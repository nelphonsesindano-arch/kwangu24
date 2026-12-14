-- KWANGU : schéma complet (001 à 004 concaténés) pour une NOUVELLE installation. Ne l'exécutez pas sur une base déjà installée : utilisez les migrations une par une.
-- KWANGU — schéma Supabase. À exécuter une seule fois dans Supabase > SQL Editor.
-- Toute la sécurité est appliquée ici, côté serveur (RLS + triggers), pas dans le navigateur.

create table if not exists public.profiles(
  id uuid primary key references auth.users(id) on delete cascade,
  phone text unique, email text unique,
  role text not null default 'locataire' check (role in ('locataire','proprietaire','agent','pro','admin','moderateur','verificateur','support','finance','marketing','super')),
  s text not null default 'actif' check (s in ('actif','suspendu','bloqué')),
  vf boolean not null default false, watch boolean not null default false,
  data jsonb not null default '{}'::jsonb, created_at timestamptz not null default now());

-- ===== fonctions d'autorisation
create or replace function public.kw_role() returns text language sql stable security definer set search_path=public as
$$ select role from profiles where id=auth.uid() and s='actif' $$;
create or replace function public.kw_active() returns boolean language sql stable security definer set search_path=public as
$$ select exists(select 1 from profiles where id=auth.uid() and s='actif') $$;
create or replace function public.kw_is_super() returns boolean language sql stable security definer set search_path=public as
$$ select coalesce(kw_role()='super',false)
   and (not exists(select 1 from auth.mfa_factors f where f.user_id=auth.uid() and f.status='verified')
        or coalesce(auth.jwt()->>'aal','')='aal2') $$;
create or replace function public.kw_can(p text) returns boolean language sql stable security definer set search_path=public as
$$ select case kw_role()
  when 'super' then kw_is_super()
  when 'admin' then p in ('stats','users','props','reqs','reports','content','pay','log')
  when 'moderateur' then p in ('stats','props','reqs','reports')
  when 'verificateur' then p in ('props')
  when 'support' then p in ('users','reports')
  when 'finance' then p in ('stats','pay')
  when 'marketing' then p in ('content')
  else false end $$;

-- ===== création automatique du profil à l'inscription (téléphone et e-mail uniques)
create or replace function public.kw_new_user() returns trigger language plpgsql security definer set search_path=public as $$
declare m jsonb := coalesce(new.raw_user_meta_data,'{}'::jsonb); r text := m->>'role';
  em text := nullif(lower(trim(coalesce(nullif(new.email,''), m->>'email', ''))),'');
  ph text := coalesce(nullif(new.phone,''), nullif(regexp_replace(coalesce(m->>'phone',''),'[^0-9+]','','g'),''));
begin
  if r is null or r not in ('locataire','proprietaire','agent','pro') then r := 'locataire'; end if;
  insert into profiles(id,phone,email,role,data) values(
    new.id, case when ph is not null then '+'||ltrim(ph,'+') end, em, r,
    jsonb_build_object('name',coalesce(nullif(m->>'name',''),'Utilisateur'),'cat',m->>'cat','zone',m->>'zone','fav','[]'::jsonb));
  return new;
end $$;
drop trigger if exists kw_on_auth_user on auth.users;
create trigger kw_on_auth_user after insert on auth.users for each row execute function public.kw_new_user();

-- ===== protection des profils (rôle, statut, contacts)
create or replace function public.kw_profiles_guard() returns trigger language plpgsql security definer set search_path=public as $$
begin
  if auth.uid() is null or coalesce(current_setting('kw.sys',true),'')='1' then return new; end if;  -- éditeur SQL / système
  new.id:=old.id; new.phone:=old.phone; new.email:=old.email; new.created_at:=old.created_at;
  if new.role='super' and old.role<>'super' then new.role:=old.role; end if;           -- le rôle super ne s'attribue que dans l'éditeur SQL
  if old.role='super' and old.id<>auth.uid() then new.role:=old.role; new.s:=old.s; new.vf:=old.vf; new.watch:=old.watch; new.data:=old.data; return new; end if;  -- propriétaire protégé
  if old.id<>auth.uid() then new.data:=old.data; end if;
  if not kw_can('users') then new.role:=old.role; new.s:=old.s; new.vf:=old.vf; new.watch:=old.watch;
  elsif new.role<>old.role and not kw_is_super() then new.role:=old.role; end if;
  if old.id=auth.uid() and not kw_is_super() then new.role:=old.role; end if;           -- nul ne change son propre rôle
  return new;
end $$;
drop trigger if exists kw_profiles_guard on public.profiles;
create trigger kw_profiles_guard before update on public.profiles for each row execute function public.kw_profiles_guard();

-- ===== tables de données
create table if not exists public.props(id text primary key, owner uuid not null references public.profiles(id) on delete cascade, st text not null default 'en attente', data jsonb not null, ts timestamptz not null default now());
create table if not exists public.reqs(id text primary key, owner uuid not null references public.profiles(id) on delete cascade, st text not null default 'ouverte', data jsonb not null, ts timestamptz not null default now());
create table if not exists public.convs(id text primary key, a uuid[] not null, data jsonb not null, ts timestamptz not null default now());
create table if not exists public.msgs(id text primary key, conv text not null references public.convs(id) on delete cascade, sender uuid not null, data jsonb not null, ts timestamptz not null default now());
create table if not exists public.notifs(id text primary key, owner uuid not null references public.profiles(id) on delete cascade, data jsonb not null, ts timestamptz not null default now());
create table if not exists public.reports(id text primary key, owner uuid not null references public.profiles(id) on delete cascade, data jsonb not null, ts timestamptz not null default now());
create table if not exists public.audit(id text primary key, data jsonb not null, ts timestamptz not null default now());
create table if not exists public.pays(id text primary key, owner uuid not null references public.profiles(id) on delete cascade, st text, data jsonb not null, ts timestamptz not null default now());
create table if not exists public.appeals(id text primary key, owner uuid not null references public.profiles(id) on delete cascade, data jsonb not null, ts timestamptz not null default now());
create table if not exists public.recov(id text primary key, data jsonb not null, ts timestamptz not null default now());
create table if not exists public.settings(key text primary key, data jsonb not null);
create index if not exists props_st on public.props(st); create index if not exists props_owner on public.props(owner);
create index if not exists msgs_conv on public.msgs(conv); create index if not exists notifs_owner on public.notifs(owner);

create or replace view public.pub_profiles as
  select id, role, s, vf, created_at, data->>'name' as name, data->>'cat' as cat, data->>'zone' as zone, data->>'bio' as bio from public.profiles;
grant select on public.pub_profiles to anon, authenticated;

insert into public.settings(key,data) values
 ('public','{"phone":"+243857498938","wa":"243857498938","email":"","banner":"Votre logement, votre espace, votre choix","premPrice":"","payInfo":""}'),
 ('rules','{"th":{"low":30,"high":60},"auto":true}') on conflict (key) do nothing;

-- ===== score de risque (exécuté par le serveur à chaque nouvelle annonce)
create or replace function public.kw_score(pid text, uid uuid, d jsonb) returns jsonb language plpgsql security definer set search_path=public as $$
declare s int:=0; w jsonb:='[]'::jsonb; tx text:=coalesce(d->>'t','')||' '||coalesce(d->>'d',''); txc text; m numeric; n int; cr timestamptz; hs text[]; ch int:=coalesce(nullif(d->>'ch','')::int,0);
begin
  txc:=regexp_replace(tx,'[\s-]','','g');
  select coalesce(array_agg(x),'{}') into hs from jsonb_array_elements_text(coalesce(d->'hashes','[]'::jsonb)) x;
  if exists(select 1 from props o where o.id<>pid and (o.data->'hashes') ?| hs) then s:=s+40; w:=w||to_jsonb('Photo déjà utilisée dans une autre annonce (+40)'::text); end if;
  if exists(select 1 from props o where o.id<>pid and o.owner=uid and o.data->>'t'=d->>'t' and o.data->>'c'=d->>'c' and o.data->>'pr'=d->>'pr') then s:=s+35; w:=w||to_jsonb('Annonce identique déjà publiée par ce compte (+35)'::text);
  elsif exists(select 1 from props o where o.id<>pid and o.owner<>uid and o.data->>'type'=d->>'type' and o.data->>'c'=d->>'c' and o.data->>'pr'=d->>'pr' and o.data->>'tr'=d->>'tr' and coalesce(o.data->>'ch','')=coalesce(d->>'ch','')) then s:=s+25; w:=w||to_jsonb('Annonce très proche d’une annonce d’un autre compte (+25)'::text); end if;
  if exists(select 1 from profiles p where p.id<>uid and p.phone is not null and length(p.phone)>=9 and txc like '%'||right(regexp_replace(p.phone,'\D','','g'),9)||'%') then s:=s+30; w:=w||to_jsonb('Numéro d’un autre compte dans la description (+30)'::text); end if;
  select percentile_cont(0.5) within group (order by (o.data->>'pr')::numeric), count(*) into m,n from props o where o.id<>pid and o.st='publiée' and o.data->>'tr'=d->>'tr' and o.data->>'type'=d->>'type' and o.data->>'c'=d->>'c' and o.data->>'cur'=d->>'cur';
  if n>=3 and ((d->>'pr')::numeric < m*0.3 or (d->>'pr')::numeric > m*3) then s:=s+25; w:=w||to_jsonb('Prix très éloigné des biens comparables (+25)'::text); end if;
  select created_at into cr from profiles where id=uid; select count(*) into n from props where owner=uid and id<>pid;
  if cr>now()-interval '1 day' and n>=2 then s:=s+20; w:=w||to_jsonb('Compte récent avec plusieurs publications (+20)'::text); end if;
  if tx ~* 'https?://|www\.' then s:=s+30; w:=w||to_jsonb('Lien dans l’annonce (+30)'::text); end if;
  if tx ~* 'western union|(paiement|payer|paye[zr]?).{0,12}avance|acompte|envoyez? .{0,20}argent' then s:=s+30; w:=w||to_jsonb('Demande de paiement anticipé (+30)'::text); end if;
  if (d->>'type' in ('Parcelle','Terrain') and ch>0) or (d->>'type' in ('Studio','Chambre') and ch>2) then s:=s+15; w:=w||to_jsonb('Informations contradictoires (+15)'::text); end if;
  select count(distinct r.owner) into n from reports r where r.data->>'p' in (select id from props where owner=uid);
  if n>=3 then s:=s+25; w:=w||to_jsonb('Compte signalé par plusieurs personnes (+25)'::text); end if;
  return jsonb_build_object('s',least(s,100),'w',w);
end $$;

-- ===== le serveur décide du statut d'une annonce (le navigateur ne peut pas se publier lui-même)
create or replace function public.kw_props_guard() returns trigger language plpgsql security definer set search_path=public as $$
declare rl jsonb; lo int:=30; hi int:=60; au boolean:=true; sc jsonb; sv int; lv text; ok boolean; stf boolean;
begin
  if coalesce(current_setting('kw.sys',true),'')='1' or auth.uid() is null then
    new.data:=jsonb_set(new.data,'{st}',to_jsonb(new.st)); return new; end if;
  stf:=kw_can('props');
  if tg_op='INSERT' then
    new.owner:=auth.uid();
    if new.data->>'tr'='location' and new.data->>'type' in ('Maison','Appartement','Studio','Chambre') and coalesce(nullif(new.data->>'gar','')::numeric,0)>3 then raise exception 'Garantie locative superieure a 3 mois de loyer : interdit pour un bail residentiel (loi 15/025, art. 18)'; end if;
    new.data:=jsonb_set(new.data - 'risk' - 'contact','{u}',to_jsonb(new.owner::text));
    new.data:=jsonb_set(jsonb_set(jsonb_set(new.data,'{v}','[]'::jsonb),'{vs}','"aucune"'::jsonb),'{prem}','false'::jsonb);
    new.data:=jsonb_set(new.data,'{views}','0'::jsonb);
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
    if new.st not in (old.st,'louée','vendue','retirée','archivée') then new.st:=old.st; end if;
    if coalesce(new.data->>'vs','') not in (coalesce(old.data->>'vs',''),'demandée') then new.data:=jsonb_set(new.data,'{vs}',coalesce(old.data->'vs','"aucune"'::jsonb)); end if;
  end if;
  new.data:=jsonb_set(new.data,'{st}',to_jsonb(new.st));
  return new;
