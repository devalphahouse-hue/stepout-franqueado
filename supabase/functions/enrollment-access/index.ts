import { adminClient } from '../_shared/payments.ts';
import { invoiceAccessToken } from '../_shared/invoice-email.ts';

Deno.serve(async req=>{
  const origin=req.headers.get('origin')||'';
  const allowed=origin==='https://aluno.stepout.com.br'||/^https?:\/\/(localhost|127\.0\.0\.1)(:\d+)?$/.test(origin);
  const headers={'Content-Type':'application/json','Cache-Control':'no-store',Vary:'Origin',...(allowed?{'Access-Control-Allow-Origin':origin}:{}),'Access-Control-Allow-Headers':'authorization,apikey,content-type,x-client-info','Access-Control-Allow-Methods':'POST,OPTIONS'};
  const reply=(body,status=200)=>new Response(JSON.stringify(body),{status,headers});
  if(req.method==='OPTIONS')return new Response(null,{status:204,headers});
  if(req.method!=='POST')return reply({error:'Método inválido.'},405);
  let body;
  try{body=await req.json();}catch{return reply({error:'Link inválido.'},400);}
  if(!/^[0-9a-f-]{36}$/i.test(body.invoice_id||'')|| !/^[0-9a-f]{64}$/.test(body.access||''))return reply({error:'Link inválido.'},400);
  const admin=adminClient();
  const settings=await admin.from('purchase_email_settings').select('enabled,new_accounts_after').eq('id',true).maybeSingle();
  if(settings.error || !settings.data?.enabled)return reply({error:'Acesso temporariamente indisponível.'},503);
  const result=await admin.from('invoice_email_jobs').select('*').eq('invoice_id',body.invoice_id).maybeSingle();
  if(result.error)return reply({error:'Não foi possível verificar o link.'},503);
  const job=result.data;
  const invalid=()=>reply({error:'Link indisponível ou expirado. Solicite uma nova cobrança à sua franquia.'},403);
  if(!job?.access_nonce || job.status==='cancelled' || Date.parse(job.expires_at)<=Date.now())return invalid();
  const expected=await invoiceAccessToken(Deno.env.get('PURCHASE_CREDENTIAL_KEY'),job);
  let difference=0;
  for(let i=0;i<64;i++)difference|=expected.charCodeAt(i)^body.access.charCodeAt(i);
  if(difference)return invalid();
  const buyer=await admin.from('users').select('deleted_at,role').eq('id',job.user_id).maybeSingle();
  const auth=await admin.auth.admin.getUserById(job.user_id);
  const bill=await admin.from('cobrancas').select('user_id,status_cobranca').eq('id',job.invoice_id).maybeSingle();
  const paid=await admin.from('cobrancas').select('id').eq('user_id',job.user_id).in('status_cobranca',['CONFIRMED','RECEIVED','RECEIVED_IN_CASH']).limit(1);
  if(buyer.error||auth.error||bill.error||paid.error)return reply({error:'Não foi possível verificar o link.'},503);
  if(!buyer.data || buyer.data.deleted_at || buyer.data.role!=='aluno' || auth.data?.user?.email!==job.recipient || Date.parse(auth.data.user.created_at)<Date.parse(settings.data.new_accounts_after) || bill.data?.user_id!==job.user_id || ![null,'PENDING','AWAITING_RISK_ANALYSIS'].includes(bill.data.status_cobranca) || paid.data?.length)return invalid();
  // Admin-generated OTP is consumed server-side; nothing is sent through SMTP.
  const link=await admin.auth.admin.generateLink({type:'magiclink',email:job.recipient});
  if(link.error || !link.data?.properties?.hashed_token)return reply({error:'Não foi possível abrir sua cobrança.'},503);
  const verified=await admin.auth.verifyOtp({token_hash:link.data.properties.hashed_token,type:'magiclink'});
  const session=verified.data?.session;
  if(verified.error || !session || verified.data?.user?.id!==job.user_id)return reply({error:'Não foi possível abrir sua cobrança.'},503);
  return reply({access_token:session.access_token,refresh_token:session.refresh_token});
});
