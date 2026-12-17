import { createClient } from 'https://esm.sh/@supabase/supabase-js@2.108.2';

import { collaboratorPassword, collaboratorEmailConfig, validCollaboratorEmailConfig, deliverCollaboratorEmail } from '../_shared/collaborator-email.ts';

const uuid = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
const origins = new Set(['https://franqueado.stepout.com.br', 'https://stepout-franqueado.vercel.app']);
function headers(req) {
  const origin = req.headers.get('origin') || '';
  const allowed = origins.has(origin) || /^http:\/\/(localhost|127\.0\.0\.1)(:\d+)?$/.test(origin);
  return {
    'content-type': 'application/json',
    'cache-control': 'no-store',
    'vary': 'Origin',
    'access-control-allow-methods': 'POST, OPTIONS',
    'access-control-allow-headers': 'authorization, apikey, content-type, x-client-info',
    ...(allowed ? {'access-control-allow-origin': origin} : {}),
  };
}
function reply(req, status, body) {
  return new Response(status === 204 ? null : JSON.stringify(body), { status, headers: headers(req) });
}
function databaseError(req, error) {
  if (error.code === '42501') return reply(req, 403, {error: 'Somente a responsável pela franquia pode cadastrar colaboradoras.'});
  if (error.code === '23505') return reply(req, 409, {error: 'Este e-mail já está cadastrado em outra conta.'});
  if (error.code === '55P03') return reply(req, 409, {error: 'Cadastro em andamento. Aguarde alguns instantes e tente novamente.'});
  if (error.code === '22023') return reply(req, 400, {error: 'Confira o nome e o e-mail informados.'});
  return reply(req, 503, {error: 'Não foi possível concluir o cadastro. Tente novamente em instantes.'});
}

async function accessReply(req, admin, registrationId, config, existing) {
  const claim = await admin.rpc('claim_collaborator_email', {p_registration: registrationId});
  if (claim.error) return reply(req, 503, {error:'O acesso foi criado, mas não foi possível confirmar o envio. Tente novamente.'});
  const job = claim.data?.[0];
  if (job) await deliverCollaboratorEmail(admin, job, config);
  const email = await admin.from('collaborator_email_jobs').select('status,recipient,password_required').eq('registration_id',registrationId).maybeSingle();
  if (email.error) return reply(req, 503, {error:'Não foi possível confirmar o envio. Tente novamente.'});
  return reply(req, 200, {success:true,existing,email_status:email.data?.password_required === false ? 'existing' : email.data?.status || 'existing',recipient:email.data?.recipient || null});
}

Deno.serve(async req => {
  if (req.method === 'OPTIONS') return reply(req, 204, null);
  if (req.method !== 'POST') return reply(req, 405, {error: 'Método não permitido.'});
  try {
    const authorization = req.headers.get('authorization') || '';
    if (!/^Bearer /i.test(authorization)) return reply(req, 401, {error: 'Entre novamente para continuar.'});
    const session = createClient(Deno.env.get('SUPABASE_URL'), Deno.env.get('SUPABASE_ANON_KEY'),
      {global: {headers: {Authorization: authorization}}, auth: {persistSession: false}});
    const {data: identity, error: authError} = await session.auth.getUser();
    if (authError || !identity?.user) return reply(req, 401, {error: 'Entre novamente para continuar.'});
    const body = await req.json().catch(() => null);
    const nome = typeof body?.nome === 'string' ? body.nome.trim() : '';
    const email = typeof body?.email === 'string' ? body.email.trim().toLowerCase() : '';
    const franchise = typeof body?.franchise_id === 'string' ? body.franchise_id : '';
    if (!uuid.test(franchise) || !nome || nome.length>160 || email.length>254 ||
        !/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(email)) {
      return reply(req, 400, {error: 'Confira o nome e o e-mail informados.'});
    }
    const config = collaboratorEmailConfig();
    if (!validCollaboratorEmailConfig(config)) return reply(req, 503, {error:'O envio de acessos está temporariamente indisponível.'});
    const admin = createClient(Deno.env.get('SUPABASE_URL'), Deno.env.get('SUPABASE_SERVICE_ROLE_KEY'),
      {auth: {persistSession: false, autoRefreshToken: false}});
    const prepared = await admin.rpc('prepare_franchise_collaborator', {
      p_actor: identity.user.id, p_franchise: franchise, p_nome: nome, p_email: email,
    });
    if (prepared.error) return databaseError(req, prepared.error);
    const registration = prepared.data;
    if (registration.action === 'existing') {
      return await accessReply(req, admin, registration.id, config, true);
    }

    if (registration.action === 'create') {
      const created = await admin.auth.admin.createUser({
        email: registration.email, password: await collaboratorPassword(config.credentialKey,registration.id), email_confirm: true,
        app_metadata: {
          stepout_franchise_access: 'colaboradora',
          stepout_collaborator_id: registration.id,
          stepout_collaborator_email_version: 1,
        },
      });
      if (created.error) {
        // An ambiguous provider response may have created Auth already. Only
        // the matching server-generated registration marker can be finalized.
        const recovered = await admin.rpc('finish_franchise_collaborator', {p_registration: registration.id});
        if (!recovered.error && recovered.data?.success) return await accessReply(req, admin, registration.id, config, true);
        return reply(req, 503, {error: 'Cadastro ainda não concluído. Aguarde alguns instantes e tente novamente.'});
      }
    }
    const finalized = await admin.rpc('finish_franchise_collaborator', {p_registration: registration.id});
    if (finalized.error) return databaseError(req, finalized.error);
    if (!finalized.data?.success) return reply(req,503,{error:'Não foi possível confirmar o cadastro.'});
    return await accessReply(req, admin, registration.id, config, registration.action === 'finalize');
  } catch {
    return reply(req, 503, {error: 'Cadastro ainda não concluído. Tente novamente em instantes.'});
  }
});