end $$;
drop trigger if exists kw_props_guard on public.props;
create trigger kw_props_guard before insert or update on public.props for each row execute function public.kw_props_guard();

-- ===== 3 personnes différentes qui signalent une annonce la masquent (un signalement isolé ne bannit personne)
create or replace function public.kw_report_after() returns trigger language plpgsql security definer set search_path=public as $$
declare n int;
begin
  select count(distinct r.owner) into n from reports r where r.data->>'p'=new.data->>'p';
  if n>=3 then
    perform set_config('kw.sys','1',true);
    update props set st='à vérifier' where id=new.data->>'p' and st='publiée';
    if found then insert into audit(id,data) values(gen_random_uuid()::text,jsonb_build_object('t',(extract(epoch from now())*1000)::bigint,'u','Système KWANGU','a','Annonce '||(new.data->>'p')||' masquée : '||n||' personnes différentes l’ont signalée')); end if;
    perform set_config('kw.sys','',true);
  end if;
  return null;
end $$;
drop trigger if exists kw_report_after on public.reports;
create trigger kw_report_after after insert on public.reports for each row execute function public.kw_report_after();

create or replace function public.inc_views(pid text) returns void language plpgsql security definer set search_path=public as $$
begin perform set_config('kw.sys','1',true);
  update props set data=jsonb_set(data,'{views}',to_jsonb(coalesce((data->>'views')::int,0)+1)) where id=pid and st='publiée';
  perform set_config('kw.sys','',true); end $$;
grant execute on function public.inc_views(text) to anon, authenticated;

-- ===== messages : seul le champ « lu » peut changer
create or replace function public.kw_blocked(cid text) returns boolean language sql stable security definer set search_path=public as $$
  select exists(select 1 from convs c, unnest(c.a) u1, unnest(c.a) u2, profiles p where c.id=cid and u1<>u2 and p.id=u1 and coalesce(p.data->'bl','[]'::jsonb) ? u2::text) $$;
create or replace function public.kw_in_conv(cid text) returns boolean language sql stable security definer set search_path=public as $$
  select exists(select 1 from convs c where c.id=cid and auth.uid()=any(c.a)) $$;
create or replace function public.kw_msgs_guard() returns trigger language plpgsql security definer set search_path=public as $$
begin
  if tg_op='UPDATE' then
    if (new.data - 'r')<>(old.data - 'r') or new.sender<>old.sender or new.conv<>old.conv then raise exception 'modification interdite'; end if;
  else if kw_blocked(new.conv) then raise exception 'conversation bloquée'; end if; end if;
  return new;
end $$;
drop trigger if exists kw_msgs_guard on public.msgs;
create trigger kw_msgs_guard before insert or update on public.msgs for each row execute function public.kw_msgs_guard();

-- ===== Row Level Security
alter table public.profiles enable row level security; alter table public.props enable row level security; alter table public.reqs enable row level security;
alter table public.convs enable row level security; alter table public.msgs enable row level security; alter table public.notifs enable row level security;
alter table public.reports enable row level security; alter table public.audit enable row level security; alter table public.pays enable row level security;
alter table public.appeals enable row level security; alter table public.recov enable row level security; alter table public.settings enable row level security;

drop policy if exists p_sel on public.profiles; create policy p_sel on public.profiles for select to authenticated using (id=auth.uid() or kw_can('users'));
drop policy if exists p_upd on public.profiles; create policy p_upd on public.profiles for update to authenticated using (id=auth.uid() or kw_can('users')) with check (true);

drop policy if exists props_sel on public.props; create policy props_sel on public.props for select using (st='publiée' or owner=auth.uid() or kw_can('props'));
drop policy if exists props_ins on public.props; create policy props_ins on public.props for insert to authenticated with check (kw_active());
drop policy if exists props_upd on public.props; create policy props_upd on public.props for update to authenticated using ((owner=auth.uid() and kw_active()) or kw_can('props')) with check (true);
drop policy if exists props_del on public.props; create policy props_del on public.props for delete to authenticated using (owner=auth.uid() or kw_can('props'));

drop policy if exists reqs_sel on public.reqs; create policy reqs_sel on public.reqs for select to authenticated using (st='ouverte' or owner=auth.uid() or kw_can('reqs'));
drop policy if exists reqs_ins on public.reqs; create policy reqs_ins on public.reqs for insert to authenticated with check (owner=auth.uid() and kw_active());
drop policy if exists reqs_upd on public.reqs; create policy reqs_upd on public.reqs for update to authenticated using (owner=auth.uid() or kw_can('reqs')) with check (true);
drop policy if exists reqs_del on public.reqs; create policy reqs_del on public.reqs for delete to authenticated using (owner=auth.uid() or kw_can('reqs'));

drop policy if exists convs_sel on public.convs; create policy convs_sel on public.convs for select to authenticated using (auth.uid()=any(a));
drop policy if exists convs_ins on public.convs; create policy convs_ins on public.convs for insert to authenticated with check (auth.uid()=any(a) and kw_active() and cardinality(a)=2);
drop policy if exists msgs_sel on public.msgs; create policy msgs_sel on public.msgs for select to authenticated using (kw_in_conv(conv));
drop policy if exists msgs_ins on public.msgs; create policy msgs_ins on public.msgs for insert to authenticated with check (sender=auth.uid() and kw_active() and kw_in_conv(conv));
drop policy if exists msgs_upd on public.msgs; create policy msgs_upd on public.msgs for update to authenticated using (kw_in_conv(conv)) with check (true);

drop policy if exists n_sel on public.notifs; create policy n_sel on public.notifs for select to authenticated using (owner=auth.uid());
drop policy if exists n_ins on public.notifs; create policy n_ins on public.notifs for insert to authenticated with check (kw_active());
drop policy if exists n_upd on public.notifs; create policy n_upd on public.notifs for update to authenticated using (owner=auth.uid()) with check (true);
drop policy if exists n_del on public.notifs; create policy n_del on public.notifs for delete to authenticated using (owner=auth.uid());

drop policy if exists r_sel on public.reports; create policy r_sel on public.reports for select to authenticated using (owner=auth.uid() or kw_can('reports'));
drop policy if exists r_ins on public.reports; create policy r_ins on public.reports for insert to authenticated with check (owner=auth.uid() and kw_active());
drop policy if exists r_upd on public.reports; create policy r_upd on public.reports for update to authenticated using (kw_can('reports')) with check (true);

-- journal : lecture réservée au personnel autorisé, ajout seulement (aucune modification ni suppression possible)
drop policy if exists a_sel on public.audit; create policy a_sel on public.audit for select to authenticated using (kw_can('log') or kw_can('reports') or kw_can('props'));
drop policy if exists a_ins on public.audit; create policy a_ins on public.audit for insert to authenticated with check (kw_active());

drop policy if exists y_sel on public.pays; create policy y_sel on public.pays for select to authenticated using (owner=auth.uid() or kw_can('pay'));
drop policy if exists y_ins on public.pays; create policy y_ins on public.pays for insert to authenticated with check (owner=auth.uid() and kw_active());
drop policy if exists y_upd on public.pays; create policy y_upd on public.pays for update to authenticated using (kw_can('pay')) with check (true);
drop policy if exists ap_sel on public.appeals; create policy ap_sel on public.appeals for select to authenticated using (owner=auth.uid() or kw_can('reports'));
drop policy if exists ap_ins on public.appeals; create policy ap_ins on public.appeals for insert to authenticated with check (owner=auth.uid() and kw_active());

drop policy if exists rc_ins on public.recov; create policy rc_ins on public.recov for insert to anon, authenticated with check (length(data::text)<2000);
drop policy if exists rc_sel on public.recov; create policy rc_sel on public.recov for select to authenticated using (kw_can('users'));
drop policy if exists rc_del on public.recov; create policy rc_del on public.recov for delete to authenticated using (kw_can('users'));

drop policy if exists s_sel on public.settings; create policy s_sel on public.settings for select using (key='public' or kw_can('log'));
drop policy if exists s_ins on public.settings; create policy s_ins on public.settings for insert to authenticated with check ((key='public' and kw_can('content')) or (key='rules' and kw_is_super()));
drop policy if exists s_upd on public.settings; create policy s_upd on public.settings for update to authenticated using ((key='public' and kw_can('content')) or (key='rules' and kw_is_super())) with check (true);

-- ===== stockage des photos et vidéos
insert into storage.buckets(id,name,public,file_size_limit,allowed_mime_types)
values('media','media',true,52428800,array['image/jpeg','image/png','image/webp','video/mp4','video/webm','video/quicktime'])
on conflict (id) do update set public=true, file_size_limit=52428800, allowed_mime_types=excluded.allowed_mime_types;
drop policy if exists media_ins on storage.objects; create policy media_ins on storage.objects for insert to authenticated with check (bucket_id='media' and (storage.foldername(name))[1]=auth.uid()::text and public.kw_active());
drop policy if exists media_del on storage.objects; create policy media_del on storage.objects for delete to authenticated using (bucket_id='media' and ((storage.foldername(name))[1]=auth.uid()::text or public.kw_can('props')));


-- ===== MIGRATION 3 (validation, anti-spam, identifiants stricts)
create or replace function public.kw_new_user() returns trigger language plpgsql security definer set search_path=public as $$
declare m jsonb := coalesce(new.raw_user_meta_data,'{}'::jsonb); r text := m->>'role';
  em text := nullif(lower(trim(coalesce(nullif(new.email,''), m->>'email', ''))),'');
  ph text := coalesce(nullif(new.phone,''), nullif(regexp_replace(coalesce(m->>'phone',''),'[^0-9+]','','g'),''));
begin
  if r is null or r not in ('locataire','proprietaire','agent','pro') then r := 'locataire'; end if;
  insert into profiles(id,phone,email,role,data) values(
    new.id, case when ph is not null then '+'||ltrim(ph,'+') end, em, r,
    jsonb_build_object('name',coalesce(nullif(m->>'name',''),'Utilisateur'),'cat',m->>'cat','zone',m->>'zone','fav','[]'::jsonb));
  return new;
end $$;

create or replace function public.kw_props_guard() returns trigger language plpgsql security definer set search_path=public as $$
declare rl jsonb; lo int:=30; hi int:=60; au boolean:=true; sc jsonb; sv int; lv text; ok boolean; stf boolean;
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
    new.data:=jsonb_set(new.data - 'risk' - 'contact','{u}',to_jsonb(new.owner::text));
    new.data:=jsonb_set(jsonb_set(jsonb_set(new.data,'{v}','[]'::jsonb),'{vs}','"aucune"'::jsonb),'{prem}','false'::jsonb);
    new.data:=jsonb_set(new.data,'{views}','0'::jsonb);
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
    if new.st not in (old.st,'louée','vendue','retirée','archivée') then new.st:=old.st; end if;
    if coalesce(new.data->>'vs','') not in (coalesce(old.data->>'vs',''),'demandée') then new.data:=jsonb_set(new.data,'{vs}',coalesce(old.data->'vs','"aucune"'::jsonb)); end if;
  end if;
  new.data:=jsonb_set(new.data,'{st}',to_jsonb(new.st));
  return new;
end $$;

-- ===== messages : contenu, taille et cadence contrôlés par le serveur
create or replace function public.kw_msgs_guard() returns trigger language plpgsql security definer set search_path=public as $$
begin
  if tg_op='UPDATE' then
    if (new.data - 'r')<>(old.data - 'r') or new.sender<>old.sender or new.conv<>old.conv then raise exception 'KW: Modification interdite.'; end if;
  else
    if kw_blocked(new.conv) then raise exception 'KW: Conversation bloquée.'; end if;
    if length(btrim(coalesce(new.data->>'x','')))<1 or length(new.data->>'x')>1000 then raise exception 'KW: Message vide ou trop long (1000 caractères maximum).'; end if;
    if (select count(*) from msgs where sender=auth.uid() and ts>now()-interval '1 minute')>=30 then raise exception 'KW: Trop de messages, patientez un instant.'; end if;
    new.data:=new.data || jsonb_build_object('id',new.id,'c',new.conv,'f',new.sender);
  end if;
  return new;
