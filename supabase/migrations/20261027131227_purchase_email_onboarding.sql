begin;

-- Disabled until sender, secrets and application releases are ready.
create table public.purchase_email_settings (
  id boolean primary key default true check (id),
  enabled boolean not null default false,
  new_accounts_after timestamptz not null default now()
);
insert into public.purchase_email_settings(id) values(true);

create table public.purchase_email_jobs (
  invoice_id uuid primary key references public.cobrancas(id),
  user_id uuid not null references auth.users(id) on delete cascade,
  kind text not null check(kind in ('franquia','aluno')),
  recipient text not null,
  recipient_name text not null,
  credential_nonce uuid,
  status text not null default 'pending' check(status in ('pending','processing','sent','review')),
  lease_id uuid,
  lease_until timestamptz,
  first_attempt_at timestamptz,
  next_attempt_at timestamptz not null default now(),
  attempts integer not null default 0,
  resend_id text,
  error_code text,
  created_at timestamptz not null default now(),
  sent_at timestamptz
);
create index purchase_email_jobs_pending on public.purchase_email_jobs(next_attempt_at)
  where status in ('pending','processing');
create index purchase_email_jobs_user on public.purchase_email_jobs(user_id);

create table public.purchase_first_access (
  user_id uuid primary key references auth.users(id) on delete cascade,
  invoice_id uuid unique not null references public.purchase_email_jobs(invoice_id) on delete cascade,
  required boolean not null default false,
  password_initialized boolean not null default false,
  initialization_started_at timestamptz,
  changed_at timestamptz,
  created_at timestamptz not null default now()
);
alter table public.purchase_email_settings enable row level security;
alter table public.purchase_email_jobs enable row level security;
alter table public.purchase_first_access enable row level security;
revoke all on public.purchase_email_settings,public.purchase_email_jobs,public.purchase_first_access from public,anon,authenticated;
grant all on public.purchase_email_settings,public.purchase_email_jobs,public.purchase_first_access to service_role;

create or replace function public.enqueue_purchase_email(p_invoice uuid)
returns boolean language plpgsql security definer set search_path=public,pg_temp as $$
declare bill public.cobrancas%rowtype; buyer public.users%rowtype; cutoff timestamptz; nonce uuid; recipient_email text;
begin
  select new_accounts_after into cutoff from public.purchase_email_settings where id and enabled;
  if not found then return false; end if;
  select * into bill from public.cobrancas where id=p_invoice;
  if not found or bill.status_cobranca is null or bill.status_cobranca not in ('CONFIRMED','RECEIVED','RECEIVED_IN_CASH')
    or bill.id_cobranca_asaas is null or bill.tipo_cobranca is null or bill.tipo_cobranca not in ('franquia','aluno') then return false; end if;
  select * into buyer from public.users where id=bill.user_id for update;
  if not found or buyer.deleted_at is not null or buyer.role is null or buyer.role::text<>bill.tipo_cobranca
    or nullif(trim(buyer.email),'') is null then return false; end if;
  -- Auth owns the login address; a mutable public profile must never redirect
  -- a provisional password to another recipient.
  select email into recipient_email from auth.users where id=buyer.id;
  if nullif(trim(recipient_email),'') is null then return false; end if;
  if exists(select 1 from public.purchase_email_jobs where invoice_id=bill.id) then return true; end if;
  -- Only accounts created after the explicit launch cutoff receive a new
  -- provisional password. Renewals and existing customers keep their password.
  if exists(select 1 from auth.users where id=buyer.id and created_at>=cutoff)
    and not exists(select 1 from public.purchase_first_access where user_id=buyer.id)
    and not exists(select 1 from public.cobrancas where user_id=buyer.id and id<>bill.id
      and status_cobranca in ('CONFIRMED','RECEIVED','RECEIVED_IN_CASH')) then
    nonce:=gen_random_uuid();
  end if;
  insert into public.purchase_email_jobs(invoice_id,user_id,kind,recipient,recipient_name,credential_nonce)
  values(bill.id,buyer.id,bill.tipo_cobranca,recipient_email,coalesce(buyer.nome,''),nonce);
  if nonce is not null then
    insert into public.purchase_first_access(user_id,invoice_id) values(buyer.id,bill.id);
  end if;
  return true;
end $$;

