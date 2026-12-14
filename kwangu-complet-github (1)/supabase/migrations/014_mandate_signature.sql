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
