-- KWANGU 010 — Control Center (additif et idempotent : ne modifie ni ne supprime aucune table existante).
-- Toutes les tables sont préfixées kw2_. RLS activé partout. Les écritures sensibles passent par les
-- fonctions serveur (clé service_role, jamais exposée au navigateur) ; les politiques ci-dessous sont une 2e barrière.

create table if not exists public.kw2_admins(
  user_id uuid primary key references auth.users(id) on delete cascade,
  role text not null check (role in ('super','admin','moderateur','verificateur','support','finance','marketing','technique')),
  perms text[] not null default '{}',
  active boolean not null default true,
  created_by uuid, created_at timestamptz not null default now());

create or replace function public.kw2_is_super(u uuid default auth.uid()) returns boolean
language sql stable security definer set search_path=public as
$$ select exists(select 1 from public.kw2_admins where user_id=u and active and role='super') $$;

create or replace function public.kw2_has_perm(p text, u uuid default auth.uid()) returns boolean
language sql stable security definer set search_path=public as
$$ select exists(select 1 from public.kw2_admins where user_id=u and active and (role='super' or p=any(perms))) $$;

-- Garde-fou : on ne peut jamais retirer/désactiver le dernier Super Admin actif.
create or replace function public.kw2_guard_last_super() returns trigger language plpgsql as $$
begin
  if (tg_op='DELETE' and old.role='super' and old.active)
     or (tg_op='UPDATE' and old.role='super' and old.active and (new.role<>'super' or not new.active)) then
    if (select count(*) from public.kw2_admins where role='super' and active and user_id<>old.user_id)=0 then
      raise exception 'Impossible : il doit rester au moins un Super Admin actif';
    end if;
  end if;
  if tg_op='DELETE' then return old; end if; return new;
end $$;
drop trigger if exists kw2_admins_guard on public.kw2_admins;
create trigger kw2_admins_guard before update or delete on public.kw2_admins for each row execute function public.kw2_guard_last_super();

-- Journal d'audit : append-only, chaîné par empreinte (toute altération est détectable).
create table if not exists public.kw2_audit(
  id bigserial primary key, at timestamptz not null default now(),
  actor uuid, action text not null, object_type text, object_id text,
  result text not null default 'ok', reason text, meta jsonb not null default '{}'::jsonb,
  prev_hash text, hash text);

create or replace function public.kw2_audit_chain() returns trigger language plpgsql as $$
declare p text;
begin
  perform pg_advisory_xact_lock(7001);
  select hash into p from public.kw2_audit order by id desc limit 1;
  new.prev_hash := coalesce(p,'GENESIS');
  new.hash := encode(sha256(convert_to(new.prev_hash||'|'||coalesce(new.actor::text,'')||'|'||new.action||'|'||coalesce(new.object_type,'')||'|'||coalesce(new.object_id,'')||'|'||new.result||'|'||coalesce(new.reason,'')||'|'||new.meta::text||'|'||new.at::text,'UTF8')),'hex');
  return new;
end $$;
drop trigger if exists kw2_audit_chain_t on public.kw2_audit;
create trigger kw2_audit_chain_t before insert on public.kw2_audit for each row execute function public.kw2_audit_chain();

create or replace function public.kw2_audit_immutable() returns trigger language plpgsql as $$
begin raise exception 'Le journal d''audit est en lecture seule'; end $$;
drop trigger if exists kw2_audit_noupd on public.kw2_audit;
create trigger kw2_audit_noupd before update or delete on public.kw2_audit for each row execute function public.kw2_audit_immutable();
drop trigger if exists kw2_audit_notrunc on public.kw2_audit;
create trigger kw2_audit_notrunc before truncate on public.kw2_audit for each statement execute function public.kw2_audit_immutable();

create or replace function public.kw2_audit_verify() returns table(ok boolean, broken_at bigint) language plpgsql security definer set search_path=public as $$
declare r record; p text:='GENESIS'; h text;
begin
  for r in select * from public.kw2_audit order by id loop
    h:=encode(sha256(convert_to(p||'|'||coalesce(r.actor::text,'')||'|'||r.action||'|'||coalesce(r.object_type,'')||'|'||coalesce(r.object_id,'')||'|'||r.result||'|'||coalesce(r.reason,'')||'|'||r.meta::text||'|'||r.at::text,'UTF8')),'hex');
    if r.prev_hash<>p or r.hash<>h then return query select false, r.id; return; end if;
    p:=r.hash;
  end loop;
  return query select true, null::bigint;
end $$;

