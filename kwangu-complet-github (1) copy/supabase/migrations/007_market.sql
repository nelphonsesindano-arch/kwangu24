-- 007 : marketplace multisectoriel (voitures, construction et matériaux, équipements et machines, services)
-- Additif : ne modifie ni ne supprime aucune donnée. À exécuter une seule fois, APRÈS 005 et 006.

create table if not exists public.market(
  id text primary key,
  owner uuid not null references public.profiles(id) on delete cascade,
  sector text not null check (sector in ('auto','construction','equipement','service')),
  st text not null default 'en attente',
  data jsonb not null,
  ts timestamptz not null default now()
);
create index if not exists market_pub_idx on public.market(sector, ts desc) where st='publiée';
create index if not exists market_owner_idx on public.market(owner, ts desc);

alter table public.market enable row level security;
revoke all on public.market from anon;
grant select on public.market to anon;
grant select, insert, update on public.market to authenticated;
drop policy if exists mk_sel on public.market;
create policy mk_sel on public.market for select using (st='publiée' or owner=auth.uid() or kw_can('props'));
drop policy if exists mk_ins on public.market;
create policy mk_ins on public.market for insert to authenticated with check (owner=auth.uid() and kw_active());
drop policy if exists mk_upd on public.market;
create policy mk_upd on public.market for update to authenticated using ((owner=auth.uid() and kw_active()) or kw_can('props')) with check (true);

