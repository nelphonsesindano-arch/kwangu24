-- 006 : transparence des annonces, modification, pause / réactivation / archivage, historique, adresse privée
-- Additif : ne supprime aucune donnée. À exécuter une seule fois dans le SQL Editor de Supabase, APRÈS 005_visits.sql.

-- Historique des annonces (30 dernières entrées)
create or replace function public.kw_hist_add(h jsonb, e jsonb) returns jsonb language sql immutable set search_path=public as $$
  select coalesce(jsonb_agg(x.e order by x.ord),'[]'::jsonb)
  from jsonb_array_elements(coalesce(h,'[]'::jsonb)||jsonb_build_array(e||jsonb_build_object('t',(extract(epoch from now())*1000)::bigint))) with ordinality as x(e,ord)
  where x.ord>greatest(jsonb_array_length(coalesce(h,'[]'::jsonb))+1-30,0)
$$;

-- Champs de transparence (tous facultatifs, validés par le serveur)
create or replace function public.kw_props_cond(d jsonb) returns void language plpgsql immutable set search_path=public as $$
declare x jsonb;
begin
  if coalesce(nullif(d->>'ad',''),'0') !~ '^[0-9]{1,2}(\.[0-9])?$' or coalesce(nullif(d->>'ad',''),'0')::numeric>12 then raise exception 'KW: Avance demandée invalide (0 à 12 mois).'; end if;
  if coalesce(d->>'fv','') !~ '^[0-9]{0,6}$' then raise exception 'KW: Frais de visite invalides.'; end if;
  if coalesce(d->>'cm','') !~ '^([0-9]{1,7}(\.[0-9]{1,2})?)?$' then raise exception 'KW: Commission invalide.'; end if;
  if coalesce(nullif(d->>'cp',''),'aucune') not in ('aucune','locataire','propriétaire','partagée') then raise exception 'KW: Payeur de la commission invalide.'; end if;
  if coalesce(nullif(d->>'cm',''),'0')::numeric>0 and coalesce(nullif(d->>'cp',''),'aucune')='aucune' then raise exception 'KW: Indiquez qui paie la commission.'; end if;
  if coalesce(d->>'et','') not in ('','neuf','bon','à rénover') then raise exception 'KW: État du bien invalide.'; end if;
  if coalesce(d->>'av','') !~ '^([0-9]{4}-[0-9]{2}-[0-9]{2})?$' then raise exception 'KW: Date de disponibilité invalide.'; end if;
  if length(coalesce(d->>'cd',''))>500 then raise exception 'KW: Conditions particulières trop longues (500 caractères maximum).'; end if;
  if length(coalesce(d->>'rp',''))>200 then raise exception 'KW: Points de repère trop longs (200 caractères maximum).'; end if;
  if d ? 'ng' and jsonb_typeof(d->'ng') not in ('boolean','null') then raise exception 'KW: Négociation invalide.'; end if;
  if d ? 'eq' and jsonb_typeof(d->'eq')<>'null' then
    if jsonb_typeof(d->'eq')<>'array' or jsonb_array_length(d->'eq')>20 then raise exception 'KW: Équipements invalides (20 maximum).'; end if;
    for x in select * from jsonb_array_elements(d->'eq') loop
      if jsonb_typeof(x)<>'string' or length(x#>>'{}')>40 then raise exception 'KW: Équipement invalide (40 caractères maximum).'; end if;
    end loop;
  end if;
end $$;

-- Contrôles communs de l'annonce (mêmes règles qu'à la création), réutilisés lors d'une modification
create or replace function public.kw_props_check(d jsonb) returns void language plpgsql immutable set search_path=public as $$
begin
    if length(coalesce(d->>'t',''))<3 or length(d->>'t')>120 then raise exception 'KW: Titre invalide (3 à 120 caractères).'; end if;
    if length(coalesce(d->>'d',''))>3000 then raise exception 'KW: Description trop longue (3000 caractères maximum).'; end if;
    if length(coalesce(d->>'q',''))>60 then raise exception 'KW: Quartier trop long.'; end if;
    if coalesce(d->>'cur','') not in ('USD','CDF') or coalesce(d->>'tr','') not in ('location','vente')
       or coalesce(d->>'type','') not in ('Maison','Appartement','Studio','Chambre','Parcelle','Terrain','Bureau','Boutique','Entrepôt')
       or coalesce(d->>'c','') not in ('Lubumbashi','Kampemba','Kenya','Katuba','Ruashi','Annexe','Golf') then raise exception 'KW: Données de l’annonce invalides.'; end if;
    if coalesce(d->>'pr','') !~ '^[0-9]+(\.[0-9]+)?$' then raise exception 'KW: Prix invalide.'; end if;
    if (d->>'pr')::numeric<=0 or (d->>'pr')::numeric>1000000000 then raise exception 'KW: Prix invalide.'; end if;
    if coalesce(d->>'ch','') !~ '^[0-9]{0,4}$' or coalesce(d->>'sb','') !~ '^[0-9]{0,4}$' or coalesce(d->>'sf','') !~ '^[0-9]{0,4}$' then raise exception 'KW: Nombre de chambres, salles de bain ou surface invalide.'; end if;
    if coalesce(nullif(d->>'gar',''),'0') !~ '^[0-9]+(\.[0-9]+)?$' or coalesce(nullif(d->>'gar',''),'0')::numeric>12 then raise exception 'KW: Garantie locative invalide.'; end if;
    if jsonb_typeof(d->'ph') is distinct from 'array' then raise exception 'KW: Photos invalides.'; end if;
    if jsonb_array_length(d->'ph')>8 or exists(select 1 from jsonb_array_elements_text(d->'ph') u where u !~ '^https://[a-z0-9.-]+\.supabase\.co/storage/v1/object/public/media/[A-Za-z0-9_./-]+$') then raise exception 'KW: Photos invalides.'; end if;
    if jsonb_typeof(d->'vd')='array' then
      if jsonb_array_length(d->'vd')>1 or exists(select 1 from jsonb_array_elements_text(d->'vd') u where u !~ '^https://[a-z0-9.-]+\.supabase\.co/storage/v1/object/public/media/[A-Za-z0-9_./-]+$') then raise exception 'KW: Vidéo invalide.'; end if;
    end if;
    if d->>'tr'='location' and d->>'type' in ('Maison','Appartement','Studio','Chambre') and coalesce(nullif(d->>'gar','')::numeric,0)>3 then raise exception 'KW: Garantie locative supérieure à 3 mois de loyer : interdit pour un bail résidentiel (loi 15/025, art. 18).'; end if;
  perform kw_props_cond(d);
