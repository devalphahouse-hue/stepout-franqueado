-- Uses the existing worker-only secret in Vault; no credentials in source.
select cron.schedule('stepout-collaborator-email-retry','* * * * *',$job$
  select net.http_post(
    url:=(select decrypted_secret from vault.decrypted_secrets where name='stepout_project_url') || '/functions/v1/collaborator-email-worker',
    headers:=jsonb_build_object('Content-Type','application/json','x-worker-secret',
      (select decrypted_secret from vault.decrypted_secrets where name='stepout_purchase_mail_worker_secret')),
    body:='{}'::jsonb,timeout_milliseconds:=120000);
$job$);