end $$;

-- ===== validation des autres tables (demandes, signalements, notifications)
create or replace function public.kw_validate() returns trigger language plpgsql security definer set search_path=public as $$
declare n int;
begin
  if auth.uid() is null or coalesce(current_setting('kw.sys',true),'')='1' then return new; end if;
  new.data := new.data || jsonb_build_object('id',new.id);
  if tg_table_name='reqs' then
    if length(coalesce(new.data->>'txt',''))<5 or length(new.data->>'txt')>1000 then raise exception 'KW: Demande trop courte ou trop longue (1000 caractères maximum).'; end if;
    if coalesce(new.data->>'cur','USD') not in ('USD','CDF') or coalesce(new.data->>'mode','location') not in ('location','achat','colocation') then raise exception 'KW: Demande invalide.'; end if;
    select count(*) into n from reqs where owner=auth.uid() and ts>now()-interval '1 day';
    if n>=10 then raise exception 'KW: Limite de 10 demandes par jour atteinte.'; end if;
  elsif tg_table_name='reports' then
    if length(coalesce(new.data->>'r',''))<1 or length(new.data->>'r')>60 or length(coalesce(new.data->>'x',''))>1000 then raise exception 'KW: Signalement invalide.'; end if;
    select count(*) into n from reports where owner=auth.uid() and ts>now()-interval '1 day';
    if n>=20 then raise exception 'KW: Trop de signalements aujourd’hui.'; end if;
  elsif tg_table_name='notifs' then
    if length(coalesce(new.data->>'x',''))>300 or coalesce(new.data->>'l','/dashboard') !~ '^/[A-Za-z0-9/_?=&.#-]*$' then raise exception 'KW: Notification invalide.'; end if;
    select count(*) into n from notifs where owner=new.owner and ts>now()-interval '1 hour';
    if n>=200 then raise exception 'KW: Trop de notifications.'; end if;
  end if;
  return new;
end $$;
drop trigger if exists kw_validate_reqs on public.reqs; create trigger kw_validate_reqs before insert on public.reqs for each row execute function public.kw_validate();
drop trigger if exists kw_validate_reports on public.reports; create trigger kw_validate_reports before insert on public.reports for each row execute function public.kw_validate();
drop trigger if exists kw_validate_notifs on public.notifs; create trigger kw_validate_notifs before insert on public.notifs for each row execute function public.kw_validate();

create or replace function public.kw_profiles_validate() returns trigger language plpgsql security definer set search_path=public as $$
begin
  if auth.uid() is not null and (length(coalesce(new.data->>'name',''))>80 or length(new.data::text)>30000) then raise exception 'KW: Profil invalide.'; end if;
  return new;
end $$;
drop trigger if exists kw_profiles_validate on public.profiles; create trigger kw_profiles_validate before update on public.profiles for each row execute function public.kw_profiles_validate();

