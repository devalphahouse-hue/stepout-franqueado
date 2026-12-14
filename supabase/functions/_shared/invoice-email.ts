import { escapeHtml, PURCHASE_LINKS, stepoutLayout } from './purchase-email.ts';

// A checkout token is bound to one new account/invoice and its stored expiry.
// No password or raw session is kept in the database or in the email queue.
export async function invoiceAccessToken(key, job) {
  if (!key || key.length < 43) throw new Error('credential_key_missing');
  const encoder = new TextEncoder();
  const secret = await crypto.subtle.importKey('raw', encoder.encode(key), { name:'HMAC', hash:'SHA-256' }, false, ['sign']);
  const signature = await crypto.subtle.sign('HMAC', secret, encoder.encode(`stepout-checkout-v1:${job.invoice_id}:${job.user_id}:${job.access_nonce}`));
  return Array.from(new Uint8Array(signature), byte=>byte.toString(16).padStart(2,'0')).join('');
}

export async function invoiceEmail(job, key) {
  const url = new URL('/cobranca', PURCHASE_LINKS.student);
  url.searchParams.set('idcobranca',job.invoice_id);
  if (job.access_nonce) url.searchParams.set('access',await invoiceAccessToken(key,job));
  const text = `Olá, ${job.recipient_name || 'aluno(a)'}!\n\nSua cobrança Step Out está disponível. Confira o plano, os valores e as formas de pagamento no link:\n${url}\n\nAbra pelo computador. Este link é pessoal; não o compartilhe. Após a confirmação do pagamento enviaremos as orientações de acesso. Se você já tem cadastro, use sua senha atual.\n\nEquipe Step Out`;
  const html = `<!doctype html><html lang="pt-BR"><body style="background:#f1f4f8;font-family:Arial,sans-serif;color:#243434"><div style="max-width:600px;margin:32px auto;background:white;border-radius:16px;padding:32px"><p style="color:#0d5654;font-size:22px;font-weight:bold">STEP OUT</p><h1 style="font-size:24px">Sua cobrança está disponível</h1><p>Olá, ${escapeHtml(job.recipient_name || 'aluno(a)')}!</p><p>Confira o plano, os valores e as formas de pagamento antes de confirmar.</p><p><a href="${escapeHtml(url.href)}" style="display:inline-block;background:#0d5654;color:white;padding:14px 22px;border-radius:10px;text-decoration:none">Ver cobrança e pagar</a></p><p>Abra pelo computador. Este link é pessoal; não o compartilhe. Após a confirmação do pagamento enviaremos as orientações de acesso.</p><p>Se você já tem cadastro, use sua senha atual.</p><p>Equipe Step Out</p></div></body></html>`;
  const responsiveHtml = stepoutLayout('Sua cobrança está disponível', html.match(/<h1[^>]*>.*?<\/h1>([\s\S]*)<p>Equipe Step Out/)[1], 'aluno');
  return {to:[job.recipient],subject:'Sua cobrança está disponível | Step Out',text,html:responsiveHtml};
}

export async function sendInvoiceEmail(job,config,fetcher=fetch) {
  if (!config.apiKey || !config.from) throw new Error('email_configuration_missing');
  const response=await fetcher('https://api.resend.com/emails',{
    method:'POST',headers:{Authorization:`Bearer ${config.apiKey}`,'Content-Type':'application/json','Idempotency-Key':`stepout-invoice-v1/${job.invoice_id}`},
    body:JSON.stringify({from:config.from,...await invoiceEmail(job,config.credentialKey)}),signal:AbortSignal.timeout(20000),
  });
  if(!response.ok)throw new Error(response.status===409?'email_idempotency_conflict':`resend_http_${response.status}`);
  const result=await response.json();
  if(!result.id)throw new Error('resend_response_invalid');
  return result.id;
}

