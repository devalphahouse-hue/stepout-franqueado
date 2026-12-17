begin;
create table public.collaborator_email_jobs (
  registration_id uuid primary key references public.franchise_collaborators(id) on delete cascade,
  user_id uuid not null unique references auth.users(id) on delete cascade,
  recipient text not null,
  recipient_name text not null,
  status text not null default 'pending' check(status in ('pending','sent','review','cancelled')),
  password_required boolean not null default true,
  changed_at timestamptz,
  attempts integer not null default 0,
  first_attempt_at timestamptz,
  lease_id uuid,
  lease_until timestamptz,
  next_attempt_at timestamptz not null default now(),
  sent_at timestamptz,
  resend_id text,
  error_code text,
  created_at timestamptz not null default now()
);
alter table public.collaborator_email_jobs enable row level security;
revoke all on public.collaborator_email_jobs from public,anon,authenticated;
grant all on public.collaborator_email_jobs to service_role;
create index collaborator_email_pending on public.collaborator_email_jobs(next_attempt_at) where status='pending';

-- Only accounts created by the new server flow get provisional credentials.
-- Existing collaborators keep their current password and are not bulk emailed.
create function private.enqueue_collaborator_access_email()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  if new.status='active' and new.user_id is not null and exists(
    select 1 from auth.users u where u.id=new.user_id and lower(u.email)=new.email
      and u.raw_app_meta_data->>'stepout_collaborator_id'=new.id::text
      and u.raw_app_meta_data->>'stepout_collaborator_email_version'='1'
  ) then
    insert into public.collaborator_email_jobs(registration_id,user_id,recipient,recipient_name)
      values(new.id,new.user_id,new.email,new.nome) on conflict(registration_id) do nothing;
  end if;
  return new;
end;
$$;
revoke all on function private.enqueue_collaborator_access_email() from public,anon,authenticated;
create trigger enqueue_collaborator_access_email after insert or update of status,user_id
on public.franchise_collaborators for each row execute function private.enqueue_collaborator_access_email();

create function public.claim_collaborator_email(p_registration uuid default null)
returns setof public.collaborator_email_jobs language plpgsql security definer set search_path = '' as $$
declare claimed uuid;
begin
  -- Resend idempotency lasts 24h; ambiguous sends older than 23h need review.
  update public.collaborator_email_jobs set status='review',error_code='email_idempotency_expired'
    where status='pending' and first_attempt_at<now()-interval '23 hours'
      and (lease_until is null or lease_until<now());
  select registration_id into claimed from public.collaborator_email_jobs
    where status='pending' and password_required and next_attempt_at<=now()
      and (lease_until is null or lease_until<now())
      and (p_registration is null or registration_id=p_registration)
    order by next_attempt_at,registration_id for update skip locked limit 1;
  if not found then return; end if;
  return query update public.collaborator_email_jobs
    set attempts=attempts+1,first_attempt_at=coalesce(first_attempt_at,now()),lease_id=gen_random_uuid(),lease_until=now()+interval '2 minutes'
    where registration_id=claimed returning *;
end;
$$;
revoke all on function public.claim_collaborator_email(uuid) from public,anon,authenticated;
grant execute on function public.claim_collaborator_email(uuid) to service_role;
notify pgrst,'reload schema';
commit;
