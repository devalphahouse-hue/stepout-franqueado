import { adminClient } from '../_shared/payments.ts';
Deno.serve(async req => {
 const origin=req.headers.get('origin')||'';
 const allowed=origin==='https://franqueado.stepout.com.br'||/^http:\/\/(localhost|127\.0\.0\.1)(:\d+)?$/.test(origin);
 const headers={'Content-Type':'application/json','Cache-Control':'no-store',Vary:'Origin',...(allowed?{'Access-Control-Allow-Origin':origin}:{}),'Access-Control-Allow-Headers':'authorization,apikey,content-type,x-client-info'};
 const reply=(body,status=200)=>Response.json(body,{status,headers});
 if(req.method==='OPTIONS')return new Response(null,{status:204,headers:{...headers,'Access-Control-Allow-Methods':'POST,OPTIONS'}});
 if(req.method!=='POST')return reply({error:'method_not_allowed'},405);
 const admin=adminClient();
 const auth=await admin.auth.getUser((req.headers.get('authorization')||'').replace(/^Bearer\s+/i,''));
 if(auth.error||!auth.data?.user)return reply({error:'unauthorized'},401);
 let body;try{body=await req.json();}catch{return reply({error:'invalid_body'},400);}
 if(!/^[0-9a-f-]{36}$/i.test(body.invoice_id||''))return reply({error:'invalid_invoice'},400);
 const actor=await admin.from('users').select('role,deleted_at').eq('id',auth.data.user.id).maybeSingle();
 if(actor.error)return reply({error:'lookup_failed'},503);
 if(!actor.data||actor.data.deleted_at)return reply({error:'forbidden'},403);
 const bill=await admin.from('cobrancas').select('user_id,if_franquia').eq('id',body.invoice_id).maybeSingle();
 if(bill.error)return reply({error:'lookup_failed'},503);
 if(!bill.data)return reply({error:'not_found'},404);
 if(actor.data.role!=='admin'&&bill.data.user_id!==auth.data.user.id){
  const owner=await admin.from('franquias').select('id').eq('id',bill.data.if_franquia).eq('user_responsavel',auth.data.user.id).maybeSingle();
  if(owner.error)return reply({error:'lookup_failed'},503);
  if(!owner.data)return reply({error:'forbidden'},403);
 }
 const job=await admin.from('invoice_email_jobs').select('status,recipient').eq('invoice_id',body.invoice_id).maybeSingle();
 if(job.error)return reply({error:'lookup_failed'},503);
 return reply({status:job.data?.status||'not_queued',recipient:job.data?.recipient||null});
});
