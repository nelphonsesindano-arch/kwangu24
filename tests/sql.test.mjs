import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { PGlite } from '@electric-sql/pglite';

const mig = readFileSync(new URL('../supabase/migrations/010_kw2_control_center.sql', import.meta.url), 'utf8');
const U = { super: '00000000-0000-4000-8000-000000000001', mod: '00000000-0000-4000-8000-000000000002', user: '00000000-0000-4000-8000-000000000003', user2: '00000000-0000-4000-8000-000000000004' };

async function setup() {
  const db = new PGlite();
  await db.exec(`create schema auth; create table auth.users(id uuid primary key);
    create function auth.uid() returns uuid language sql stable as $$ select nullif(current_setting('request.jwt.claim.sub',true),'')::uuid $$;
    create role authenticated; grant usage on schema public, auth to authenticated;`);
  for (const id of Object.values(U)) await db.query('insert into auth.users values($1)', [id]);
  await db.exec(mig);
  await db.exec('grant select,insert,update,delete on all tables in schema public to authenticated; grant usage on all sequences in schema public to authenticated;');
  await db.exec(`insert into kw2_admins(user_id,role,perms) values('${U.super}','super','{}'),('${U.mod}','moderateur','{reports,props,stats}')`);
  return db;
}
const as = async (db, uid, sql, params) => { await db.exec(`set role authenticated; select set_config('request.jwt.claim.sub','${uid}',false)`); try { return await db.query(sql, params); } finally { await db.exec('reset role'); } };
const fails = async (p) => { try { await p; return false; } catch { return true; } };

test('la migration est idempotente (2 exécutions sans erreur)', async () => { const db = await setup(); await db.exec(mig); });

test('audit : insertion chaînée, modification/suppression/troncature refusées', async () => {
  const db = await setup();
  await db.exec(`insert into kw2_audit(actor,action,object_type,object_id) values('${U.super}','test.a','x','1'),('${U.super}','test.b','x','2')`);
  const r = await db.query('select prev_hash,hash from kw2_audit order by id'); assert.equal(r.rows[0].prev_hash, 'GENESIS'); assert.equal(r.rows[1].prev_hash, r.rows[0].hash);
  assert.ok(await fails(db.exec("update kw2_audit set action='x'"))); assert.ok(await fails(db.exec('delete from kw2_audit'))); assert.ok(await fails(db.exec('truncate kw2_audit')));
  assert.equal((await db.query('select * from kw2_audit_verify()')).rows[0].ok, true);
});

test('audit : une altération contournée est détectée par la vérification', async () => {
  const db = await setup(); await db.exec(`insert into kw2_audit(actor,action) values('${U.super}','a'),('${U.super}','b')`);
  await db.exec('alter table kw2_audit disable trigger kw2_audit_noupd'); await db.exec("update kw2_audit set reason='falsifié' where id=1");
  const v = (await db.query('select * from kw2_audit_verify()')).rows[0]; assert.equal(v.ok, false); assert.equal(Number(v.broken_at), 1);
});

test('impossible de retirer ou désactiver le dernier Super Admin', async () => {
  const db = await setup();
  assert.ok(await fails(db.exec(`delete from kw2_admins where user_id='${U.super}'`))); assert.ok(await fails(db.exec(`update kw2_admins set active=false where user_id='${U.super}'`)));
  assert.ok(await fails(db.exec(`update kw2_admins set role='admin' where user_id='${U.super}'`)));
});

test('RLS : un modérateur ne peut pas s’élever, ni créer d’admin ; un simple utilisateur ne voit rien', async () => {
  const db = await setup();
  const up = await as(db, U.mod, "update kw2_admins set role='super' where user_id=$1 returning *", [U.mod]); assert.equal(up.rows.length, 0);
  assert.ok(await fails(as(db, U.mod, "insert into kw2_admins(user_id,role,perms) values($1,'super','{}')", [U.user])));
  assert.equal((await db.query('select role from kw2_admins where user_id=$1', [U.mod])).rows[0].role, 'moderateur');
  assert.equal((await as(db, U.user, 'select * from kw2_admins')).rows.length, 0);
  assert.equal((await as(db, U.mod, 'select * from kw2_admins')).rows.length, 1);
  assert.equal((await as(db, U.super, 'select * from kw2_admins')).rows.length, 2);
});

