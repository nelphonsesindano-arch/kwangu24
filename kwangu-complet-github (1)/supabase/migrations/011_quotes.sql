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
