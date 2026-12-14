import { adminClient } from '../_shared/payments.ts';
import { sendInvoiceEmail } from '../_shared/invoice-email.ts';

Deno.serve(async req=>{
  if(req.method!=='POST')return new Response('method not allowed',{status:405});
  const secret=Deno.env.get('PURCHASE_MAIL_WORKER_SECRET');
  if(!secret || req.headers.get('x-worker-secret')!==secret)return new Response('unauthorized',{status:401});
  const config={apiKey:Deno.env.get('RESEND_API_KEY'),from:Deno.env.get('PURCHASE_EMAIL_FROM'),credentialKey:Deno.env.get('PURCHASE_CREDENTIAL_KEY')};
  if(!config.apiKey || !config.from || !config.credentialKey || config.credentialKey.length<43)return new Response('configuration incomplete',{status:503});
  const admin=adminClient();
  let sent=0,failed=0;
  for(let index=0;index<10;index++){
    const claim=await admin.rpc('claim_invoice_email');
    if(claim.error)return new Response('queue unavailable',{status:503});
    const job=claim.data?.[0];
    if(!job)break;
    const save=data=>admin.from('invoice_email_jobs').update(data).eq('invoice_id',job.invoice_id).eq('lease_id',job.lease_id);
    try{
      const bill=await admin.from('cobrancas').select('user_id,status_cobranca,tipo_cobranca').eq('id',job.invoice_id).maybeSingle();
      if(bill.error)throw new Error('lookup_failed');
      if(!bill.data || bill.data.user_id!==job.user_id || bill.data.tipo_cobranca!=='aluno' || ![null,'PENDING','AWAITING_RISK_ANALYSIS'].includes(bill.data.status_cobranca) || Date.parse(job.expires_at)<=Date.now()){
        const saved=await save({status:'cancelled',lease_until:null,error_code:'invoice_unavailable'});
        if(saved.error)throw new Error('state_failed');
        continue;
      }
      const buyer=await admin.from('users').select('deleted_at').eq('id',job.user_id).maybeSingle();
      const auth=await admin.auth.admin.getUserById(job.user_id);
      if(buyer.error || auth.error)throw new Error('lookup_failed');
      if(!buyer.data || buyer.data.deleted_at || auth.data?.user?.email!==job.recipient)throw new Error('recipient_review_required');
      const resendId=await sendInvoiceEmail(job,config);
      const saved=await save({status:'sent',sent_at:new Date().toISOString(),resend_id:resendId,lease_until:null,error_code:null});
      if(saved.error)throw new Error('state_failed');
      sent++;
    }catch(error){
      const code=String(error.message||'').match(/^(credential_key_missing|email_[a-z_]+|resend_http_\d+|resend_response_invalid|recipient_review_required|lookup_failed|state_failed)$/)?.[0]||'delivery_transient';
      await save({status:['recipient_review_required','email_idempotency_conflict','credential_key_missing'].includes(code)?'review':'pending',error_code:code,lease_until:null,next_attempt_at:new Date(Date.now()+Math.min(3600,60*2**Math.min(job.attempts,6))*1000).toISOString()});
      failed++;
    }
  }
  return Response.json({sent,failed});
});
