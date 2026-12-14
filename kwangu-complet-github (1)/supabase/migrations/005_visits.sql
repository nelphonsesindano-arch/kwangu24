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
