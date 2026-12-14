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
