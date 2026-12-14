-- TESTS DE SÉCURITÉ SQL (RLS) — à exécuter dans un projet Supabase de PRÉPRODUCTION, jamais en production.
-- Tout est annulé à la fin (rollback). Une erreur « ÉCHEC DU TEST » signale une faille ; sinon le dernier message dit « TOUS LES TESTS… ».
-- Ces tests n'ont PAS pu être exécutés dans l'environnement de développement (aucun Postgres disponible) : exécutez-les avant la mise en pilote.
begin;
insert into auth.users(id,aud,role,email) values
 ('11111111-1111-1111-1111-111111111111','authenticated','authenticated','a@test.kwangu'),
 ('22222222-2222-2222-2222-222222222222','authenticated','authenticated','b@test.kwangu'),
 ('33333333-3333-3333-3333-333333333333','authenticated','authenticated','c@test.kwangu');
create or replace function pg_temp.act(u uuid, aal text default 'aal1') returns void language plpgsql as $$
begin reset role; perform set_config('request.jwt.claims', json_build_object('sub',u,'role','authenticated','aal',aal)::text, true); perform set_config('role','authenticated',true); end $$;
create or replace function pg_temp.sysr() returns void language plpgsql as $$ begin reset role; perform set_config('request.jwt.claims','',true); end $$;
create or replace function pg_temp.must_fail(q text, label text) returns void language plpgsql as $$
begin begin execute q; exception when others then return; end; raise exception 'ÉCHEC DU TEST : % devait être refusé', label; end $$;
create or replace function pg_temp.rows_eq(q text, n int, label text) returns void language plpgsql as $$
declare c int; begin execute q; get diagnostics c = row_count; if c<>n then raise exception 'ÉCHEC DU TEST : % (lignes touchées : %, attendu : %)', label, c, n; end if; end $$;
create or replace function pg_temp.val(q text) returns text language plpgsql as $$ declare r text; begin execute q into r; return r; end $$;

-- 1. Notifications
select pg_temp.sysr();
select public.kw_notify('22222222-2222-2222-2222-222222222222','Notification privée de B','/dashboard');
select pg_temp.act('11111111-1111-1111-1111-111111111111');
select pg_temp.must_fail($q$insert into notifs(id,owner,data) values ('hack1','22222222-2222-2222-2222-222222222222','{"x":"faux"}')$q$,'A crée une notification pour B');
select pg_temp.must_fail($q$insert into notifs(id,owner,data) values ('hack2','11111111-1111-1111-1111-111111111111','{"x":"auto-notification"}')$q$,'A crée une notification sans passer par le serveur');
select pg_temp.rows_eq($q$select * from notifs where owner='22222222-2222-2222-2222-222222222222'$q$,0,'A lit les notifications de B') ;
select pg_temp.rows_eq($q$update notifs set data=data||'{"r":1}' where owner='22222222-2222-2222-2222-222222222222'$q$,0,'A modifie une notification de B');
select pg_temp.act('22222222-2222-2222-2222-222222222222');
select pg_temp.must_fail($q$update notifs set owner='11111111-1111-1111-1111-111111111111'$q$,'B transfère sa notification à A');
select pg_temp.must_fail($q$update notifs set data=jsonb_set(data,'{x}','"texte modifié"')$q$,'B modifie le contenu de sa notification');
select pg_temp.rows_eq($q$update notifs set data=data||'{"r":1}'$q$,1,'B marque sa notification comme lue');

-- 2. Demandes de logement
select pg_temp.act('22222222-2222-2222-2222-222222222222');
insert into reqs(id,owner,st,data) values ('req1','22222222-2222-2222-2222-222222222222','ouverte','{"txt":"Je cherche une maison de deux chambres","cur":"USD","mode":"location","qs":["Golf"]}');
select pg_temp.act('11111111-1111-1111-1111-111111111111');
select pg_temp.rows_eq($q$update reqs set st='trouvée' where id='req1'$q$,0,'A modifie la demande de B');
select pg_temp.rows_eq($q$delete from reqs where id='req1'$q$,0,'A supprime la demande de B');
select pg_temp.act('22222222-2222-2222-2222-222222222222');
update reqs set owner='11111111-1111-1111-1111-111111111111' where id='req1';
select pg_temp.sysr();
do $$ begin if (select owner from reqs where id='req1')<>'22222222-2222-2222-2222-222222222222' then raise exception 'ÉCHEC DU TEST : le propriétaire d''une demande a changé'; end if; end $$;

