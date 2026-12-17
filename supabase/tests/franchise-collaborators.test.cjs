const { test, before, after } = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { PGlite } = require('@electric-sql/pglite');
const OWNER = '00000000-0000-0000-0000-000000000001';
const EMPLOYEE = '00000000-0000-0000-0000-000000000002';
const STUDENT = '00000000-0000-0000-0000-000000000003';
const FRANCHISE = '00000000-0000-0000-0000-000000000010';
const OTHER = '00000000-0000-0000-0000-000000000011';
let db, registration;
before(async () => {
  db = new PGlite();
  await db.exec(`
    create role anon; create role authenticated; create role service_role bypassrls;
    create schema auth;
    create table auth.users(id uuid primary key,email text,raw_app_meta_data jsonb);
    create function auth.uid() returns uuid language sql stable as
      $$ select nullif(current_setting('request.jwt.claim.sub',true),'')::uuid $$;
    create function auth.jwt() returns jsonb language sql stable as
      $$ select coalesce(nullif(current_setting('request.jwt.claims',true),''),'{}')::jsonb $$;
    grant usage on schema auth to authenticated,service_role;
    grant execute on all functions in schema auth to authenticated,service_role;
    create table users(id uuid primary key,nome text,email text,role text,id_franquia uuid,deleted_at timestamptz);
    create table franquias(id uuid primary key,created_at timestamptz default now(),razao_social text,
      user_responsavel uuid,status_franquia boolean,wallet_id text,api_key text);
    create table meta_user_franquia(id uuid primary key default gen_random_uuid(),created_at timestamptz default now(),
      user_id uuid,id_franquia uuid,level text);
    create table cobrancas(id uuid primary key default gen_random_uuid(),valor numeric);
    create table planos(id uuid); create table descontos(id uuid);
    create table payment_profiles(id uuid); create table payment_operations(id uuid);
    create function get_wallet_id(uuid) returns text language sql as $$select 'wallet'::text$$;
    do $$declare t text;begin
      foreach t in array array['users','franquias','meta_user_franquia','cobrancas','planos','descontos','payment_profiles','payment_operations'] loop
        execute format('alter table public.%I enable row level security',t);
        execute format('create policy legacy on public.%I for all to authenticated using(true) with check(true)',t);
        execute format('grant all on public.%I to authenticated,service_role',t);
      end loop;
    end$$;
  `);
  await db.exec(fs.readFileSync(path.join(__dirname, '../migrations/20261202122615_franchise_collaborator_access.sql'), 'utf8'));
  await db.exec(fs.readFileSync(path.join(__dirname, '../migrations/20261217174701_collaborator_access_email.sql'), 'utf8'));
  await db.query('insert into auth.users values($1,$2,$3)', [OWNER, 'owner@example.invalid', {}]);
  await db.query("insert into users(id,role,id_franquia) values($1,'franquia',$2)", [OWNER, FRANCHISE]);
  await db.query("insert into users(id,role,id_franquia) values($1,'aluno',$2)", [STUDENT, FRANCHISE]);
  await db.query("insert into franquias(id,razao_social,user_responsavel,status_franquia,wallet_id,api_key) values($1,'Teste',$2,true,'private-wallet','private-key')", [FRANCHISE, OWNER]);
  await db.query('insert into franquias(id,status_franquia) values($1,true)', [OTHER]);
  await db.query("insert into meta_user_franquia(user_id,id_franquia,level) values($1,$2,'ADMIN')", [OWNER, FRANCHISE]);
  await db.exec("insert into cobrancas(valor) values(10);");
});
after(async () => db.close());
async function asUser(id, callback, claims = {}) {
  await db.query("select set_config('request.jwt.claim.sub',$1,false),set_config('request.jwt.claims',$2,false)", [id, JSON.stringify(claims)]);
  await db.exec('set role authenticated');
  try { return await callback(); }
  finally {
    await db.exec('reset role');
    await db.exec("select set_config('request.jwt.claim.sub','',false),set_config('request.jwt.claims','{}',false)");
  }
}