-- Signalements et modération
create table if not exists public.kw2_reports(
  id uuid primary key default gen_random_uuid(),
  category text not null check (category in ('faux_compte','faux_proprietaire','faux_agent','fausse_agence','fausse_annonce','fraude_financiere','faux_documents','numero_suspect','annonce_dupliquee','harcelement','usurpation','autre')),
  reporter uuid references auth.users(id) on delete set null,
  target_user uuid, target_listing text,
  reason text not null check (char_length(reason) between 3 and 200),
  description text check (char_length(description)<=3000),
  evidence jsonb not null default '[]'::jsonb,
  status text not null default 'nouveau' check (status in ('nouveau','examen','info_demandee','accepte','rejete','clos')),
  decision_reason text, assigned_to uuid, ai_analysis jsonb,
  created_at timestamptz not null default now(), updated_at timestamptz not null default now());
create index if not exists kw2_reports_status on public.kw2_reports(status, created_at desc);
create index if not exists kw2_reports_target on public.kw2_reports(target_user);
create table if not exists public.kw2_report_events(
  id bigserial primary key, report_id uuid not null references public.kw2_reports(id) on delete cascade,
  actor uuid, action text not null, note text, at timestamptz not null default now());

create table if not exists public.kw2_sanctions(
  id uuid primary key default gen_random_uuid(), user_id uuid not null,
  kind text not null check (kind in ('avertissement','suspension','blocage','desactivation','reactivation')),
  reason text not null check (char_length(btrim(reason))>=5),
  actor uuid, report_id uuid, created_at timestamptz not null default now(), ends_at timestamptz);
create index if not exists kw2_sanctions_user on public.kw2_sanctions(user_id, created_at desc);

-- Corbeille
create table if not exists public.kw2_trash(
  id uuid primary key default gen_random_uuid(), entity text not null, entity_id text not null,
  snapshot jsonb not null, deleted_by uuid, reason text,
  deleted_at timestamptz not null default now(), restored_at timestamptz, purged_at timestamptz);

-- CMS : contenu structuré (blocs typés), jamais de HTML libre.
create table if not exists public.kw2_cms_pages(
  slug text primary key check (slug ~ '^[a-z0-9][a-z0-9-]{0,60}$'),
  title text not null, status text not null default 'brouillon' check (status in ('brouillon','publie','masque')),
  draft jsonb not null default '{"blocks":[]}'::jsonb, published jsonb,
  scheduled_at timestamptz, updated_by uuid, updated_at timestamptz not null default now(), deleted_at timestamptz);
create table if not exists public.kw2_cms_versions(
  id bigserial primary key, slug text not null, content jsonb not null,
  kind text not null check (kind in ('brouillon','publication','restauration')),
  by_user uuid, note text, at timestamptz not null default now());
create index if not exists kw2_cms_versions_slug on public.kw2_cms_versions(slug, id desc);

-- Notifications
create table if not exists public.kw2_notif_templates(
  id uuid primary key default gen_random_uuid(), name text not null unique, title text not null, body text not null,
  created_by uuid, created_at timestamptz not null default now());
create table if not exists public.kw2_notif_outbox(
  id uuid primary key default gen_random_uuid(), audience jsonb not null, title text not null, body text not null,
  channel text not null default 'app' check (channel in ('app','email','sms')),
  status text not null default 'brouillon' check (status in ('brouillon','programme','envoye','erreur')),
  scheduled_at timestamptz, sent_at timestamptz, recipients int not null default 0, error text,
  created_by uuid, created_at timestamptz not null default now());
create table if not exists public.kw2_inbox(
  id uuid primary key default gen_random_uuid(), user_id uuid not null, title text not null, body text not null,
  outbox_id uuid, at timestamptz not null default now(), read_at timestamptz);
create index if not exists kw2_inbox_user on public.kw2_inbox(user_id, at desc);

-- Copilote IA et monitoring
create table if not exists public.kw2_ai_actions(
  id uuid primary key default gen_random_uuid(), requested_by uuid, prompt text not null, answer text,
  proposed jsonb not null default '[]'::jsonb,
  status text not null default 'propose' check (status in ('propose','execute','annule','erreur')),
  confirmed_by uuid, executed_at timestamptz, result jsonb, created_at timestamptz not null default now());
create table if not exists public.kw2_ai_usage(
  id bigserial primary key, at timestamptz not null default now(), actor uuid, provider text not null, model text,
  tokens_in int, tokens_out int, ok boolean not null default true);
