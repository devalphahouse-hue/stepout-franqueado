# Purchase emails and first access

This integration is prepared locally and disabled by default. Do not enable it until the verified Resend sender, server secrets, Supabase deployment, application releases and delivery smoke test are complete.

## Behavior

- New student invoices enqueue a separate billing notice in the same database transaction. The notice links to the desktop checkout and never claims the payment was approved. Paid, cancelled or expired invoices are not dispatched.
- Only new accounts with no paid history receive a personal checkout capability, derived from a server-only HMAC key and bound to one invoice/account for seven days. `enrollment-access` checks canonical Auth ownership, expiry and unpaid status before consuming an admin-generated OTP server-side. It never sends a second SMTP message or stores a login session. Existing accounts must sign in with their current password and are returned to their invoice.
- Franchise-created students use a random bootstrap credential instead of the historical shared password. Publish this client change only with working billing/purchase delivery. Existing student and professor credentials remain untouched.
- `applyPayment` queues mail only after authoritative paid status. Franchise mail waits for successful franchise activation. Queue failures request webhook retry without charging again or undoing payment.
- One job per invoice and leased claims prevent duplicate processing. Resend receives a stable idempotency key and payload. Its deduplication window is 24 hours; uncertain jobs older than 23 hours require reconciliation rather than automatic resend.
- Existing users and renewals keep their password. Only users created after the explicit launch cutoff with no previous paid invoice or first-access job receive a provisional credential.
- Passwords and rendered credential emails are never stored or logged. A random per-job nonce and a secret HMAC key reproduce the provisional password for safe provider retries. Keep that key stable while any first-access records or pending jobs use it.
- The worker initializes a new password once. Ambiguous credential initialization stops for review, rather than risking overwriting a password the customer may have changed.
- `purchase-access` verifies the actual Auth user and changes only their password. Clients cannot update the pending-access records. The new app gate requires a personal password before displaying the application.
- This gate is application behavior, not a new database authorization boundary. Old mobile binaries do not contain it. A new student AAB/iOS release is required before enabling provisional-password onboarding. Existing business/RLS/validity rules remain unchanged.

## Server configuration

Set these in Supabase Edge Function secrets, never frontend configuration:

- `RESEND_API_KEY`: a key scoped to sending with the verified domain.
- `PURCHASE_EMAIL_FROM`: `Step Out <adm@stepout.com.br>`, approved by the owner. Verify `stepout.com.br` in Resend before dispatch.
- `PURCHASE_CREDENTIAL_KEY`: randomly generated secret with at least 32 bytes of entropy (base64, at least 43 characters). Do not rotate until dependent jobs/access records are resolved.
- `PURCHASE_MAIL_WORKER_SECRET`: independent random secret for dispatch-only worker calls.
- `PURCHASE_EMAIL_ENABLED`: start with `false`.

The official student store links supplied by the owner are fixed in `_shared/purchase-email.ts`. Web access links are `https://aluno.stepout.com.br` (desktop only) and `https://franqueado.stepout.com.br`. The franchise email instructs the buyer to log in to Asaas and submit documents; it does not expose an Asaas API key or invent an automatic Asaas login.

## Release sequence

1. Apply `20261027131227_purchase_email_onboarding.sql`; its database setting starts disabled. Inspect advisors and grants on the live database.
2. Configure secrets and deploy `purchase-email-worker`, `invoice-email-worker`, `purchase-access`, `enrollment-access`, `asaas-proxy` and `asaas-webhook`, preserving webhook authentication configuration.
3. Verify the Resend domain and sender, then send to an owner-approved test recipient. Provider acceptance is not proof of inbox delivery; check delivery/bounce status in Resend.
4. Publish compatible franchise/student web clients and student store releases. The gate calls `purchase-access`, so deploy the endpoint before the clients.
5. Verify `pg_cron`, `pg_net` and Vault availability. Store `stepout_project_url` and `stepout_purchase_mail_worker_secret` in Vault, then run `functions/purchase-email-worker/schedule.sql` (both invoice and purchase workers). Verify both schedulers actually consume pending test jobs. Restrict database roles able to inspect `net.http_request_queue`, which temporarily contains the dispatch key.
6. Set `purchase_email_settings.enabled=true,new_accounts_after=now()` and `PURCHASE_EMAIL_ENABLED=true` only when ready. There is no historical backfill.
7. Monitor `purchase_email_jobs`: `sent` means accepted by Resend; `pending` retries with backoff; `review` requires checking Auth/provider state before any manual action. Do not blindly requeue jobs past the idempotency window or reinitialize passwords.

Run `npm test` in `supabase/tests`. Tests use isolated PostgreSQL and mocked Auth/Resend. No real charge, customer password change, email or production migration is part of the local test suite.

## Release state — 2026-12-07

Both additive migrations are applied and the four new endpoints are deployed with dispatch disabled. Both queues are empty. Transactional tests on the hosted database verified student billing notices, paid-only enrollment, deduplication, leases and franchise purchase jobs; all fixtures were rolled back. The sender-scope migration blocks anonymous/foreign-franchise billing mail. Existing Asaas functions remain v15/v8 until the complete release is configured. Resend secrets/domain, real delivery verification, cron setup, updated web clients and compatible store releases remain prerequisites to enabling dispatch. The 127 regression cases use provider mocks, not a real payment.