test('owner reserves registration, concurrent retry is busy, foreign franchise denied', async () => {
  const result = await db.query("select prepare_franchise_collaborator($1,$2,'Equipe','team@example.invalid') data", [OWNER, FRANCHISE]);
  registration = result.rows[0].data.id;
  assert.equal(result.rows[0].data.action, 'create');
  await assert.rejects(db.query("select prepare_franchise_collaborator($1,$2,'Equipe','team@example.invalid')", [OWNER, FRANCHISE]), /Registration in progress/);
  await assert.rejects(db.query("select prepare_franchise_collaborator($1,$2,'Equipe','other@example.invalid')", [OWNER, OTHER]), /Only the franchise owner/);
});
test('cannot attach an existing Auth account to a new collaborator', async () => {
  await db.query('insert into auth.users values($1,$2,$3)', ['00000000-0000-0000-0000-000000000099', 'existing@example.invalid', {}]);
  await assert.rejects(db.query("select prepare_franchise_collaborator($1,$2,'Equipe','existing@example.invalid')", [OWNER, FRANCHISE]), /Email already registered/);
});
test('Auth-only partial creation remains financially restricted and can be recovered', async () => {
  await db.query('insert into auth.users values($1,$2,$3)', [EMPLOYEE, 'team@example.invalid', {
    stepout_franchise_access: 'colaboradora', stepout_collaborator_id: registration,
  }]);
  await asUser(EMPLOYEE, async () => {
    assert.equal((await db.query('select * from cobrancas')).rows.length, 0);
    await assert.rejects(db.query('select get_my_franchise_access()'), /Franchise access unavailable/);
  });
  const resumed = await db.query("select prepare_franchise_collaborator($1,$2,'Equipe','team@example.invalid') data", [OWNER, FRANCHISE]);
  assert.equal(resumed.rows[0].data.action, 'finalize');
  await db.query('select finish_franchise_collaborator($1)', [registration]);
  await db.query('select finish_franchise_collaborator($1)', [registration]);
  assert.equal((await db.query('select * from meta_user_franquia where user_id=$1',[EMPLOYEE])).rows.length,1);
});
test('retry returns existing account and collaborator cannot provision another one', async () => {
  const result = await db.query("select prepare_franchise_collaborator($1,$2,'Equipe','team@example.invalid') data", [OWNER, FRANCHISE]);
  assert.equal(result.rows[0].data.action, 'existing');
  await assert.rejects(db.query("select prepare_franchise_collaborator($1,$2,'Equipe','another@example.invalid')", [EMPLOYEE, FRANCHISE]), /Only the franchise owner/);
});
test('collaborator cannot query any financial table or wallet RPC', async () => {
  await asUser(EMPLOYEE, async () => {
    for (const table of ['franquias','cobrancas','planos','descontos','payment_profiles','payment_operations']) {
      assert.deepEqual((await db.query('select * from '+table)).rows, []);
    }
    assert.equal((await db.query('select get_wallet_id($1) wallet',[FRANCHISE])).rows[0].wallet,null);
    await assert.rejects(db.exec('insert into cobrancas(valor) values(20)'), /row-level security/);
  });
});
test('operational access returns own franchise and excludes financial credentials', async () => {
  await asUser(EMPLOYEE, async () => {
    const result = (await db.query('select get_my_franchise_access() data')).rows[0].data;
    assert.equal(result.id,FRANCHISE);
    assert.equal(result.access_level,'COLABORADORA');
    assert.equal(result.wallet_id,undefined);
    assert.equal(result.api_key,undefined);
    assert.equal((await db.query('select * from meta_user_franquia')).rows.length,1);
  });
});
test('collaborator cannot self-promote, create a membership, or rewrite owner identity', async () => {
  await asUser(EMPLOYEE, async () => {
    await assert.rejects(db.query("update users set role='admin' where id=$1",[EMPLOYEE]), /cannot change account privileges/);
    await assert.rejects(db.query("update users set nome='Changed' where id=$1",[OWNER]), /cannot change account privileges/);
    await assert.rejects(db.query("insert into meta_user_franquia(user_id,id_franquia,level) values($1,$2,'ADMIN')",[EMPLOYEE,FRANCHISE]), /row-level security/);
    await assert.rejects(db.query('select finish_franchise_collaborator($1)',[registration]), /permission denied/);
    await assert.rejects(db.query('select * from franchise_collaborators'), /permission denied/);
  });
});
test('collaborator can edit operational student data', async () => {
  await asUser(EMPLOYEE, async () => {
    await db.query("update users set nome='Aluno editado' where id=$1",[STUDENT]);
  });
  assert.equal((await db.query('select nome from users where id=$1',[STUDENT])).rows[0].nome,'Aluno editado');
});
test('owner retains financial access and can still edit franchise settings', async () => {
  await asUser(OWNER,async () => {
    assert.equal((await db.query('select * from cobrancas')).rows.length,1);
    assert.equal((await db.query('select get_wallet_id($1) wallet',[FRANCHISE])).rows[0].wallet,'private-wallet');
    await db.query("update franquias set razao_social='Atualizada' where id=$1",[FRANCHISE]);
  });
});
test('old collaborator JWT stays financially blocked after Auth removal', async () => {
  await db.query('delete from auth.users where id=$1',[EMPLOYEE]);
  await asUser(EMPLOYEE,async () => {
    assert.deepEqual((await db.query('select * from cobrancas')).rows,[]);
  },{app_metadata:{stepout_franchise_access:'colaboradora'}});
});

