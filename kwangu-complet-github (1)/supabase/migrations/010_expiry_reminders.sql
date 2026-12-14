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
