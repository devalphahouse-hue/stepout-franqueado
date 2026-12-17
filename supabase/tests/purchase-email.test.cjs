const {test,before,beforeEach,after}=require('node:test');
const assert=require('node:assert/strict');
const fs=require('node:fs');
const path=require('node:path');
const vm=require('node:vm');
const {webcrypto}=require('node:crypto');
const {PGlite}=require('@electric-sql/pglite');
const id=n=>`00000000-0000-0000-0000-${String(n).padStart(12,'0')}`;
const USER=id(1),BILL=id(10),OTHER=id(2);
let db;
before(async()=>{
  db=new PGlite();
  await db.exec(`create role anon;create role authenticated;create role service_role;
    create schema auth;create table auth.users(id uuid primary key,created_at timestamptz,email text);
    create function auth.uid() returns uuid language sql stable as $$select (nullif(current_setting('request.jwt.claims',true),'')::jsonb->>'sub')::uuid$$;
    create table public.franquias(id uuid primary key,user_responsavel uuid);
    create table public.users(id uuid primary key,nome text,email text,role text,deleted_at timestamptz);
    create table public.cobrancas(id uuid primary key,user_id uuid,tipo_cobranca text,status_cobranca text,id_cobranca_asaas text);
    create table public.collaborator_email_jobs(user_id uuid primary key,registration_id uuid,password_required boolean,changed_at timestamptz);
  `);
  await db.exec(fs.readFileSync(path.join(__dirname,'../migrations/20261027131227_purchase_email_onboarding.sql'),'utf8'));
  await db.exec(fs.readFileSync(path.join(__dirname,'../migrations/20261207191347_invoice_email_sender_scope.sql'),'utf8'));
  await db.exec('alter table users add column id_franquia uuid;alter table cobrancas add column if_franquia uuid;');
});
beforeEach(async()=>{
  await db.exec(`select set_config('request.jwt.claims','{"role":"service_role"}',false);`);
  await db.exec('truncate purchase_first_access,purchase_email_jobs,cobrancas,users,auth.users cascade;');
  await db.exec('truncate franquias,collaborator_email_jobs;');
  await db.exec(`update purchase_email_settings set enabled=true,new_accounts_after='2026-01-01';`);
  await db.query("insert into auth.users values($1,$2,'buyer@example.invalid'),($3,$2,'other@example.invalid')",[USER,'2026-10-27',OTHER]);
  await db.query(`insert into users values($1,'Teste <script>','buyer@example.invalid','aluno',null),($2,'Outro','other@example.invalid','aluno',null)`,[USER,OTHER]);
  await db.query(`insert into cobrancas values($1,$2,'aluno','CONFIRMED','pay_test')`,[BILL,USER]);
});
after(async()=>db.close());
async function enqueue(){return (await db.query('select enqueue_purchase_email($1) result',[BILL])).rows[0].result;}
async function claim(){return (await db.query('select * from claim_purchase_email($1)',[BILL])).rows[0];}
function runtime(options={}){
  const authChanges=[],requests=[];
  class Query {
    constructor(table){this.table=table;this.filters=[];this.data=null;}
    select(){return this;}
    eq(k,v){this.filters.push([k,v]);return this;}
    in(k,v){this.filters.push([k,v,'in']);return this;}
    limit(){return this;}
    update(data){this.data=data;return this;}
    async execute(single=false){
      try {
        const args=[],push=v=>{args.push(v);return '$'+args.length;};
        const sql=(this.data?'update '+this.table+' set '+Object.entries(this.data).map(([k,v])=>k+'='+push(v)).join(','):'select * from '+this.table)
          +' where '+this.filters.map(([k,v,op])=>op==='in'?k+' in ('+v.map(push).join(',')+')':k+'='+push(v)).join(' and ');
        const result=await db.query(sql,args);return {data:single?result.rows[0]??null:result.rows,error:null};
      }catch(error){return {data:null,error};}
    }
    maybeSingle(){return this.execute(true);}
    then(resolve,reject){return this.execute().then(resolve,reject);}
  }
  const client={
    from:table=>new Query(table),
    rpc:async(name,args)=>{
      try{return {data:(await db.query(args?`select * from ${name}($1)`:`select * from ${name}()`,args?[args.p_invoice]:[])).rows,error:null};}
      catch(error){return {data:null,error};}
    },
    auth:{getUser:async token=>({data:{user:token==='valid'?{id:options.actor||USER}:null},error:token==='valid'?null:{message:'invalid'}}),
      verifyOtp:async()=>({data:{user:{id:USER},session:{access_token:'test-access',refresh_token:'test-refresh'}},error:null}),
      admin:{getUserById:async user=>({data:{user:(await db.query('select * from auth.users where id=$1',[user])).rows[0]},error:null}),
        generateLink:async()=>({data:{properties:{hashed_token:'test-hash'}},error:null}),
        updateUserById:async(user,data)=>{authChanges.push({user,...data});return {error:options.authError?{message:'failure'}:null};}}},
  };
  const config={apiKey:'fake-resend-key',from:'Step Out <mail@example.invalid>',credentialKey:'k'.repeat(64)};
  const env={RESEND_API_KEY:config.apiKey,PURCHASE_EMAIL_FROM:config.from,PURCHASE_CREDENTIAL_KEY:config.credentialKey,PURCHASE_MAIL_WORKER_SECRET:'worker-test-secret'};
  let handler;
  const context=vm.createContext({crypto:webcrypto,TextEncoder,Uint8Array,Request,Response,URL,AbortSignal,Date,console,
    adminClient:()=>client,
    Deno:{env:{get:key=>env[key]},serve:fn=>{handler=fn;}},
    fetch:async(url,request)=>{
      assert.equal(url,'https://api.resend.com/emails');requests.push({url,...request});
      if(options.timeout)throw new Error('timeout');
      return new Response(JSON.stringify({id:'email-test-id'}),{status:options.status||200});
    },
  });
  const evaluate=file=>vm.runInContext(fs.readFileSync(path.join(__dirname,'../functions',file),'utf8').replace(/^import .*;\r?\n/gm,'').replace(/^export /gm,''),context,{filename:file});
  evaluate('_shared/purchase-email.ts');
  evaluate('_shared/collaborator-email.ts');
  evaluate('_shared/invoice-email.ts');
  return {context,client,config,authChanges,requests,evaluate,get handler(){return handler;},
    password:(nonce,user=USER)=>context.provisionalPassword(config.credentialKey,nonce,user),
    email:(job,password)=>context.purchaseEmail(job,password),
    send:job=>context.sendPurchaseEmail(client,job,config,context.fetch),
  };
}
test('Pending payment does not queue email or change credentials',async()=>{
  await db.query(`update cobrancas set status_cobranca='PENDING' where id=$1`,[BILL]);assert.equal(await enqueue(),false);
  assert.equal((await db.query('select count(*)::int n from purchase_email_jobs')).rows[0].n,0);
});
test('Null payment status is never treated as a successful purchase',async()=>{
  await db.query('update cobrancas set status_cobranca=null where id=$1',[BILL]);assert.equal(await enqueue(),false);
});
test('Configuration starts disabled and can pause new dispatches',async()=>{
  await db.exec('update purchase_email_settings set enabled=false');assert.equal(await enqueue(),false);
});
test('Repeated payment notifications produce one welcome job and one first-access record',async()=>{
  assert.equal(await enqueue(),true);assert.equal(await enqueue(),true);
  assert.equal((await db.query('select count(*)::int n from purchase_email_jobs')).rows[0].n,1);
  assert.equal((await db.query('select count(*)::int n from purchase_first_access')).rows[0].n,1);
});
test('Existing customers retain their password',async()=>{
  await db.query(`update auth.users set created_at='2025-01-01' where id=$1`,[USER]);await enqueue();
  const job=await claim();assert.equal(job.credential_nonce,null);const rt=runtime();await rt.send(job);
  assert.equal(rt.authChanges.length,0);assert.match(JSON.parse(rt.requests[0].body).text,/senha atual/);
});
test('A renewal never provisions a second password',async()=>{
  await enqueue();await db.query(`insert into cobrancas values($1,$2,'aluno','RECEIVED','pay_renewal')`,[id(11),USER]);
  await db.query('select enqueue_purchase_email($1)',[id(11)]);
  assert.equal((await db.query('select credential_nonce from purchase_email_jobs where invoice_id=$1',[id(11)])).rows[0].credential_nonce,null);
});
test('Claim locks prevent concurrent workers from owning the same email',async()=>{
  await enqueue();assert(await claim());assert.equal(await claim(),undefined);
});
test('Expired idempotency window requires reconciliation instead of automatic resend',async()=>{
  await enqueue();await db.exec(`update purchase_email_jobs set first_attempt_at=now()-interval '24 hours'`);
  assert.equal(await claim(),undefined);assert.equal((await db.query('select status from purchase_email_jobs')).rows[0].status,'review');
});
test('New customer gets a strong retry-stable provisional password and first-access flag',async()=>{
  await enqueue();const job=await claim();const rt=runtime();await rt.send(job);
  const password=rt.authChanges[0].password;assert.equal(password,await rt.password(job.credential_nonce));assert(password.length>=24);
  assert.match(password,/[A-Z]/);assert.match(password,/[a-z]/);assert.match(password,/\d/);assert.match(password,/[^a-zA-Z0-9]/);
  const state=(await db.query('select * from purchase_first_access')).rows[0];assert.equal(state.required,true);assert.equal(state.password_initialized,true);
  const stored=JSON.stringify((await db.query('select * from purchase_email_jobs')).rows);assert(!stored.includes(password));
});
test('Delivery retries use the same Resend key and never reset a changed password',async()=>{
  await enqueue();const job=await claim();const rt=runtime();await rt.send(job);
  await db.exec('update purchase_first_access set required=false,changed_at=now()');await rt.send(job);
  assert.equal(rt.authChanges.length,1);assert.equal(rt.requests[0].headers['Idempotency-Key'],rt.requests[1].headers['Idempotency-Key']);
  assert.equal(rt.requests[0].body,rt.requests[1].body);
});
test('Ambiguous credential initialization is held for review instead of rotating again',async()=>{
  await enqueue();const job=await claim();const rt=runtime({authError:true});await assert.rejects(rt.send(job),/initialization_failed/);
  await assert.rejects(rt.send(job),/review_required/);assert.equal(rt.authChanges.length,1);
});
test('Student email contains both official stores, desktop restriction and escaped user data',async()=>{
  const mail=runtime().email({kind:'aluno',recipient:'buyer@example.invalid',recipient_name:'<script>alert(1)</script>'},'Provisor!9');
  assert.match(mail.text,/br.com.stepout.aluno.app&pli=1/);assert.match(mail.text,/id6771817851/);assert.match(mail.text,/exclusiva para computador/);
  assert.match(mail.text,/primeira vez/);assert(!mail.html.includes('<script>'));assert(mail.html.includes('&lt;script&gt;'));
});
test('Franchise email contains access, user and Asaas document instructions',async()=>{
  const mail=runtime().email({kind:'franquia',recipient:'buyer@example.invalid',recipient_name:'Teste'},'Provisor!9');
  assert.match(mail.text,/franqueado.stepout.com.br/);assert.match(mail.text,/envie seus documentos/);assert.match(mail.text,/buyer@example.invalid/);
  assert(!mail.text.includes('apiKey'));assert(!mail.text.includes('fake-resend-key'));
});
test('Worker rejects unauthenticated requests',async()=>{
  const rt=runtime();rt.evaluate('purchase-email-worker/index.ts');
  assert.equal((await rt.handler(new Request('https://offline.invalid',{method:'POST',body:'{}'}))).status,401);
});
test('Authorized worker records provider acceptance and consumes no job twice',async()=>{
  await enqueue();const rt=runtime();rt.evaluate('purchase-email-worker/index.ts');
  const request=()=>new Request('https://offline.invalid',{method:'POST',headers:{'x-worker-secret':'worker-test-secret'},body:'{}'});
  const first=await rt.handler(request());assert.equal(first.status,200);assert.equal((await first.json()).sent,1);
  const second=await rt.handler(request());assert.equal((await second.json()).sent,0);assert.equal(rt.requests.length,1);
  const job=(await db.query('select * from purchase_email_jobs')).rows[0];assert.equal(job.status,'sent');assert.equal(job.resend_id,'email-test-id');
});
test('Provider timeout schedules retry without marking mail sent or affecting payment',async()=>{
  await enqueue();const rt=runtime({timeout:true});rt.evaluate('purchase-email-worker/index.ts');
  const result=await rt.handler(new Request('https://offline.invalid',{method:'POST',headers:{'x-worker-secret':'worker-test-secret'},body:'{}'}));
  assert.equal((await result.json()).failed,1);assert.equal((await db.query('select status from purchase_email_jobs')).rows[0].status,'pending');
  assert.equal((await db.query('select status_cobranca from cobrancas')).rows[0].status_cobranca,'CONFIRMED');
});
test('Public profile changes cannot redirect a credential email away from Auth email',async()=>{
  await db.query("update users set email='different@example.invalid' where id=$1",[USER]);await enqueue();
  assert.equal((await claim()).recipient,'buyer@example.invalid');
});
test('Refund before dispatch prevents welcome mail and password initialization',async()=>{
  await enqueue();await db.query("update cobrancas set status_cobranca='REFUNDED' where id=$1",[BILL]);
  const rt=runtime();rt.evaluate('purchase-email-worker/index.ts');
  await rt.handler(new Request('https://offline.invalid',{method:'POST',headers:{'x-worker-secret':'worker-test-secret'},body:'{}'}));
  assert.equal(rt.requests.length,0);assert.equal(rt.authChanges.length,0);
  assert.equal((await db.query('select status from purchase_email_jobs')).rows[0].status,'review');
});
test('Queue and credential state cannot be read or modified by ordinary clients',async()=>{
  const permissions=(await db.query(`select has_table_privilege('authenticated','purchase_email_jobs','SELECT') read_jobs,
    has_table_privilege('authenticated','purchase_first_access','UPDATE') update_access,
    has_function_privilege('authenticated','enqueue_purchase_email(uuid)','EXECUTE') enqueue,
    has_function_privilege('anon','claim_purchase_email(uuid)','EXECUTE') claim`)).rows[0];
  assert.deepEqual(permissions,{read_jobs:false,update_access:false,enqueue:false,claim:false});
});
test('First-access endpoint rejects an invalid session',async()=>{
  const rt=runtime();rt.evaluate('purchase-access/index.ts');
  assert.equal((await rt.handler(new Request('https://offline.invalid',{headers:{authorization:'Bearer invalid'}}))).status,401);
});
test('Only the authenticated buyer can read and complete their pending password change',async()=>{
  await enqueue();const rt=runtime();await rt.send(await claim());rt.evaluate('purchase-access/index.ts');
  const get=await rt.handler(new Request('https://offline.invalid',{headers:{authorization:'Bearer valid'}}));assert.equal((await get.json()).required,true);
  const request=password=>new Request('https://offline.invalid',{method:'POST',headers:{authorization:'Bearer valid','content-type':'application/json'},body:JSON.stringify({password})});
  assert.equal((await rt.handler(request('weak'))).status,400);
  assert.equal((await rt.handler(request(rt.authChanges[0].password))).status,400);
  const result=await rt.handler(request('MinhaNovaSenha!2026'));assert.equal(result.status,200);
  assert.equal((await db.query('select required from purchase_first_access')).rows[0].required,false);
});
test('Another user has no access to the buyer pending first-access action',async()=>{
  await enqueue();const owner=runtime();await owner.send(await claim());const rt=runtime({actor:OTHER});rt.evaluate('purchase-access/index.ts');
  const result=await rt.handler(new Request('https://offline.invalid',{headers:{authorization:'Bearer valid'}}));assert.equal((await result.json()).required,false);
});
test('Collaborator must choose own password on first login; provisional cannot be reused',async()=>{
  await db.query('insert into collaborator_email_jobs(user_id,registration_id,password_required) values($1,$2,true)',[USER,id(99)]);
  const rt=runtime();rt.evaluate('purchase-access/index.ts');
  const get=()=>new Request('https://offline.invalid',{headers:{authorization:'Bearer valid'}});
  assert.equal((await (await rt.handler(get())).json()).required,true);
  const temp=await rt.context.collaboratorPassword(rt.config.credentialKey,id(99));
  const post=password=>new Request('https://offline.invalid',{method:'POST',headers:{authorization:'Bearer valid','Content-Type':'application/json'},body:JSON.stringify({password})});
  assert.equal((await rt.handler(post(temp))).status,400);
  assert.equal((await rt.handler(post('SenhaPessoalNova!2026'))).status,200);
  assert.equal((await db.query('select password_required from collaborator_email_jobs')).rows[0].password_required,false);
  assert.equal((await (await rt.handler(get())).json()).required,false);
  assert.equal((await db.query('select count(*)::int n from purchase_first_access')).rows[0].n,0);
});
test('Existing Auth-first student deletion remains possible and preserves financial history',async()=>{
  await enqueue();await db.query('delete from auth.users where id=$1',[USER]);
  assert.equal((await db.query('select count(*)::int n from purchase_email_jobs')).rows[0].n,0);
  assert.equal((await db.query('select count(*)::int n from purchase_first_access')).rows[0].n,0);
  assert.equal((await db.query('select count(*)::int n from cobrancas')).rows[0].n,1);
  assert.equal((await db.query('select count(*)::int n from users where id=$1',[USER])).rows[0].n,1);
});