test('Legacy collaborator is not emailed or forced to change their current password', async()=>{
  assert.equal((await db.query('select * from collaborator_email_jobs')).rows.length,0);
});
let emailRegistration;
test('New server-created collaborator queues one email atomically with activation',async()=>{
  const created=await db.query("select prepare_franchise_collaborator($1,$2,'Equipe nova','new@example.invalid') data",[OWNER,FRANCHISE]);
  emailRegistration=created.rows[0].data.id;
  await db.query('insert into auth.users values($1,$2,$3)',[STUDENT,'new@example.invalid',{
    stepout_franchise_access:'colaboradora',stepout_collaborator_id:emailRegistration,stepout_collaborator_email_version:1,
  }]);
  // The fixture student profile must be replaced before finalizing its new role.
  await db.query('delete from users where id=$1',[STUDENT]);
  await db.query('select finish_franchise_collaborator($1)',[emailRegistration]);
  await db.query('select finish_franchise_collaborator($1)',[emailRegistration]);
  const jobs=(await db.query('select * from collaborator_email_jobs')).rows;
  assert.equal(jobs.length,1);assert.equal(jobs[0].recipient,'new@example.invalid');
  assert.equal(jobs[0].password_required,true);assert.equal(jobs[0].status,'pending');
  assert(!Object.keys(jobs[0]).some(k=>['password','credential','senha'].includes(k)));
});
test('Claim locks prevent double sends and expired leases can be retried',async()=>{
  const a=(await db.query('select * from claim_collaborator_email($1)',[emailRegistration])).rows[0];
  assert(a.lease_id);assert.equal(a.attempts,1);
  assert.equal((await db.query('select * from claim_collaborator_email($1)',[emailRegistration])).rows.length,0);
  await db.exec("update collaborator_email_jobs set lease_until=now()-interval '1 second'");
  const b=(await db.query('select * from claim_collaborator_email($1)',[emailRegistration])).rows[0];
  assert.notEqual(a.lease_id,b.lease_id);assert.equal(b.attempts,2);
});
test('Mail queue is private and ordinary clients cannot claim or clear first-access requirement',async()=>{
  await asUser(OWNER,async()=>{
    await assert.rejects(db.query('select * from collaborator_email_jobs'),/permission denied/);
    await assert.rejects(db.query('select * from claim_collaborator_email(null)'),/permission denied/);
    await assert.rejects(db.exec('update collaborator_email_jobs set password_required=false'),/permission denied/);
  });
});
test('Sent mail and changed-password accounts are not claimed again',async()=>{
  await db.exec("update collaborator_email_jobs set status='sent',lease_until=null");
  assert.equal((await db.query('select * from claim_collaborator_email(null)')).rows.length,0);
  await db.exec("update collaborator_email_jobs set status='pending',password_required=false");
  assert.equal((await db.query('select * from claim_collaborator_email(null)')).rows.length,0);
});
test('Ambiguous sends beyond provider idempotency window require review instead of duplicate email',async()=>{
  await db.exec("update collaborator_email_jobs set status='pending',password_required=true,lease_until=null,first_attempt_at=now()-interval '24 hours'");
  assert.equal((await db.query('select * from claim_collaborator_email(null)')).rows.length,0);
  assert.equal((await db.query('select status from collaborator_email_jobs')).rows[0].status,'review');
});
