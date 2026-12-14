-- Run only after verifying pg_cron/pg_net and creating the two named secrets
-- in Supabase Vault. Values are configured separately; never commit secrets.
-- The worker key is scoped to mail dispatch, not a Supabase service-role key.
select cron.schedule(
  'stepout-purchase-email-retry',
  '* * * * *',
  $job$
    select net.http_post(
      url:=(select decrypted_secret from vault.decrypted_secrets where name='stepout_project_url') || '/functions/v1/purchase-email-worker',
      headers:=jsonb_build_object('Content-Type','application/json','x-worker-secret',
        (select decrypted_secret from vault.decrypted_secrets where name='stepout_purchase_mail_worker_secret')),
      body:='{}'::jsonb,
      timeout_milliseconds:=120000
    );
  $job$
);

select cron.schedule(
  'stepout-invoice-email-retry', '* * * * *',
  $job$
    select net.http_post(
      url:=(select decrypted_secret from vault.decrypted_secrets where name='stepout_project_url') || '/functions/v1/invoice-email-worker',
      headers:=jsonb_build_object('Content-Type','application/json','x-worker-secret',
        (select decrypted_secret from vault.decrypted_secrets where name='stepout_purchase_mail_worker_secret')),
      body:='{}'::jsonb, timeout_milliseconds:=120000
    );
  $job$
);