test('RLS : audit lisible seulement avec la permission « log » ; jamais modifiable par un utilisateur', async () => {
  const db = await setup(); await db.exec(`insert into kw2_audit(actor,action) values('${U.super}','a')`);
  assert.equal((await as(db, U.mod, 'select * from kw2_audit')).rows.length, 0); assert.equal((await as(db, U.user, 'select * from kw2_audit')).rows.length, 0);
  assert.equal((await as(db, U.super, 'select * from kw2_audit')).rows.length, 1);
  assert.ok(await fails(as(db, U.super, "insert into kw2_audit(action) values('forge')")));
  assert.equal((await as(db, U.super, "update kw2_audit set action='x' returning *")).rows.length, 0); // RLS : aucune ligne modifiable
  assert.equal((await db.query('select action from kw2_audit')).rows[0].action, 'a');
});

test('RLS signalements : le déclarant crée (statut nouveau) et ne voit que les siens ; le modérateur voit tout', async () => {
  const db = await setup();
  await as(db, U.user, "insert into kw2_reports(category,reporter,target_user,reason) values('fausse_annonce',$1,$2,'photos volées')", [U.user, U.user2]);
  assert.ok(await fails(as(db, U.user, "insert into kw2_reports(category,reporter,reason,status) values('autre',$1,'test','accepte')", [U.user])));
  assert.ok(await fails(as(db, U.user, "insert into kw2_reports(category,reporter,reason) values('autre',$1,'usurpé')", [U.user2])));
  assert.equal((await as(db, U.user, 'select * from kw2_reports')).rows.length, 1); assert.equal((await as(db, U.user2, 'select * from kw2_reports')).rows.length, 0);
  assert.equal((await as(db, U.mod, 'select * from kw2_reports')).rows.length, 1);
  assert.equal((await as(db, U.user, "update kw2_reports set status='rejete' returning *")).rows.length, 0);
  assert.equal((await as(db, U.mod, "update kw2_reports set status='examen' returning *")).rows.length, 1);
});

test('sanctions : motif obligatoire (≥5 caractères) au niveau base', async () => {
  const db = await setup();
  assert.ok(await fails(db.exec(`insert into kw2_sanctions(user_id,kind,reason) values('${U.user}','suspension','  ab ')`)));
  await db.exec(`insert into kw2_sanctions(user_id,kind,reason) values('${U.user}','suspension','fraude avérée')`);
});

test('boîte de réception : seul read_at est modifiable par l’utilisateur ; isolation entre utilisateurs', async () => {
  const db = await setup(); await db.exec(`insert into kw2_inbox(user_id,title,body) values('${U.user}','t','b')`);
  assert.equal((await as(db, U.user2, 'select * from kw2_inbox')).rows.length, 0);
  assert.equal((await as(db, U.user, "update kw2_inbox set read_at=now() returning *")).rows.length, 1);
  assert.ok(await fails(as(db, U.user, "update kw2_inbox set title='piraté'")));
});

test('CMS : slug invalide refusé ; pages invisibles sans permission « content »', async () => {
  const db = await setup(); assert.ok(await fails(db.exec("insert into kw2_cms_pages(slug,title) values('../etc','x')")));
  await db.exec("insert into kw2_cms_pages(slug,title) values('faq','FAQ')");
  assert.equal((await as(db, U.user, 'select * from kw2_cms_pages')).rows.length, 0); assert.equal((await as(db, U.super, 'select * from kw2_cms_pages')).rows.length, 1);
});
