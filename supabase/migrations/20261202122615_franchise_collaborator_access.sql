create schema if not exists private;
revoke all on schema private from public;
grant usage on schema private to authenticated, service_role;

create table public.franchise_collaborators (
  id uuid primary key default gen_random_uuid(),
  franchise_id uuid not null references public.franquias(id),
  created_by uuid not null references auth.users(id),
  email text not null unique check (email = lower(btrim(email))),
  nome text not null,
  user_id uuid unique references auth.users(id) on delete set null,
  status text not null default 'pending' check (status in ('pending', 'active')),
  started_at timestamptz,
  created_at timestamptz not null default now()
);
alter table public.franchise_collaborators enable row level security;
revoke all on public.franchise_collaborators from anon, authenticated;
grant all on public.franchise_collaborators to service_role;

create function private.is_franchise_collaborator()
returns boolean language sql stable security definer set search_path = ''
as $function$
  select coalesce(auth.jwt()->'app_metadata'->>'stepout_franchise_access' = 'colaboradora', false) or exists (
    select 1 from public.franchise_collaborators c where c.user_id = auth.uid()
  ) or exists (
    select 1 from auth.users u where u.id = auth.uid()
      and u.raw_app_meta_data->>'stepout_franchise_access' = 'colaboradora'
  );
$function$;
revoke all on function private.is_franchise_collaborator() from public;
grant execute on function private.is_franchise_collaborator() to authenticated, service_role;

-- Restrictive policies also apply when a legacy permissive policy grants access.
do $policies$
declare t text;
begin
  foreach t in array array['cobrancas','franquias','planos','descontos','payment_profiles','payment_operations'] loop
    execute format(
      'create policy collaborator_no_financial_access on public.%I as restrictive for all to authenticated using (not (select private.is_franchise_collaborator())) with check (not (select private.is_franchise_collaborator()))', t
    );
  end loop;
end;
$policies$;

-- Collaborators cannot grant themselves an owner membership.
create policy collaborator_read_membership on public.meta_user_franquia
as restrictive for select to authenticated
using (not (select private.is_franchise_collaborator()) or user_id = (select auth.uid()));
create policy collaborator_no_membership_insert on public.meta_user_franquia
as restrictive for insert to authenticated
with check (not (select private.is_franchise_collaborator()));
create policy collaborator_no_membership_update on public.meta_user_franquia
as restrictive for update to authenticated
using (not (select private.is_franchise_collaborator()))
with check (not (select private.is_franchise_collaborator()));
create policy collaborator_no_membership_delete on public.meta_user_franquia
as restrictive for delete to authenticated
using (not (select private.is_franchise_collaborator()));

create function private.guard_collaborator_user_changes()
returns trigger language plpgsql security definer set search_path = ''
as $function$
declare franchise uuid;
begin
  if not private.is_franchise_collaborator() then
    if tg_op = 'DELETE' then return old; end if;
    return new;
  end if;
  select c.franchise_id into franchise from public.franchise_collaborators c
    where c.user_id = auth.uid() and c.status = 'active';
  if tg_op = 'DELETE' then
    raise exception 'Account deletion requires the authorized account service' using errcode='42501';
  end if;
  if franchise is null or new.id_franquia is distinct from franchise then
    raise exception 'User outside collaborator franchise' using errcode='42501';
  end if;
  if tg_op = 'INSERT' then
    if new.role::text not in ('aluno','professor') or new.role is null then
      raise exception 'Collaborators cannot grant roles' using errcode='42501';
    end if;
  elsif (new.id,new.role,new.id_franquia) is distinct from (old.id,old.role,old.id_franquia)
      or old.id_franquia is distinct from franchise
      or (old.role::text not in ('aluno','professor') and old.id <> auth.uid())
      or (new.deleted_at is distinct from old.deleted_at) then
    raise exception 'Collaborators cannot change account privileges' using errcode='42501';
  end if;
  return new;
end;
$function$;
revoke all on function private.guard_collaborator_user_changes() from public;
create trigger guard_collaborator_user_changes before insert or update or delete on public.users
for each row execute function private.guard_collaborator_user_changes();

-- Safe operational franchise data; no Asaas key, wallet, or financial fields.
create function public.get_my_franchise_access()
returns jsonb language plpgsql stable security definer set search_path = ''
as $function$
declare result jsonb;
begin
  if auth.uid() is null then raise exception 'Authentication required' using errcode='42501'; end if;
  if private.is_franchise_collaborator() then
    select jsonb_build_object('id',f.id,'razao_social',f.razao_social,
      'status_franquia',f.status_franquia,'access_level','COLABORADORA')
    into result
    from public.franchise_collaborators c
    join public.franquias f on f.id=c.franchise_id
    join public.users u on u.id=c.user_id and u.deleted_at is null
    where c.user_id=auth.uid() and c.status='active';
  else
    select jsonb_build_object('id',f.id,'razao_social',f.razao_social,
      'status_franquia',f.status_franquia,'access_level',m.level)
    into result from public.meta_user_franquia m
    join public.franquias f on f.id=m.id_franquia
    join public.users u on u.id=m.user_id and u.deleted_at is null
    where m.user_id=auth.uid() order by m.created_at,m.id limit 1;
  end if;
  if result is null then raise exception 'Franchise access unavailable' using errcode='42501'; end if;
  return result;
