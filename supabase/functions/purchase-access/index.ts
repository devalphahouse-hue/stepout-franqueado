import { adminClient } from '../_shared/payments.ts';
import { collaboratorPassword } from '../_shared/collaborator-email.ts';
import { provisionalPassword } from '../_shared/purchase-email.ts';

const origins=new Set(['https://franqueado.stepout.com.br','https://aluno.stepout.com.br']);
function headers(req) {
  const origin=req.headers.get('origin') || '';
  const local=/^https?:\/\/(localhost|127\.0\.0\.1)(:\d+)?$/.test(origin);
  return {'Content-Type':'application/json','Cache-Control':'no-store',Vary:'Origin',
    ...(origins.has(origin)||local?{'Access-Control-Allow-Origin':origin}:{}),
    'Access-Control-Allow-Headers':'authorization,apikey,content-type,x-client-info',
    'Access-Control-Allow-Methods':'GET,POST,OPTIONS'};
}
Deno.serve(async req=>{
  const cors=headers(req);
  if(req.method==='OPTIONS') return new Response(null,{status:204,headers:cors});
  const reply=(body,status=200)=>new Response(JSON.stringify(body),{status,headers:cors});
  if(!['GET','POST'].includes(req.method))return reply({error:'Método inválido.'},405);
  const token=req.headers.get('authorization')?.replace(/^Bearer\s+/i,'');
  if(!token)return reply({error:'Entre novamente.'},401);
  const admin=adminClient();
  const auth=await admin.auth.getUser(token);
  if(auth.error || !auth.data?.user)return reply({error:'Entre novamente.'},401);
  const user=auth.data.user;
  const buyer=await admin.from('users').select('deleted_at').eq('id',user.id).maybeSingle();
  if(buyer.error)return reply({error:'Não foi possível verificar seu acesso.'},503);
  if(!buyer.data || buyer.data.deleted_at)return reply({error:'Conta indisponível.'},403);
  const collaborator=await admin.from('collaborator_email_jobs').select('registration_id,password_required').eq('user_id',user.id).maybeSingle();
  if(collaborator.error)return reply({error:'Não foi possível verificar seu acesso.'},503);
  const access=collaborator.data ? {data:{required:collaborator.data.password_required,password_initialized:true},error:null} : await admin.from('purchase_first_access').select('*').eq('user_id',user.id).maybeSingle();
  if(access.error)return reply({error:'Não foi possível verificar seu acesso.'},503);
  if(req.method==='GET')return reply({required:access.data?.required===true,ready:access.data?.password_initialized===true});
  if(!access.data?.required)return reply({error:'Não há troca de senha provisória pendente.'},409);
  if(!access.data.password_initialized)return reply({error:'Seu acesso está sendo preparado. Tente novamente em instantes.'},409);
  let body;
  try{body=await req.json();}catch{return reply({error:'Dados inválidos.'},400);}
  const password=typeof body.password==='string'?body.password:'';
  if(password.length<8 || password.length>128 || !/[A-Z]/.test(password) || !/[a-z]/.test(password) || !/\d/.test(password) || !/[^a-zA-Z0-9\s]/.test(password))
    return reply({error:'Use de 8 a 128 caracteres, com maiúscula, minúscula, número e símbolo.'},400);
  // Reject reusing the provisional credential without storing either password.
  let temporary;
  if(collaborator.data) {
    temporary=await collaboratorPassword(Deno.env.get('PURCHASE_CREDENTIAL_KEY'),collaborator.data.registration_id);
  } else {
    const job=await admin.from('purchase_email_jobs').select('credential_nonce').eq('invoice_id',access.data.invoice_id).maybeSingle();
    if(job.error || !job.data?.credential_nonce)return reply({error:'Não foi possível concluir a troca.'},503);
    temporary=await provisionalPassword(Deno.env.get('PURCHASE_CREDENTIAL_KEY'),job.data.credential_nonce,user.id);
  }
  if(password===temporary)return reply({error:'Escolha uma senha diferente da senha provisória.'},400);
  const changed=await admin.auth.admin.updateUserById(user.id,{password});
  if(changed.error)return reply({error:'Não foi possível alterar sua senha. Tente novamente.'},503);
  const saved=collaborator.data
    ? await admin.from('collaborator_email_jobs').update({password_required:false,changed_at:new Date().toISOString()}).eq('user_id',user.id)
    : await admin.from('purchase_first_access').update({required:false,changed_at:new Date().toISOString()}).eq('user_id',user.id);
  if(saved.error)return reply({error:'Sua senha foi alterada, mas é necessário confirmar novamente para liberar o acesso.'},503);
  return reply({success:true});
});