async function pendingInvoice(){
  await db.query("insert into cobrancas values($1,$2,'aluno',null,null)",[id(20),USER]);
  return (await db.query('select * from invoice_email_jobs where invoice_id=$1',[id(20)])).rows[0];
}
const workerRequest=()=>new Request('https://offline.invalid',{method:'POST',headers:{'x-worker-secret':'worker-test-secret'},body:'{}'});
test('Invoice insert atomically queues billing mail with canonical Auth recipient',async()=>{
  await db.query("update cobrancas set status_cobranca='PENDING' where id=$1",[BILL]);
  await db.query("update users set email='attacker@example.invalid' where id=$1",[USER]);
  const job=await pendingInvoice();assert.equal(job.recipient,'buyer@example.invalid');assert(job.access_nonce);
  assert.equal((await db.query('select count(*)::int n from invoice_email_jobs')).rows[0].n,1);
});
test('Existing student invoice does not issue checkout capability or rotate password',async()=>{
  await db.query("update auth.users set created_at='2025-01-01' where id=$1",[USER]);
  const job=await pendingInvoice();assert.equal(job.access_nonce,null);
  const rt=runtime();const mail=await rt.context.invoiceEmail(job,rt.config.credentialKey);
  assert(!mail.text.includes('&access='));assert.match(mail.text,/senha atual/);assert.equal(rt.authChanges.length,0);
});
test('Paid history prevents a new-account checkout capability on renewal',async()=>{
  assert.equal((await pendingInvoice()).access_nonce,null);
});
test('Disabled launch does not queue notices or backfill existing invoices',async()=>{
  await db.exec('update purchase_email_settings set enabled=false');
  assert.equal(await pendingInvoice(),undefined);
  await db.exec('update purchase_email_settings set enabled=true');
  assert.equal((await db.query('select count(*)::int n from invoice_email_jobs')).rows[0].n,0);
});
test('Billing mail is escaped and repeated sends have identical payload/idempotency key',async()=>{
  await db.query("update cobrancas set status_cobranca='PENDING' where id=$1",[BILL]);
  const job=await pendingInvoice(),rt=runtime();
  await rt.context.sendInvoiceEmail(job,rt.config,rt.context.fetch);await rt.context.sendInvoiceEmail(job,rt.config,rt.context.fetch);
  assert.equal(rt.requests[0].body,rt.requests[1].body);
  assert.equal(rt.requests[0].headers['Idempotency-Key'],rt.requests[1].headers['Idempotency-Key']);
  const body=JSON.parse(rt.requests[0].body);assert.match(body.text,/access=[a-f0-9]{64}/);assert(!body.html.includes('<script>'));assert(!rt.authChanges.length);
});
test('Billing worker requires scoped secret and consumes an invoice only once',async()=>{
  await pendingInvoice();const rt=runtime();rt.evaluate('invoice-email-worker/index.ts');
  assert.equal((await rt.handler(new Request('https://offline.invalid',{method:'POST'}))).status,401);
  assert.equal((await (await rt.handler(workerRequest())).json()).sent,1);
  assert.equal((await (await rt.handler(workerRequest())).json()).sent,0);assert.equal(rt.requests.length,1);
});
test('Already paid invoice is cancelled before a stale billing notice is dispatched',async()=>{
  const job=await pendingInvoice();await db.query("update cobrancas set status_cobranca='CONFIRMED' where id=$1",[job.invoice_id]);
  const rt=runtime();rt.evaluate('invoice-email-worker/index.ts');await rt.handler(workerRequest());
  assert.equal(rt.requests.length,0);assert.equal((await db.query('select status from invoice_email_jobs')).rows[0].status,'cancelled');
});
test('Billing provider timeout retries without charging or resetting credentials',async()=>{
  await pendingInvoice();const rt=runtime({timeout:true});rt.evaluate('invoice-email-worker/index.ts');
  assert.equal((await (await rt.handler(workerRequest())).json()).failed,1);
  assert.equal((await db.query('select status from invoice_email_jobs')).rows[0].status,'pending');assert(!rt.authChanges.length);
});
test('Checkout token is bound to the invoice and cannot access a different account',async()=>{
  await db.query("update cobrancas set status_cobranca='PENDING' where id=$1",[BILL]);
  const job=await pendingInvoice(),rt=runtime();rt.evaluate('enrollment-access/index.ts');
  const token=await rt.context.invoiceAccessToken(rt.config.credentialKey,job);
  const request=(access,invoice=job.invoice_id)=>new Request('https://offline.invalid',{method:'POST',body:JSON.stringify({access,invoice_id:invoice})});
  assert.equal((await rt.handler(request('a'.repeat(64)))).status,403);
  assert.equal((await rt.handler(request(token,id(99)))).status,403);
  const valid=await rt.handler(request(token));assert.equal(valid.status,200);assert.equal((await valid.json()).refresh_token,'test-refresh');
  await db.query("update cobrancas set status_cobranca='CONFIRMED' where id=$1",[job.invoice_id]);
  assert.equal((await rt.handler(request(token))).status,403);
});
test('Expired checkout token is rejected without creating a session',async()=>{
  await db.query("update cobrancas set status_cobranca='PENDING' where id=$1",[BILL]);
  const job=await pendingInvoice(),rt=runtime();rt.evaluate('enrollment-access/index.ts');
  const token=await rt.context.invoiceAccessToken(rt.config.credentialKey,job);
  await db.exec("update invoice_email_jobs set expires_at=now()-interval '1 minute'");
  const result=await rt.handler(new Request('https://offline.invalid',{method:'POST',body:JSON.stringify({access:token,invoice_id:job.invoice_id})}));assert.equal(result.status,403);
});
test('Invoice queue and claim function are unavailable to ordinary clients',async()=>{
  const perms=(await db.query("select has_table_privilege('anon','invoice_email_jobs','SELECT') read,has_function_privilege('authenticated','claim_invoice_email()','EXECUTE') claim")).rows[0];
  assert.deepEqual(perms,{read:false,claim:false});
});

