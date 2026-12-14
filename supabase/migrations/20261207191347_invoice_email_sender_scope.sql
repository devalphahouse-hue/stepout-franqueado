begin;

-- Billing notices must not turn a legacy permissive insert policy into an
-- email relay. The recipient is always Auth-owned and the sender is scoped.
create or replace function public.queue_invoice_email() returns trigger
language plpgsql security definer set search_path=public,pg_temp as $$
declare buyer public.users%rowtype; recipient_email text; nonce uuid; cutoff timestamptz; actor uuid;
begin
  select new_accounts_after into cutoff from public.purchase_email_settings where id and enabled;
  if not found or new.tipo_cobranca is distinct from 'aluno'
    or coalesce(new.status_cobranca,'PENDING') not in ('PENDING','AWAITING_RISK_ANALYSIS') then return new; end if;
  select * into buyer from public.users where id=new.user_id;
  if not found or buyer.deleted_at is not null or buyer.role::text is distinct from 'aluno' then return new; end if;
  actor:=auth.uid();
  if coalesce(nullif(current_setting('request.jwt.claims',true),'')::jsonb->>'role','')<>'service_role'
    and not (
      coalesce(actor=buyer.id,false)
      or exists(select 1 from public.users where id=actor and role::text='admin' and deleted_at is null)
      or exists(select 1 from public.franquias f where f.user_responsavel=actor
        and f.id::text=to_jsonb(new)->>'if_franquia'
        and f.id::text=to_jsonb(buyer)->>'id_franquia')
    ) then return new; end if;
  select email into recipient_email from auth.users where id=buyer.id;
  if nullif(trim(recipient_email),'') is null then return new; end if;
  if exists(select 1 from auth.users where id=buyer.id and created_at>=cutoff)
    and not exists(select 1 from public.cobrancas where user_id=buyer.id
      and status_cobranca in ('CONFIRMED','RECEIVED','RECEIVED_IN_CASH')) then nonce:=gen_random_uuid(); end if;
  insert into public.invoice_email_jobs(invoice_id,user_id,recipient,recipient_name,access_nonce)
    values(new.id,buyer.id,recipient_email,coalesce(buyer.nome,''),nonce) on conflict do nothing;
  return new;
end $$;
revoke all on function public.queue_invoice_email() from public,anon,authenticated;
commit;
