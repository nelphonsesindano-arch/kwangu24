-- 013 : mandats immobiliers (propriétaire <-> agence), affectation d'un bien sous mandat accepté, affichage public limité
-- Additif. Remplace seulement kw_expire_now (pour y ajouter l'expiration des mandats) et kw_agency_attach (pour accepter un bien sous mandat).
-- À exécuter une seule fois, APRÈS 005 à 012.
-- Un mandat enregistré ici est un ACCORD NUMÉRIQUE entre deux comptes (acceptation horodatée) : ce n'est pas une signature électronique qualifiée.

create table if not exists public.mandates(
  id text primary key,
  owner uuid not null references public.profiles(id) on delete cascade,     -- le propriétaire du bien (mandant)
  agency text not null references public.agencies(id) on delete cascade,    -- l'agence (mandataire)
  prop text not null references public.props(id) on delete cascade,
  st text not null default 'proposé' check (st in ('proposé','accepté','refusé','terminé','expiré')),
  data jsonb not null default '{}'::jsonb,
  ts timestamptz not null default now()
);
create unique index if not exists mandates_active_uq on public.mandates(prop) where st in ('proposé','accepté');
create index if not exists mandates_owner_idx on public.mandates(owner, ts desc);
create index if not exists mandates_agency_idx on public.mandates(agency, ts desc);

alter table public.mandates enable row level security;
revoke all on public.mandates from anon, authenticated;
grant select, insert, update on public.mandates to authenticated;
drop policy if exists md_sel on public.mandates;
create policy md_sel on public.mandates for select to authenticated using (owner=auth.uid() or kw_can('users') or exists(select 1 from public.agencies a where a.id=mandates.agency and a.owner=auth.uid()));
drop policy if exists md_ins on public.mandates;
create policy md_ins on public.mandates for insert to authenticated with check (owner=auth.uid() and kw_active());
drop policy if exists md_upd on public.mandates;
create policy md_upd on public.mandates for update to authenticated using ((owner=auth.uid() or exists(select 1 from public.agencies a where a.id=mandates.agency and a.owner=auth.uid())) and kw_active()) with check (true);

-- Vue publique : seulement l'existence d'un mandat accepté en cours (agence, exclusivité, date de fin). Commission et conditions restent privées.
create or replace view public.pub_mandates as
  select m.id, m.agency, m.prop, coalesce((m.data->>'ex')::boolean,false) as ex, m.data->>'end' as ends, m.ts
  from public.mandates m join public.agencies a on a.id=m.agency and a.st='validée'
  where m.st='accepté' and (m.data->>'end')::date >= current_date;
grant select on public.pub_mandates to anon, authenticated;

create or replace function public.kw_mandates_guard() returns trigger language plpgsql security definer set search_path=public as $$
declare me uuid:=auth.uid(); a record; pr record; who text; d jsonb; ev jsonb; e date; ms bigint:=(extract(epoch from now())*1000)::bigint;
begin
  if coalesce(current_setting('kw.sys',true),'')='1' or me is null then return new; end if;
  if tg_op='INSERT' then
    select id, owner into pr from props where id=new.prop;
    if pr.id is null or pr.owner<>me then raise exception 'KW: Vous ne pouvez proposer un mandat que pour votre propre annonce.'; end if;
    select id, owner, st into a from agencies where id=new.agency;
    if a.id is null or a.st<>'validée' then raise exception 'KW: Agence introuvable ou non validée.'; end if;
    if a.owner=me then raise exception 'KW: Vous ne pouvez pas vous confier un mandat à vous-même.'; end if;
    if exists(select 1 from mandates where prop=new.prop and st in ('proposé','accepté')) then raise exception 'KW: Ce bien a déjà un mandat en cours ou en attente de réponse.'; end if;
    d:=new.data;
    if coalesce(d->>'end','') !~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}$' then raise exception 'KW: Date de fin du mandat invalide.'; end if;
    e:=(d->>'end')::date;
    if e<=current_date or e>current_date+interval '2 years' then raise exception 'KW: La fin du mandat doit être dans le futur et dans moins de 2 ans.'; end if;
    if coalesce(d->>'cm','') !~ '^([0-9]{1,6}(\.[0-9]{1,2})?)?$' or coalesce(d->>'cu','%') not in ('%','USD','CDF') then raise exception 'KW: Commission invalide.'; end if;
    if coalesce(d->>'cu','%')='%' and coalesce(nullif(d->>'cm',''),'0')::numeric>100 then raise exception 'KW: Une commission en pourcentage ne peut pas dépasser 100.'; end if;
    if length(coalesce(d->>'tr',''))>500 then raise exception 'KW: Conditions trop longues (500 caractères maximum).'; end if;
    new.owner:=me; new.st:='proposé';
    new.data:=jsonb_build_object('id',new.id,'ex',coalesce((d->>'ex')::boolean,false),'cm',coalesce(d->>'cm',''),'cu',coalesce(d->>'cu','%'),'end',d->>'end','tr',coalesce(d->>'tr',''),'st','proposé',
      'hist',kw_hist_add('[]'::jsonb,jsonb_build_object('s','proposé','by','propriétaire')));
    return new;
  end if;
  if new.owner<>old.owner or new.agency<>old.agency or new.prop<>old.prop then raise exception 'KW: Modification interdite.'; end if;
  select owner into a from agencies where id=old.agency;
  if me=old.owner then who:='propriétaire'; elsif me=a.owner then who:='agence'; else raise exception 'KW: Modification interdite.'; end if;
  if old.st in ('refusé','terminé','expiré') then raise exception 'KW: Ce mandat est clôturé.'; end if;
  if new.st<>old.st then
    if who='agence' then
      if not ((old.st='proposé' and new.st in ('accepté','refusé')) or (old.st='accepté' and new.st='terminé')) then raise exception 'KW: Statut invalide.'; end if;
    else
      if new.st<>'terminé' then raise exception 'KW: Le propriétaire peut seulement mettre fin au mandat.'; end if;
    end if;
  end if;
  ev:=kw_hist_add(coalesce(old.data->'hist','[]'::jsonb),jsonb_build_object('s',new.st,'by',who));
  d:=old.data;
  if new.st='accepté' and old.st='proposé' then
    if (d->>'end')::date<=current_date then raise exception 'KW: La date de fin est dépassée : demandez une nouvelle proposition.'; end if;
    d:=d||jsonb_build_object('acc',ms);
  end if;
  new.data:=d||jsonb_build_object('st',new.st,'hist',ev);
  return new;
