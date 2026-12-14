// No plaintext password or rendered credential email is persisted or logged.
// The retry-stable provisional password is derived from a server-only key and
// a random per-purchase nonce. Never expose the derivation key to clients.
export async function provisionalPassword(key, nonce, userId) {
  if (!key || key.length < 43) throw new Error('credential_key_missing');
  const encoder = new TextEncoder();
  const cryptoKey = await crypto.subtle.importKey('raw', encoder.encode(key), { name: 'HMAC', hash: 'SHA-256' }, false, ['sign']);
  const bytes = new Uint8Array(await crypto.subtle.sign('HMAC', cryptoKey, encoder.encode(`stepout-first-access-v1:${nonce}:${userId}`)));
  return 'So!9' + Array.from(bytes, byte => byte.toString(16).padStart(2, '0')).join('').slice(0, 28);
}
export function escapeHtml(value) {
  return String(value ?? '').replace(/[&<>"']/g, c => ({ '&':'&amp;', '<':'&lt;', '>':'&gt;', '"':'&quot;', "'":'&#39;' })[c]);
}
export const PURCHASE_LINKS = Object.freeze({
  franchise: 'https://franqueado.stepout.com.br',
  student: 'https://aluno.stepout.com.br',
  asaas: 'https://www.asaas.com',
  apple: 'https://apps.apple.com/us/app/stepout-aluno/id6771817851',
  google: 'https://play.google.com/store/apps/details?id=br.com.stepout.aluno.app&pli=1',
});
function originalPurchaseEmail(job, password = null) {
  if (!['franquia','aluno'].includes(job.kind)) throw new Error('invalid_kind');
  const franchise = job.kind === 'franquia';
  const url = franchise ? PURCHASE_LINKS.franchise : PURCHASE_LINKS.student;
  const title = franchise ? 'Sua compra de franquia foi confirmada' : 'Sua compra foi confirmada';
  const credentials = password
    ? `Senha provisória: ${password}\nAo entrar pela primeira vez, você deverá criar sua própria senha.`
    : 'Use sua senha atual. Esta compra não altera a senha da sua conta.';
  const instructions = franchise
    ? `Próximo passo: acesse sua conta no Asaas (${PURCHASE_LINKS.asaas}) e envie seus documentos para concluir a análise cadastral. Siga as orientações exibidas pelo Asaas.`
    : `Aplicativo para iPhone/iPad: ${PURCHASE_LINKS.apple}\nAplicativo para Android: ${PURCHASE_LINKS.google}\nA versão web é exclusiva para computador (desktop). No celular ou tablet, use o aplicativo instalado pela App Store ou Play Store.`;
  const text = `Olá, ${job.recipient_name || 'seja bem-vindo(a)'}!\n\n${title}.\n\nAcesso: ${url}\nUsuário (e-mail): ${job.recipient}\n${credentials}\n\n${instructions}\n\nNão compartilhe seus dados de acesso.\nEquipe Step Out`;
  const button = (label, href) => `<a href="${escapeHtml(href)}" style="display:inline-block;background:#0d5654;color:#fff;padding:14px 22px;border-radius:10px;text-decoration:none;font-weight:600;margin:6px 8px 6px 0">${escapeHtml(label)}</a>`;
  const html = `<!doctype html><html lang="pt-BR"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"></head><body style="margin:0;background:#f1f4f8;font-family:Arial,sans-serif;color:#243434"><div style="max-width:600px;margin:32px auto;background:#fff;border-radius:16px;padding:32px"><p style="color:#0d5654;font-weight:700;font-size:22px">STEP OUT</p><h1 style="font-size:24px;line-height:1.35">${title}</h1><p>Olá, ${escapeHtml(job.recipient_name || 'seja bem-vindo(a)')}!</p><p>O pagamento foi confirmado. Veja abaixo como acessar sua conta.</p><div style="padding:20px;background:#f1f4f8;border-radius:12px"><p><strong>Usuário:</strong> ${escapeHtml(job.recipient)}</p>${password ? `<p><strong>Senha provisória:</strong> <code>${escapeHtml(password)}</code></p><p>Ao entrar pela primeira vez, você deverá criar sua própria senha.</p>` : '<p>Use sua senha atual. Esta compra não altera a senha da sua conta.</p>'}</div><p>${button(franchise ? 'Acessar painel da franquia' : 'Acessar no computador', url)}</p>${franchise ? `<h2 style="font-size:18px">Conclua seu cadastro no Asaas</h2><p>Acesse sua conta no Asaas e envie seus documentos para concluir a análise cadastral. Siga as orientações exibidas pelo Asaas.</p>${button('Acessar Asaas', PURCHASE_LINKS.asaas)}` : `<h2 style="font-size:18px">No celular, use o aplicativo</h2>${button('Baixar na App Store', PURCHASE_LINKS.apple)}${button('Baixar na Play Store', PURCHASE_LINKS.google)}<p><strong>A versão web é exclusiva para computador (desktop).</strong> No celular ou tablet, acesse pelo aplicativo instalado pelas lojas.</p>`}<p style="color:#637472;font-size:13px;margin-top:28px">Não compartilhe seus dados de acesso.<br>Equipe Step Out</p></div></body></html>`;
  return { to: [job.recipient], subject: `${title} | Step Out`, text, html };
}

export async function sendPurchaseEmail(admin, job, config, fetcher = fetch) {
  if (!config.apiKey || !config.from) throw new Error('email_configuration_missing');
  const access = job.credential_nonce
    ? await admin.from('purchase_first_access').select('*').eq('user_id', job.user_id).maybeSingle()
    : { data: null, error: null };
  if (access.error) throw new Error('access_lookup_failed');
  let password = null;
  if (job.credential_nonce) {
    password = await provisionalPassword(config.credentialKey, job.credential_nonce, job.user_id);
    if (!access.data) throw new Error('access_record_missing');
    if (!access.data.password_initialized) {
      if (access.data.initialization_started_at) throw new Error('credential_review_required');
      const started = await admin.from('purchase_first_access').update({ required: true, initialization_started_at: new Date().toISOString() }).eq('user_id', job.user_id);
      if (started.error) throw new Error('credential_state_failed');
      const result = await admin.auth.admin.updateUserById(job.user_id, { password, email_confirm: true });
      if (result.error) throw new Error('credential_initialization_failed');
      const saved = await admin.from('purchase_first_access').update({ password_initialized: true, required: true }).eq('user_id', job.user_id);
      if (saved.error) throw new Error('credential_state_failed');
    }
    // If the buyer has already changed their password, do not reset it on a
    // worker retry. The stable payload/key also prevents a second welcome mail.
  }
  const response = await fetcher('https://api.resend.com/emails', {
    method: 'POST',
    headers: { Authorization: `Bearer ${config.apiKey}`, 'Content-Type':'application/json', 'Idempotency-Key': `stepout-purchase-v1/${job.invoice_id}` },
    body: JSON.stringify({ from: config.from, ...purchaseEmail(job, password) }),
    signal: AbortSignal.timeout(20000),
  });
  if (!response.ok) throw new Error(response.status === 409 ? 'email_idempotency_conflict' : `resend_http_${response.status}`);
  const result = await response.json();
  if (!result.id) throw new Error('resend_response_invalid');
  return result.id;
}

// Shared responsive presentation for transactional Step Out emails.
export function stepoutLayout(title, body, kind) {
  return `<!doctype html><html lang="pt-BR"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><style>@media(max-width:620px){.content{padding:22px 16px!important}a{max-width:100%;box-sizing:border-box} .action{display:block!important;text-align:center}}</style></head><body style="margin:0;background:#f1f4f8;font-family:Arial,sans-serif;color:#232424"><table role="presentation" width="100%" cellpadding="0" cellspacing="0"><tr><td align="center" style="padding:20px 8px"><table role="presentation" width="600" cellpadding="0" cellspacing="0" style="width:100%;max-width:600px;background:#fff;border-radius:16px;overflow:hidden"><tr><td style="background:#0c5854;padding:28px;color:#fff;border-bottom:5px solid #f68f05"><strong style="font-size:30px;letter-spacing:2px">STEP<span style="color:#f68f05">OUT</span></strong><p style="font-size:12px;letter-spacing:2px">${kind === 'franquia' ? 'SUA FRANQUIA' : 'ÁREA DO ALUNO'}</p></td></tr><tr><td class="content" style="padding:32px;line-height:1.6;word-break:break-word"><h1 style="font-size:25px;color:#0c5854">${escapeHtml(title)}</h1>${body}</td></tr><tr><td style="background:#edf4f3;padding:22px;font-size:12px;color:#57636c">Equipe Step Out<br>Não compartilhe seus dados de acesso.</td></tr></table></td></tr></table></body></html>`;
}
export function purchaseEmail(job, password = null) {
  const mail = originalPurchaseEmail(job, password);
  const body = mail.html.match(/<h1[^>]*>.*?<\/h1>([\s\S]*)<p style="color:#637472/)[1];
  return {...mail, html:stepoutLayout(mail.subject.replace(' | Step Out',''),body,job.kind)};
}