end $$;

-- Règles des annonces (remplace la version précédente : mêmes contrôles, plus champs, statuts et historique)
create or replace function public.kw_props_guard() returns trigger language plpgsql security definer set search_path=public as $$
declare chg boolean; fl jsonb; ev jsonb; rl jsonb; lo int:=30; hi int:=60; au boolean:=true; sc jsonb; sv int; lv text; ok boolean; stf boolean;
begin
  if coalesce(current_setting('kw.sys',true),'')='1' or auth.uid() is null then
    new.data:=jsonb_set(new.data,'{st}',to_jsonb(new.st)); return new; end if;
  stf:=kw_can('props');
  if tg_op='INSERT' then
    new.owner:=auth.uid();
    if length(coalesce(new.data->>'t',''))<3 or length(new.data->>'t')>120 then raise exception 'KW: Titre invalide (3 à 120 caractères).'; end if;
    if length(coalesce(new.data->>'d',''))>3000 then raise exception 'KW: Description trop longue (3000 caractères maximum).'; end if;
    if length(coalesce(new.data->>'q',''))>60 then raise exception 'KW: Quartier trop long.'; end if;
    if coalesce(new.data->>'cur','') not in ('USD','CDF') or coalesce(new.data->>'tr','') not in ('location','vente')
       or coalesce(new.data->>'type','') not in ('Maison','Appartement','Studio','Chambre','Parcelle','Terrain','Bureau','Boutique','Entrepôt')
       or coalesce(new.data->>'c','') not in ('Lubumbashi','Kampemba','Kenya','Katuba','Ruashi','Annexe','Golf') then raise exception 'KW: Données de l’annonce invalides.'; end if;
    if coalesce(new.data->>'pr','') !~ '^[0-9]+(\.[0-9]+)?$' then raise exception 'KW: Prix invalide.'; end if;
    if (new.data->>'pr')::numeric<=0 or (new.data->>'pr')::numeric>1000000000 then raise exception 'KW: Prix invalide.'; end if;
    if coalesce(new.data->>'ch','') !~ '^[0-9]{0,4}$' or coalesce(new.data->>'sb','') !~ '^[0-9]{0,4}$' or coalesce(new.data->>'sf','') !~ '^[0-9]{0,4}$' then raise exception 'KW: Nombre de chambres, salles de bain ou surface invalide.'; end if;
    if coalesce(nullif(new.data->>'gar',''),'0') !~ '^[0-9]+(\.[0-9]+)?$' or coalesce(nullif(new.data->>'gar',''),'0')::numeric>12 then raise exception 'KW: Garantie locative invalide.'; end if;
    if jsonb_typeof(new.data->'ph') is distinct from 'array' then raise exception 'KW: Photos invalides.'; end if;
    if jsonb_array_length(new.data->'ph')>8 or exists(select 1 from jsonb_array_elements_text(new.data->'ph') u where u !~ '^https://[a-z0-9.-]+\.supabase\.co/storage/v1/object/public/media/[A-Za-z0-9_./-]+$') then raise exception 'KW: Photos invalides.'; end if;
    if jsonb_typeof(new.data->'vd')='array' then
      if jsonb_array_length(new.data->'vd')>1 or exists(select 1 from jsonb_array_elements_text(new.data->'vd') u where u !~ '^https://[a-z0-9.-]+\.supabase\.co/storage/v1/object/public/media/[A-Za-z0-9_./-]+$') then raise exception 'KW: Vidéo invalide.'; end if;
    end if;
    if (select count(*) from props where owner=auth.uid() and ts>now()-interval '1 day')>=10 then raise exception 'KW: Limite de 10 annonces par jour atteinte.'; end if;
    if new.data->>'tr'='location' and new.data->>'type' in ('Maison','Appartement','Studio','Chambre') and coalesce(nullif(new.data->>'gar','')::numeric,0)>3 then raise exception 'KW: Garantie locative supérieure à 3 mois de loyer : interdit pour un bail résidentiel (loi 15/025, art. 18).'; end if;
    perform kw_props_cond(new.data);
    new.data:=jsonb_set(new.data - 'risk' - 'contact','{u}',to_jsonb(new.owner::text));
    new.data:=jsonb_set(jsonb_set(jsonb_set(new.data,'{v}','[]'::jsonb),'{vs}','"aucune"'::jsonb),'{prem}','false'::jsonb);
    new.data:=jsonb_set(new.data,'{views}','0'::jsonb);
    new.data:=jsonb_set(new.data,'{hist}',kw_hist_add('[]'::jsonb,jsonb_build_object('s','créée','by','propriétaire')));
    if coalesce((new.data->>'sh')::boolean,false) then new.data:=jsonb_set(new.data,'{contact}',to_jsonb(coalesce((select phone from profiles where id=new.owner),''))); end if;
    select data into rl from settings where key='rules';
    if rl is not null then lo:=coalesce((rl->'th'->>'low')::int,30); hi:=coalesce((rl->'th'->>'high')::int,60); au:=coalesce((rl->>'auto')::boolean,true); end if;
    sc:=kw_score(new.id,new.owner,new.data); sv:=(sc->>'s')::int;
    lv:=case when sv<lo then 'faible' when sv<hi then 'moyen' else 'élevé' end;
    ok:=coalesce(jsonb_array_length(new.data->'ph'),0)>0 and length(coalesce(new.data->>'d',''))>=20 and coalesce((new.data->>'pr')::numeric,0)>0;
    new.st:=case when lv='faible' and au and ok then 'publiée' when lv='élevé' then 'à vérifier' else 'en attente' end;
    new.data:=jsonb_set(new.data,'{risk}',jsonb_build_object('s',sv,'lv',lv,'w',sc->'w'));
    insert into audit(id,data) values(gen_random_uuid()::text,jsonb_build_object('t',(extract(epoch from now())*1000)::bigint,'u','Système KWANGU','a','Annonce « '||coalesce(new.data->>'t','')||' » : risque '||sv||'/100 ('||lv||') → '||new.st));
  elsif not stf then
    if new.owner<>old.owner then raise exception 'interdit'; end if;
    new.data:=new.data || jsonb_build_object('v',coalesce(old.data->'v','[]'::jsonb),'prem',coalesce(old.data->'prem','false'::jsonb),'risk',old.data->'risk','contact',old.data->'contact','views',coalesce(old.data->'views','0'::jsonb),'u',old.data->'u');
    if new.st<>old.st and not ((old.st='publiée' and new.st='en pause') or (old.st='en pause' and new.st='publiée' and coalesce(old.data->>'pz','')='true') or (old.st in ('archivée','retirée') and new.st='en attente') or new.st in ('louée','vendue','retirée','archivée')) then new.st:=old.st; end if;
    if coalesce(new.data->>'vs','') not in (coalesce(old.data->>'vs',''),'demandée') then new.data:=jsonb_set(new.data,'{vs}',coalesce(old.data->'vs','"aucune"'::jsonb)); end if;
    new.data:=jsonb_set(new.data,'{pz}',to_jsonb(new.st='en pause' and (old.st='publiée' or coalesce(old.data->>'pz','')='true')));
    chg:=(new.data - 'st' - 'hist' - 'risk' - 'views' - 'v' - 'vs' - 'prem' - 'pz') is distinct from (old.data - 'st' - 'hist' - 'risk' - 'views' - 'v' - 'vs' - 'prem' - 'pz');
    ev:=coalesce(old.data->'hist','[]'::jsonb);
    if chg then
      perform kw_props_check(new.data);
      select coalesce(jsonb_agg(k order by k),'[]'::jsonb) into fl from jsonb_object_keys(new.data) k where k not in ('st','hist','risk','views','v','vs','prem','pz','u','contact','id') and (new.data->k) is distinct from (old.data->k);
      ev:=kw_hist_add(ev,jsonb_build_object('s','modifiée','f',fl,'by','propriétaire'));
      select data into rl from settings where key='rules';
      if rl is not null then lo:=coalesce((rl->'th'->>'low')::int,30); hi:=coalesce((rl->'th'->>'high')::int,60); end if;
      sc:=kw_score(new.id,new.owner,new.data); sv:=(sc->>'s')::int;
      lv:=case when sv<lo then 'faible' when sv<hi then 'moyen' else 'élevé' end;
      new.data:=jsonb_set(new.data,'{risk}',jsonb_build_object('s',sv,'lv',lv,'w',sc->'w'));
      if lv='élevé' and new.st='publiée' then new.st:='à vérifier'; end if;
    end if;
    if new.st<>old.st then ev:=kw_hist_add(ev,jsonb_build_object('s',new.st,'by','propriétaire')); end if;
    new.data:=jsonb_set(new.data,'{hist}',ev);
  else
    if new.st<>old.st then new.data:=jsonb_set(new.data,'{hist}',kw_hist_add(coalesce(old.data->'hist','[]'::jsonb),jsonb_build_object('s',new.st,'by','modération'))); end if;
  end if;
  new.data:=jsonb_set(new.data,'{st}',to_jsonb(new.st));
  return new;
