import { provisionalPassword, escapeHtml, stepoutLayout } from './purchase-email.ts';

// Retry-stable server-only derivation. No credential is stored or returned.
export function collaboratorPassword(key, registrationId) {
  return provisionalPassword(key, 'collaborator-access-v1', registrationId);
}
export function collaboratorEmail(job, password) {
  const url='https://franqueado.stepout.com.br';
  const text=`Olá, ${job.recipient_name}!\n\nSeu acesso à equipe da franquia foi criado.\nE-mail: ${job.recipient}\nSenha provisória: ${password}\nAcesse: ${url}\n\nNo primeiro acesso, crie sua própria senha.\nVocê terá acesso às áreas operacionais. Financeiro, faturamento e cobranças são restritos.\n\nEquipe Step Out`;
  const html=stepoutLayout('Seu acesso à equipe está pronto',`
    <p>Olá, ${escapeHtml(job.recipient_name)}!</p>
    <p>Você recebeu um acesso individual para a equipe da sua franquia.</p>
    <div style="background:#edf4f3;padding:20px;border-radius:12px">
    <p><strong>E-mail de acesso:</strong><br>${escapeHtml(job.recipient)}</p>
    <p><strong>Senha provisória:</strong><br><code style="font-size:17px;word-break:break-all">${escapeHtml(password)}</code></p></div>
    <p>No primeiro acesso, o sistema solicitará que você crie sua própria senha.</p>
    <p><a class="action" href="${url}" style="display:inline-block;background:#0c5854;color:#fff;text-decoration:none;font-weight:bold;padding:15px 24px;border-radius:10px">Acessar Portal do Franqueado</a></p>
    <p>Você poderá acessar as áreas operacionais da franquia. Financeiro, faturamento e cobranças são restritos.</p>`, 'franquia');
  return {to:[job.recipient],subject:'Seu acesso à equipe | Step Out',text,html};
}
export function collaboratorEmailConfig() {
  return {apiKey:Deno.env.get('RESEND_API_KEY'),from:Deno.env.get('PURCHASE_EMAIL_FROM'),credentialKey:Deno.env.get('PURCHASE_CREDENTIAL_KEY')};
}
export function validCollaboratorEmailConfig(config) {
  return !!(config.apiKey && config.from && config.credentialKey?.length>=43);
}
export async function deliverCollaboratorEmail(admin, job, config, fetcher=fetch) {
  const save=async data=>{
    const result=await admin.from('collaborator_email_jobs').update({...data,lease_until:null})
      .eq('registration_id',job.registration_id).eq('lease_id',job.lease_id);
    if(result.error)throw new Error('delivery_state_failed');
  };
  try {
    if(!validCollaboratorEmailConfig(config))throw new Error('email_configuration_missing');
    const auth=await admin.auth.admin.getUserById(job.user_id);
    const profile=await admin.from('users').select('deleted_at').eq('id',job.user_id).maybeSingle();
    const current=await admin.from('collaborator_email_jobs').select('password_required').eq('registration_id',job.registration_id).maybeSingle();
    if(auth.error || profile.error || current.error)throw new Error('recipient_lookup_failed');
    const user=auth.data?.user;
    if(!user || user.email!==job.recipient || !profile.data || profile.data.deleted_at ||
      user.app_metadata?.stepout_collaborator_id!==job.registration_id ||
      user.app_metadata?.stepout_collaborator_email_version!==1)throw new Error('recipient_review_required');
    if(current.data?.password_required!==true){await save({status:'cancelled',error_code:'password_already_changed'});return 'cancelled';}
    const password=await collaboratorPassword(config.credentialKey,job.registration_id);
    const response=await fetcher('https://api.resend.com/emails',{
      method:'POST',headers:{Authorization:`Bearer ${config.apiKey}`,'Content-Type':'application/json',
        'Idempotency-Key':`stepout-collaborator-v1/${job.registration_id}`},
      body:JSON.stringify({from:config.from,...collaboratorEmail(job,password)}),signal:AbortSignal.timeout(20000),
    });
    if(!response.ok)throw new Error(response.status===409?'email_idempotency_conflict':`resend_http_${response.status}`);
    const result=await response.json();if(!result.id)throw new Error('resend_response_invalid');
    await save({status:'sent',sent_at:new Date().toISOString(),resend_id:result.id,error_code:null});
    return 'sent';
  } catch(error) {
    // Only safe codes are retained, never provider bodies, credentials or PII.
    const code=String(error.message||'').match(/^(email_configuration_missing|recipient_lookup_failed|recipient_review_required|email_idempotency_conflict|resend_http_\d+|resend_response_invalid|delivery_state_failed)$/)?.[0]||'delivery_transient';
    await save({status:['recipient_review_required','email_idempotency_conflict'].includes(code)?'review':'pending',error_code:code,
      next_attempt_at:new Date(Date.now()+Math.min(3600,60*2**Math.min(job.attempts,6))*1000).toISOString()});
    return 'pending';
  }
}