-- Contrôles communs et propres à chaque secteur (appliqués par la base : le navigateur ne peut pas les contourner)
create or replace function public.kw_market_check(sec text, d jsonb) returns void language plpgsql immutable set search_path=public as $$
declare x jsonb; yr int:=extract(year from now())::int;
begin
  if length(coalesce(d->>'t',''))<3 or length(d->>'t')>120 then raise exception 'KW: Titre invalide (3 à 120 caractères).'; end if;
  if length(coalesce(d->>'d',''))<20 or length(d->>'d')>3000 then raise exception 'KW: Description invalide (20 à 3000 caractères).'; end if;
  if length(coalesce(d->>'q',''))>60 then raise exception 'KW: Quartier trop long.'; end if;
  if coalesce(d->>'cur','') not in ('USD','CDF') or coalesce(d->>'c','') not in ('Lubumbashi','Kampemba','Kenya','Katuba','Ruashi','Annexe','Golf') then raise exception 'KW: Devise ou commune invalide.'; end if;
  if coalesce(d->>'pr','') !~ '^[0-9]{1,10}(\.[0-9]{1,2})?$' then raise exception 'KW: Prix invalide.'; end if;
  if (d->>'pr')::numeric<=0 then raise exception 'KW: Prix invalide.'; end if;
  if jsonb_typeof(d->'ph') is distinct from 'array' then raise exception 'KW: Photos invalides.'; end if;
  if jsonb_array_length(d->'ph')>8 or exists(select 1 from jsonb_array_elements_text(d->'ph') u where u !~ '^https://[a-z0-9.-]+\.supabase\.co/storage/v1/object/public/media/[A-Za-z0-9_./-]+$') then raise exception 'KW: Photos invalides.'; end if;
  if jsonb_typeof(d->'vd')='array' then
    if jsonb_array_length(d->'vd')>1 or exists(select 1 from jsonb_array_elements_text(d->'vd') u where u !~ '^https://[a-z0-9.-]+\.supabase\.co/storage/v1/object/public/media/[A-Za-z0-9_./-]+$') then raise exception 'KW: Vidéo invalide.'; end if;
  end if;
  if sec='auto' then
    if coalesce(d->>'kind','') not in ('voiture','moto','camion','utilitaire','professionnel') then raise exception 'KW: Type de véhicule invalide.'; end if;
    if length(coalesce(d->>'mk',''))<2 or length(d->>'mk')>40 or length(coalesce(d->>'md',''))<1 or length(d->>'md')>40 then raise exception 'KW: Marque ou modèle invalide.'; end if;
    if coalesce(d->>'yr','') !~ '^[0-9]{4}$' or (d->>'yr')::int<1950 or (d->>'yr')::int>yr+1 then raise exception 'KW: Année invalide.'; end if;
    if coalesce(d->>'km','') !~ '^[0-9]{1,7}$' then raise exception 'KW: Kilométrage invalide.'; end if;
    if coalesce(d->>'et','') not in ('neuf','bon','à réparer') then raise exception 'KW: État du véhicule invalide.'; end if;
    if coalesce(d->>'cb','') not in ('essence','diesel','hybride','électrique','autre') then raise exception 'KW: Carburant invalide.'; end if;
    if coalesce(d->>'bv','') not in ('manuelle','automatique') then raise exception 'KW: Transmission invalide.'; end if;
    if d ? 'dc' and jsonb_typeof(d->'dc')<>'null' then
      if jsonb_typeof(d->'dc')<>'array' or jsonb_array_length(d->'dc')>10 then raise exception 'KW: Documents invalides (10 maximum).'; end if;
      for x in select * from jsonb_array_elements(d->'dc') loop
        if jsonb_typeof(x)<>'string' or length(x#>>'{}')>40 then raise exception 'KW: Document invalide (40 caractères maximum).'; end if;
      end loop;
    end if;
  elsif sec='construction' then
    if coalesce(d->>'kind','') not in ('Ciment','Fer à béton','Sable','Gravier','Briques','Bois','Toiture','Équipement de construction','Fournisseur','Entrepreneur','Service de construction') then raise exception 'KW: Catégorie invalide.'; end if;
    if coalesce(d->>'qt','') !~ '^([0-9]{1,9}(\.[0-9]{1,2})?)?$' then raise exception 'KW: Quantité invalide.'; end if;
    if coalesce(d->>'un','') not in ('','sac','tonne','kg','m3','m2','pièce','barre','camion','lot') then raise exception 'KW: Unité invalide.'; end if;
    if coalesce(d->>'pg','') !~ '^([0-9]{1,10}(\.[0-9]{1,2})?)?$' or coalesce(d->>'pd','') !~ '^([0-9]{1,10}(\.[0-9]{1,2})?)?$' then raise exception 'KW: Prix de gros ou de détail invalide.'; end if;
    if d ? 'lv' and jsonb_typeof(d->'lv') not in ('boolean','null') then raise exception 'KW: Livraison invalide.'; end if;
    if length(coalesce(d->>'cd',''))>300 then raise exception 'KW: Conditions de commande trop longues (300 caractères maximum).'; end if;
    if coalesce(d->>'dp','') not in ('','en stock','sur commande') then raise exception 'KW: Disponibilité invalide.'; end if;
  elsif sec='equipement' then
    if coalesce(d->>'kind','') not in ('Machine industrielle','Matériel minier','Équipement agricole','Groupe électrogène','Engin de chantier','Équipement professionnel') then raise exception 'KW: Catégorie invalide.'; end if;
    if coalesce(d->>'md','') not in ('vente','location','les deux') then raise exception 'KW: Mode vente ou location invalide.'; end if;
    if coalesce(d->>'et','') not in ('neuf','bon','à réparer') then raise exception 'KW: État invalide.'; end if;
    if length(coalesce(d->>'mk',''))>40 then raise exception 'KW: Marque trop longue.'; end if;
    if coalesce(d->>'lj','') !~ '^([0-9]{1,8}(\.[0-9]{1,2})?)?$' or coalesce(d->>'cg','') !~ '^([0-9]{1,8}(\.[0-9]{1,2})?)?$' or coalesce(d->>'dm','') !~ '^[0-9]{0,3}$' then raise exception 'KW: Prix de location, caution ou durée invalide.'; end if;
    if d->>'md' in ('location','les deux') and coalesce(d->>'lj','')='' then raise exception 'KW: Indiquez le prix de location par jour.'; end if;
    if length(coalesce(d->>'cd',''))>300 then raise exception 'KW: Conditions d’utilisation trop longues (300 caractères maximum).'; end if;
  elsif sec='service' then
    if coalesce(d->>'kind','') not in ('Construction','Transport','Réparation','Installation','Services immobiliers','Services professionnels','Maintenance','Autre') then raise exception 'KW: Catégorie de service invalide.'; end if;
    if coalesce(d->>'un','') not in ('forfait','heure','jour','m2') then raise exception 'KW: Unité de prix invalide.'; end if;
    if length(coalesce(d->>'zn',''))>100 then raise exception 'KW: Zone trop longue.'; end if;
    if coalesce(d->>'ex','') !~ '^[0-9]{0,2}$' then raise exception 'KW: Expérience invalide.'; end if;
  else
    raise exception 'KW: Secteur invalide.';
  end if;
end $$;

-- Règles de l'annonce : propriétaire fixé par le serveur, limites, statuts, historique
create or replace function public.kw_market_guard() returns trigger language plpgsql security definer set search_path=public as $$
declare stf boolean; chg boolean; fl jsonb; ev jsonb; ok boolean;
begin
  if coalesce(current_setting('kw.sys',true),'')='1' or auth.uid() is null then
    new.data:=jsonb_set(new.data,'{st}',to_jsonb(new.st)); return new; end if;
  stf:=kw_can('props');
  if tg_op='INSERT' then
    new.owner:=auth.uid();
    perform kw_market_check(new.sector,new.data);
    if (select count(*) from market where owner=auth.uid() and ts>now()-interval '1 day')>=20 then raise exception 'KW: Limite de 20 annonces par jour atteinte.'; end if;
    if exists(select 1 from market where owner=auth.uid() and sector=new.sector and lower(data->>'t')=lower(new.data->>'t') and st in ('publiée','en attente','en pause')) then raise exception 'KW: Une annonce avec ce titre existe déjà.'; end if;
    new.data:=jsonb_set(new.data - 'contact','{u}',to_jsonb(new.owner::text));
    new.data:=jsonb_set(new.data,'{views}','0'::jsonb);
    new.data:=jsonb_set(new.data,'{hist}',kw_hist_add('[]'::jsonb,jsonb_build_object('s','créée','by','vendeur')));
    if coalesce((new.data->>'sh')::boolean,false) then new.data:=jsonb_set(new.data,'{contact}',to_jsonb(coalesce((select phone from profiles where id=new.owner),''))); end if;
    ok:=new.sector in ('service','construction') or jsonb_array_length(new.data->'ph')>0;
    new.st:=case when ok then 'publiée' else 'en attente' end;
  elsif not stf then
    if new.owner<>old.owner or new.sector<>old.sector then raise exception 'KW: Modification interdite.'; end if;
    new.data:=(new.data - 'contact' - 'u' - 'views') || jsonb_strip_nulls(jsonb_build_object('u',old.data->'u','contact',old.data->'contact','views',old.data->'views'));
    if new.st<>old.st and not ((old.st='publiée' and new.st='en pause') or (old.st='en pause' and new.st='publiée' and coalesce(old.data->>'pz','')='true') or (old.st in ('archivée','retirée') and new.st='en attente') or new.st in ('vendue','retirée','archivée')) then new.st:=old.st; end if;
    new.data:=jsonb_set(new.data,'{pz}',to_jsonb(new.st='en pause' and (old.st='publiée' or coalesce(old.data->>'pz','')='true')));
    chg:=(new.data - 'st' - 'hist' - 'views' - 'pz' - 'contact') is distinct from (old.data - 'st' - 'hist' - 'views' - 'pz' - 'contact');
    ev:=coalesce(old.data->'hist','[]'::jsonb);
    if chg then
      perform kw_market_check(new.sector,new.data);
      select coalesce(jsonb_agg(k order by k),'[]'::jsonb) into fl from jsonb_object_keys(new.data) k where k not in ('st','hist','views','pz','u','contact','id') and (new.data->k) is distinct from (old.data->k);
      ev:=kw_hist_add(ev,jsonb_build_object('s','modifiée','f',fl,'by','vendeur'));
      new.data:=new.data - 'contact';
      if coalesce((new.data->>'sh')::boolean,false) then new.data:=jsonb_set(new.data,'{contact}',to_jsonb(coalesce((select phone from profiles where id=new.owner),''))); end if;
    end if;
    if new.st<>old.st then ev:=kw_hist_add(ev,jsonb_build_object('s',new.st,'by','vendeur')); end if;
    new.data:=jsonb_set(new.data,'{hist}',ev);
  else
    if new.st<>old.st then new.data:=jsonb_set(new.data,'{hist}',kw_hist_add(coalesce(old.data->'hist','[]'::jsonb),jsonb_build_object('s',new.st,'by','modération'))); end if;
  end if;
  new.data:=jsonb_set(new.data,'{st}',to_jsonb(new.st));
  return new;
end $$;
drop trigger if exists kw_market_guard on public.market;
create trigger kw_market_guard before insert or update on public.market for each row execute function public.kw_market_guard();

insert into public.schema_migrations(version) values ('007_market') on conflict do nothing;