create table if not exists public.kw2_events(
  id bigserial primary key, at timestamptz not null default now(), level text not null default 'error',
  source text not null, message text not null, meta jsonb not null default '{}'::jsonb);

-- RLS : activé partout ; aucune politique d'écriture pour les utilisateurs ordinaires.
do $$ declare t text; begin
  foreach t in array array['kw2_admins','kw2_audit','kw2_reports','kw2_report_events','kw2_sanctions','kw2_trash','kw2_cms_pages','kw2_cms_versions','kw2_notif_templates','kw2_notif_outbox','kw2_inbox','kw2_ai_actions','kw2_ai_usage','kw2_events'] loop
    execute format('alter table public.%I enable row level security', t);
  end loop; end $$;

drop policy if exists adm_self on public.kw2_admins;
create policy adm_self on public.kw2_admins for select using (user_id=auth.uid() or public.kw2_is_super());
drop policy if exists adm_super_w on public.kw2_admins;
create policy adm_super_w on public.kw2_admins for all using (public.kw2_is_super()) with check (public.kw2_is_super());

drop policy if exists audit_read on public.kw2_audit;
create policy audit_read on public.kw2_audit for select using (public.kw2_has_perm('log'));

drop policy if exists rep_insert on public.kw2_reports;
create policy rep_insert on public.kw2_reports for insert with check (reporter=auth.uid() and status='nouveau' and ai_analysis is null and decision_reason is null and assigned_to is null);
drop policy if exists rep_own on public.kw2_reports;
create policy rep_own on public.kw2_reports for select using (reporter=auth.uid() or public.kw2_has_perm('reports'));
drop policy if exists rep_mod on public.kw2_reports;
create policy rep_mod on public.kw2_reports for update using (public.kw2_has_perm('reports')) with check (public.kw2_has_perm('reports'));
drop policy if exists repev_read on public.kw2_report_events;
create policy repev_read on public.kw2_report_events for select using (public.kw2_has_perm('reports'));

drop policy if exists sanc_read on public.kw2_sanctions;
create policy sanc_read on public.kw2_sanctions for select using (public.kw2_has_perm('users'));
drop policy if exists trash_read on public.kw2_trash;
create policy trash_read on public.kw2_trash for select using (public.kw2_has_perm('trash'));
drop policy if exists cms_read on public.kw2_cms_pages;
create policy cms_read on public.kw2_cms_pages for select using (public.kw2_has_perm('content'));
drop policy if exists cmsv_read on public.kw2_cms_versions;
create policy cmsv_read on public.kw2_cms_versions for select using (public.kw2_has_perm('content'));
drop policy if exists nt_read on public.kw2_notif_templates;
create policy nt_read on public.kw2_notif_templates for select using (public.kw2_has_perm('notifs'));
drop policy if exists no_read on public.kw2_notif_outbox;
create policy no_read on public.kw2_notif_outbox for select using (public.kw2_has_perm('notifs'));
drop policy if exists inbox_own_r on public.kw2_inbox;
create policy inbox_own_r on public.kw2_inbox for select using (user_id=auth.uid());
drop policy if exists inbox_own_u on public.kw2_inbox;
create policy inbox_own_u on public.kw2_inbox for update using (user_id=auth.uid()) with check (user_id=auth.uid());
drop policy if exists ai_read on public.kw2_ai_actions;
create policy ai_read on public.kw2_ai_actions for select using (public.kw2_is_super());
drop policy if exists aiu_read on public.kw2_ai_usage;
create policy aiu_read on public.kw2_ai_usage for select using (public.kw2_has_perm('tech'));
drop policy if exists ev_read on public.kw2_events;
create policy ev_read on public.kw2_events for select using (public.kw2_has_perm('tech'));

-- Un utilisateur ne peut modifier que read_at dans sa boîte de réception.
create or replace function public.kw2_inbox_guard() returns trigger language plpgsql as $$
begin
  if auth.uid() is not null and (new.title<>old.title or new.body<>old.body or new.user_id<>old.user_id or new.outbox_id is distinct from old.outbox_id) then
    raise exception 'Seul read_at est modifiable'; end if; return new; end $$;
drop trigger if exists kw2_inbox_guard_t on public.kw2_inbox;
create trigger kw2_inbox_guard_t before update on public.kw2_inbox for each row execute function public.kw2_inbox_guard();

-- Amorçage : exécutez UNE fois, avec votre identifiant utilisateur (Supabase > Authentication > Users) :
--   insert into public.kw2_admins(user_id, role) values ('<VOTRE-UUID>', 'super');