-- 3. Journal d'audit
select pg_temp.act('11111111-1111-1111-1111-111111111111');
select pg_temp.must_fail($q$insert into audit(id,data) values ('fake1','{"a":"fausse entrée"}')$q$,'A fabrique une entrée d''audit');
select pg_temp.rows_eq($q$delete from audit$q$,0,'A supprime des entrées d''audit');
select pg_temp.sysr();
select public.kw_audit('Test','journal','ok') ;
select pg_temp.must_fail($q$update audit set result='modifié' where action='Test'$q$,'modification d''une entrée d''audit');
select pg_temp.must_fail($q$delete from audit where action='Test'$q$,'suppression d''une entrée d''audit');
do $$ begin if public.kw_audit_verify() is not null then raise exception 'ÉCHEC DU TEST : la chaîne d''audit est rompue'; end if; end $$;

-- 4. Rôles et comptes
select pg_temp.act('11111111-1111-1111-1111-111111111111');
update profiles set role='super' where id='11111111-1111-1111-1111-111111111111';
update profiles set role='admin' where id='11111111-1111-1111-1111-111111111111';
select pg_temp.rows_eq($q$update profiles set s='suspendu' where id='22222222-2222-2222-2222-222222222222'$q$,0,'A suspend le compte de B');
select pg_temp.sysr();
do $$ begin if (select role from profiles where id='11111111-1111-1111-1111-111111111111')<>'locataire' then raise exception 'ÉCHEC DU TEST : un utilisateur a changé son propre rôle'; end if; end $$;
update profiles set role='super' where id='33333333-3333-3333-3333-333333333333';
select pg_temp.act('33333333-3333-3333-3333-333333333333','aal1');
do $$ begin if public.kw_is_super() then raise exception 'ÉCHEC DU TEST : Super Admin accepté sans double authentification'; end if; end $$;
select pg_temp.act('33333333-3333-3333-3333-333333333333','aal2');
do $$ begin if not public.kw_is_super() then raise exception 'ÉCHEC DU TEST : Super Admin refusé alors que la 2FA est validée'; end if; end $$;
select pg_temp.sysr();
update profiles set s='suspendu' where id='11111111-1111-1111-1111-111111111111';
select pg_temp.act('11111111-1111-1111-1111-111111111111');
select pg_temp.must_fail($q$insert into reqs(id,owner,st,data) values ('req2','11111111-1111-1111-1111-111111111111','ouverte','{"txt":"demande d''un compte suspendu","cur":"USD","mode":"location","qs":[]}')$q$,'compte suspendu crée une demande');
select pg_temp.sysr();
update profiles set s='actif' where id='11111111-1111-1111-1111-111111111111';

-- 5. Messagerie
select pg_temp.act('11111111-1111-1111-1111-111111111111');
insert into convs(id,a,data) values ('conv1',array['11111111-1111-1111-1111-111111111111'::uuid,'22222222-2222-2222-2222-222222222222'::uuid],'{"ref":{"type":"prop","id":"x","t":"test"}}');
insert into msgs(id,conv,sender,data) values ('m1','conv1','11111111-1111-1111-1111-111111111111','{"x":"Bonjour"}');
select pg_temp.must_fail($q$insert into msgs(id,conv,sender,data) values ('m2','conv1','22222222-2222-2222-2222-222222222222','{"x":"usurpation"}')$q$,'A écrit au nom de B');
select pg_temp.must_fail($q$insert into convs(id,a,data) values ('conv2',array['11111111-1111-1111-1111-111111111111'::uuid,'11111111-1111-1111-1111-111111111111'::uuid],'{}')$q$,'conversation avec soi-même');
select pg_temp.act('33333333-3333-3333-3333-333333333333');
select pg_temp.rows_eq($q$select * from msgs where conv='conv1'$q$,0,'C lit la conversation de A et B');
select pg_temp.must_fail($q$insert into msgs(id,conv,sender,data) values ('m3','conv1','33333333-3333-3333-3333-333333333333','{"x":"intrus"}')$q$,'C écrit dans la conversation de A et B');
select pg_temp.act('22222222-2222-2222-2222-222222222222');
select pg_temp.rows_eq($q$delete from msgs where id='m1'$q$,0,'suppression d''un message');
select pg_temp.must_fail($q$update msgs set data=jsonb_set(data,'{x}','"message falsifié"') where id='m1'$q$,'modification du contenu d''un message');

select pg_temp.sysr();
do $$ begin raise notice 'TOUS LES TESTS DE SÉCURITÉ SQL SONT PASSÉS'; end $$;
rollback;
