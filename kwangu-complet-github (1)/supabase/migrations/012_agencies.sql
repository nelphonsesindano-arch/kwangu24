-- 012 : agences multi-agents (profil validé, agents par code d'invitation, permissions, affectation des annonces,
--       performances avec consentement de l'agent, historique des actions)
-- Additif : ne modifie aucune règle existante, n'ajoute qu'une lecture des visites pour l'agence. À exécuter une seule fois, APRÈS 005 à 011.

create table if not exists public.agencies(
  id text primary key,
  owner uuid not null unique references public.profiles(id) on delete cascade,
  st text not null default 'en attente' check (st in ('en attente','validée','refusée','suspendue')),
  data jsonb not null,
  ts timestamptz not null default now()
);
create table if not exists public.agency_members(
  id text primary key,
  agency text not null references public.agencies(id) on delete cascade,
  member uuid not null references public.profiles(id) on delete cascade,
  st text not null default 'actif' check (st in ('actif','retiré')),
  perms jsonb not null default '["publier","vitrine"]'::jsonb,
  data jsonb not null default '{}'::jsonb,
  ts timestamptz not null default now(),
  unique (agency, member)
);
create table if not exists public.agency_listings(
  id text primary key,
  agency text not null references public.agencies(id) on delete cascade,
  kind text not null check (kind in ('props','market')),
  item text not null,
  owner uuid not null references public.profiles(id) on delete cascade,
  ts timestamptz not null default now(),
  unique (kind, item)
);
-- Codes d'invitation : table PRIVÉE (jamais dans la fiche publique de l'agence)
create table if not exists public.agency_codes(
  id text primary key references public.agencies(id) on delete cascade,
  code text not null unique,
  ts timestamptz not null default now()
);
create table if not exists public.agency_log(
  id text primary key default substr(md5(random()::text||clock_timestamp()::text),1,12),
  agency text not null references public.agencies(id) on delete cascade,
  actor uuid,
  action text not null,
  detail text not null default '',
  ts timestamptz not null default now()
);
create index if not exists agency_members_agency_idx on public.agency_members(agency);
create index if not exists agency_listings_agency_idx on public.agency_listings(agency);
create index if not exists agency_log_agency_idx on public.agency_log(agency, ts desc);

alter table public.agencies enable row level security;
alter table public.agency_members enable row level security;
alter table public.agency_listings enable row level security;
alter table public.agency_log enable row level security;
alter table public.agency_codes enable row level security;
revoke all on public.agencies, public.agency_members, public.agency_listings, public.agency_log, public.agency_codes from anon, authenticated;
grant select on public.agencies, public.agency_members, public.agency_listings to anon, authenticated;
grant select on public.agency_log, public.agency_codes to authenticated;
grant insert, update on public.agencies to authenticated;

-- Lecture : le public ne voit que les agences validées, leurs agents « en vitrine » et les annonces affectées
drop policy if exists ag_sel on public.agencies;
create policy ag_sel on public.agencies for select using (st='validée' or owner=auth.uid() or kw_can('users'));
drop policy if exists ag_ins on public.agencies;
create policy ag_ins on public.agencies for insert to authenticated with check (owner=auth.uid() and kw_active());
drop policy if exists ag_upd on public.agencies;
create policy ag_upd on public.agencies for update to authenticated using ((owner=auth.uid() and kw_active()) or kw_can('users')) with check (true);
drop policy if exists am_sel on public.agency_members;
create policy am_sel on public.agency_members for select using (
  member=auth.uid() or kw_can('users')
  or exists(select 1 from public.agencies a where a.id=agency_members.agency and a.owner=auth.uid())
  or (st='actif' and perms ? 'vitrine' and exists(select 1 from public.agencies a where a.id=agency_members.agency and a.st='validée')));
drop policy if exists al_sel on public.agency_listings;
create policy al_sel on public.agency_listings for select using (exists(select 1 from public.agencies a where a.id=agency_listings.agency and a.st='validée') or owner=auth.uid() or kw_can('users'));
drop policy if exists ac_sel on public.agency_codes;
create policy ac_sel on public.agency_codes for select to authenticated using (exists(select 1 from public.agencies a where a.id=agency_codes.id and a.owner=auth.uid()));
drop policy if exists alog_sel on public.agency_log;
create policy alog_sel on public.agency_log for select to authenticated using (kw_can('users') or exists(select 1 from public.agencies a where a.id=agency_log.agency and a.owner=auth.uid()));

