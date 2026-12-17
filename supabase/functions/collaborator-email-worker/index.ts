import { adminClient } from '../_shared/payments.ts';
import { collaboratorEmailConfig, validCollaboratorEmailConfig, deliverCollaboratorEmail } from '../_shared/collaborator-email.ts';

Deno.serve(async req=>{
  if(req.method!=='POST')return new Response('method not allowed',{status:405});
  const secret=Deno.env.get('PURCHASE_MAIL_WORKER_SECRET');
  if(!secret || req.headers.get('x-worker-secret')!==secret)return new Response('unauthorized',{status:401});
  const config=collaboratorEmailConfig();
  if(!validCollaboratorEmailConfig(config))return new Response('email configuration incomplete',{status:503});
  const admin=adminClient();let sent=0,pending=0;
  for(let i=0;i<10;i++){
    const claim=await admin.rpc('claim_collaborator_email',{});
    if(claim.error)return new Response('queue unavailable',{status:503});
    const job=claim.data?.[0];if(!job)break;
    const status=await deliverCollaboratorEmail(admin,job,config);
    if(status==='sent')sent++;else pending++;
  }
  return Response.json({sent,pending});
});