-- ===== identifiants : format strict (empêche d'injecter du code dans un identifiant)
alter table public.props   drop constraint if exists props_id_fmt,   add constraint props_id_fmt   check (id ~ '^[A-Za-z0-9_-]{1,40}$');
alter table public.reqs    drop constraint if exists reqs_id_fmt,    add constraint reqs_id_fmt    check (id ~ '^[A-Za-z0-9_-]{1,40}$');
alter table public.convs   drop constraint if exists convs_id_fmt,   add constraint convs_id_fmt   check (id ~ '^[A-Za-z0-9_-]{1,40}$');
alter table public.msgs    drop constraint if exists msgs_id_fmt,    add constraint msgs_id_fmt    check (id ~ '^[A-Za-z0-9_-]{1,40}$');
alter table public.notifs  drop constraint if exists notifs_id_fmt,  add constraint notifs_id_fmt  check (id ~ '^[A-Za-z0-9_-]{1,40}$');
alter table public.reports drop constraint if exists reports_id_fmt, add constraint reports_id_fmt check (id ~ '^[A-Za-z0-9_-]{1,40}$');
alter table public.audit   drop constraint if exists audit_id_fmt,   add constraint audit_id_fmt   check (id ~ '^[A-Za-z0-9_-]{1,40}$');
alter table public.pays    drop constraint if exists pays_id_fmt,    add constraint pays_id_fmt    check (id ~ '^[A-Za-z0-9_-]{1,40}$');
alter table public.appeals drop constraint if exists appeals_id_fmt, add constraint appeals_id_fmt check (id ~ '^[A-Za-z0-9_-]{1,40}$');
alter table public.recov   drop constraint if exists recov_id_fmt,   add constraint recov_id_fmt   check (id ~ '^[A-Za-z0-9_-]{1,40}$');

-- ===== journal : seul le personnel peut y écrire (le système écrit via ses triggers)
drop policy if exists a_ins on public.audit;
create policy a_ins on public.audit for insert to authenticated with check (public.kw_role() in ('super','admin','moderateur','verificateur','support','finance','marketing'));

-- ===== PROPRIÉTAIRE : après votre inscription, exécutez :
-- update public.profiles set role='super' where email='votre@email.com';


-- ===== 002_security_core =====
-- KWANGU 002 : double authentification OBLIGATOIRE pour le Super Admin (vérifiée par le serveur).
-- AVANT de l'exécuter : connectez-vous au site avec le compte propriétaire et activez la double authentification sur /securite-2fa.
-- Secours si vous perdez votre application : Supabase > Authentication > Users > votre compte > supprimer le facteur MFA.
create or replace function public.kw_is_super() returns boolean language sql stable security definer set search_path=public as
$$ select coalesce(kw_role()='super',false) and coalesce(auth.jwt()->>'aal','')='aal2' $$;


-- ===== 003_ai_core =====
-- KWANGU 003 : KWANGU AI CORE (réglages et journal des appels). Accès réservé aux fonctions serveur (clé de service) : aucune règle pour le navigateur.
create table if not exists public.ai_settings(key text primary key, value jsonb not null, updated_by uuid, updated_at timestamptz not null default now());
create table if not exists public.ai_calls(id bigserial primary key, user_id uuid, task text not null, provider text, model text, status text not null, error_code text, latency_ms int, input_tokens int, output_tokens int, created_at timestamptz not null default now());
create index if not exists ai_calls_user_day on public.ai_calls(user_id, created_at);
create index if not exists ai_calls_day on public.ai_calls(created_at);
alter table public.ai_settings enable row level security;
alter table public.ai_calls enable row level security;
-- Valeurs de départ prudentes (à ajuster d'après les limites réelles affichées dans Google AI Studio pour votre projet).
insert into public.ai_settings(key,value) values ('ai_enabled','true'),('user_rpd','20'),('global_rpm','5'),('global_rpd','200') on conflict (key) do nothing;


-- ===== 004_security_hardening =====
-- KWANGU 004 : durcissement de la sécurité (V11). Non destructive. À exécuter après 001, 002 et 003.
-- Contenu : 2FA Super Admin intégrée (reprend 002), notifications créées par le serveur seulement, demandes protégées,
-- journal d'audit immuable avec chaîne de hachage, protection du personnel, messagerie, stockage (photos et documents privés), contrôle de santé.

create table if not exists public.schema_migrations(version text primary key, applied_at timestamptz not null default now());
alter table public.schema_migrations enable row level security;

-- ===== 1. Super Admin : double authentification obligatoire, vérifiée par le serveur (intégrée ici : plus de risque d'oublier la 002)
create or replace function public.kw_is_super() returns boolean language sql stable security definer set search_path=public as
$$ select coalesce(kw_role()='super',false) and coalesce(auth.jwt()->>'aal','')='aal2' $$;
create or replace function public.kw_is_staff_role(r text) returns boolean language sql immutable as
$$ select r in ('super','admin','moderateur','verificateur','support','finance','marketing') $$;

-- ===== 2. Aide aux déclencheurs : contournement réservé au système (drapeau de session, restauré après usage)
create or replace function public.kw_sys_on() returns text language plpgsql as $$
declare o text := coalesce(current_setting('kw.sys',true),''); begin perform set_config('kw.sys','1',true); return o; end $$;
create or replace function public.kw_sys_off(o text) returns void language plpgsql as $$ begin perform set_config('kw.sys',coalesce(o,''),true); end $$;
revoke all on function public.kw_sys_on() from public, anon, authenticated;
revoke all on function public.kw_sys_off(text) from public, anon, authenticated;

-- ===== 3. Notifications : plus aucune création depuis le navigateur ; lecture et « lu » seulement pour le propriétaire
drop policy if exists n_ins on public.notifs;
drop policy if exists n_upd on public.notifs;
create policy n_upd on public.notifs for update to authenticated using (owner=auth.uid()) with check (owner=auth.uid());
create or replace function public.kw_notifs_guard() returns trigger language plpgsql security definer set search_path=public as $$
begin
  if auth.uid() is null or coalesce(current_setting('kw.sys',true),'')='1' then return new; end if;
  if new.owner<>old.owner or new.id<>old.id or (new.data - 'r')<>(old.data - 'r') then raise exception 'KW: Modification interdite.'; end if;
  new.data := old.data || jsonb_build_object('r', case when coalesce(new.data->>'r','0') in ('1','true') then 1 else 0 end);
  return new;
end $$;
drop trigger if exists kw_notifs_guard on public.notifs;
create trigger kw_notifs_guard before update on public.notifs for each row execute function public.kw_notifs_guard();

create or replace function public.kw_notify(p_user uuid, p_text text, p_link text default '/dashboard') returns void language plpgsql security definer set search_path=public as $$
declare v text := replace(gen_random_uuid()::text,'-',''); o text;
begin
  if p_user is null then return; end if;
  o := kw_sys_on();
  insert into notifs(id,owner,data) values (v, p_user, jsonb_build_object('id',v,'u',p_user::text,'x',left(coalesce(p_text,''),300),'l',p_link,'t',(extract(epoch from now())*1000)::bigint,'r',0));
  perform kw_sys_off(o);
end $$;
revoke all on function public.kw_notify(uuid,text,text) from public, anon, authenticated;
create or replace function public.kw_notify_staff(p_perm text, p_text text, p_link text) returns void language plpgsql security definer set search_path=public as $$
declare s record;
begin
  for s in select id, role from profiles where s='actif' and kw_is_staff_role(role) loop
    if s.role='super' or (p_perm='props' and s.role in ('admin','moderateur','verificateur')) or (p_perm='reports' and s.role in ('admin','moderateur','support')) or (p_perm='users' and s.role in ('admin','support')) or (p_perm='pay' and s.role in ('admin','finance')) then
      perform kw_notify(s.id,p_text,p_link);
    end if;
  end loop;
end $$;
revoke all on function public.kw_notify_staff(text,text,text) from public, anon, authenticated;

-- message reçu -> notification du destinataire
create or replace function public.kw_trg_msg_notify() returns trigger language plpgsql security definer set search_path=public as $$
declare o uuid; nm text;
begin
  select u into o from convs c, unnest(c.a) u where c.id=new.conv and u<>new.sender limit 1;
  select coalesce(data->>'name','Un utilisateur') into nm from profiles where id=new.sender;
  perform kw_notify(o,'Nouveau message de '||nm,'/messages?c='||new.conv);
  return null;
end $$;
drop trigger if exists kw_trg_msg_notify on public.msgs;
create trigger kw_trg_msg_notify after insert on public.msgs for each row execute function public.kw_trg_msg_notify();

-- annonce : statut communiqué au propriétaire, personnel prévenu si examen nécessaire, demandes correspondantes prévenues à la publication
create or replace function public.kw_match_notify(p props) returns void language plpgsql security definer set search_path=public as $$
declare r record; bud numeric; q text; hit boolean;
begin
  for r in select * from reqs where st='ouverte' and owner<>p.owner loop
    if (coalesce(r.data->>'mode','location')='achat') <> (p.data->>'tr'='vente') then continue; end if;
    bud := nullif(r.data->>'b','')::numeric;
    if bud is not null and coalesce(r.data->>'cur','USD')=p.data->>'cur' and (p.data->>'pr')::numeric>bud then continue; end if;
    if nullif(r.data->>'ch','') is not null and coalesce(nullif(p.data->>'ch','')::int,0) < (r.data->>'ch')::int then continue; end if;
    hit := jsonb_array_length(coalesce(r.data->'qs','[]'::jsonb))=0;
    for q in select jsonb_array_elements_text(coalesce(r.data->'qs','[]'::jsonb)) loop
      if lower(coalesce(p.data->>'c','')) like '%'||lower(q)||'%' or lower(coalesce(p.data->>'q','')) like '%'||lower(q)||'%' then hit := true; end if;
    end loop;
    if hit then perform kw_notify(r.owner,'Un bien correspond à votre demande : '||left(p.data->>'t',80),'/annonces/'||p.id); end if;
  end loop;
end $$;
revoke all on function public.kw_match_notify(props) from public, anon, authenticated;
create or replace function public.kw_trg_prop_notify() returns trigger language plpgsql security definer set search_path=public as $$
begin
  if tg_op='INSERT' or new.st is distinct from old.st then
    perform kw_notify(new.owner,'Votre annonce « '||left(coalesce(new.data->>'t',''),80)||' » : '||new.st,'/annonces/'||new.id);
    if new.st in ('en attente','à vérifier') then perform kw_notify_staff('props','Annonce à examiner : '||left(coalesce(new.data->>'t',''),80)||' ('||new.st||')','/admin?t=props'); end if;
    if new.st='publiée' then perform kw_match_notify(new); end if;
  end if;
  return null;
end $$;
drop trigger if exists kw_trg_prop_notify on public.props;
create trigger kw_trg_prop_notify after insert or update on public.props for each row execute function public.kw_trg_prop_notify();
create or replace function public.kw_trg_report_notify() returns trigger language plpgsql security definer set search_path=public as $$
begin perform kw_notify_staff('reports','Nouveau signalement : '||left(coalesce(new.data->>'r',''),60),'/super-admin?t=rep'); return null; end $$;
drop trigger if exists kw_trg_report_notify on public.reports;
create trigger kw_trg_report_notify after insert on public.reports for each row execute function public.kw_trg_report_notify();
create or replace function public.kw_trg_appeal_notify() returns trigger language plpgsql security definer set search_path=public as $$
begin perform kw_notify_staff('reports','Contestation reçue','/super-admin?t=sec'); return null; end $$;
drop trigger if exists kw_trg_appeal_notify on public.appeals;
create trigger kw_trg_appeal_notify after insert on public.appeals for each row execute function public.kw_trg_appeal_notify();

-- ===== 4. Demandes de logement : le propriétaire ne change jamais ; statuts contrôlés
drop policy if exists reqs_upd on public.reqs;
create policy reqs_upd on public.reqs for update to authenticated using ((owner=auth.uid() and kw_active()) or kw_can('reqs')) with check ((owner=auth.uid() and kw_active()) or kw_can('reqs'));
create or replace function public.kw_reqs_guard() returns trigger language plpgsql security definer set search_path=public as $$
begin
  if auth.uid() is null or coalesce(current_setting('kw.sys',true),'')='1' then return new; end if;
  new.owner := old.owner; new.id := old.id;
  if not kw_can('reqs') then
    if new.st not in (old.st,'ouverte','trouvée') then new.st := old.st; end if;
    new.data := new.data || jsonb_build_object('u', old.owner::text);
  end if;
  new.data := jsonb_set(new.data,'{st}',to_jsonb(new.st));
  return new;
end $$;
drop trigger if exists kw_reqs_guard on public.reqs;
create trigger kw_reqs_guard before update on public.reqs for each row execute function public.kw_reqs_guard();

-- ===== 5. Fin des « with check (true) » : chaque écriture vérifie à nouveau l'appartenance
drop policy if exists p_upd on public.profiles;
create policy p_upd on public.profiles for update to authenticated using (id=auth.uid() or kw_can('users')) with check ((id=auth.uid() and kw_active()) or kw_can('users'));
drop policy if exists props_upd on public.props;
create policy props_upd on public.props for update to authenticated using ((owner=auth.uid() and kw_active()) or kw_can('props')) with check ((owner=auth.uid() and kw_active()) or kw_can('props'));
drop policy if exists msgs_upd on public.msgs;
create policy msgs_upd on public.msgs for update to authenticated using (kw_in_conv(conv)) with check (kw_in_conv(conv));
drop policy if exists r_upd on public.reports;
create policy r_upd on public.reports for update to authenticated using (kw_can('reports')) with check (kw_can('reports'));
drop policy if exists y_upd on public.pays;
create policy y_upd on public.pays for update to authenticated using (kw_can('pay')) with check (kw_can('pay'));
drop policy if exists s_upd on public.settings;
create policy s_upd on public.settings for update to authenticated using ((key='public' and kw_can('content')) or (key='rules' and kw_is_super())) with check ((key='public' and kw_can('content')) or (key='rules' and kw_is_super()));

-- ===== 6. Comptes : le personnel ne peut pas être modifié par un autre membre du personnel (seul le Super Admin le peut)
create or replace function public.kw_profiles_guard() returns trigger language plpgsql security definer set search_path=public as $$
begin
  if auth.uid() is null or coalesce(current_setting('kw.sys',true),'')='1' then return new; end if;
  new.id:=old.id; new.phone:=old.phone; new.email:=old.email; new.created_at:=old.created_at;
  if new.role='super' and old.role<>'super' then new.role:=old.role; end if;
  if old.role='super' and old.id<>auth.uid() then new.role:=old.role; new.s:=old.s; new.vf:=old.vf; new.watch:=old.watch; new.data:=old.data; return new; end if;
  if kw_is_staff_role(old.role) and old.id<>auth.uid() and not kw_is_super() then new.role:=old.role; new.s:=old.s; new.vf:=old.vf; new.watch:=old.watch; new.data:=old.data; return new; end if;
  if old.id<>auth.uid() then new.data:=old.data; end if;
  if not kw_can('users') then new.role:=old.role; new.s:=old.s; new.vf:=old.vf; new.watch:=old.watch;
  elsif new.role<>old.role and not kw_is_super() then new.role:=old.role; end if;
  if old.id=auth.uid() and not kw_is_super() then new.role:=old.role; end if;
  return new;
end $$;

-- ===== 7. Messagerie : deux participants distincts, limite de création de conversations
drop policy if exists convs_ins on public.convs;
create policy convs_ins on public.convs for insert to authenticated with check (auth.uid()=any(a) and kw_active() and cardinality(a)=2 and a[1]<>a[2]);
create or replace function public.kw_convs_guard() returns trigger language plpgsql security definer set search_path=public as $$
begin
  if auth.uid() is null or coalesce(current_setting('kw.sys',true),'')='1' then return new; end if;
  if (select count(*) from convs where a @> array[auth.uid()] and ts>now()-interval '1 day')>=30 then raise exception 'KW: Limite de 30 nouvelles conversations par jour atteinte.'; end if;
  new.data := new.data || jsonb_build_object('id',new.id,'a',to_jsonb(new.a));
  return new;
end $$;
drop trigger if exists kw_convs_guard on public.convs;
create trigger kw_convs_guard before insert on public.convs for each row execute function public.kw_convs_guard();

-- ===== 8. Journal d'audit : écriture par le serveur seulement, immuable, chaîne de hachage
alter table public.audit add column if not exists seq bigserial;
alter table public.audit add column if not exists actor uuid;
alter table public.audit add column if not exists action text;
alter table public.audit add column if not exists target text;
alter table public.audit add column if not exists result text;
alter table public.audit add column if not exists prev_hash text;
alter table public.audit add column if not exists row_hash text;
drop policy if exists a_ins on public.audit;
create or replace function public.kw_audit_guard() returns trigger language plpgsql security definer set search_path=public as $$
declare p text;
begin
  if tg_op in ('UPDATE','DELETE') then raise exception 'KW: Le journal d’audit est immuable.'; end if;
  perform pg_advisory_xact_lock(7771);
  select row_hash into p from audit order by seq desc limit 1;
  new.prev_hash := coalesce(p,'GENESIS');
  new.row_hash := encode(sha256(convert_to(new.prev_hash||'|'||coalesce(new.actor::text,'')||'|'||coalesce(new.action,'')||'|'||coalesce(new.target,'')||'|'||coalesce(new.result,'')||'|'||coalesce(new.data::text,'')||'|'||new.ts::text,'UTF8')),'hex');
  return new;
end $$;
drop trigger if exists kw_audit_guard on public.audit;
create trigger kw_audit_guard before insert or update or delete on public.audit for each row execute function public.kw_audit_guard();
create or replace function public.kw_audit(p_action text, p_target text, p_result text default 'ok') returns void language plpgsql security definer set search_path=public as $$
declare nm text;
begin
  select coalesce(data->>'name','Système') into nm from profiles where id=auth.uid();
  insert into audit(id,actor,action,target,result,data) values (replace(gen_random_uuid()::text,'-',''), auth.uid(), left(p_action,200), left(p_target,200), left(p_result,100),
    jsonb_build_object('t',(extract(epoch from now())*1000)::bigint,'u',coalesce(nm,'Système'),'a',left(p_action||' : '||p_target||' ('||p_result||')',400)));
end $$;
revoke all on function public.kw_audit(text,text,text) from public, anon, authenticated;
create or replace function public.kw_audit_verify() returns bigint language plpgsql security definer set search_path=public as $$
declare r record; prev text := 'GENESIS'; h text;
begin
  for r in select * from audit where row_hash is not null order by seq loop
    h := encode(sha256(convert_to(r.prev_hash||'|'||coalesce(r.actor::text,'')||'|'||coalesce(r.action,'')||'|'||coalesce(r.target,'')||'|'||coalesce(r.result,'')||'|'||coalesce(r.data::text,'')||'|'||r.ts::text,'UTF8')),'hex');
    if r.prev_hash is distinct from prev or r.row_hash is distinct from h then return r.seq; end if;
    prev := r.row_hash;
  end loop;
  return null;
end $$;
revoke all on function public.kw_audit_verify() from public, anon, authenticated;
grant execute on function public.kw_audit_verify() to service_role;

-- opérations sensibles journalisées automatiquement (auteur = utilisateur connecté, cible, résultat)
create or replace function public.kw_trg_audit_profiles() returns trigger language plpgsql security definer set search_path=public as $$
begin
  if new.role is distinct from old.role then perform kw_audit('Changement de rôle',coalesce(new.data->>'name','?')||' : '||old.role||' → '||new.role); end if;
  if new.s is distinct from old.s then perform kw_audit('Statut du compte',coalesce(new.data->>'name','?')||' : '||old.s||' → '||new.s); end if;
  if new.vf is distinct from old.vf then perform kw_audit('Vérification d’identité',coalesce(new.data->>'name','?')||' : '||case when new.vf then 'validée' else 'retirée' end); end if;
  return null;
end $$;
drop trigger if exists kw_trg_audit_profiles on public.profiles;
create trigger kw_trg_audit_profiles after update on public.profiles for each row execute function public.kw_trg_audit_profiles();
create or replace function public.kw_trg_audit_props() returns trigger language plpgsql security definer set search_path=public as $$
begin
  if new.st is distinct from old.st and coalesce(current_setting('kw.sys',true),'')<>'1' then perform kw_audit('Statut d’annonce',left(coalesce(new.data->>'t',new.id),80)||' : '||old.st||' → '||new.st); end if;
  if (new.data->'v') is distinct from (old.data->'v') and coalesce(current_setting('kw.sys',true),'')<>'1' then perform kw_audit('Contrôles d’annonce',left(coalesce(new.data->>'t',new.id),80),coalesce((new.data->'v')::text,'[]')); end if;
  return null;
end $$;
drop trigger if exists kw_trg_audit_props on public.props;
create trigger kw_trg_audit_props after update on public.props for each row execute function public.kw_trg_audit_props();
create or replace function public.kw_trg_audit_reports() returns trigger language plpgsql security definer set search_path=public as $$
begin if (new.data->>'st') is distinct from (old.data->>'st') then perform kw_audit('Signalement',coalesce(new.data->>'r','?')||' ('||new.id||')',coalesce(new.data->>'st','?')); end if; return null; end $$;
drop trigger if exists kw_trg_audit_reports on public.reports;
create trigger kw_trg_audit_reports after update on public.reports for each row execute function public.kw_trg_audit_reports();
create or replace function public.kw_trg_audit_settings() returns trigger language plpgsql security definer set search_path=public as $$
begin perform kw_audit('Réglage de la plateforme',new.key); return null; end $$;
drop trigger if exists kw_trg_audit_settings on public.settings;
create trigger kw_trg_audit_settings after insert or update on public.settings for each row execute function public.kw_trg_audit_settings();

-- ===== 9. Paiement manuel : jamais « confirmé » sans preuve, sans montant, sans autre personne que le demandeur
create or replace function public.kw_pays_guard() returns trigger language plpgsql security definer set search_path=public as $$
begin
  if auth.uid() is null or coalesce(current_setting('kw.sys',true),'')='1' then return new; end if;
  if tg_op='INSERT' then
    new.owner := auth.uid(); new.st := 'en attente';
    new.data := jsonb_build_object('id',new.id,'u',new.owner::text,'p',new.data->>'p','ref',left(coalesce(new.data->>'ref',''),60),'t',(extract(epoch from now())*1000)::bigint,'st','en attente');
    return new;
  end if;
  if new.owner<>old.owner then raise exception 'KW: Modification interdite.'; end if;
  if old.st='confirmée' then raise exception 'KW: Un paiement confirmé ne peut plus être modifié.'; end if;
  if new.st='confirmée' then
    if new.owner=auth.uid() then raise exception 'KW: Vous ne pouvez pas confirmer votre propre paiement.'; end if;
    if coalesce(new.data->>'proof_ref','')='' or coalesce(nullif(new.data->>'amount','')::numeric,0)<=0 or coalesce(new.data->>'cur','') not in ('USD','CDF') then raise exception 'KW: Confirmation impossible sans référence de preuve, montant et devise.'; end if;
    new.data := new.data || jsonb_build_object('confirmed_by',auth.uid()::text,'confirmed_at',(extract(epoch from now())*1000)::bigint);
  end if;
  new.data := jsonb_set(new.data,'{st}',to_jsonb(new.st));
  return new;
end $$;
drop trigger if exists kw_pays_guard on public.pays;
create trigger kw_pays_guard before insert or update on public.pays for each row execute function public.kw_pays_guard();
create or replace function public.kw_trg_audit_pays() returns trigger language plpgsql security definer set search_path=public as $$
begin if new.st is distinct from old.st then perform kw_audit('Paiement manuel',new.id||' : '||old.st||' → '||new.st,coalesce(new.data->>'proof_ref','sans preuve')); perform kw_notify(new.owner,'Paiement '||new.st,'/dashboard'); end if; return null; end $$;
drop trigger if exists kw_trg_audit_pays on public.pays;
create trigger kw_trg_audit_pays after update on public.pays for each row execute function public.kw_trg_audit_pays();


-- Premium : activé par la base quand un paiement est confirmé avec preuve (l'équipe finance n'a pas le droit de modifier les annonces)
create or replace function public.kw_trg_pays_premium() returns trigger language plpgsql security definer set search_path=public as $$
declare o text;
begin
  if new.st='confirmée' and old.st is distinct from 'confirmée' and coalesce(new.data->>'p','')<>'' then
    o := kw_sys_on();
    update props set data=jsonb_set(data,'{prem}','true'::jsonb) where id=new.data->>'p';
    perform kw_sys_off(o);
  end if;
  return null;
end $$;
drop trigger if exists kw_trg_pays_premium on public.pays;
create trigger kw_trg_pays_premium after update on public.pays for each row execute function public.kw_trg_pays_premium();

-- ===== 10. Stockage : dossier personnel, nom de fichier strict, types limités ; documents privés dans un bucket non public
drop policy if exists media_ins on storage.objects;
create policy media_ins on storage.objects for insert to authenticated with check (bucket_id='media' and (storage.foldername(name))[1]=auth.uid()::text and name ~ '^[0-9a-f-]{36}/[A-Za-z0-9_-]{1,80}\.(jpe?g|png|webp|mp4|webm|mov)$' and public.kw_active());
insert into storage.buckets(id,name,public,file_size_limit,allowed_mime_types)
values('private-docs','private-docs',false,10485760,array['application/pdf','image/jpeg','image/png','image/webp'])
on conflict (id) do update set public=false, file_size_limit=10485760, allowed_mime_types=excluded.allowed_mime_types;
drop policy if exists docs_ins on storage.objects;
create policy docs_ins on storage.objects for insert to authenticated with check (bucket_id='private-docs' and (storage.foldername(name))[1]=auth.uid()::text and name ~ '^[0-9a-f-]{36}/[A-Za-z0-9_-]{1,80}\.(pdf|jpe?g|png|webp)$' and public.kw_active());
drop policy if exists docs_sel on storage.objects;
create policy docs_sel on storage.objects for select to authenticated using (bucket_id='private-docs' and ((storage.foldername(name))[1]=auth.uid()::text or public.kw_can('users') or public.kw_can('props')));
drop policy if exists docs_del on storage.objects;
create policy docs_del on storage.objects for delete to authenticated using (bucket_id='private-docs' and (storage.foldername(name))[1]=auth.uid()::text);

-- ===== 11. Contrôle de santé : la fonction /api/health vérifie que ces protections sont bien en place (aucune dépendance à un oubli)
create or replace function public.kw_health() returns jsonb language plpgsql security definer set search_path=public as $$
declare d text := pg_get_functiondef('public.kw_is_super()'::regprocedure);
begin
  return jsonb_build_object(
    'mfa_enforced', position('aal2' in d)>0 and position('mfa_factors' in d)=0,
    'notifs_client_insert_blocked', not exists(select 1 from pg_policies where schemaname='public' and tablename='notifs' and cmd='INSERT'),
    'audit_client_insert_blocked', not exists(select 1 from pg_policies where schemaname='public' and tablename='audit' and cmd='INSERT'),
    'audit_immutable', exists(select 1 from pg_trigger where tgname='kw_audit_guard'),
    'rls_all_tables', not exists(select 1 from pg_tables where schemaname='public' and not rowsecurity),
    'migration_004', exists(select 1 from schema_migrations where version='004_security_hardening'));
end $$;
revoke all on function public.kw_health() from public, anon, authenticated;
grant execute on function public.kw_health() to service_role;

insert into public.schema_migrations(version) values ('004_security_hardening') on conflict do nothing;
-- 005 : visites immobilières (demande, confirmation, report, annulation, historique, notifications)
-- Additif : ne modifie ni ne supprime aucune donnée existante. À exécuter une seule fois dans le SQL Editor de Supabase.

create table if not exists public.visits(
  id text primary key,
  owner uuid not null references public.profiles(id) on delete cascade,   -- le visiteur
  host uuid not null references public.profiles(id) on delete cascade,    -- le propriétaire ou l'agent de l'annonce (fixé par le serveur)
  prop text not null references public.props(id) on delete cascade,
  slot timestamptz not null,
  st text not null default 'demandée' check (st in ('demandée','confirmée','refusée','annulée','effectuée')),
  data jsonb not null default '{}'::jsonb,
  ts timestamptz not null default now()
);
-- Protection finale contre les doubles réservations (même en cas de demandes simultanées)
create unique index if not exists visits_slot_uq on public.visits(prop, slot) where st in ('demandée','confirmée');
create index if not exists visits_owner_idx on public.visits(owner, ts desc);
create index if not exists visits_host_idx on public.visits(host, ts desc);

alter table public.visits enable row level security;
revoke all on public.visits from anon;
grant select, insert, update on public.visits to authenticated;

-- Lecture : le visiteur, l'hôte et le personnel autorisé. Aucune suppression : l'historique est conservé.
drop policy if exists v_sel on public.visits;
create policy v_sel on public.visits for select to authenticated using (owner=auth.uid() or host=auth.uid() or kw_can('props'));
drop policy if exists v_ins on public.visits;
create policy v_ins on public.visits for insert to authenticated with check (owner=auth.uid() and kw_active());
drop policy if exists v_upd on public.visits;
create policy v_upd on public.visits for update to authenticated using ((owner=auth.uid() or host=auth.uid()) and kw_active()) with check ((owner=auth.uid() or host=auth.uid()) and kw_active());

-- Règles métier appliquées par la base (le navigateur ne peut pas les contourner)
create or replace function public.kw_visits_guard() returns trigger language plpgsql security definer set search_path=public as $$
declare pr record; me uuid:=auth.uid(); who text; hist jsonb; fee int:=0; n int; rp int; slot_changed boolean;
begin
  if coalesce(current_setting('kw.sys',true),'')='1' or me is null then return new; end if;

  if tg_op='INSERT' then
    select id, owner, st, data into pr from props where id=new.prop;
    if pr.id is null or pr.st<>'publiée' then raise exception 'KW: Ce bien n’accepte pas de visite pour le moment.'; end if;
    if pr.owner=me then raise exception 'KW: Vous ne pouvez pas réserver une visite de votre propre annonce.'; end if;
    if new.slot<now()+interval '1 hour' or new.slot>now()+interval '90 days' then raise exception 'KW: Choisissez un créneau entre 1 heure et 90 jours à partir de maintenant.'; end if;
    if extract(second from new.slot)<>0 or extract(minute from new.slot) not in (0,30) then raise exception 'KW: Les visites se réservent par créneaux de 30 minutes.'; end if;
    select count(*) into n from visits where owner=me and st in ('demandée','confirmée');
    if n>=5 then raise exception 'KW: Vous avez déjà 5 visites en cours. Annulez-en une avant d’en demander une autre.'; end if;
    if exists(select 1 from visits where prop=new.prop and slot=new.slot and st in ('demandée','confirmée')) then raise exception 'KW: Ce créneau est déjà réservé. Choisissez une autre heure.'; end if;
    if coalesce(pr.data->>'fv','') ~ '^[0-9]{1,6}$' then fee:=(pr.data->>'fv')::int; end if;
    new.owner:=me; new.host:=pr.owner; new.st:='demandée';
    new.data:=jsonb_build_object('id',new.id,'n',left(coalesce(new.data->>'n',''),300),'fee',fee,'cur',case when pr.data->>'cur'='CDF' then 'CDF' else 'USD' end,'rp',0,'st','demandée',
      'hist',jsonb_build_array(jsonb_build_object('t',(extract(epoch from now())*1000)::bigint,'s','demandée','by','visiteur')));
    return new;
  end if;

  -- Mise à jour : seuls le visiteur et l'hôte, jamais sur une visite clôturée
  if new.id<>old.id or new.owner<>old.owner or new.host<>old.host or new.prop<>old.prop then raise exception 'KW: Modification interdite.'; end if;
  if me=old.owner then who:='visiteur'; elsif me=old.host then who:='hôte'; else raise exception 'KW: Modification interdite.'; end if;
  if old.st in ('refusée','annulée','effectuée') then raise exception 'KW: Cette visite est clôturée.'; end if;
  slot_changed:=new.slot<>old.slot;
  rp:=coalesce((old.data->>'rp')::int,0);
  hist:=coalesce(old.data->'hist','[]'::jsonb);

  if slot_changed then
    -- Report : nouveau créneau, la visite repasse « demandée » et l'autre personne doit confirmer
    if rp>=3 then raise exception 'KW: Cette visite a déjà été reportée 3 fois. Annulez-la et faites une nouvelle demande.'; end if;
    if new.slot<now()+interval '1 hour' or new.slot>now()+interval '90 days' then raise exception 'KW: Choisissez un créneau entre 1 heure et 90 jours à partir de maintenant.'; end if;
    if extract(second from new.slot)<>0 or extract(minute from new.slot) not in (0,30) then raise exception 'KW: Les visites se réservent par créneaux de 30 minutes.'; end if;
    if exists(select 1 from visits where prop=old.prop and slot=new.slot and st in ('demandée','confirmée') and id<>old.id) then raise exception 'KW: Ce créneau est déjà réservé. Choisissez une autre heure.'; end if;
    new.st:='demandée'; rp:=rp+1;
    hist:=hist||jsonb_build_array(jsonb_build_object('t',(extract(epoch from now())*1000)::bigint,'s','reportée','by',who));
  elsif new.st<>old.st then
    if who='visiteur' then
      if new.st<>'annulée' then raise exception 'KW: Seul le propriétaire peut confirmer ou refuser une visite.'; end if;
    else
      if old.st='demandée' and new.st not in ('confirmée','refusée') then raise exception 'KW: Statut invalide.'; end if;
      if old.st='confirmée' and new.st not in ('annulée','effectuée') then raise exception 'KW: Statut invalide.'; end if;
      if new.st='effectuée' and old.slot>now() then raise exception 'KW: La visite n’a pas encore eu lieu.'; end if;
    end if;
    hist:=hist||jsonb_build_array(jsonb_build_object('t',(extract(epoch from now())*1000)::bigint,'s',new.st,'by',who));
  end if;

  -- Le contenu est reconstruit côté serveur : le navigateur ne peut modifier ni le frais, ni l'historique
  new.data:=old.data||jsonb_build_object('st',new.st,'rp',rp,'hist',(select coalesce(jsonb_agg(x.e order by x.ord),'[]'::jsonb) from jsonb_array_elements(hist) with ordinality as x(e,ord) where x.ord>greatest(jsonb_array_length(hist)-20,0)));
  return new;
end $$;
drop trigger if exists kw_visits_guard on public.visits;
create trigger kw_visits_guard before insert or update on public.visits for each row execute function public.kw_visits_guard();

-- Notifications créées par la base (jamais par le navigateur)
create or replace function public.kw_visits_after() returns trigger language plpgsql security definer set search_path=public as $$
declare t text; txt text; when_txt text;
begin
  select left(coalesce(data->>'t','votre annonce'),60) into t from props where id=new.prop;
  when_txt:=to_char(new.slot at time zone 'Africa/Lubumbashi','DD/MM/YYYY "à" HH24:MI');
  if tg_op='INSERT' then
    perform kw_notify(new.host,'Nouvelle demande de visite pour « '||t||' » le '||when_txt||'.','/dashboard');
  elsif new.slot<>old.slot then
    perform kw_notify(case when auth.uid()=new.owner then new.host else new.owner end,'Visite de « '||t||' » reportée au '||when_txt||' : confirmation nécessaire.','/dashboard');
  elsif new.st<>old.st then
    txt:=case new.st when 'confirmée' then 'confirmée' when 'refusée' then 'refusée' when 'annulée' then 'annulée' when 'effectuée' then 'marquée comme effectuée' else new.st end;
    perform kw_notify(case when auth.uid()=new.owner then new.host else new.owner end,'Visite de « '||t||' » du '||when_txt||' '||txt||'.','/dashboard');
  end if;
  return new;
end $$;
drop trigger if exists kw_visits_after on public.visits;
create trigger kw_visits_after after insert or update on public.visits for each row execute function public.kw_visits_after();

insert into public.schema_migrations(version) values ('005_visits') on conflict do nothing;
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
-- 008 : KWANGU PARTNERS (candidatures, validation par l'administration, annuaire public)
-- Additif : ne modifie ni ne supprime aucune donnée. À exécuter une seule fois, APRÈS 005, 006 et 007.

create table if not exists public.partners(
  id text primary key,
  owner uuid not null references public.profiles(id) on delete cascade,
  st text not null default 'en attente',
  data jsonb not null,
  ts timestamptz not null default now()
);
create unique index if not exists partners_owner_uq on public.partners(owner);
create index if not exists partners_pub_idx on public.partners(ts desc) where st='validé';

alter table public.partners enable row level security;
revoke all on public.partners from anon;
grant select on public.partners to anon;
grant select, insert, update on public.partners to authenticated;
drop policy if exists pt_sel on public.partners;
create policy pt_sel on public.partners for select using (st='validé' or owner=auth.uid() or kw_can('users'));
drop policy if exists pt_ins on public.partners;
create policy pt_ins on public.partners for insert to authenticated with check (owner=auth.uid() and kw_active());
drop policy if exists pt_upd on public.partners;
create policy pt_upd on public.partners for update to authenticated using ((owner=auth.uid() and kw_active()) or kw_can('users')) with check (true);

create or replace function public.kw_partners_check(d jsonb) returns void language plpgsql immutable set search_path=public as $$
declare x jsonb;
begin
  if length(coalesce(d->>'nm',''))<3 or length(d->>'nm')>80 then raise exception 'KW: Nom du partenaire invalide (3 à 80 caractères).'; end if;
  if coalesce(d->>'ty','') not in ('agence immobilière','constructeur','fournisseur de matériaux','transporteur','banque ou microfinance','notaire ou juriste','autre') then raise exception 'KW: Type de partenariat invalide.'; end if;
  if jsonb_typeof(d->'zn') is distinct from 'array' or jsonb_array_length(d->'zn')<1 or jsonb_array_length(d->'zn')>8 then raise exception 'KW: Choisissez 1 à 8 zones de couverture.'; end if;
  for x in select * from jsonb_array_elements(d->'zn') loop
    if jsonb_typeof(x)<>'string' or (x#>>'{}') not in ('Lubumbashi','Kampemba','Kenya','Katuba','Ruashi','Annexe','Golf','Toute la ville') then raise exception 'KW: Zone de couverture invalide.'; end if;
  end loop;
  if length(coalesce(d->>'ds',''))<20 or length(d->>'ds')>1000 then raise exception 'KW: Description invalide (20 à 1000 caractères).'; end if;
  if coalesce(d->>'ph','') !~ '^(\+?[0-9 ]{6,20})?$' then raise exception 'KW: Numéro de téléphone invalide.'; end if;
  if coalesce(d->>'web','') !~ '^(https://[A-Za-z0-9./_?=&%#:-]{3,150})?$' then raise exception 'KW: Adresse du site invalide (https:// uniquement).'; end if;
end $$;

create or replace function public.kw_partners_guard() returns trigger language plpgsql security definer set search_path=public as $$
declare stf boolean; chg boolean; ev jsonb;
begin
  if coalesce(current_setting('kw.sys',true),'')='1' or auth.uid() is null then
    new.data:=jsonb_set(new.data,'{st}',to_jsonb(new.st)); return new; end if;
  stf:=kw_can('users');
  if tg_op='INSERT' then
    new.owner:=auth.uid();
    perform kw_partners_check(new.data);
    new.st:='en attente';
    new.data:=jsonb_set(new.data - 'rn','{u}',to_jsonb(new.owner::text));
    new.data:=jsonb_set(new.data,'{hist}',kw_hist_add('[]'::jsonb,jsonb_build_object('s','demandée','by','partenaire')));
  elsif not stf then
    if new.owner<>old.owner then raise exception 'KW: Modification interdite.'; end if;
    new.data:=(new.data - 'rn' - 'u') || jsonb_strip_nulls(jsonb_build_object('u',old.data->'u','rn',old.data->'rn'));
    if new.st<>old.st and not (new.st='retiré' or (old.st='retiré' and new.st='en attente')) then new.st:=old.st; end if;
    chg:=(new.data - 'st' - 'hist') is distinct from (old.data - 'st' - 'hist');
    ev:=coalesce(old.data->'hist','[]'::jsonb);
    if chg then
      perform kw_partners_check(new.data);
      ev:=kw_hist_add(ev,jsonb_build_object('s','modifiée','by','partenaire'));
      if old.st in ('validé','refusé') then new.st:='en attente'; end if;
    end if;
    if new.st<>old.st then ev:=kw_hist_add(ev,jsonb_build_object('s',new.st,'by','partenaire')); end if;
    new.data:=jsonb_set(new.data,'{hist}',ev);
  else
    if new.st not in ('en attente','validé','refusé','suspendu','retiré') then raise exception 'KW: Statut invalide.'; end if;
    ev:=coalesce(old.data->'hist','[]'::jsonb);
    if new.st<>old.st then ev:=kw_hist_add(ev,jsonb_build_object('s',new.st,'by','administration')); end if;
    -- l'administration décide du statut et de la remarque, sans modifier le contenu du partenaire
    new.data:=old.data||jsonb_build_object('rn',left(coalesce(new.data->>'rn',''),300),'hist',ev);
  end if;
  new.data:=jsonb_set(new.data,'{st}',to_jsonb(new.st));
  return new;
end $$;
drop trigger if exists kw_partners_guard on public.partners;
create trigger kw_partners_guard before insert or update on public.partners for each row execute function public.kw_partners_guard();

insert into public.schema_migrations(version) values ('008_partners') on conflict do nothing;
-- 009 : vérification complète avec documents privés
-- Additif : ne modifie ni ne supprime aucune donnée. À exécuter une seule fois, APRÈS 005 à 008.
-- Les documents vont dans un espace de stockage PRIVÉ (« kyc ») : jamais d'adresse publique.
-- Seuls le propriétaire du document et le personnel autorisé peuvent le lire.

insert into storage.buckets(id,name,public,file_size_limit,allowed_mime_types)
values('kyc','kyc',false,10485760,array['image/jpeg','image/png','image/webp','application/pdf'])
on conflict (id) do update set public=false, file_size_limit=10485760, allowed_mime_types=excluded.allowed_mime_types;
drop policy if exists kyc_ins on storage.objects;
create policy kyc_ins on storage.objects for insert to authenticated with check (bucket_id='kyc' and (storage.foldername(name))[1]=auth.uid()::text and public.kw_active());
drop policy if exists kyc_sel on storage.objects;
create policy kyc_sel on storage.objects for select to authenticated using (bucket_id='kyc' and ((storage.foldername(name))[1]=auth.uid()::text or public.kw_can('props')));

create table if not exists public.verifications(
  id text primary key,
  owner uuid not null references public.profiles(id) on delete cascade,
  kind text not null check (kind in ('identite','mandat','bien')),
  prop text references public.props(id) on delete set null,
  st text not null default 'demandée' check (st in ('demandée','en examen','vérifiée','refusée','expirée')),
  data jsonb not null default '{}'::jsonb,
  ts timestamptz not null default now()
);
create index if not exists verifications_owner_idx on public.verifications(owner, ts desc);
create index if not exists verifications_st_idx on public.verifications(st, ts desc);

alter table public.verifications enable row level security;
revoke all on public.verifications from anon;
grant select, insert, update on public.verifications to authenticated;
drop policy if exists vf_sel on public.verifications;
create policy vf_sel on public.verifications for select to authenticated using (owner=auth.uid() or kw_can('props'));
drop policy if exists vf_ins on public.verifications;
create policy vf_ins on public.verifications for insert to authenticated with check (owner=auth.uid() and kw_active());
drop policy if exists vf_upd on public.verifications;
create policy vf_upd on public.verifications for update to authenticated using (kw_can('props')) with check (true);

create or replace function public.kw_verif_guard() returns trigger language plpgsql security definer set search_path=public as $$
declare me uuid:=auth.uid(); n int; d jsonb; x jsonb; ev jsonb; docs jsonb;
begin
  if coalesce(current_setting('kw.sys',true),'')='1' or me is null then return new; end if;
  if tg_op='INSERT' then
    new.owner:=me;
    if new.kind='bien' then
      if new.prop is null or not exists(select 1 from props where id=new.prop and owner=me) then raise exception 'KW: Choisissez une de vos annonces pour vérifier le bien.'; end if;
    else new.prop:=null; end if;
    select count(*) into n from verifications where owner=me and st in ('demandée','en examen');
    if n>=3 then raise exception 'KW: Vous avez déjà 3 demandes en cours. Attendez leur traitement.'; end if;
    docs:=new.data->'docs';
    if jsonb_typeof(docs) is distinct from 'array' or jsonb_array_length(docs)<1 or jsonb_array_length(docs)>5 then raise exception 'KW: Ajoutez de 1 à 5 documents.'; end if;
    for x in select * from jsonb_array_elements(docs) loop
      if jsonb_typeof(x)<>'object' or coalesce(x->>'p','') !~ ('^'||me::text||'/[A-Za-z0-9_.-]{1,100}$') or length(coalesce(x->>'n',''))>60 then raise exception 'KW: Document invalide.'; end if;
      if not exists(select 1 from storage.objects o where o.bucket_id='kyc' and o.name=(x->>'p')) then raise exception 'KW: Un document n’a pas été envoyé correctement. Réessayez.'; end if;
    end loop;
    if length(coalesce(new.data->>'note',''))>300 then raise exception 'KW: Note trop longue (300 caractères maximum).'; end if;
    new.st:='demandée';
    new.data:=jsonb_build_object('id',new.id,'docs',docs,'note',left(coalesce(new.data->>'note',''),300),'hist',kw_hist_add('[]'::jsonb,jsonb_build_object('s','demandée','by','demandeur')));
    return new;
  end if;
  -- mise à jour : réservée au personnel, qui décide du statut sans pouvoir modifier les documents
  if not kw_can('props') then raise exception 'KW: Modification interdite.'; end if;
  if new.owner<>old.owner or new.kind<>old.kind or new.prop is distinct from old.prop then raise exception 'KW: Modification interdite.'; end if;
  if not ((old.st='demandée' and new.st in ('en examen','vérifiée','refusée')) or (old.st='en examen' and new.st in ('vérifiée','refusée')) or (old.st='vérifiée' and new.st='refusée') or (old.st='refusée' and new.st='en examen') or new.st=old.st) then raise exception 'KW: Changement de statut invalide.'; end if;
  ev:=coalesce(old.data->'hist','[]'::jsonb);
  if new.st<>old.st then ev:=kw_hist_add(ev,jsonb_build_object('s',new.st,'by','vérificateur')); end if;
  d:=old.data||jsonb_build_object('rn',left(coalesce(new.data->>'rn',''),300),'hist',ev,'st',new.st);
  if new.st='vérifiée' then d:=jsonb_set(d,'{exp}',to_jsonb(to_char(now()+interval '1 year','YYYY-MM-DD"T"HH24:MI:SS"Z"'))); else d:=d-'exp'; end if;
  new.data:=d;
  return new;
end $$;
drop trigger if exists kw_verif_guard on public.verifications;
create trigger kw_verif_guard before insert or update on public.verifications for each row execute function public.kw_verif_guard();

-- Conséquences réelles du statut : le badge vient toujours d'ici, jamais d'un champ modifiable par l'utilisateur
create or replace function public.kw_verif_after() returns trigger language plpgsql security definer set search_path=public as $$
declare o text; kl text;
begin
  o:=coalesce(current_setting('kw.sys',true),''); perform set_config('kw.sys','1',true);
  if tg_op='INSERT' then
    perform kw_notify_staff('props','Nouvelle demande de vérification ('||new.kind||')','/admin?t=verifs');
  elsif new.st<>old.st then
    if new.kind='identite' then
      update profiles set vf=exists(select 1 from verifications v where v.owner=new.owner and v.kind='identite' and v.st='vérifiée') where id=new.owner;
    elsif new.kind='bien' and new.prop is not null then
      update props set data=jsonb_set(data,'{vs}',to_jsonb(case when new.st='vérifiée' then 'vérifiée' when new.st='refusée' then 'refusée' else 'aucune' end)) where id=new.prop;
    end if;
    kl:=case new.kind when 'identite' then 'd’identité' when 'mandat' then 'de mandat' else 'du bien' end;
    perform kw_notify(new.owner,'Votre vérification '||kl||' est '||case new.st when 'vérifiée' then 'acceptée' when 'refusée' then 'refusée' when 'en examen' then 'en cours d’examen' else new.st end||'.','/verification');
  end if;
  perform set_config('kw.sys',o,true);
  return new;
end $$;
drop trigger if exists kw_verif_after on public.verifications;
create trigger kw_verif_after after insert or update on public.verifications for each row execute function public.kw_verif_after();

insert into public.schema_migrations(version) values ('009_verification') on conflict do nothing;
-- 010 : expiration des annonces, renouvellement, rappels de visite, vérifications expirées, compteur de vues du marché
-- Additif : ne supprime aucune donnée. À exécuter une seule fois, APRÈS 005 à 009.

-- Renouvellement par le propriétaire (annonce expirée ou encore publiée) : remet la durée de 60 jours à zéro
create or replace function public.kw_renew(p_kind text, p_id text) returns void language plpgsql security definer set search_path=public as $$
declare o text; ms bigint:=(extract(epoch from now())*1000)::bigint;
begin
  if auth.uid() is null or not kw_active() then raise exception 'KW: Connexion requise.'; end if;
  o:=coalesce(current_setting('kw.sys',true),''); perform set_config('kw.sys','1',true);
  if p_kind='props' then
    update props set st='publiée', data=jsonb_set(jsonb_set(jsonb_set(data,'{st}','"publiée"'),'{rn}',to_jsonb(ms)),'{hist}',kw_hist_add(coalesce(data->'hist','[]'::jsonb),jsonb_build_object('s','renouvelée','by','propriétaire')))
      where id=p_id and owner=auth.uid() and st in ('expirée','publiée');
  elsif p_kind='market' then
    update market set st='publiée', data=jsonb_set(jsonb_set(jsonb_set(data,'{st}','"publiée"'),'{rn}',to_jsonb(ms)),'{hist}',kw_hist_add(coalesce(data->'hist','[]'::jsonb),jsonb_build_object('s','renouvelée','by','vendeur')))
      where id=p_id and owner=auth.uid() and st in ('expirée','publiée');
  else
    raise exception 'KW: Type d’annonce invalide.';
  end if;
  if not found then raise exception 'KW: Annonce introuvable ou non renouvelable.'; end if;
  perform set_config('kw.sys',o,true);
end $$;
revoke all on function public.kw_renew(text,text) from public, anon;
grant execute on function public.kw_renew(text,text) to authenticated;

-- Travail périodique : expirations, avertissements, rappels de visite, vérifications expirées
create or replace function public.kw_expire() returns jsonb language plpgsql security definer set search_path=public as $$
declare o text; r record; nx int:=0; nw int:=0; nr int:=0; nv int:=0; base timestamptz;
begin
  o:=coalesce(current_setting('kw.sys',true),''); perform set_config('kw.sys','1',true);
  -- annonces immobilières : expirent 60 jours après la publication ou le dernier renouvellement
  for r in select id, owner, left(coalesce(data->>'t',''),60) t from props where st='publiée'
    and greatest(ts, case when data->>'rn' ~ '^[0-9]{10,13}$' then to_timestamp((data->>'rn')::bigint/1000.0) else ts end) < now()-interval '60 days' loop
    update props set st='expirée', data=jsonb_set(jsonb_set(data,'{st}','"expirée"'),'{hist}',kw_hist_add(coalesce(data->'hist','[]'::jsonb),jsonb_build_object('s','expirée','by','système'))) where id=r.id;
    perform kw_notify(r.owner,'Votre annonce « '||r.t||' » a expiré après 60 jours. Renouvelez-la pour la remettre en ligne.','/dashboard'); nx:=nx+1;
  end loop;
  for r in select id, owner, left(coalesce(data->>'t',''),60) t from market where st='publiée'
    and greatest(ts, case when data->>'rn' ~ '^[0-9]{10,13}$' then to_timestamp((data->>'rn')::bigint/1000.0) else ts end) < now()-interval '60 days' loop
    update market set st='expirée', data=jsonb_set(jsonb_set(data,'{st}','"expirée"'),'{hist}',kw_hist_add(coalesce(data->'hist','[]'::jsonb),jsonb_build_object('s','expirée','by','système'))) where id=r.id;
    perform kw_notify(r.owner,'Votre annonce « '||r.t||' » a expiré après 60 jours. Renouvelez-la pour la remettre en ligne.','/dashboard'); nx:=nx+1;
  end loop;
  -- avertissement 7 jours avant l'expiration (une seule fois par période)
  for r in select id, owner, left(coalesce(data->>'t',''),60) t from props where st='publiée' and coalesce(data->>'exw','')<>'1'
    and greatest(ts, case when data->>'rn' ~ '^[0-9]{10,13}$' then to_timestamp((data->>'rn')::bigint/1000.0) else ts end) < now()-interval '53 days' loop
    update props set data=jsonb_set(data,'{exw}','"1"') where id=r.id;
    perform kw_notify(r.owner,'Votre annonce « '||r.t||' » expire dans moins de 7 jours. Renouvelez-la depuis votre tableau de bord.','/dashboard'); nw:=nw+1;
  end loop;
  for r in select id, owner, left(coalesce(data->>'t',''),60) t from market where st='publiée' and coalesce(data->>'exw','')<>'1'
    and greatest(ts, case when data->>'rn' ~ '^[0-9]{10,13}$' then to_timestamp((data->>'rn')::bigint/1000.0) else ts end) < now()-interval '53 days' loop
    update market set data=jsonb_set(data,'{exw}','"1"') where id=r.id;
    perform kw_notify(r.owner,'Votre annonce « '||r.t||' » expire dans moins de 7 jours. Renouvelez-la depuis votre tableau de bord.','/dashboard'); nw:=nw+1;
  end loop;
  -- rappel 24 heures avant une visite confirmée (une seule fois)
  for r in select v.id, v.owner, v.host, v.slot, left(coalesce(p.data->>'t','votre visite'),60) t from visits v join props p on p.id=v.prop
    where v.st='confirmée' and v.slot between now()+interval '23 hours' and now()+interval '25 hours' and coalesce(v.data->>'rem','')<>'1' loop
    update visits set data=jsonb_set(data,'{rem}','"1"') where id=r.id;
    perform kw_notify(r.owner,'Rappel : visite de « '||r.t||' » demain à '||to_char(r.slot at time zone 'Africa/Lubumbashi','HH24:MI')||'.','/dashboard');
    perform kw_notify(r.host,'Rappel : visite de « '||r.t||' » demain à '||to_char(r.slot at time zone 'Africa/Lubumbashi','HH24:MI')||'.','/dashboard'); nr:=nr+1;
  end loop;
  -- vérifications arrivées à échéance
  for r in select id from verifications where st='vérifiée' and coalesce(data->>'exp','')<>'' and (data->>'exp')::timestamptz < now() loop
    update verifications set st='expirée', data=jsonb_set(data,'{st}','"expirée"') where id=r.id; nv:=nv+1;
  end loop;
  perform set_config('kw.sys',o,true);
  return jsonb_build_object('annonces_expirees',nx,'avertissements',nw,'rappels_visites',nr,'verifications_expirees',nv);
end $$;
revoke all on function public.kw_expire() from public, anon, authenticated;
grant execute on function public.kw_expire() to service_role;

-- Déclenchement manuel par un administrateur (bouton du tableau de bord)
create or replace function public.kw_expire_now() returns jsonb language plpgsql security definer set search_path=public as $$
begin
  if not kw_can('stats') then raise exception 'KW: Non autorisé.'; end if;
  return kw_expire();
end $$;
revoke all on function public.kw_expire_now() from public, anon;
grant execute on function public.kw_expire_now() to authenticated;

-- Compteur de vues des annonces du marché (une vue par visiteur et par session, côté navigateur)
create or replace function public.inc_mviews(pid text) returns void language plpgsql security definer set search_path=public as $$
declare o text;
begin
  o:=coalesce(current_setting('kw.sys',true),''); perform set_config('kw.sys','1',true);
  update market set data=jsonb_set(data,'{views}',to_jsonb(coalesce(nullif(data->>'views','')::int,0)+1)) where id=pid and st='publiée';
  perform set_config('kw.sys',o,true);
end $$;
revoke all on function public.inc_mviews(text) from public;
grant execute on function public.inc_mviews(text) to anon, authenticated;

-- Planification automatique (toutes les heures) : fonctionne si l'extension pg_cron est disponible.
-- Sinon, activez-la dans Supabase (Database > Extensions > pg_cron) puis relancez ce bloc, ou utilisez le bouton de l'administration.
do $cron$
begin
  create extension if not exists pg_cron;
  perform cron.schedule('kwangu-expire','0 * * * *','select public.kw_expire()');
exception when others then
  raise notice 'pg_cron indisponible (%). Les expirations et rappels se déclenchent alors avec le bouton de l''administration.', sqlerrm;
end $cron$;

insert into public.schema_migrations(version) values ('010_expiry_reminders') on conflict do nothing;
-- 011 : demandes de devis pour les services du marché (client <-> prestataire)
-- Additif : ne modifie ni ne supprime aucune donnée. À exécuter une seule fois, APRÈS 005 à 010.

create table if not exists public.quotes(
  id text primary key,
  owner uuid not null references public.profiles(id) on delete cascade,      -- le client
  provider uuid not null references public.profiles(id) on delete cascade,   -- le prestataire (fixé par le serveur)
  item text not null references public.market(id) on delete cascade,
  st text not null default 'envoyée' check (st in ('envoyée','devis reçu','acceptée','refusée','annulée')),
  data jsonb not null default '{}'::jsonb,
  ts timestamptz not null default now()
);
create index if not exists quotes_owner_idx on public.quotes(owner, ts desc);
create index if not exists quotes_provider_idx on public.quotes(provider, ts desc);

alter table public.quotes enable row level security;
revoke all on public.quotes from anon;
grant select, insert, update on public.quotes to authenticated;
drop policy if exists q_sel on public.quotes;
create policy q_sel on public.quotes for select to authenticated using (owner=auth.uid() or provider=auth.uid() or kw_can('props'));
drop policy if exists q_ins on public.quotes;
create policy q_ins on public.quotes for insert to authenticated with check (owner=auth.uid() and kw_active());
drop policy if exists q_upd on public.quotes;
create policy q_upd on public.quotes for update to authenticated using ((owner=auth.uid() or provider=auth.uid()) and kw_active()) with check (true);

create or replace function public.kw_quotes_guard() returns trigger language plpgsql security definer set search_path=public as $$
declare me uuid:=auth.uid(); m record; who text; ev jsonb; d jsonb; n int;
begin
  if coalesce(current_setting('kw.sys',true),'')='1' or me is null then return new; end if;
  if tg_op='INSERT' then
    select id, owner, sector, st into m from market where id=new.item;
    if m.id is null or m.sector<>'service' or m.st<>'publiée' then raise exception 'KW: Ce service n’accepte pas de demande de devis pour le moment.'; end if;
    if m.owner=me then raise exception 'KW: Vous ne pouvez pas demander un devis pour votre propre service.'; end if;
    select count(*) into n from quotes where owner=me and ts>now()-interval '1 day';
    if n>=10 then raise exception 'KW: Limite de 10 demandes de devis par jour atteinte.'; end if;
    if exists(select 1 from quotes where owner=me and item=new.item and st in ('envoyée','devis reçu')) then raise exception 'KW: Vous avez déjà une demande en cours pour ce service.'; end if;
    if length(coalesce(new.data->>'de',''))<20 or length(new.data->>'de')>1000 then raise exception 'KW: Décrivez votre besoin (20 à 1000 caractères).'; end if;
    if coalesce(new.data->>'bd','') !~ '^([0-9]{1,9}(\.[0-9]{1,2})?)?$' or coalesce(new.data->>'dl','') !~ '^[0-9]{0,3}$' then raise exception 'KW: Budget ou délai invalide.'; end if;
    new.owner:=me; new.provider:=m.owner; new.st:='envoyée';
    new.data:=jsonb_build_object('id',new.id,'de',new.data->>'de','bd',coalesce(new.data->>'bd',''),'cur',case when new.data->>'cur'='CDF' then 'CDF' else 'USD' end,'dl',coalesce(new.data->>'dl',''),'st','envoyée',
      'hist',kw_hist_add('[]'::jsonb,jsonb_build_object('s','envoyée','by','client')));
    return new;
  end if;
  if new.owner<>old.owner or new.provider<>old.provider or new.item<>old.item then raise exception 'KW: Modification interdite.'; end if;
  if me=old.provider then who:='prestataire'; elsif me=old.owner then who:='client'; else raise exception 'KW: Modification interdite.'; end if;
  if old.st in ('acceptée','refusée','annulée') then raise exception 'KW: Cette demande est clôturée.'; end if;
  ev:=coalesce(old.data->'hist','[]'::jsonb); d:=old.data;
  if who='prestataire' then
    if new.st='devis reçu' then
      if coalesce(new.data->>'amt','') !~ '^[0-9]{1,10}(\.[0-9]{1,2})?$' or (new.data->>'amt')::numeric<=0 then raise exception 'KW: Montant du devis invalide.'; end if;
      if coalesce(new.data->>'qd','') !~ '^[0-9]{1,3}$' then raise exception 'KW: Délai proposé invalide (en jours).'; end if;
      if length(coalesce(new.data->>'nt',''))>500 then raise exception 'KW: Note trop longue (500 caractères maximum).'; end if;
      d:=d||jsonb_build_object('amt',new.data->>'amt','qd',new.data->>'qd','nt',coalesce(new.data->>'nt',''));
    elsif new.st='refusée' then null;
    elsif new.st<>old.st then raise exception 'KW: Statut invalide.'; end if;
  else
    if not ((old.st='devis reçu' and new.st in ('acceptée','refusée')) or (new.st='annulée') or new.st=old.st) then raise exception 'KW: Statut invalide.'; end if;
  end if;
  if new.st<>old.st or who='prestataire' then ev:=kw_hist_add(ev,jsonb_build_object('s',new.st,'by',who)); end if;
  new.data:=d||jsonb_build_object('st',new.st,'hist',ev);
  return new;
end $$;
drop trigger if exists kw_quotes_guard on public.quotes;
create trigger kw_quotes_guard before insert or update on public.quotes for each row execute function public.kw_quotes_guard();

create or replace function public.kw_quotes_after() returns trigger language plpgsql security definer set search_path=public as $$
declare t text; me uuid:=auth.uid();
begin
  select left(coalesce(data->>'t','votre service'),60) into t from market where id=new.item;
  if tg_op='INSERT' then
    perform kw_notify(new.provider,'Nouvelle demande de devis pour « '||t||' ».','/dashboard');
  elsif new.st<>old.st or (new.data->>'amt') is distinct from (old.data->>'amt') then
    perform kw_notify(case when me=new.owner then new.provider else new.owner end,
      case when new.st='devis reçu' then 'Vous avez reçu un devis pour « '||t||' ».'
           when new.st='acceptée' then 'Votre devis pour « '||t||' » a été accepté.'
           when new.st='refusée' then 'La demande de devis pour « '||t||' » a été refusée.'
           else 'La demande de devis pour « '||t||' » est '||new.st||'.' end,'/dashboard');
  end if;
  return new;
end $$;
drop trigger if exists kw_quotes_after on public.quotes;
create trigger kw_quotes_after after insert or update on public.quotes for each row execute function public.kw_quotes_after();

insert into public.schema_migrations(version) values ('011_quotes') on conflict do nothing;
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
-- 014 : signature électronique simple RENFORCÉE des mandats
-- Chaque signature (propriétaire à la proposition, agence à l'acceptation) exige :
--   1. une confirmation récente par code à usage unique (e-mail ou SMS), vérifiée par le serveur ;
--   2. la même empreinte SHA-256 du contrat, calculée par le serveur (le texte ne peut plus changer après la proposition) ;
--   3. un enregistrement fait par le serveur : date, empreinte, confirmation par code, adresse réseau et appareil.
-- Ce n'est PAS une signature électronique qualifiée. À exécuter une seule fois, APRÈS 005 à 013.
-- Si la vérification du code posait problème, l'administrateur peut la désactiver temporairement :
--   insert into public.settings(key,data) values('sign','{"otp":"off"}') on conflict (key) do update set data='{"otp":"off"}';
-- (les preuves continuent d'être enregistrées ; remettre "on" ou supprimer la ligne pour réactiver)

create or replace function public.kw_req_header(n text) returns text language plpgsql stable as $$
begin
  return nullif(current_setting('request.headers',true)::json->>n,'');
exception when others then return null;
end $$;

create or replace function public.kw_sign_mode() returns text language sql stable security definer set search_path=public as $$
  select coalesce((select data->>'otp' from settings where key='sign'),'on')
$$;

-- Vrai si le jeton de l'utilisateur provient d'une confirmation par code à usage unique datant de moins de p_age secondes
create or replace function public.kw_recent_otp(p_age int default 300) returns boolean language plpgsql stable as $$
declare a jsonb:=auth.jwt()->'amr'; e jsonb;
begin
  if a is null or jsonb_typeof(a)<>'array' then return false; end if;
  for e in select * from jsonb_array_elements(a) loop
    if lower(coalesce(e->>'method','')) = any(array['otp','magiclink','sms','email']) and coalesce(nullif(e->>'timestamp','')::bigint,0) > extract(epoch from now())-p_age then return true; end if;
  end loop;
  return false;
end $$;

-- Empreinte canonique du contrat (identique au calcul fait par le navigateur)
create or replace function public.kw_mandate_hash(m_id text, m_prop text, m_owner uuid, m_agency text, d jsonb) returns text language sql immutable set search_path=public as $$
  select encode(sha256(convert_to(concat_ws('|','KWANGU-MANDAT-V1',coalesce(m_id,''),coalesce(m_prop,''),coalesce(m_owner::text,''),coalesce(m_agency,''),
    case when coalesce((d->>'ex')::boolean,false) then '1' else '0' end,coalesce(d->>'cm',''),coalesce(d->>'cu','%'),coalesce(d->>'end',''),replace(coalesce(d->>'tr',''),'|','/')),'UTF8')),'hex')
$$;

create or replace function public.kw_mandates_guard() returns trigger language plpgsql security definer set search_path=public as $$
declare me uuid:=auth.uid(); a record; pr record; who text; d jsonb; ev jsonb; e date; ms bigint:=(extract(epoch from now())*1000)::bigint; h text; otp boolean; sm text; sg jsonb;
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
    sm:=kw_sign_mode(); otp:=kw_recent_otp();
    if sm='on' and not otp then raise exception 'KW: Confirmez votre identité par code avant de signer le mandat.'; end if;
    h:=kw_mandate_hash(new.id,new.prop,me,new.agency,jsonb_build_object('ex',coalesce((d->>'ex')::boolean,false),'cm',coalesce(d->>'cm',''),'cu',coalesce(d->>'cu','%'),'end',d->>'end','tr',coalesce(d->>'tr','')));
    if coalesce(d->>'sh','')<>h then raise exception 'KW: Le contrat a changé depuis son affichage. Relisez-le puis signez de nouveau.'; end if;
    sg:=jsonb_build_object('t',ms,'h',h,'otp',otp,'ip',left(trim(split_part(coalesce(kw_req_header('x-forwarded-for'),''),',',1)),45),'ua',left(coalesce(kw_req_header('user-agent'),''),120));
    new.owner:=me; new.st:='proposé';
    new.data:=jsonb_build_object('id',new.id,'ex',coalesce((d->>'ex')::boolean,false),'cm',coalesce(d->>'cm',''),'cu',coalesce(d->>'cu','%'),'end',d->>'end','tr',coalesce(d->>'tr',''),'h',h,'so',sg,'st','proposé',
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
    sm:=kw_sign_mode(); otp:=kw_recent_otp();
    if sm='on' and not otp then raise exception 'KW: Confirmez votre identité par code avant de signer le mandat.'; end if;
    h:=kw_mandate_hash(old.id,old.prop,old.owner,old.agency,old.data);
    if coalesce(new.data->>'sh','')<>h or coalesce(old.data->>'h','')<>h then raise exception 'KW: Le contrat a changé depuis son affichage. Relisez-le puis signez de nouveau.'; end if;
    sg:=jsonb_build_object('t',ms,'h',h,'otp',otp,'ip',left(trim(split_part(coalesce(kw_req_header('x-forwarded-for'),''),',',1)),45),'ua',left(coalesce(kw_req_header('user-agent'),''),120));
    d:=d||jsonb_build_object('acc',ms,'sa',sg);
  end if;
  new.data:=d||jsonb_build_object('st',new.st,'hist',ev);
  return new;
end $$;
insert into public.schema_migrations(version) values ('014_mandate_signature') on conflict do nothing;