test('New student journey: billing notice, checkout access, paid welcome and personal password',async()=>{
  await db.query("update cobrancas set status_cobranca='PENDING' where id=$1",[BILL]);
  const job=await pendingInvoice(),rt=runtime();
  rt.evaluate('invoice-email-worker/index.ts');
  assert.equal((await (await rt.handler(workerRequest())).json()).sent,1);
  assert.equal(rt.authChanges.length,0);
  const checkoutToken=await rt.context.invoiceAccessToken(rt.config.credentialKey,job);
  rt.evaluate('enrollment-access/index.ts');
  assert.equal((await rt.handler(new Request('https://offline.invalid',{method:'POST',body:JSON.stringify({invoice_id:job.invoice_id,access:checkoutToken})}))).status,200);
  await db.query("update cobrancas set status_cobranca='CONFIRMED',id_cobranca_asaas='pay_mock_confirmed' where id=$1",[job.invoice_id]);
  await db.query('select enqueue_purchase_email($1)',[job.invoice_id]);
  rt.evaluate('purchase-email-worker/index.ts');
  assert.equal((await (await rt.handler(workerRequest())).json()).sent,1);
  assert.equal(rt.requests.length,2);assert.equal(rt.authChanges.length,1);
  assert.match(JSON.parse(rt.requests[1].body).text,/Senha provisória:/);
  rt.evaluate('purchase-access/index.ts');
  const response=await rt.handler(new Request('https://offline.invalid',{method:'POST',headers:{authorization:'Bearer valid'},body:JSON.stringify({password:'MinhaSenhaPessoal!2026'})}));
  assert.equal(response.status,200);assert.equal((await db.query('select required from purchase_first_access')).rows[0].required,false);
});

