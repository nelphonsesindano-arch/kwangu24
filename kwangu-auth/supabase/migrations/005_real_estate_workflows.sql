-- KWANGU V11C : réservations, vérifications et mandats.
-- À appliquer d'abord sur une base de préproduction après sauvegarde.
create table if not exists public.visits (
  id text primary key,
  property_id text not null references public.props(id) on delete cascade,
  requester uuid not null references auth.users(id) on delete cascade,
  owner uuid not null references auth.users(id) on delete cascade,
  scheduled_at timestamptz not null,
  status text not null default 'pending' check (status in ('pending','accepted','rejected','proposed','confirmed','completed','cancelled')),
  note text not null default '' check (char_length(note) <= 500),
  fee_amount numeric(14,2) not null default 0 check (fee_amount >= 0),
  fee_currency text not null default 'USD' check (fee_currency in ('USD','CDF')),
  proposed_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  check (requester <> owner)
);
create index if not exists visits_owner_schedule_idx on public.visits(owner, scheduled_at);
create index if not exists visits_requester_schedule_idx on public.visits(requester, scheduled_at);
create unique index if not exists visits_no_duplicate_slot on public.visits(property_id, scheduled_at)
  where status in ('pending','accepted','confirmed');

create table if not exists public.verification_requests (
  id uuid primary key default gen_random_uuid(),
  subject uuid not null references auth.users(id) on delete cascade,
  property_id text references public.props(id) on delete cascade,
  kind text not null check (kind in ('identity','owner','mandate','documents','physical_visit')),
  status text not null default 'pending' check (status in ('pending','in_review','approved','rejected','expired')),
  note text not null default '' check (char_length(note) <= 1000),
  reviewer uuid references auth.users(id),
  reviewer_note text not null default '' check (char_length(reviewer_note) <= 1000),
  created_at timestamptz not null default now(),
  reviewed_at timestamptz
);
create index if not exists verification_subject_idx on public.verification_requests(subject, created_at desc);

create table if not exists public.property_mandates (
  id uuid primary key default gen_random_uuid(),
  property_id text not null references public.props(id) on delete cascade,
  owner uuid not null references auth.users(id) on delete cascade,
  agent uuid not null references auth.users(id) on delete cascade,
  status text not null default 'pending' check (status in ('pending','approved','rejected','revoked','expired')),
  commission_amount numeric(14,2) not null default 0 check (commission_amount >= 0),
  currency text not null default 'USD' check (currency in ('USD','CDF')),
  payer text not null default 'À convenir' check (payer in ('Locataire / acheteur','Propriétaire','Partagée','À convenir')),
  terms text not null default '' check (char_length(terms) <= 1000),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  check (owner <> agent)
);
create index if not exists mandates_property_idx on public.property_mandates(property_id);

alter table public.visits enable row level security;
alter table public.verification_requests enable row level security;
alter table public.property_mandates enable row level security;

drop policy if exists visits_select_parties on public.visits;
create policy visits_select_parties on public.visits for select to authenticated
  using (requester = auth.uid() or owner = auth.uid() or public.kw_can('props'));
drop policy if exists visits_insert_requester on public.visits;
create policy visits_insert_requester on public.visits for insert to authenticated
  with check (requester = auth.uid() and owner <> auth.uid() and status = 'pending'
    and exists (select 1 from public.props p where p.id = property_id and p.owner = visits.owner and p.st = 'publiée'));
drop policy if exists visits_update_parties on public.visits;
create policy visits_update_parties on public.visits for update to authenticated
  using (requester = auth.uid() or owner = auth.uid() or public.kw_can('props'))
  with check (requester = auth.uid() or owner = auth.uid() or public.kw_can('props'));

-- L'utilisateur ne peut soumettre une demande que pour lui-même.
drop policy if exists verification_select_owner_staff on public.verification_requests;
create policy verification_select_owner_staff on public.verification_requests for select to authenticated
  using (subject = auth.uid() or public.kw_can('props'));
drop policy if exists verification_insert_self on public.verification_requests;
create policy verification_insert_self on public.verification_requests for insert to authenticated
  with check (subject = auth.uid() and status = 'pending' and reviewer is null and reviewed_at is null);
drop policy if exists verification_update_staff on public.verification_requests;
create policy verification_update_staff on public.verification_requests for update to authenticated
  using (public.kw_can('props')) with check (public.kw_can('props'));

-- Mandat visible uniquement aux deux parties et au personnel autorisé.
drop policy if exists mandates_select_parties on public.property_mandates;
create policy mandates_select_parties on public.property_mandates for select to authenticated
  using (owner = auth.uid() or agent = auth.uid() or public.kw_can('props'));
drop policy if exists mandates_insert_owner on public.property_mandates;
create policy mandates_insert_owner on public.property_mandates for insert to authenticated
  with check (owner = auth.uid() and status = 'pending' and exists (
    select 1 from public.props p where p.id = property_id and p.owner = auth.uid()));
drop policy if exists mandates_update_parties on public.property_mandates;
create policy mandates_update_parties on public.property_mandates for update to authenticated
  using (owner = auth.uid() or public.kw_can('props'))
  with check (owner = auth.uid() or public.kw_can('props'));

revoke all on public.visits, public.verification_requests, public.property_mandates from anon;
grant select, insert, update on public.visits to authenticated;
grant select, insert, update on public.verification_requests to authenticated;
grant select, insert, update on public.property_mandates to authenticated;

create or replace function public.kw_visits_guard() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if tg_op = 'UPDATE' then
    if new.id <> old.id or new.property_id <> old.property_id or new.requester <> old.requester
       or new.owner <> old.owner or new.scheduled_at <> old.scheduled_at
       or new.fee_amount <> old.fee_amount or new.fee_currency <> old.fee_currency
       or new.created_at <> old.created_at then
      raise exception 'Champs de réservation non modifiables';
    end if;
    if auth.uid() = old.requester and not public.kw_can('props') then
      if new.status <> 'cancelled' or old.status not in ('pending','proposed','accepted','confirmed') then
        raise exception 'Le demandeur peut uniquement annuler sa demande';
      end if;
    elsif auth.uid() = old.owner and not public.kw_can('props') then
      if new.status not in ('accepted','rejected','proposed','confirmed','completed','cancelled') then
        raise exception 'Statut de visite invalide';
      end if;
    elsif not public.kw_can('props') then
      raise exception 'Action non autorisée';
    end if;
    new.updated_at := now();
  end if;
  return new;
end $$;
drop trigger if exists kw_visits_guard on public.visits;
create trigger kw_visits_guard before update on public.visits
for each row execute function public.kw_visits_guard();