end $$;
drop trigger if exists kw_mandates_guard on public.mandates;
create trigger kw_mandates_guard before insert or update on public.mandates for each row execute function public.kw_mandates_guard();

create or replace function public.kw_mandates_after() returns trigger language plpgsql security definer set search_path=public as $$
declare t text; ao uuid;
begin
  select left(coalesce(data->>'t','votre bien'),60) into t from props where id=new.prop;
  select owner into ao from agencies where id=new.agency;
  if tg_op='INSERT' then
    perform kw_notify(ao,'Nouvelle proposition de mandat pour « '||t||' ».','/dashboard');
    insert into agency_log(agency,actor,action,detail) values(new.agency,new.owner,'mandat','Proposition de mandat reçue');
  elsif new.st<>old.st then
    perform kw_notify(case when auth.uid()=new.owner then ao else new.owner end,'Le mandat pour « '||t||' » est '||new.st||'.','/dashboard');
    insert into agency_log(agency,actor,action,detail) values(new.agency,auth.uid(),'mandat','Mandat '||new.st);
    if new.st in ('terminé','expiré','refusé') then delete from agency_listings where agency=new.agency and kind='props' and item=new.prop; end if;
  end if;
  return new;
end $$;
drop trigger if exists kw_mandates_after on public.mandates;
create trigger kw_mandates_after after insert or update on public.mandates for each row execute function public.kw_mandates_after();

