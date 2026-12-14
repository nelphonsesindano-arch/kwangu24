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
