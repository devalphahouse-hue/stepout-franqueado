const {test}=require('node:test');
const assert=require('node:assert/strict');
const fs=require('node:fs');
const path=require('node:path');
const vm=require('node:vm');
const {webcrypto}=require('node:crypto');
const config={apiKey:'re_test',from:'Step Out <test@example.invalid>',credentialKey:'server-only-test-key-'.repeat(4)};
const job={registration_id:'00000000-0000-0000-0000-000000000001',user_id:'00000000-0000-0000-0000-000000000002',
  recipient:'team@example.invalid',recipient_name:'Ana <script>',lease_id:'lease-1',attempts:1};
function runtime(options={}){
  const requests=[],updates=[];let createdUser,handler;
  const jobs=new Map();if(!options.legacy)jobs.set(job.registration_id,{...job,status:'pending',password_required:!options.changed});
  const user={id:job.user_id,email:options.changedRecipient?'other@example.invalid':job.recipient,
    app_metadata:{stepout_collaborator_id:job.registration_id,stepout_collaborator_email_version:1}};
  const client={
    auth:{getUser:async()=>({data:{user:{id:'owner'}}}),admin:{
      getUserById:async()=>({data:{user},error:null}),
      createUser:async data=>{createdUser=data;return {data:{user},error:null};},
      updateUserById:async()=>{throw Error('Email retries must never change passwords');},
    }},
    rpc:async(name)=>{
      if(name==='prepare_franchise_collaborator')return {data:{...job,id:job.registration_id,email:job.recipient,action:options.existing?'existing':'create'}};
      if(name==='finish_franchise_collaborator')return {data:{success:true}};
      if(name==='claim_collaborator_email'){
        const row=jobs.get(job.registration_id);return {data:row?.status==='pending'?[{...job}]:[],error:null};
      }
      throw Error('Unexpected RPC '+name);
    },
    from(table){let data;
      const query={select(){return query},update(v){data=v;return query},eq(){return query},
        async maybeSingle(){
          if(table==='users')return {data:{deleted_at:null}};
          return {data:jobs.get(job.registration_id)||null,error:null};
        },then(resolve,reject){
          if(data){updates.push({table,...data});Object.assign(jobs.get(job.registration_id)||{},data);}
          return Promise.resolve({error:null}).then(resolve,reject);
        }};return query;
    },
  };
  const context=vm.createContext({crypto:webcrypto,TextEncoder,Uint8Array,Request,Response,AbortSignal,Date,
    fetch:async(url,request)=>{
      requests.push({url,...request});
      if(options.timeout)throw Error('network timeout');
      return new Response(JSON.stringify({id:'mail-test'}),{status:options.status||200,headers:{'Content-Type':'application/json'}});
    },
    createClient:()=>client,Deno:{env:{get:name=>({RESEND_API_KEY:config.apiKey,PURCHASE_EMAIL_FROM:config.from,
      PURCHASE_CREDENTIAL_KEY:config.credentialKey})[name]},serve:fn=>handler=fn},
  });
  function evaluate(file){vm.runInContext(fs.readFileSync(path.join(__dirname,'../functions',file),'utf8').replace(/^import .*;\r?\n/gm,'').replace(/^export /gm,''),context,{filename:file});}
  evaluate('_shared/purchase-email.ts');evaluate('_shared/collaborator-email.ts');
  return {context,client,requests,updates,evaluate,jobs,get handler(){return handler},get createdUser(){return createdUser}};
}
test('Credential is server-derived, stable for retries and unique per registration',async()=>{
  const r=runtime();const a=await r.context.collaboratorPassword(config.credentialKey,job.registration_id);
  assert.equal(a,await r.context.collaboratorPassword(config.credentialKey,job.registration_id));
  assert.notEqual(a,await r.context.collaboratorPassword(config.credentialKey,'other'));
  assert(a.length>=12&&a.length<=72);assert(/[a-z]/.test(a)&&/[A-Z]/.test(a)&&/\d/.test(a)&&/[^a-zA-Z0-9]/.test(a));
});
test('Branded mail includes login, temporary password, portal and first-login instructions; escapes HTML',async()=>{
  const r=runtime();const email=r.context.collaboratorEmail(job,'So!9Test');
  assert.equal(email.to[0],job.recipient);assert(email.html.includes('&lt;script&gt;'));
  assert(!email.html.includes('Ana <script>'));assert(email.text.includes('So!9Test'));
  assert(email.html.includes('franqueado.stepout.com.br'));assert(email.html.includes('@media'));
  assert(email.text.includes('primeiro acesso'));assert(!email.text.includes('pagamento'));
});
test('Sends automatically through Resend with idempotency and stores only safe delivery state',async()=>{
  const r=runtime();assert.equal(await r.context.deliverCollaboratorEmail(r.client,job,config),'sent');
  const request=r.requests[0];assert.equal(request.url,'https://api.resend.com/emails');
  assert.equal(request.headers['Idempotency-Key'],'stepout-collaborator-v1/'+job.registration_id);
  assert.equal(r.updates[0].status,'sent');assert.equal(r.updates[0].resend_id,'mail-test');
  assert(!JSON.stringify(r.updates).includes('Senha provisória'));assert(!JSON.stringify(r.updates).includes('So!9'));
});
for(const options of [{timeout:true},{status:429},{status:503}])test('Transient delivery failure stays queued: '+JSON.stringify(options),async()=>{
  const r=runtime(options);assert.equal(await r.context.deliverCollaboratorEmail(r.client,job,config),'pending');
  assert.equal(r.updates[0].status,'pending');assert(r.updates[0].next_attempt_at);
});
test('Recipient changes stop the send for review; never leak credentials to another address',async()=>{
  const r=runtime({changedRecipient:true});await r.context.deliverCollaboratorEmail(r.client,job,config);
  assert.equal(r.requests.length,0);assert.equal(r.updates[0].status,'review');
});
test('Already-changed password is not reset and old credentials are not sent',async()=>{
  const r=runtime({changed:true});assert.equal(await r.context.deliverCollaboratorEmail(r.client,job,config),'cancelled');
  assert.equal(r.requests.length,0);assert.equal(r.updates[0].status,'cancelled');
});
async function register(r,password){r.evaluate('create-franchise-collaborator/index.ts');const response=await r.handler(new Request('https://test.invalid',{method:'POST',headers:{Authorization:'Bearer test','Content-Type':'application/json'},body:JSON.stringify({nome:'Ana',email:job.recipient,franchise_id:job.registration_id,...(password?{password}:{})})}));return {status:response.status,body:await response.json()};}
test('Registration accepts only name/email and does not expose the generated credential',async()=>{
  const r=runtime();const result=await register(r);assert.equal(result.status,200);assert.equal(result.body.email_status,'sent');
  assert(r.createdUser.password);assert.equal(result.body.recipient,job.recipient);
  assert(!JSON.stringify(result.body).includes(r.createdUser.password));assert.equal(result.body.password,undefined);
});
test('Older client-supplied passwords are ignored; server retains control of provisioning',async()=>{
  const r=runtime();await register(r,'ClientChosenPassword!123');assert.notEqual(r.createdUser.password,'ClientChosenPassword!123');
});
test('Email failure is honestly reported as pending and retains automatic retry',async()=>{
  const r=runtime({timeout:true});const result=await register(r);assert.equal(result.body.success,true);
  assert.equal(result.body.email_status,'pending');assert.equal(result.body.password,undefined);
});
test('Legacy existing access keeps its password and is not sent a fake provisional one',async()=>{
  const r=runtime({legacy:true,existing:true});const result=await register(r);assert.equal(result.body.email_status,'existing');
  assert.equal(r.createdUser,undefined);assert.equal(r.requests.length,0);
});
