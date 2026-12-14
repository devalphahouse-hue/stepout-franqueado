import { adminClient } from '../_shared/payments.ts';
import { sendPurchaseEmail } from '../_shared/purchase-email.ts';

Deno.serve(async req => {
  if (req.method !== 'POST') return new Response('method not allowed', { status:405 });
  const secret = Deno.env.get('PURCHASE_MAIL_WORKER_SECRET');
  if (!secret || req.headers.get('x-worker-secret') !== secret) return new Response('unauthorized', { status:401 });
  const config = { apiKey:Deno.env.get('RESEND_API_KEY'), from:Deno.env.get('PURCHASE_EMAIL_FROM'), credentialKey:Deno.env.get('PURCHASE_CREDENTIAL_KEY') };
  if (!config.apiKey || !config.from || !config.credentialKey || config.credentialKey.length<43) return new Response('email configuration incomplete', { status:503 });
  let body;
  try { body=await req.json(); } catch { return new Response('invalid body', { status:400 }); }
  if (body.invoice_id && !/^[0-9a-f]{8}-[0-9a-f-]{27}$/i.test(body.invoice_id)) return new Response('invalid invoice', { status:400 });
  const admin=adminClient();
  let sent=0, failed=0;
  for(let index=0;index<(body.invoice_id?1:10);index++) {
    const claim=await admin.rpc('claim_purchase_email',{p_invoice:body.invoice_id || null});
    if(claim.error) return new Response('queue unavailable',{status:503});
    const job=claim.data?.[0];
    if(!job) break;
    try {
      const buyer=await admin.from('users').select('deleted_at').eq('id',job.user_id).maybeSingle();
      if(buyer.error) throw new Error('buyer_lookup_failed');
      const auth=await admin.auth.admin.getUserById(job.user_id);
      if(!buyer.data || buyer.data.deleted_at || auth.error || auth.data?.user?.email!==job.recipient) throw new Error('recipient_review_required');
      const payment=await admin.from('cobrancas').select('user_id,status_cobranca').eq('id',job.invoice_id).maybeSingle();
      if(payment.error) throw new Error('buyer_lookup_failed');
      if(payment.data?.user_id!==job.user_id || !['CONFIRMED','RECEIVED','RECEIVED_IN_CASH'].includes(payment.data?.status_cobranca)) throw new Error('purchase_state_changed');
      const resendId=await sendPurchaseEmail(admin,job,config);
      const saved=await admin.from('purchase_email_jobs').update({status:'sent',sent_at:new Date().toISOString(),resend_id:resendId,lease_until:null,error_code:null})
        .eq('invoice_id',job.invoice_id).eq('lease_id',job.lease_id);
      if(saved.error) throw new Error('delivery_state_failed');
      sent++;
    } catch(error) {
      // Error codes only: never log provider payloads, email bodies or passwords.
      const code=String(error.message || '').match(/^(credential_[a-z_]+|email_[a-z_]+|resend_http_\d+|resend_response_invalid|recipient_review_required|purchase_state_changed|buyer_lookup_failed|delivery_state_failed)$/)?.[0] || 'delivery_transient';
      const review=code.startsWith('credential_') || ['recipient_review_required','purchase_state_changed','email_idempotency_conflict'].includes(code);
      await admin.from('purchase_email_jobs').update({status:review?'review':'pending',error_code:code,lease_until:null,
        next_attempt_at:new Date(Date.now()+Math.min(3600,60*2**Math.min(job.attempts,6))*1000).toISOString()})
        .eq('invoice_id',job.invoice_id).eq('lease_id',job.lease_id);
      failed++;
    }
  }
  return Response.json({sent,failed});
});
