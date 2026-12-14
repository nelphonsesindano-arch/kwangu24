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