-- Les performances : l'agence voit les visites des annonces AFFECTÉES à l'agence, uniquement si l'agent a donné son accord à son entrée
drop policy if exists v_sel_agency on public.visits;
create policy v_sel_agency on public.visits for select to authenticated using (
  exists(select 1 from public.agency_listings al
    join public.agencies a on a.id=al.agency and a.owner=auth.uid() and a.st='validée'
    join public.agency_members m on m.agency=a.id and m.member=visits.host and m.st='actif' and coalesce(m.data->>'consent','')='true'
    where al.kind='props' and al.item=visits.prop));

create or replace function public.kw_agencies_check(d jsonb) returns void language plpgsql immutable set search_path=public as $$
declare x jsonb;
begin
  if length(coalesce(d->>'nm',''))<3 or length(d->>'nm')>80 then raise exception 'KW: Nom de l’agence invalide (3 à 80 caractères).'; end if;
  if length(coalesce(d->>'ds',''))<20 or length(d->>'ds')>1000 then raise exception 'KW: Présentation invalide (20 à 1000 caractères).'; end if;
  if jsonb_typeof(d->'zn') is distinct from 'array' or jsonb_array_length(d->'zn')<1 or jsonb_array_length(d->'zn')>8 then raise exception 'KW: Choisissez 1 à 8 zones d’intervention.'; end if;
  for x in select * from jsonb_array_elements(d->'zn') loop
    if jsonb_typeof(x)<>'string' or (x#>>'{}') not in ('Lubumbashi','Kampemba','Kenya','Katuba','Ruashi','Annexe','Golf','Toute la ville') then raise exception 'KW: Zone invalide.'; end if;
  end loop;
  if coalesce(d->>'ph','') !~ '^(\+?[0-9 ]{6,20})?$' then raise exception 'KW: Numéro de téléphone invalide.'; end if;
end $$;

create or replace function public.kw_agencies_guard() returns trigger language plpgsql security definer set search_path=public as $$
declare stf boolean; chg boolean; ev jsonb;
begin
  if coalesce(current_setting('kw.sys',true),'')='1' or auth.uid() is null then
    new.data:=jsonb_set(new.data,'{st}',to_jsonb(new.st)); return new; end if;
  stf:=kw_can('users');
  if tg_op='INSERT' then
    new.owner:=auth.uid(); perform kw_agencies_check(new.data); new.st:='en attente';
    new.data:=jsonb_build_object('id',new.id,'nm',new.data->>'nm','ds',new.data->>'ds','ph',coalesce(new.data->>'ph',''),'zn',new.data->'zn',
      'rn','','u',new.owner::text,
      'hist',kw_hist_add('[]'::jsonb,jsonb_build_object('s','demandée','by','agence')));
  elsif not stf then
    if new.owner<>old.owner then raise exception 'KW: Modification interdite.'; end if;
    new.data:=(new.data - 'code' - 'rn' - 'u') || jsonb_build_object('rn',coalesce(old.data->'rn','""'::jsonb),'u',old.data->'u');
    if new.st<>old.st then new.st:=old.st; end if;
    chg:=(new.data - 'st' - 'hist') is distinct from (old.data - 'st' - 'hist');
    ev:=coalesce(old.data->'hist','[]'::jsonb);
    if chg then
      perform kw_agencies_check(new.data);
      ev:=kw_hist_add(ev,jsonb_build_object('s','modifiée','by','agence'));
      if old.st in ('validée','refusée') then new.st:='en attente'; end if;
    end if;
    if new.st<>old.st then ev:=kw_hist_add(ev,jsonb_build_object('s',new.st,'by','agence')); end if;
    new.data:=jsonb_set(new.data,'{hist}',ev);
  else
    if new.st not in ('en attente','validée','refusée','suspendue') then raise exception 'KW: Statut invalide.'; end if;
    ev:=coalesce(old.data->'hist','[]'::jsonb);
    if new.st<>old.st then ev:=kw_hist_add(ev,jsonb_build_object('s',new.st,'by','administration')); end if;
    new.data:=(old.data - 'code')||jsonb_build_object('rn',left(coalesce(new.data->>'rn',''),300),'hist',ev);
  end if;
  new.data:=jsonb_set(new.data,'{st}',to_jsonb(new.st));
  return new;
end $$;
drop trigger if exists kw_agencies_guard on public.agencies;
create trigger kw_agencies_guard before insert or update on public.agencies for each row execute function public.kw_agencies_guard();

create or replace function public.kw_agencies_after() returns trigger language plpgsql security definer set search_path=public as $$
begin
  if tg_op='INSERT' then
    perform kw_notify_staff('users','Nouvelle agence à valider : '||left(coalesce(new.data->>'nm',''),60),'/admin?t=agencies');
    insert into agency_codes(id,code) values(new.id,upper(substr(md5(random()::text||clock_timestamp()::text),1,8)));
    insert into agency_log(agency,actor,action,detail) values(new.id,new.owner,'création','Demande de validation envoyée');
  elsif new.st<>old.st then
    perform kw_notify(new.owner,'Votre agence « '||left(coalesce(new.data->>'nm',''),60)||' » est '||new.st||'.','/agences/gestion');
    insert into agency_log(agency,actor,action,detail) values(new.id,auth.uid(),'statut',new.st);
  end if;
  return new;
end $$;
drop trigger if exists kw_agencies_after on public.agencies;
create trigger kw_agencies_after after insert or update on public.agencies for each row execute function public.kw_agencies_after();

-- Un agent rejoint une agence validée avec le code d'invitation, en acceptant que l'agence consulte les performances de ses annonces affectées
create or replace function public.kw_agency_join(p_code text, p_consent boolean) returns text language plpgsql security definer set search_path=public as $$
declare a record; n int; mid text;
begin
  if auth.uid() is null or not kw_active() then raise exception 'KW: Connexion requise.'; end if;
  if not coalesce(p_consent,false) then raise exception 'KW: Vous devez accepter que l’agence consulte les statistiques de vos annonces affectées.'; end if;
  select g.id, g.owner, g.data into a from agencies g join agency_codes c on c.id=g.id where g.st='validée' and c.code=upper(trim(coalesce(p_code,'')));
  if a.id is null then raise exception 'KW: Code d’invitation invalide ou agence non validée.'; end if;
  if a.owner=auth.uid() then raise exception 'KW: Vous êtes déjà le responsable de cette agence.'; end if;
  select count(*) into n from agency_members where member=auth.uid() and st='actif' and agency<>a.id;
  if n>=3 then raise exception 'KW: Vous appartenez déjà à 3 agences.'; end if;
  mid:=substr(md5(random()::text||clock_timestamp()::text),1,12);
  insert into agency_members(id,agency,member,st,perms,data) values(mid,a.id,auth.uid(),'actif','["publier","vitrine"]'::jsonb,jsonb_build_object('consent','true','at',(extract(epoch from now())*1000)::bigint))
  on conflict (agency,member) do update set st='actif', perms='["publier","vitrine"]'::jsonb, data=excluded.data;
  insert into agency_log(agency,actor,action,detail) values(a.id,auth.uid(),'agent','Un agent a rejoint l’agence');
  perform kw_notify(a.owner,'Un agent a rejoint votre agence « '||left(coalesce(a.data->>'nm',''),60)||' ».','/agences/gestion');
  return a.id;
end $$;
revoke all on function public.kw_agency_join(text,boolean) from public, anon;
grant execute on function public.kw_agency_join(text,boolean) to authenticated;

-- Gestion d'un agent : permissions et retrait (par le responsable), départ (par l'agent lui-même)
create or replace function public.kw_agency_member_set(p_id text, p_action text, p_perm text default null, p_on boolean default null) returns void language plpgsql security definer set search_path=public as $$
declare m record; a record;
begin
  if auth.uid() is null or not kw_active() then raise exception 'KW: Connexion requise.'; end if;
  select * into m from agency_members where id=p_id;
  if m.id is null then raise exception 'KW: Agent introuvable.'; end if;
  select id, owner into a from agencies where id=m.agency;
  if p_action='leave' then
    if m.member<>auth.uid() then raise exception 'KW: Action interdite.'; end if;
  elsif p_action in ('remove','perm') then
    if a.owner<>auth.uid() then raise exception 'KW: Seul le responsable de l’agence peut faire cela.'; end if;
  else raise exception 'KW: Action invalide.'; end if;
  if p_action='perm' then
    if p_perm not in ('publier','vitrine') then raise exception 'KW: Permission invalide.'; end if;
    update agency_members set perms=case when coalesce(p_on,false) then (case when perms ? p_perm then perms else perms||to_jsonb(p_perm) end) else coalesce((select jsonb_agg(e) from jsonb_array_elements(perms) e where e#>>'{}'<>p_perm),'[]'::jsonb) end where id=p_id;
    insert into agency_log(agency,actor,action,detail) values(m.agency,auth.uid(),'permission',p_perm||' : '||case when coalesce(p_on,false) then 'accordée' else 'retirée' end);
  else
    update agency_members set st='retiré' where id=p_id;
    delete from agency_listings where agency=m.agency and owner=m.member;
    insert into agency_log(agency,actor,action,detail) values(m.agency,auth.uid(),case when p_action='leave' then 'départ' else 'retrait' end,'Agent '||case when p_action='leave' then 'parti' else 'retiré' end||' : ses annonces ne sont plus affectées à l’agence');
    if p_action='remove' then perform kw_notify(m.member,'Vous avez été retiré d’une agence.','/agences/gestion'); end if;
  end if;
end $$;
revoke all on function public.kw_agency_member_set(text,text,text,boolean) from public, anon;
grant execute on function public.kw_agency_member_set(text,text,text,boolean) to authenticated;

-- Affectation d'une annonce à l'agence (par son propriétaire : agent autorisé « publier » ou responsable)
create or replace function public.kw_agency_attach(p_kind text, p_item text, p_agency text) returns void language plpgsql security definer set search_path=public as $$
declare a record; own uuid; ok boolean:=false;
begin
  if auth.uid() is null or not kw_active() then raise exception 'KW: Connexion requise.'; end if;
  select id, owner into a from agencies where id=p_agency and st='validée';
  if a.id is null then raise exception 'KW: Agence introuvable ou non validée.'; end if;
  if p_kind='props' then select owner into own from props where id=p_item;
  elsif p_kind='market' then select owner into own from market where id=p_item;
  else raise exception 'KW: Type d’annonce invalide.'; end if;
  if own is null or own<>auth.uid() then raise exception 'KW: Vous ne pouvez affecter que vos propres annonces.'; end if;
  if a.owner=auth.uid() then ok:=true;
  else ok:=exists(select 1 from agency_members where agency=a.id and member=auth.uid() and st='actif' and perms ? 'publier'); end if;
  if not ok then raise exception 'KW: Vous n’avez pas la permission d’affecter des annonces à cette agence.'; end if;
  if exists(select 1 from agency_listings where kind=p_kind and item=p_item) then raise exception 'KW: Cette annonce est déjà affectée à une agence. Retirez-la d’abord.'; end if;
  insert into agency_listings(id,agency,kind,item,owner) values(substr(md5(random()::text||clock_timestamp()::text),1,12),a.id,p_kind,p_item,own);
  insert into agency_log(agency,actor,action,detail) values(a.id,auth.uid(),'annonce','Annonce affectée ('||p_kind||')');
end $$;
revoke all on function public.kw_agency_attach(text,text,text) from public, anon;
grant execute on function public.kw_agency_attach(text,text,text) to authenticated;

create or replace function public.kw_agency_detach(p_kind text, p_item text) returns void language plpgsql security definer set search_path=public as $$
declare l record; ao uuid;
begin
  if auth.uid() is null or not kw_active() then raise exception 'KW: Connexion requise.'; end if;
  select * into l from agency_listings where kind=p_kind and item=p_item;
  if l.id is null then raise exception 'KW: Annonce non affectée.'; end if;
  select owner into ao from agencies where id=l.agency;
  if l.owner<>auth.uid() and ao<>auth.uid() then raise exception 'KW: Action interdite.'; end if;
  delete from agency_listings where id=l.id;
  insert into agency_log(agency,actor,action,detail) values(l.agency,auth.uid(),'annonce','Annonce retirée de l’agence ('||p_kind||')');
end $$;
revoke all on function public.kw_agency_detach(text,text) from public, anon;
grant execute on function public.kw_agency_detach(text,text) to authenticated;

-- Nouveau code d'invitation (l'ancien devient invalide)
create or replace function public.kw_agency_newcode(p_agency text) returns void language plpgsql security definer set search_path=public as $$
begin
  if auth.uid() is null or not kw_active() then raise exception 'KW: Connexion requise.'; end if;
  if not exists(select 1 from agencies where id=p_agency and owner=auth.uid()) then raise exception 'KW: Action interdite.'; end if;
  update agency_codes set code=upper(substr(md5(random()::text||clock_timestamp()::text),1,8)), ts=now() where id=p_agency;
  insert into agency_log(agency,actor,action,detail) values(p_agency,auth.uid(),'code','Nouveau code d’invitation généré');
end $$;
revoke all on function public.kw_agency_newcode(text) from public, anon;
grant execute on function public.kw_agency_newcode(text) to authenticated;

insert into public.schema_migrations(version) values ('012_agencies') on conflict do nothing;