test('Franchise approved welcome includes Asaas instructions and preserves an existing password',async()=>{
  await db.query("update users set role='franquia' where id=$1",[USER]);
  await db.query("update auth.users set created_at='2025-01-01' where id=$1",[USER]);
  await db.query("update cobrancas set tipo_cobranca='franquia' where id=$1",[BILL]);
  assert(await enqueue());const rt=runtime();rt.evaluate('purchase-email-worker/index.ts');
  assert.equal((await (await rt.handler(workerRequest())).json()).sent,1);
  const mail=JSON.parse(rt.requests[0].body);
  assert.match(mail.text,/franqueado.stepout.com.br/);assert.match(mail.text,/envie seus documentos/);assert.match(mail.text,/senha atual/);
  assert.equal(rt.authChanges.length,0);
});

test('Anonymous and unrelated authenticated inserts cannot send another student an invoice email',async()=>{
  await db.query('select set_config($1,$2,false)',['request.jwt.claims',JSON.stringify({role:'anon'})]);
  assert.equal(await pendingInvoice(),undefined);
  await db.query('select set_config($1,$2,false)',['request.jwt.claims',JSON.stringify({role:'authenticated',sub:OTHER})]);
  await db.query("insert into cobrancas(id,user_id,tipo_cobranca) values($1,$2,'aluno')",[id(21),USER]);
  assert.equal((await db.query('select count(*)::int n from invoice_email_jobs')).rows[0].n,0);
});

test('Franchise owner may send billing mail only for a student in the same franchise',async()=>{
  await db.query('select set_config($1,$2,false)',['request.jwt.claims',JSON.stringify({role:'authenticated',sub:OTHER})]);
  await db.query('insert into franquias values($1,$2)',[id(30),OTHER]);
  await db.query('update users set id_franquia=$1 where id=$2',[id(30),USER]);
  await db.query("insert into cobrancas(id,user_id,tipo_cobranca,if_franquia) values($1,$2,'aluno',$3)",[id(21),USER,id(31)]);
  assert.equal((await db.query('select count(*)::int n from invoice_email_jobs')).rows[0].n,0);
  await db.query("insert into cobrancas(id,user_id,tipo_cobranca,if_franquia) values($1,$2,'aluno',$3)",[id(22),USER,id(30)]);
  assert.equal((await db.query('select count(*)::int n from invoice_email_jobs')).rows[0].n,1);
});