end $$;
-- Adresse exacte privée : jamais dans la fiche publique. Visible par le propriétaire, le personnel autorisé
-- et le visiteur dont la visite est confirmée.
create table if not exists public.prop_private(
  prop text primary key references public.props(id) on delete cascade,
  owner uuid not null references public.profiles(id) on delete cascade,
  addr text not null check (length(addr) between 3 and 200),
  ts timestamptz not null default now()
);
alter table public.prop_private enable row level security;
revoke all on public.prop_private from anon;
grant select, insert, update, delete on public.prop_private to authenticated;
drop policy if exists pp_sel on public.prop_private;
create policy pp_sel on public.prop_private for select to authenticated using (
  owner=auth.uid() or kw_can('props')
  or exists(select 1 from public.visits v where v.prop=prop_private.prop and v.owner=auth.uid() and v.st in ('confirmée','effectuée')));
drop policy if exists pp_ins on public.prop_private;
create policy pp_ins on public.prop_private for insert to authenticated with check (owner=auth.uid() and kw_active() and exists(select 1 from public.props p where p.id=prop and p.owner=auth.uid()));
drop policy if exists pp_upd on public.prop_private;
create policy pp_upd on public.prop_private for update to authenticated using (owner=auth.uid() and kw_active()) with check (owner=auth.uid() and kw_active());
drop policy if exists pp_del on public.prop_private;
create policy pp_del on public.prop_private for delete to authenticated using (owner=auth.uid());

insert into public.schema_migrations(version) values ('006_listing_transparency') on conflict do nothing;