end;
$function$;
revoke all on function public.get_my_franchise_access() from public, anon;
grant execute on function public.get_my_franchise_access() to authenticated;

create function public.prepare_franchise_collaborator(p_actor uuid,p_franchise uuid,p_nome text,p_email text)
returns jsonb language plpgsql security definer set search_path = ''
as $function$
declare f uuid; registration public.franchise_collaborators%rowtype; existing_user uuid;
begin
  select x.id into f from public.franquias x join public.users u on u.id=x.user_responsavel
    where x.id=p_franchise and x.user_responsavel=p_actor and x.status_franquia=true
      and u.role::text='franquia' and u.deleted_at is null
      and not exists(select 1 from public.franchise_collaborators c where c.user_id=p_actor)
    order by x.created_at,x.id limit 1;
  if f is null then raise exception 'Only the franchise owner can register collaborators' using errcode='42501'; end if;
  if length(btrim(p_nome)) not between 1 and 160 or p_nome is null
     or p_email is null or p_email !~ '^[^[:space:]@]+@[^[:space:]@]+[.][^[:space:]@]+$'
     or length(p_email)>254 then raise exception 'Invalid collaborator details' using errcode='22023'; end if;

  insert into public.franchise_collaborators(franchise_id,created_by,email,nome)
    values(f,p_actor,lower(btrim(p_email)),btrim(p_nome)) on conflict(email) do nothing;
  select * into strict registration from public.franchise_collaborators
    where email=lower(btrim(p_email)) for update;
  if registration.franchise_id<>f or registration.created_by<>p_actor then
    raise exception 'Email already registered' using errcode='23505';
  end if;
  if registration.status='active' and registration.user_id is not null then
    return jsonb_build_object('action','existing','id',registration.id,'user_id',registration.user_id);
  end if;
  select u.id into existing_user from auth.users u where lower(u.email)=registration.email
    and u.raw_app_meta_data->>'stepout_collaborator_id'=registration.id::text
    and u.raw_app_meta_data->>'stepout_franchise_access'='colaboradora';
  if existing_user is not null then
    return jsonb_build_object('action','finalize','id',registration.id);
  end if;
  if exists(select 1 from auth.users where lower(email)=registration.email) then
    raise exception 'Email already registered' using errcode='23505';
  end if;
  if registration.started_at>now()-interval '90 seconds' then
    raise exception 'Registration in progress; retry shortly' using errcode='55P03';
  end if;
  update public.franchise_collaborators set started_at=now() where id=registration.id;
  return jsonb_build_object('action','create','id',registration.id,'franchise_id',f,
    'nome',registration.nome,'email',registration.email);
end;
$function$;
revoke all on function public.prepare_franchise_collaborator(uuid,uuid,text,text) from public, anon, authenticated;
grant execute on function public.prepare_franchise_collaborator(uuid,uuid,text,text) to service_role;

create function public.finish_franchise_collaborator(p_registration uuid)
returns jsonb language plpgsql security definer set search_path = ''
as $function$
declare registration public.franchise_collaborators%rowtype; new_user uuid;
begin
  select * into strict registration from public.franchise_collaborators where id=p_registration for update;
  if not exists(select 1 from public.franquias f join public.users u on u.id=f.user_responsavel
      where f.id=registration.franchise_id and f.user_responsavel=registration.created_by
        and f.status_franquia=true and u.deleted_at is null and u.role::text='franquia') then
    raise exception 'Franchise owner is no longer authorized' using errcode='42501';
  end if;
  select u.id into new_user from auth.users u where lower(u.email)=registration.email
    and u.raw_app_meta_data->>'stepout_collaborator_id'=registration.id::text
    and u.raw_app_meta_data->>'stepout_franchise_access'='colaboradora';
  if new_user is null then raise exception 'Authentication account not available' using errcode='23505'; end if;
  insert into public.users(id,nome,email,role,id_franquia)
    values(new_user,registration.nome,registration.email,'franquia',registration.franchise_id)
    on conflict(id) do nothing;
  if not exists(select 1 from public.users where id=new_user and role::text='franquia'
      and id_franquia=registration.franchise_id and deleted_at is null) then
    raise exception 'User profile mismatch' using errcode='42501';
  end if;
  insert into public.meta_user_franquia(user_id,id_franquia,level)
    select new_user,registration.franchise_id,'COLABORADORA'
    where not exists(select 1 from public.meta_user_franquia where user_id=new_user);
  if exists(select 1 from public.meta_user_franquia where user_id=new_user
      and (id_franquia is distinct from registration.franchise_id or level is distinct from 'COLABORADORA')) then
    raise exception 'Membership mismatch' using errcode='42501';
  end if;
  update public.franchise_collaborators set user_id=new_user,status='active' where id=registration.id;
  return jsonb_build_object('success',true,'user_id',new_user);
end;
$function$;
revoke all on function public.finish_franchise_collaborator(uuid) from public, anon, authenticated;
grant execute on function public.finish_franchise_collaborator(uuid) to service_role;

-- This legacy SECURITY DEFINER RPC bypasses table RLS, so it needs its own check.
create or replace function public.get_wallet_id(franquia_id uuid)
returns text language sql security definer set search_path = ''
as $function$
  select f.wallet_id from public.franquias f where f.id=franquia_id
    and not private.is_franchise_collaborator();
$function$;