-- Expiration des mandats arrivés à leur date de fin
create or replace function public.kw_mandates_expire() returns int language plpgsql security definer set search_path=public as $$
declare o text; r record; n int:=0;
begin
  o:=coalesce(current_setting('kw.sys',true),''); perform set_config('kw.sys','1',true);
  for r in select id, owner, agency, prop from mandates where st='accepté' and (data->>'end')::date < current_date loop
    update mandates set st='expiré', data=jsonb_set(jsonb_set(data,'{st}','"expiré"'),'{hist}',kw_hist_add(coalesce(data->'hist','[]'::jsonb),jsonb_build_object('s','expiré','by','système'))) where id=r.id;
    delete from agency_listings where agency=r.agency and kind='props' and item=r.prop;
    perform kw_notify(r.owner,'Un mandat est arrivé à échéance.','/dashboard'); n:=n+1;
  end loop;
  perform set_config('kw.sys',o,true);
  return n;
end $$;
revoke all on function public.kw_mandates_expire() from public, anon, authenticated;
grant execute on function public.kw_mandates_expire() to service_role;

create or replace function public.kw_expire_now() returns jsonb language plpgsql security definer set search_path=public as $$
declare r jsonb;
begin
  if not kw_can('stats') then raise exception 'KW: Non autorisé.'; end if;
  r:=kw_expire();
  return r||jsonb_build_object('mandats_expires',kw_mandates_expire());
end $$;
revoke all on function public.kw_expire_now() from public, anon;
grant execute on function public.kw_expire_now() to authenticated;

-- Un bien sous mandat ACCEPTÉ peut être affecté à l'agence par son responsable ou par un agent autorisé
create or replace function public.kw_agency_attach(p_kind text, p_item text, p_agency text) returns void language plpgsql security definer set search_path=public as $$
declare a record; own uuid; ok boolean:=false; mand boolean:=false;
begin
  if auth.uid() is null or not kw_active() then raise exception 'KW: Connexion requise.'; end if;
  select id, owner into a from agencies where id=p_agency and st='validée';
  if a.id is null then raise exception 'KW: Agence introuvable ou non validée.'; end if;
  if p_kind='props' then select owner into own from props where id=p_item;
  elsif p_kind='market' then select owner into own from market where id=p_item;
  else raise exception 'KW: Type d’annonce invalide.'; end if;
  if own is null then raise exception 'KW: Annonce introuvable.'; end if;
  if p_kind='props' then
    mand:=exists(select 1 from mandates where prop=p_item and agency=a.id and st='accepté' and (data->>'end')::date>=current_date);
  end if;
  if own<>auth.uid() and not mand then raise exception 'KW: Vous ne pouvez affecter que vos propres annonces ou les biens sous mandat accepté.'; end if;
  if a.owner=auth.uid() then ok:=true;
  else ok:=exists(select 1 from agency_members where agency=a.id and member=auth.uid() and st='actif' and perms ? 'publier'); end if;
  if not ok then raise exception 'KW: Vous n’avez pas la permission d’affecter des annonces à cette agence.'; end if;
  if exists(select 1 from agency_listings where kind=p_kind and item=p_item) then raise exception 'KW: Cette annonce est déjà affectée à une agence. Retirez-la d’abord.'; end if;
  insert into agency_listings(id,agency,kind,item,owner) values(substr(md5(random()::text||clock_timestamp()::text),1,12),a.id,p_kind,p_item,own);
  insert into agency_log(agency,actor,action,detail) values(a.id,auth.uid(),'annonce','Annonce affectée ('||p_kind||case when mand and own<>auth.uid() then ', sous mandat' else '' end||')');
end $$;
revoke all on function public.kw_agency_attach(text,text,text) from public, anon;
grant execute on function public.kw_agency_attach(text,text,text) to authenticated;

-- Planification quotidienne (si pg_cron est disponible)
do $cron$
begin
  create extension if not exists pg_cron;
  perform cron.schedule('kwangu-mandates','5 0 * * *','select public.kw_mandates_expire()');
exception when others then
  raise notice 'pg_cron indisponible (%). Le bouton de l''administration applique aussi l''expiration des mandats.', sqlerrm;
end $cron$;

insert into public.schema_migrations(version) values ('013_mandates') on conflict do nothing;
