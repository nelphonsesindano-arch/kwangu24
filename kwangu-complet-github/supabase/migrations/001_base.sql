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