create or replace function public.claim_purchase_email(p_invoice uuid default null)
returns setof public.purchase_email_jobs language plpgsql security definer set search_path=public,pg_temp as $$
declare job_id uuid;
begin
  if not exists(select 1 from public.purchase_email_settings where id and enabled) then return; end if;
  -- An ambiguous request must not be repeated after Resend's 24-hour
  -- idempotency window; hold it for reconciliation instead of duplicating mail.
  update public.purchase_email_jobs set status='review',error_code='idempotency_window_expired'
  where status in ('pending','processing') and first_attempt_at<now()-interval '23 hours';
  select invoice_id into job_id from public.purchase_email_jobs
    where (p_invoice is null or invoice_id=p_invoice) and
      ((status='pending' and next_attempt_at<=now()) or (status='processing' and lease_until<now()))
    order by next_attempt_at,created_at for update skip locked limit 1;
  if job_id is null then return; end if;
  return query update public.purchase_email_jobs
    set status='processing',lease_id=gen_random_uuid(),lease_until=now()+interval '3 minutes',
      first_attempt_at=coalesce(first_attempt_at,now()),attempts=attempts+1
    where invoice_id=job_id returning *;
end $$;

revoke all on function public.enqueue_purchase_email(uuid) from public,anon,authenticated;
revoke all on function public.claim_purchase_email(uuid) from public,anon,authenticated;
grant execute on function public.enqueue_purchase_email(uuid) to service_role;
grant execute on function public.claim_purchase_email(uuid) to service_role;

-- Billing notices are independent of paid-purchase messages. No historical
-- invoices are backfilled, and deployment starts with both dispatches disabled.
create table public.invoice_email_jobs (
  invoice_id uuid primary key references public.cobrancas(id),
  user_id uuid not null references auth.users(id) on delete cascade,
  recipient text not null,
  recipient_name text not null,
  access_nonce uuid,
  expires_at timestamptz not null default now()+interval '7 days',
  status text not null default 'pending' check(status in ('pending','processing','sent','review','cancelled')),
  lease_id uuid,
  lease_until timestamptz,
  first_attempt_at timestamptz,
  next_attempt_at timestamptz not null default now(),
  attempts integer not null default 0,
  resend_id text,
  error_code text,
  created_at timestamptz not null default now(),
  sent_at timestamptz
);
create index invoice_email_jobs_pending on public.invoice_email_jobs(next_attempt_at)
  where status in ('pending','processing');
alter table public.invoice_email_jobs enable row level security;
revoke all on public.invoice_email_jobs from public,anon,authenticated;
grant all on public.invoice_email_jobs to service_role;

create function public.queue_invoice_email() returns trigger
language plpgsql security definer set search_path=public,pg_temp as $$
declare buyer public.users%rowtype; recipient_email text; nonce uuid; cutoff timestamptz;
begin
  select new_accounts_after into cutoff from public.purchase_email_settings where id and enabled;
  if not found or new.tipo_cobranca is distinct from 'aluno'
    or coalesce(new.status_cobranca,'PENDING') not in ('PENDING','AWAITING_RISK_ANALYSIS') then return new; end if;
  select * into buyer from public.users where id=new.user_id;
  if not found or buyer.deleted_at is not null or buyer.role::text is distinct from 'aluno' then return new; end if;
  select email into recipient_email from auth.users where id=buyer.id;
  if nullif(trim(recipient_email),'') is null then return new; end if;
  -- Only a new unpaid account gets a checkout access token. Renewals never
  -- issue a fresh login session or change the customer's current password.
  if exists(select 1 from auth.users where id=buyer.id and created_at>=cutoff)
    and not exists(select 1 from public.cobrancas where user_id=buyer.id
      and status_cobranca in ('CONFIRMED','RECEIVED','RECEIVED_IN_CASH')) then nonce:=gen_random_uuid(); end if;
  insert into public.invoice_email_jobs(invoice_id,user_id,recipient,recipient_name,access_nonce)
    values(new.id,buyer.id,recipient_email,coalesce(buyer.nome,''),nonce) on conflict do nothing;
  return new;
end $$;
revoke all on function public.queue_invoice_email() from public,anon,authenticated;
create trigger invoice_email_after_insert after insert on public.cobrancas
  for each row execute function public.queue_invoice_email();

create function public.claim_invoice_email() returns setof public.invoice_email_jobs
language plpgsql security definer set search_path=public,pg_temp as $$
declare job_id uuid;
begin
  if not exists(select 1 from public.purchase_email_settings where id and enabled) then return; end if;
  update public.invoice_email_jobs set status='review',error_code='idempotency_window_expired'
    where status in ('pending','processing') and first_attempt_at<now()-interval '23 hours';
  select invoice_id into job_id from public.invoice_email_jobs where
    ((status='pending' and next_attempt_at<=now()) or (status='processing' and lease_until<now()))
    order by next_attempt_at,created_at for update skip locked limit 1;
  if job_id is null then return; end if;
  return query update public.invoice_email_jobs set status='processing',lease_id=gen_random_uuid(),
    lease_until=now()+interval '3 minutes',first_attempt_at=coalesce(first_attempt_at,now()),attempts=attempts+1
    where invoice_id=job_id returning *;
end $$;
revoke all on function public.claim_invoice_email() from public,anon,authenticated;
grant execute on function public.claim_invoice_email() to service_role;
commit;
