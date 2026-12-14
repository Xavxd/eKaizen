-- REFERENCIA DE ENTREGA: DDL y migraciones de eKaizen
--
-- Este archivo es una copia de consulta generada desde supabase/migrations/*.sql.
-- NO ejecutar manualmente: incluye migraciones históricas, migración de datos y
-- eliminación de tablas anteriores. Para desplegar, usa Supabase CLI y ejecuta
-- las migraciones canónicas en orden.



-- ===== Fuente: supabase/migrations/20261210000000_organization_dashboard.sql =====

create table if not exists public.ekaizen_organizations (
  id uuid primary key default gen_random_uuid(),
  name text not null check (length(trim(name)) between 2 and 200),
  org_type text not null check (
    org_type in (
      'MUNICIPIO',
      'EMPRESA_RECICLAJE',
      'INSTITUCION_FINANCIERA',
      'EMPRESA_TRANSPORTE',
      'COMERCIO',
      'ONG_UNIVERSIDAD'
    )
  ),
  contact_email text not null,
  details jsonb not null default '{}'::jsonb check (jsonb_typeof(details) = 'object'),
  status text not null default 'pending' check (status in ('pending', 'approved', 'suspended')),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table if not exists public.ekaizen_org_members (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null references public.ekaizen_organizations(id) on delete cascade,
  user_id uuid references auth.users(id) on delete cascade,
  email text not null,
  role text not null check (role in ('owner', 'admin', 'operator', 'analyst')),
  member_status text not null default 'invited' check (member_status in ('invited', 'active')),
  invite_expires_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (organization_id, email)
);

create unique index if not exists ekaizen_one_active_org_per_user
  on public.ekaizen_org_members(user_id)
  where user_id is not null and member_status = 'active';

create table if not exists public.ekaizen_activity_codes (
  id uuid primary key default gen_random_uuid(),
  token uuid not null unique default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  activity_type text not null check (activity_type in ('recycling', 'public_transport', 'campaign')),
  issued_at timestamptz not null default now(),
  expires_at timestamptz not null,
  used_at timestamptz,
  revoked_at timestamptz,
  verified_by_organization_id uuid references public.ekaizen_organizations(id) on delete set null,
  check (expires_at > issued_at)
);

create index if not exists ekaizen_activity_codes_active_user_expiry
  on public.ekaizen_activity_codes(user_id, expires_at)
  where used_at is null and revoked_at is null;

create index if not exists ekaizen_activity_codes_user_issued
  on public.ekaizen_activity_codes(user_id, issued_at desc);

create table if not exists public.ekaizen_point_ledger (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  organization_id uuid not null references public.ekaizen_organizations(id) on delete cascade,
  activity_code_id uuid not null unique references public.ekaizen_activity_codes(id),
  activity_type text not null,
  points integer not null check (points > 0),
  created_at timestamptz not null default now()
);

create index if not exists ekaizen_point_ledger_user
  on public.ekaizen_point_ledger(user_id, created_at desc);

create index if not exists ekaizen_point_ledger_org
  on public.ekaizen_point_ledger(organization_id, created_at desc);

create table if not exists public.ekaizen_campaigns (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null references public.ekaizen_organizations(id) on delete cascade,
  title text not null check (length(trim(title)) between 2 and 160),
  description text not null default '',
  starts_at timestamptz not null,
  ends_at timestamptz not null,
  status text not null default 'draft' check (status in ('draft', 'active', 'archived')),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  check (ends_at > starts_at)
);

create table if not exists public.ekaizen_rewards (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null references public.ekaizen_organizations(id) on delete cascade,
  name text not null check (length(trim(name)) between 2 and 160),
  description text not null default '',
  point_cost integer not null check (point_cost > 0),
  is_active boolean not null default true,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table if not exists public.ekaizen_reward_redemptions (
  id uuid primary key default gen_random_uuid(),
  token uuid not null unique default gen_random_uuid(),
  user_id uuid not null references auth.users(id) on delete cascade,
  organization_id uuid not null references public.ekaizen_organizations(id) on delete restrict,
  reward_id uuid references public.ekaizen_rewards(id) on delete set null,
  reward_name text not null,
  point_cost integer not null check (point_cost > 0),
  status text not null default 'issued' check (status in ('issued', 'redeemed', 'cancelled')),
  issued_at timestamptz not null default now(),
  redeemed_at timestamptz,
  verified_by_member_id uuid references public.ekaizen_org_members(id) on delete set null,
  check (
    (status in ('issued', 'cancelled') and redeemed_at is null)
    or (status = 'redeemed' and redeemed_at is not null)
  )
);

create index if not exists ekaizen_reward_redemptions_user
  on public.ekaizen_reward_redemptions(user_id, issued_at desc);

create index if not exists ekaizen_reward_redemptions_org
  on public.ekaizen_reward_redemptions(organization_id, issued_at desc);

create table if not exists public.ekaizen_activity_rules (
  org_type text not null,
  activity_type text not null check (activity_type in ('recycling', 'public_transport', 'campaign')),
  points integer not null check (points > 0),
  primary key (org_type, activity_type)
);

insert into public.ekaizen_activity_rules (org_type, activity_type, points)
values
  ('EMPRESA_RECICLAJE', 'recycling', 10),
  ('EMPRESA_TRANSPORTE', 'public_transport', 5),
  ('MUNICIPIO', 'campaign', 15),
  ('ONG_UNIVERSIDAD', 'campaign', 15)
on conflict (org_type, activity_type) do nothing;

alter table public.ekaizen_organizations enable row level security;
alter table public.ekaizen_org_members enable row level security;
alter table public.ekaizen_activity_codes enable row level security;
alter table public.ekaizen_point_ledger enable row level security;
alter table public.ekaizen_campaigns enable row level security;
alter table public.ekaizen_rewards enable row level security;
alter table public.ekaizen_reward_redemptions enable row level security;
alter table public.ekaizen_activity_rules enable row level security;

revoke all on public.ekaizen_organizations,
  public.ekaizen_org_members,
  public.ekaizen_activity_codes,
  public.ekaizen_point_ledger,
  public.ekaizen_campaigns,
  public.ekaizen_rewards,
  public.ekaizen_reward_redemptions,
  public.ekaizen_activity_rules
from public, anon, authenticated;

create or replace function public.ekaizen_current_org_id()
returns uuid
language sql
stable
security definer
set search_path = pg_catalog
as $$
  select m.organization_id
  from public.ekaizen_org_members m
  join public.ekaizen_organizations o on o.id = m.organization_id
  where m.user_id = auth.uid()
    and m.member_status = 'active'
    and o.status = 'approved'
  limit 1
$$;

create or replace function public.ekaizen_current_org_role()
returns text
language sql
stable
security definer
set search_path = pg_catalog
as $$
  select m.role
  from public.ekaizen_org_members m
  where m.organization_id = public.ekaizen_current_org_id()
    and m.user_id = auth.uid()
    and m.member_status = 'active'
  limit 1
$$;

create or replace function public.ekaizen_submit_organization_request(
  p_name text,
  p_type text,
  p_email text,
  p_details jsonb default '{}'::jsonb
)
returns uuid
language plpgsql
security definer
set search_path = pg_catalog
as $$
declare
  v_id uuid;
begin
  if p_name is null or length(trim(p_name)) not between 2 and 200 then
    raise exception 'Enter a valid organization name.';
  end if;
  if p_type is null or p_type not in (
    'MUNICIPIO',
    'EMPRESA_RECICLAJE',
    'INSTITUCION_FINANCIERA',
    'EMPRESA_TRANSPORTE',
    'COMERCIO',
    'ONG_UNIVERSIDAD'
  ) then
    raise exception 'Select a valid organization type.';
  end if;
  if p_email is null or length(trim(p_email)) > 255 or position('@' in p_email) < 2 then
    raise exception 'Enter a valid contact email.';
  end if;
  if p_details is null or jsonb_typeof(p_details) <> 'object' then
    raise exception 'Organization details must be an object.';
  end if;

  insert into public.ekaizen_organizations (name, org_type, contact_email, details)
  values (trim(p_name), p_type, lower(trim(p_email)), p_details)
  returning id into v_id;

  return v_id;
end;
$$;

create or replace function public.ekaizen_list_available_rewards()
returns table(
  reward_id uuid,
  organization_name text,
  name text,
  description text,
  point_cost integer
)
language sql
stable
security definer
set search_path = pg_catalog
as $$
  select r.id, o.name, r.name, r.description, r.point_cost
  from public.ekaizen_rewards r
  join public.ekaizen_organizations o on o.id = r.organization_id
  where r.is_active
    and o.status = 'approved'
  order by r.point_cost, r.name
$$;

create or replace function public.ekaizen_get_org_context()
returns jsonb
language plpgsql
security definer
set search_path = pg_catalog
as $$
declare
  v_user_id uuid := auth.uid();
  v_email text;
  v_context jsonb;
begin
  if v_user_id is null then
    raise exception 'Sign in is required.';
  end if;

  select lower(u.email)
  into v_email
  from auth.users u
  where u.id = v_user_id
    and u.email_confirmed_at is not null;

  if v_email is null then
    return null;
  end if;

  update public.ekaizen_org_members m
  set user_id = v_user_id,
      member_status = 'active',
      updated_at = now()
  from public.ekaizen_organizations o
  where m.organization_id = o.id
    and m.id = (
      select candidate.id
      from public.ekaizen_org_members candidate
      join public.ekaizen_organizations candidate_org
        on candidate_org.id = candidate.organization_id
      where candidate.email = v_email
        and candidate.user_id is null
        and candidate.member_status = 'invited'
        and candidate.invite_expires_at > now()
        and candidate_org.status = 'approved'
        and candidate_org.contact_email <> v_email
      order by candidate.created_at
      limit 1
    )
    and m.email = v_email
    and m.user_id is null
    and m.member_status = 'invited'
    and m.invite_expires_at > now()
    and o.status = 'approved'
    and o.contact_email <> v_email
    and not exists (
      select 1
      from public.ekaizen_org_members current_membership
      where current_membership.user_id = v_user_id
        and current_membership.member_status = 'active'
    );

  insert into public.ekaizen_org_members as existing (
    organization_id, user_id, email, role, member_status
  )
  select o.id, v_user_id, v_email, 'owner', 'active'
  from public.ekaizen_organizations o
  where o.status = 'approved'
    and o.contact_email = v_email
    and not exists (
      select 1
      from public.ekaizen_org_members current_membership
      where current_membership.user_id = v_user_id
        and current_membership.member_status = 'active'
    )
  order by o.created_at
  limit 1
  on conflict (organization_id, email) do update
  set user_id = excluded.user_id,
      role = 'owner',
      member_status = 'active',
      updated_at = now()
  where existing.user_id is null
     or existing.user_id = excluded.user_id;

  select jsonb_build_object(
    'id', o.id,
    'name', o.name,
    'type', o.org_type,
    'contactEmail', o.contact_email,
    'details', o.details,
    'role', m.role,
    'allowedActivities', coalesce(
      (
        select jsonb_agg(r.activity_type order by r.activity_type)
        from public.ekaizen_activity_rules r
        where r.org_type = o.org_type
      ),
      '[]'::jsonb
    )
  )
  into v_context
  from public.ekaizen_org_members m
  join public.ekaizen_organizations o on o.id = m.organization_id
  where m.user_id = v_user_id
    and m.member_status = 'active'
    and o.status = 'approved'
  limit 1;

  return v_context;
end;
$$;

create or replace function public.ekaizen_update_org_profile(p_name text, p_contact_email text)
returns void
language plpgsql
security definer
set search_path = pg_catalog
as $$
declare
  v_org_id uuid := public.ekaizen_current_org_id();
begin
  if v_org_id is null or public.ekaizen_current_org_role() not in ('owner', 'admin') then
    raise exception 'Only organization owners and admins can edit the profile.';
  end if;
  if p_name is null or length(trim(p_name)) not between 2 and 200 then
    raise exception 'Enter a valid organization name.';
  end if;
  if p_contact_email is null or length(trim(p_contact_email)) > 255
     or position('@' in p_contact_email) < 2 then
    raise exception 'Enter a valid contact email.';
  end if;

  update public.ekaizen_organizations
  set name = trim(p_name),
      contact_email = lower(trim(p_contact_email)),
      updated_at = now()
  where id = v_org_id;
end;
$$;

create or replace function public.ekaizen_list_org_members()
returns table(member_id uuid, email text, role text, member_status text, created_at timestamptz)
language plpgsql
stable
security definer
set search_path = pg_catalog
as $$
declare
  v_org_id uuid := public.ekaizen_current_org_id();
begin
  if v_org_id is null or public.ekaizen_current_org_role() not in ('owner', 'admin') then
    raise exception 'Organization owner or admin access is required.';
  end if;
  return query
  select m.id, m.email, m.role, m.member_status, m.created_at
  from public.ekaizen_org_members m
  where m.organization_id = v_org_id
  order by case m.role when 'owner' then 0 when 'admin' then 1 else 2 end, m.created_at;
end;
$$;

create or replace function public.ekaizen_invite_org_member(p_email text, p_role text)
returns uuid
language plpgsql
security definer
set search_path = pg_catalog
as $$
declare
  v_org_id uuid := public.ekaizen_current_org_id();
  v_actor_role text := public.ekaizen_current_org_role();
  v_member_id uuid;
begin
  if v_org_id is null or v_actor_role not in ('owner', 'admin') then
    raise exception 'Organization owner or admin access is required.';
  end if;
  if p_role is null or p_role not in ('admin', 'operator', 'analyst')
     or (v_actor_role = 'admin' and p_role = 'admin') then
    raise exception 'You cannot assign that organization role.';
  end if;
  if p_email is null or length(trim(p_email)) > 255 or position('@' in p_email) < 2 then
    raise exception 'Enter a valid staff email.';
  end if;

  insert into public.ekaizen_org_members as existing (
    organization_id, email, role, member_status, invite_expires_at
  )
  values (v_org_id, lower(trim(p_email)), p_role, 'invited', now() + interval '7 days')
  on conflict (organization_id, email) do update
  set role = excluded.role,
      user_id = null,
      member_status = 'invited',
      invite_expires_at = now() + interval '7 days',
      updated_at = now()
  where existing.member_status = 'invited'
  returning id into v_member_id;

  if v_member_id is null then
    raise exception 'That email is already an active organization member.';
  end if;
  return v_member_id;
end;
$$;

create or replace function public.ekaizen_set_org_member_role(p_member_id uuid, p_role text)
returns void
language plpgsql
security definer
set search_path = pg_catalog
as $$
declare
  v_org_id uuid := public.ekaizen_current_org_id();
  v_actor_role text := public.ekaizen_current_org_role();
begin
  if v_org_id is null or v_actor_role not in ('owner', 'admin') then
    raise exception 'Organization owner or admin access is required.';
  end if;
  if p_role is null or p_role not in ('admin', 'operator', 'analyst')
     or (v_actor_role = 'admin' and p_role = 'admin') then
    raise exception 'You cannot assign that organization role.';
  end if;

  update public.ekaizen_org_members
  set role = p_role, updated_at = now()
  where id = p_member_id
    and organization_id = v_org_id
    and role <> 'owner';
  if not found then
    raise exception 'Organization member was not found or cannot be changed.';
  end if;
end;
$$;

create or replace function public.ekaizen_remove_org_member(p_member_id uuid)
returns void
language plpgsql
security definer
set search_path = pg_catalog
as $$
declare
  v_org_id uuid := public.ekaizen_current_org_id();
  v_actor_role text := public.ekaizen_current_org_role();
  v_target_role text;
begin
  if v_org_id is null or v_actor_role not in ('owner', 'admin') then
    raise exception 'Organization owner or admin access is required.';
  end if;

  select m.role into v_target_role
  from public.ekaizen_org_members m
  where m.id = p_member_id and m.organization_id = v_org_id;
  if v_target_role is null or v_target_role = 'owner'
     or (v_actor_role = 'admin' and v_target_role = 'admin') then
    raise exception 'Organization member cannot be removed.';
  end if;

  delete from public.ekaizen_org_members
  where id = p_member_id and organization_id = v_org_id;
end;
$$;

create or replace function public.ekaizen_list_campaigns()
returns table(
  campaign_id uuid,
  title text,
  description text,
  starts_at timestamptz,
  ends_at timestamptz,
  status text
)
language sql
stable
security definer
set search_path = pg_catalog
as $$
  select c.id, c.title, c.description, c.starts_at, c.ends_at, c.status
  from public.ekaizen_campaigns c
  where c.organization_id = public.ekaizen_current_org_id()
  order by c.starts_at desc
$$;

create or replace function public.ekaizen_save_campaign(
  p_campaign_id uuid,
  p_title text,
  p_description text,
  p_starts_at timestamptz,
  p_ends_at timestamptz,
  p_status text
)
returns uuid
language plpgsql
security definer
set search_path = pg_catalog
as $$
declare
  v_org_id uuid := public.ekaizen_current_org_id();
  v_id uuid;
begin
  if v_org_id is null or public.ekaizen_current_org_role() not in ('owner', 'admin', 'operator') then
    raise exception 'Organization manager access is required.';
  end if;
  if p_title is null or length(trim(p_title)) not between 2 and 160 then
    raise exception 'Enter a valid campaign title.';
  end if;
  if p_starts_at is null or p_ends_at is null or p_ends_at <= p_starts_at then
    raise exception 'Campaign end must be after its start.';
  end if;
  if p_status is null or p_status not in ('draft', 'active', 'archived') then
    raise exception 'Select a valid campaign status.';
  end if;

  if p_campaign_id is null then
    insert into public.ekaizen_campaigns (
      organization_id, title, description, starts_at, ends_at, status
    )
    values (
      v_org_id, trim(p_title), coalesce(p_description, ''), p_starts_at, p_ends_at, p_status
    )
    returning id into v_id;
  else
    update public.ekaizen_campaigns
    set title = trim(p_title),
        description = coalesce(p_description, ''),
        starts_at = p_starts_at,
        ends_at = p_ends_at,
        status = p_status,
        updated_at = now()
    where id = p_campaign_id and organization_id = v_org_id
    returning id into v_id;
    if v_id is null then
      raise exception 'Campaign was not found.';
    end if;
  end if;
  return v_id;
end;
$$;

create or replace function public.ekaizen_delete_campaign(p_campaign_id uuid)
returns void
language plpgsql
security definer
set search_path = pg_catalog
as $$
begin
  if public.ekaizen_current_org_id() is null
     or public.ekaizen_current_org_role() not in ('owner', 'admin', 'operator') then
    raise exception 'Organization manager access is required.';
  end if;
  delete from public.ekaizen_campaigns
  where id = p_campaign_id
    and organization_id = public.ekaizen_current_org_id();
  if not found then
    raise exception 'Campaign was not found.';
  end if;
end;
$$;

create or replace function public.ekaizen_list_rewards()
returns table(
  reward_id uuid,
  name text,
  description text,
  point_cost integer,
  is_active boolean
)
language sql
stable
security definer
set search_path = pg_catalog
as $$
  select r.id, r.name, r.description, r.point_cost, r.is_active
  from public.ekaizen_rewards r
  where r.organization_id = public.ekaizen_current_org_id()
  order by r.created_at desc
$$;

create or replace function public.ekaizen_save_reward(
  p_reward_id uuid,
  p_name text,
  p_description text,
  p_point_cost integer,
  p_is_active boolean
)
returns uuid
language plpgsql
security definer
set search_path = pg_catalog
as $$
declare
  v_org_id uuid := public.ekaizen_current_org_id();
  v_id uuid;
begin
  if v_org_id is null or public.ekaizen_current_org_role() not in ('owner', 'admin', 'operator') then
    raise exception 'Organization manager access is required.';
  end if;
  if p_name is null or length(trim(p_name)) not between 2 and 160 then
    raise exception 'Enter a valid reward name.';
  end if;
  if p_point_cost is null or p_point_cost <= 0 then
    raise exception 'Reward cost must be greater than zero.';
  end if;

  if p_reward_id is null then
    insert into public.ekaizen_rewards (
      organization_id, name, description, point_cost, is_active
    )
    values (
      v_org_id, trim(p_name), coalesce(p_description, ''), p_point_cost, coalesce(p_is_active, true)
    )
    returning id into v_id;
  else
    update public.ekaizen_rewards
    set name = trim(p_name),
        description = coalesce(p_description, ''),
        point_cost = p_point_cost,
        is_active = coalesce(p_is_active, true),
        updated_at = now()
    where id = p_reward_id and organization_id = v_org_id
    returning id into v_id;
    if v_id is null then
      raise exception 'Reward was not found.';
    end if;
  end if;
  return v_id;
end;
$$;

create or replace function public.ekaizen_delete_reward(p_reward_id uuid)
returns void
language plpgsql
security definer
set search_path = pg_catalog
as $$
begin
  if public.ekaizen_current_org_id() is null
     or public.ekaizen_current_org_role() not in ('owner', 'admin', 'operator') then
    raise exception 'Organization manager access is required.';
  end if;
  delete from public.ekaizen_rewards
  where id = p_reward_id
    and organization_id = public.ekaizen_current_org_id();
  if not found then
    raise exception 'Reward was not found.';
  end if;
end;
$$;

create or replace function public.ekaizen_get_org_impact()
returns jsonb
language plpgsql
stable
security definer
set search_path = pg_catalog
as $$
declare
  v_org_id uuid := public.ekaizen_current_org_id();
  v_activities jsonb;
  v_total bigint;
  v_points bigint;
begin
  if v_org_id is null then
    raise exception 'Organization access is required.';
  end if;

  select coalesce(jsonb_agg(jsonb_build_object(
    'activity', summary.activity_type,
    'count', summary.activity_count,
    'points', summary.points_awarded
  ) order by summary.activity_type), '[]'::jsonb)
  into v_activities
  from (
    select l.activity_type, count(*) as activity_count, sum(l.points) as points_awarded
    from public.ekaizen_point_ledger l
    where l.organization_id = v_org_id
    group by l.activity_type
  ) summary;

  select count(*), coalesce(sum(l.points), 0)
  into v_total, v_points
  from public.ekaizen_point_ledger l
  where l.organization_id = v_org_id;

  return jsonb_build_object(
    'verifiedActivities', v_total,
    'pointsAwarded', v_points,
    'byActivity', v_activities
  );
end;
$$;

create or replace function public.ekaizen_issue_activity_code(p_activity_type text)
returns jsonb
language plpgsql
security definer
set search_path = pg_catalog
as $$
declare
  v_user_id uuid := auth.uid();
  v_code public.ekaizen_activity_codes%rowtype;
begin
  if v_user_id is null then
    raise exception 'Sign in is required.';
  end if;
  perform 1
  from auth.users u
  where u.id = v_user_id
  for update;
  if p_activity_type is null
     or p_activity_type not in ('recycling', 'public_transport', 'campaign') then
    raise exception 'Select a valid activity.';
  end if;
  if (
    select count(*)
    from public.ekaizen_activity_codes c
    where c.user_id = v_user_id
      and c.issued_at > now() - interval '10 minutes'
  ) >= 20 then
    raise exception 'Too many codes have been requested. Try again later.';
  end if;

  update public.ekaizen_activity_codes
  set revoked_at = now()
  where user_id = v_user_id
    and used_at is null
    and revoked_at is null
    and expires_at > now();

  insert into public.ekaizen_activity_codes (user_id, activity_type, expires_at)
  values (v_user_id, p_activity_type, now() + interval '5 minutes')
  returning * into v_code;

  return jsonb_build_object(
    'version', 1,
    'app', 'eKaizen',
    'action', v_code.activity_type,
    'accountId', v_code.user_id,
    'code', v_code.token,
    'expiresAt', v_code.expires_at
  );
end;
$$;

create or replace function public.ekaizen_verify_activity_code(p_code uuid)
returns jsonb
language plpgsql
security definer
set search_path = pg_catalog
as $$
declare
  v_org_id uuid := public.ekaizen_current_org_id();
  v_actor_role text := public.ekaizen_current_org_role();
  v_org_type text;
  v_code public.ekaizen_activity_codes%rowtype;
  v_points integer;
begin
  if v_org_id is null or v_actor_role not in ('owner', 'admin', 'operator') then
    raise exception 'Organization verifier access is required.';
  end if;

  select o.org_type into v_org_type
  from public.ekaizen_organizations o
  where o.id = v_org_id;

  select c.* into v_code
  from public.ekaizen_activity_codes c
  where c.token = p_code
  for update;

  if not found then
    raise exception 'Code not found.';
  end if;
  if v_code.used_at is not null then
    raise exception 'This code has already been used.';
  end if;
  if v_code.revoked_at is not null or v_code.expires_at <= now() then
    raise exception 'This code has expired.';
  end if;

  select r.points into v_points
  from public.ekaizen_activity_rules r
  where r.org_type = v_org_type
    and r.activity_type = v_code.activity_type;
  if not found then
    raise exception 'Your organization is not authorized to verify this activity.';
  end if;

  update public.ekaizen_activity_codes
  set used_at = now(),
      verified_by_organization_id = v_org_id
  where id = v_code.id;

  insert into public.ekaizen_point_ledger (
    user_id, organization_id, activity_code_id, activity_type, points
  )
  values (
    v_code.user_id, v_org_id, v_code.id, v_code.activity_type, v_points
  );

  return jsonb_build_object(
    'accountId', v_code.user_id,
    'activity', v_code.activity_type,
    'pointsAwarded', v_points,
    'verifiedAt', now()
  );
end;
$$;

create or replace function public.ekaizen_claim_reward(p_reward_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = pg_catalog
as $$
declare
  v_user_id uuid := auth.uid();
  v_reward public.ekaizen_rewards%rowtype;
  v_organization_name text;
  v_balance bigint;
  v_token uuid;
begin
  if v_user_id is null then
    raise exception 'Sign in is required.';
  end if;

  perform 1
  from auth.users u
  where u.id = v_user_id
  for update;

  if (
    select count(*)
    from public.ekaizen_reward_redemptions d
    where d.user_id = v_user_id
      and d.issued_at > now() - interval '10 minutes'
  ) >= 20 then
    raise exception 'Too many reward codes have been requested. Try again later.';
  end if;

  select r.* into v_reward
  from public.ekaizen_rewards r
  join public.ekaizen_organizations o on o.id = r.organization_id
  where r.id = p_reward_id
    and r.is_active
    and o.status = 'approved'
  for update of r;

  if not found then
    raise exception 'This reward is no longer available.';
  end if;

  select o.name into v_organization_name
  from public.ekaizen_organizations o
  where o.id = v_reward.organization_id;

  select
    coalesce((select sum(l.points) from public.ekaizen_point_ledger l where l.user_id = v_user_id), 0)
    - coalesce((
      select sum(d.point_cost)
      from public.ekaizen_reward_redemptions d
      where d.user_id = v_user_id and d.status <> 'cancelled'
    ), 0)
  into v_balance;

  if v_balance < v_reward.point_cost then
    raise exception 'You do not have enough EcoPoints for this reward.';
  end if;

  insert into public.ekaizen_reward_redemptions (
    user_id, organization_id, reward_id, reward_name, point_cost
  )
  values (
    v_user_id, v_reward.organization_id, v_reward.id, v_reward.name, v_reward.point_cost
  )
  returning token into v_token;

  return jsonb_build_object(
    'version', 1,
    'app', 'eKaizen',
    'kind', 'reward_redemption',
    'code', v_token,
    'rewardName', v_reward.name,
    'organizationName', v_organization_name,
    'pointsCost', v_reward.point_cost,
    'pointsRemaining', v_balance - v_reward.point_cost
  );
end;
$$;

create or replace function public.ekaizen_list_my_redemptions()
returns table(
  redemption_id uuid,
  token uuid,
  organization_name text,
  reward_name text,
  point_cost integer,
  status text,
  issued_at timestamptz,
  redeemed_at timestamptz
)
language sql
stable
security definer
set search_path = pg_catalog
as $$
  select
    d.id,
    case when d.status = 'issued' then d.token else null end,
    o.name,
    d.reward_name,
    d.point_cost,
    d.status,
    d.issued_at,
    d.redeemed_at
  from public.ekaizen_reward_redemptions d
  join public.ekaizen_organizations o on o.id = d.organization_id
  where d.user_id = auth.uid()
  order by d.issued_at desc
$$;

create or replace function public.ekaizen_cancel_reward_redemption(p_redemption_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = pg_catalog
as $$
declare
  v_user_id uuid := auth.uid();
  v_redemption public.ekaizen_reward_redemptions%rowtype;
  v_balance bigint;
begin
  if v_user_id is null then
    raise exception 'Sign in is required.';
  end if;

  perform 1
  from auth.users u
  where u.id = v_user_id
  for update;

  select d.* into v_redemption
  from public.ekaizen_reward_redemptions d
  where d.id = p_redemption_id
    and d.user_id = v_user_id
  for update;

  if not found then
    raise exception 'Reward redemption was not found.';
  end if;
  if v_redemption.status <> 'issued' then
    raise exception 'Only an unused reward code can be cancelled.';
  end if;

  update public.ekaizen_reward_redemptions
  set status = 'cancelled'
  where id = v_redemption.id;

  select
    coalesce((select sum(l.points) from public.ekaizen_point_ledger l where l.user_id = v_user_id), 0)
    - coalesce((
      select sum(d.point_cost)
      from public.ekaizen_reward_redemptions d
      where d.user_id = v_user_id and d.status <> 'cancelled'
    ), 0)
  into v_balance;

  return jsonb_build_object('pointsRemaining', v_balance);
end;
$$;

create or replace function public.ekaizen_verify_reward_redemption(p_code uuid)
returns jsonb
language plpgsql
security definer
set search_path = pg_catalog
as $$
declare
  v_org_id uuid := public.ekaizen_current_org_id();
  v_actor_role text := public.ekaizen_current_org_role();
  v_member_id uuid;
  v_redemption public.ekaizen_reward_redemptions%rowtype;
begin
  if v_org_id is null or v_actor_role not in ('owner', 'admin', 'operator') then
    raise exception 'Organization verifier access is required.';
  end if;

  select m.id into v_member_id
  from public.ekaizen_org_members m
  where m.organization_id = v_org_id
    and m.user_id = auth.uid()
    and m.member_status = 'active'
  for update;

  if v_member_id is null then
    raise exception 'Active organization membership is required.';
  end if;

  select d.* into v_redemption
  from public.ekaizen_reward_redemptions d
  where d.token = p_code
  for update;

  if not found then
    raise exception 'Reward code not found.';
  end if;
  if v_redemption.organization_id <> v_org_id then
    raise exception 'This reward code belongs to a different organization.';
  end if;
  if v_redemption.status = 'redeemed' then
    raise exception 'This reward code has already been used.';
  end if;
  if v_redemption.status = 'cancelled' then
    raise exception 'This reward code has been cancelled.';
  end if;

  update public.ekaizen_reward_redemptions
  set status = 'redeemed',
      redeemed_at = now(),
      verified_by_member_id = v_member_id
  where id = v_redemption.id;

  return jsonb_build_object(
    'rewardName', v_redemption.reward_name,
    'pointsCost', v_redemption.point_cost,
    'redeemedAt', now()
  );
end;
$$;

create or replace function public.ekaizen_get_my_points()
returns integer
language plpgsql
stable
security definer
set search_path = pg_catalog
as $$
declare
  v_user_id uuid := auth.uid();
  v_points integer;
begin
  if v_user_id is null then
    raise exception 'Sign in is required.';
  end if;
  select (
    coalesce((select sum(l.points) from public.ekaizen_point_ledger l where l.user_id = v_user_id), 0)
    - coalesce((
      select sum(d.point_cost)
      from public.ekaizen_reward_redemptions d
      where d.user_id = v_user_id and d.status <> 'cancelled'
    ), 0)
  )::integer
  into v_points;
  return v_points;
end;
$$;

revoke all on function public.ekaizen_current_org_id() from public, anon, authenticated;
revoke all on function public.ekaizen_current_org_role() from public, anon, authenticated;
revoke all on function public.ekaizen_submit_organization_request(text, text, text, jsonb) from public, anon, authenticated;
revoke all on function public.ekaizen_get_org_context() from public, anon, authenticated;
revoke all on function public.ekaizen_update_org_profile(text, text) from public, anon, authenticated;
revoke all on function public.ekaizen_list_org_members() from public, anon, authenticated;
revoke all on function public.ekaizen_invite_org_member(text, text) from public, anon, authenticated;
revoke all on function public.ekaizen_set_org_member_role(uuid, text) from public, anon, authenticated;
revoke all on function public.ekaizen_remove_org_member(uuid) from public, anon, authenticated;
revoke all on function public.ekaizen_list_campaigns() from public, anon, authenticated;
revoke all on function public.ekaizen_save_campaign(uuid, text, text, timestamptz, timestamptz, text) from public, anon, authenticated;
revoke all on function public.ekaizen_delete_campaign(uuid) from public, anon, authenticated;
revoke all on function public.ekaizen_list_rewards() from public, anon, authenticated;
revoke all on function public.ekaizen_save_reward(uuid, text, text, integer, boolean) from public, anon, authenticated;
revoke all on function public.ekaizen_delete_reward(uuid) from public, anon, authenticated;
revoke all on function public.ekaizen_get_org_impact() from public, anon, authenticated;
revoke all on function public.ekaizen_issue_activity_code(text) from public, anon, authenticated;
revoke all on function public.ekaizen_verify_activity_code(uuid) from public, anon, authenticated;
revoke all on function public.ekaizen_claim_reward(uuid) from public, anon, authenticated;
revoke all on function public.ekaizen_list_my_redemptions() from public, anon, authenticated;
revoke all on function public.ekaizen_cancel_reward_redemption(uuid) from public, anon, authenticated;
revoke all on function public.ekaizen_verify_reward_redemption(uuid) from public, anon, authenticated;
revoke all on function public.ekaizen_get_my_points() from public, anon, authenticated;
revoke all on function public.ekaizen_list_available_rewards() from public, anon, authenticated;

grant execute on function public.ekaizen_submit_organization_request(text, text, text, jsonb) to anon, authenticated;
grant execute on function public.ekaizen_get_org_context() to authenticated;
grant execute on function public.ekaizen_update_org_profile(text, text) to authenticated;
grant execute on function public.ekaizen_list_org_members() to authenticated;
grant execute on function public.ekaizen_invite_org_member(text, text) to authenticated;
grant execute on function public.ekaizen_set_org_member_role(uuid, text) to authenticated;
grant execute on function public.ekaizen_remove_org_member(uuid) to authenticated;
grant execute on function public.ekaizen_list_campaigns() to authenticated;
grant execute on function public.ekaizen_save_campaign(uuid, text, text, timestamptz, timestamptz, text) to authenticated;
grant execute on function public.ekaizen_delete_campaign(uuid) to authenticated;
grant execute on function public.ekaizen_list_rewards() to authenticated;
grant execute on function public.ekaizen_save_reward(uuid, text, text, integer, boolean) to authenticated;
grant execute on function public.ekaizen_delete_reward(uuid) to authenticated;
grant execute on function public.ekaizen_get_org_impact() to authenticated;
grant execute on function public.ekaizen_issue_activity_code(text) to authenticated;
grant execute on function public.ekaizen_verify_activity_code(uuid) to authenticated;
grant execute on function public.ekaizen_claim_reward(uuid) to authenticated;
grant execute on function public.ekaizen_list_my_redemptions() to authenticated;
grant execute on function public.ekaizen_cancel_reward_redemption(uuid) to authenticated;
grant execute on function public.ekaizen_verify_reward_redemption(uuid) to authenticated;
grant execute on function public.ekaizen_get_my_points() to authenticated;
grant execute on function public.ekaizen_list_available_rewards() to authenticated;

notify pgrst, 'reload schema';


-- ===== Fuente: supabase/migrations/20261213000100_01_identidad.sql =====

create table public.actor (
  id uuid primary key default gen_random_uuid(),
  actor_tipo text not null check (actor_tipo in ('usuario', 'organizacion'))
);

create table public.usuario (
  actor_id uuid primary key references public.actor(id) on delete cascade,
  auth_user_id uuid not null unique references auth.users(id) on delete cascade,
  email text not null,
  nombre text,
  apellidos text,
  telefono text,
  estado_cuenta text not null default 'activo',
  creacion_cuenta timestamptz not null default now()
);

create or replace function public.validar_tipo_actor()
returns trigger
language plpgsql
set search_path = pg_catalog, public
as $$
declare
  v_tipo text;
  v_esperado text := case tg_table_name
    when 'usuario' then 'usuario'
    else 'organizacion' end;
  v_actor uuid := case tg_table_name
    when 'usuario' then new.actor_id
    else new.actor_id end;
begin
  select a.actor_tipo into v_tipo from public.actor a where a.id = v_actor;
  if v_tipo is distinct from v_esperado then
    raise exception 'El actor % debe tener actor_tipo=%.', v_actor, v_esperado;
  end if;
  return new;
end;
$$;

create trigger usuario_tipo_actor
before insert or update of actor_id on public.usuario
for each row execute function public.validar_tipo_actor();

create or replace function public.crear_usuario_desde_auth()
returns trigger
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
begin
  insert into public.actor (id, actor_tipo) values (new.id, 'usuario');
  insert into public.usuario (
    actor_id, auth_user_id, email, nombre, apellidos, telefono
  )
  values (
    new.id,
    new.id,
    coalesce(new.email, ''),
    new.raw_user_meta_data ->> 'nombre',
    new.raw_user_meta_data ->> 'apellidos',
    new.raw_user_meta_data ->> 'telefono'
  );
  return new;
end;
$$;

create trigger auth_user_crear_actor
after insert on auth.users
for each row execute function public.crear_usuario_desde_auth();

insert into public.actor (id, actor_tipo)
select u.id, 'usuario'
from auth.users u
on conflict (id) do nothing;

insert into public.usuario (actor_id, auth_user_id, email, nombre, apellidos, telefono)
select
  u.id,
  u.id,
  coalesce(u.email, ''),
  u.raw_user_meta_data ->> 'nombre',
  u.raw_user_meta_data ->> 'apellidos',
  u.raw_user_meta_data ->> 'telefono'
from auth.users u
on conflict (auth_user_id) do nothing;

create table public.organizacion (
  actor_id uuid primary key references public.actor(id) on delete cascade,
  tipo text not null check (tipo in (
    'MUNICIPIO',
    'EMPRESA_RECICLAJE',
    'INSTITUCION_FINANCIERA',
    'EMPRESA_TRANSPORTE',
    'COMERCIO',
    'ONG_UNIVERSIDAD'
  )),
  nombre text not null check (length(trim(nombre)) between 2 and 200),
  email_contacto text not null,
  estado text not null default 'pendiente'
    check (estado in ('pendiente', 'aprobada', 'suspendida')),
  detalles text not null default '',
  creada_en timestamptz not null default now(),
  actualizada_en timestamptz not null default now(),
  unique (actor_id, tipo)
);

create trigger organizacion_tipo_actor
before insert or update of actor_id on public.organizacion
for each row execute function public.validar_tipo_actor();

create table public.municipio (
  organizacion_id uuid primary key,
  tipo text not null default 'MUNICIPIO' check (tipo = 'MUNICIPIO'),
  entidad_federativa text not null default '',
  clave_inegi text,
  foreign key (organizacion_id, tipo)
    references public.organizacion(actor_id, tipo) on delete cascade
);

create table public.empresa_reciclaje (
  organizacion_id uuid primary key,
  tipo text not null default 'EMPRESA_RECICLAJE' check (tipo = 'EMPRESA_RECICLAJE'),
  materiales_aceptados text,
  capacidad_kg numeric check (capacidad_kg is null or capacidad_kg >= 0),
  foreign key (organizacion_id, tipo)
    references public.organizacion(actor_id, tipo) on delete cascade
);

create table public.institucion_financiera (
  organizacion_id uuid primary key,
  tipo text not null default 'INSTITUCION_FINANCIERA'
    check (tipo = 'INSTITUCION_FINANCIERA'),
  clave_regulatoria text,
  tipo_servicio text,
  foreign key (organizacion_id, tipo)
    references public.organizacion(actor_id, tipo) on delete cascade
);

create table public.empresa_transporte (
  organizacion_id uuid primary key,
  tipo text not null default 'EMPRESA_TRANSPORTE' check (tipo = 'EMPRESA_TRANSPORTE'),
  modo_transporte text not null default '',
  concesion text,
  foreign key (organizacion_id, tipo)
    references public.organizacion(actor_id, tipo) on delete cascade
);

create table public.comercio (
  organizacion_id uuid primary key,
  tipo text not null default 'COMERCIO' check (tipo = 'COMERCIO'),
  giro text,
  rfc text,
  foreign key (organizacion_id, tipo)
    references public.organizacion(actor_id, tipo) on delete cascade
);

create table public.ong_universidad (
  organizacion_id uuid primary key,
  tipo text not null default 'ONG_UNIVERSIDAD' check (tipo = 'ONG_UNIVERSIDAD'),
  tipo_institucion text,
  sector text,
  foreign key (organizacion_id, tipo)
    references public.organizacion(actor_id, tipo) on delete cascade
);

create or replace function public.verificar_organizacion_total()
returns trigger
language plpgsql
set search_path = pg_catalog, public
as $$
declare
  v_id uuid;
begin
  if tg_table_name = 'organizacion' then
    v_id := coalesce(new.actor_id, old.actor_id);
  else
    v_id := coalesce(new.organizacion_id, old.organizacion_id);
  end if;
  if exists (select 1 from public.organizacion o where o.actor_id = v_id)
     and not (
       exists (select 1 from public.municipio s where s.organizacion_id = v_id)
       or exists (select 1 from public.empresa_reciclaje s where s.organizacion_id = v_id)
       or exists (select 1 from public.institucion_financiera s where s.organizacion_id = v_id)
       or exists (select 1 from public.empresa_transporte s where s.organizacion_id = v_id)
       or exists (select 1 from public.comercio s where s.organizacion_id = v_id)
       or exists (select 1 from public.ong_universidad s where s.organizacion_id = v_id)
     ) then
    raise exception 'La organización % debe tener exactamente un subtipo.', v_id;
  end if;
  return null;
end;
$$;

create constraint trigger organizacion_especializacion_total
after insert or update on public.organizacion
deferrable initially deferred
for each row execute function public.verificar_organizacion_total();

create constraint trigger municipio_especializacion_total
after insert or update or delete on public.municipio
deferrable initially deferred
for each row execute function public.verificar_organizacion_total();
create constraint trigger reciclaje_especializacion_total
after insert or update or delete on public.empresa_reciclaje
deferrable initially deferred
for each row execute function public.verificar_organizacion_total();
create constraint trigger financiera_especializacion_total
after insert or update or delete on public.institucion_financiera
deferrable initially deferred
for each row execute function public.verificar_organizacion_total();
create constraint trigger transporte_especializacion_total
after insert or update or delete on public.empresa_transporte
deferrable initially deferred
for each row execute function public.verificar_organizacion_total();
create constraint trigger comercio_especializacion_total
after insert or update or delete on public.comercio
deferrable initially deferred
for each row execute function public.verificar_organizacion_total();
create constraint trigger ong_especializacion_total
after insert or update or delete on public.ong_universidad
deferrable initially deferred
for each row execute function public.verificar_organizacion_total();

create table public.org_members (
  id uuid primary key default gen_random_uuid(),
  organizacion_id uuid not null references public.organizacion(actor_id) on delete cascade,
  usuario_id uuid references public.usuario(actor_id) on delete cascade,
  email text not null,
  rol text not null check (rol in ('owner', 'admin', 'operator', 'analyst')),
  estado text not null default 'invitado' check (estado in ('invitado', 'activo')),
  invitacion_expira_en timestamptz,
  creado_en timestamptz not null default now(),
  actualizado_en timestamptz not null default now(),
  unique (organizacion_id, email)
);

create unique index org_members_un_usuario_activo
  on public.org_members(usuario_id)
  where usuario_id is not null and estado = 'activo';

create table public.dispositivo (
  id uuid primary key default gen_random_uuid(),
  usuario_id uuid not null references public.usuario(actor_id) on delete cascade,
  tipo_disp text not null,
  identificador text not null,
  activo boolean not null default true,
  ultimo_acceso timestamptz,
  unique (tipo_disp, identificador)
);

insert into public.actor (id, actor_tipo)
select o.id, 'organizacion' from public.ekaizen_organizations o
on conflict (id) do nothing;

insert into public.organizacion (
  actor_id, tipo, nombre, email_contacto, estado, detalles,
  creada_en, actualizada_en
)
select
  o.id,
  o.org_type,
  o.name,
  o.contact_email,
  case o.status when 'approved' then 'aprobada'
    when 'suspended' then 'suspendida' else 'pendiente' end,
  coalesce(o.details ->> 'description', ''),
  o.created_at,
  o.updated_at
from public.ekaizen_organizations o
on conflict (actor_id) do nothing;

insert into public.municipio (organizacion_id, entidad_federativa, clave_inegi)
select id, coalesce(details ->> 'entidad_federativa', ''), details ->> 'clave_inegi'
from public.ekaizen_organizations where org_type = 'MUNICIPIO'
on conflict (organizacion_id) do nothing;
insert into public.empresa_reciclaje (organizacion_id, materiales_aceptados, capacidad_kg)
select id, details ->> 'materiales_aceptados',
  nullif(details ->> 'capacidad_kg', '')::numeric
from public.ekaizen_organizations where org_type = 'EMPRESA_RECICLAJE'
on conflict (organizacion_id) do nothing;
insert into public.institucion_financiera (organizacion_id, clave_regulatoria, tipo_servicio)
select id, details ->> 'clave_regulatoria', details ->> 'tipo_servicio'
from public.ekaizen_organizations where org_type = 'INSTITUCION_FINANCIERA'
on conflict (organizacion_id) do nothing;
insert into public.empresa_transporte (organizacion_id, modo_transporte, concesion)
select id, coalesce(details ->> 'modo_transporte', ''), details ->> 'concesion'
from public.ekaizen_organizations where org_type = 'EMPRESA_TRANSPORTE'
on conflict (organizacion_id) do nothing;
insert into public.comercio (organizacion_id, giro, rfc)
select id, details ->> 'giro', details ->> 'rfc'
from public.ekaizen_organizations where org_type = 'COMERCIO'
on conflict (organizacion_id) do nothing;
insert into public.ong_universidad (organizacion_id, tipo_institucion, sector)
select id, details ->> 'tipo_institucion', details ->> 'sector'
from public.ekaizen_organizations where org_type = 'ONG_UNIVERSIDAD'
on conflict (organizacion_id) do nothing;

insert into public.org_members (
  id, organizacion_id, usuario_id, email, rol, estado, invitacion_expira_en,
  creado_en, actualizado_en
)
select
  m.id,
  m.organization_id,
  m.user_id,
  m.email,
  m.role,
  case m.member_status when 'active' then 'activo' else 'invitado' end,
  m.invite_expires_at,
  m.created_at,
  m.updated_at
from public.ekaizen_org_members m
on conflict (id) do nothing;

comment on constraint organizacion_especializacion_total on public.organizacion is
  'Totalidad: constraint trigger diferido comprueba que exista un subtipo al confirmar la transacción.';
comment on table public.organizacion is
  'Disyunción: tipo + FK compuesta en cada subtipo impiden especializar una organización en otro tipo.';

create or replace function public.ekaizen_submit_organization_request(
  p_name text,
  p_type text,
  p_email text,
  p_details jsonb default '{}'::jsonb
)
returns uuid
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
declare
  v_id uuid := gen_random_uuid();
begin
  if p_name is null or length(trim(p_name)) not between 2 and 200 then
    raise exception 'Enter a valid organization name.';
  end if;
  if p_email is null or length(trim(p_email)) > 255 or position('@' in p_email) < 2 then
    raise exception 'Enter a valid contact email.';
  end if;
  if p_details is null or jsonb_typeof(p_details) <> 'object' then
    raise exception 'Organization details must be an object.';
  end if;

  insert into public.actor (id, actor_tipo) values (v_id, 'organizacion');
  insert into public.organizacion (actor_id, tipo, nombre, email_contacto, detalles)
  values (v_id, p_type, trim(p_name), lower(trim(p_email)),
    coalesce(p_details ->> 'description', ''));

  case p_type
    when 'MUNICIPIO' then
      insert into public.municipio (organizacion_id, entidad_federativa, clave_inegi)
      values (v_id, coalesce(p_details ->> 'entidad_federativa', ''),
        p_details ->> 'clave_inegi');
    when 'EMPRESA_RECICLAJE' then
      insert into public.empresa_reciclaje (organizacion_id, materiales_aceptados, capacidad_kg)
      values (v_id, p_details ->> 'materiales_aceptados',
        nullif(p_details ->> 'capacidad_kg', '')::numeric);
    when 'INSTITUCION_FINANCIERA' then
      insert into public.institucion_financiera (organizacion_id, clave_regulatoria, tipo_servicio)
      values (v_id, p_details ->> 'clave_regulatoria', p_details ->> 'tipo_servicio');
    when 'EMPRESA_TRANSPORTE' then
      insert into public.empresa_transporte (organizacion_id, modo_transporte, concesion)
      values (v_id, coalesce(p_details ->> 'modo_transporte', ''), p_details ->> 'concesion');
    when 'COMERCIO' then
      insert into public.comercio (organizacion_id, giro, rfc)
      values (v_id, p_details ->> 'giro', p_details ->> 'rfc');
    when 'ONG_UNIVERSIDAD' then
      insert into public.ong_universidad (organizacion_id, tipo_institucion, sector)
      values (v_id, p_details ->> 'tipo_institucion', p_details ->> 'sector');
    else
      raise exception 'Select a valid organization type.';
  end case;
  return v_id;
end;
$$;

revoke all on function public.crear_usuario_desde_auth() from public, anon, authenticated;
revoke all on function public.validar_tipo_actor() from public, anon, authenticated;
revoke all on function public.verificar_organizacion_total() from public, anon, authenticated;
revoke all on function public.ekaizen_submit_organization_request(text, text, text, jsonb)
  from public, anon, authenticated;
grant execute on function public.ekaizen_submit_organization_request(text, text, text, jsonb)
  to anon, authenticated;


-- ===== Fuente: supabase/migrations/20261213000200_02_acciones.sql =====

create table public.tipo_accion (
  id uuid primary key default gen_random_uuid(),
  nombre text not null unique,
  categoria text not null,
  unidad text not null,
  factor_impacto numeric not null default 1,
  vigente boolean not null default true
);

insert into public.tipo_accion (nombre, categoria, unidad, factor_impacto)
values
  ('reciclaje', 'residuos', 'kg', 1),
  ('movilidad', 'transporte', 'viaje', 1),
  ('campana', 'participacion', 'evento', 1);

create table public.campana (
  id uuid primary key default gen_random_uuid(),
  organizacion_id uuid not null references public.organizacion(actor_id) on delete cascade,
  nombre text not null check (length(trim(nombre)) between 2 and 160),
  descripcion text not null default '',
  fecha_inicio timestamptz not null,
  fecha_fin timestamptz not null,
  estado text not null default 'borrador'
    check (estado in ('borrador', 'activa', 'archivada')),
  creada_en timestamptz not null default now(),
  actualizada_en timestamptz not null default now(),
  check (fecha_fin > fecha_inicio)
);

create table public.regla_recompensa (
  id uuid primary key default gen_random_uuid(),
  tipo_accion_id uuid not null references public.tipo_accion(id),
  organizacion_id uuid references public.organizacion(actor_id) on delete cascade,
  campana_id uuid references public.campana(id) on delete cascade,
  puntos_por_unidad numeric not null check (puntos_por_unidad > 0),
  vigente boolean not null default true,
  creada_en timestamptz not null default now()
);

create index regla_recompensa_busqueda
  on public.regla_recompensa(tipo_accion_id, organizacion_id, campana_id)
  where vigente;

insert into public.regla_recompensa (
  tipo_accion_id, puntos_por_unidad
)
select id, case nombre
  when 'reciclaje' then 10
  when 'movilidad' then 5
  when 'campana' then 15
end
from public.tipo_accion;

create table public.accion_sostenible (
  id uuid primary key default gen_random_uuid(),
  usuario_id uuid not null references public.usuario(actor_id) on delete cascade,
  organizacion_id uuid not null references public.organizacion(actor_id) on delete restrict,
  tipo_accion_id uuid not null references public.tipo_accion(id),
  fecha_accion timestamptz not null default now(),
  verificada_en timestamptz,
  cantidad numeric not null default 1 check (cantidad > 0)
);

create index accion_sostenible_usuario_fecha
  on public.accion_sostenible(usuario_id, fecha_accion desc);
create index accion_sostenible_organizacion_fecha
  on public.accion_sostenible(organizacion_id, fecha_accion desc);

create table public.accion_reciclaje (
  accion_id uuid primary key references public.accion_sostenible(id) on delete cascade,
  peso_kg numeric not null check (peso_kg > 0),
  material text not null,
  piezas integer check (piezas is null or piezas >= 0),
  estado_verificacion text not null default 'verificada'
    check (estado_verificacion in ('pendiente', 'verificada', 'rechazada'))
);

create table public.accion_campana (
  accion_id uuid primary key references public.accion_sostenible(id) on delete cascade,
  campana_id uuid references public.campana(id) on delete restrict
);

create table public.accion_movilidad (
  accion_id uuid primary key references public.accion_sostenible(id) on delete cascade,
  viaje_id uuid
);

create table public.codigo_actividad (
  id uuid primary key default gen_random_uuid(),
  token uuid not null unique default gen_random_uuid(),
  usuario_id uuid not null references public.usuario(actor_id) on delete cascade,
  tipo_accion_id uuid not null references public.tipo_accion(id),
  emitido_en timestamptz not null default now(),
  expira_en timestamptz not null,
  usado_en timestamptz,
  revocado_en timestamptz,
  verificado_por_organizacion_id uuid references public.organizacion(actor_id) on delete set null,
  accion_id uuid unique references public.accion_sostenible(id) on delete set null,
  datos jsonb not null default '{}'::jsonb check (jsonb_typeof(datos) = 'object'),
  check (expira_en > emitido_en)
);

create index codigo_actividad_usuario_expiracion
  on public.codigo_actividad(usuario_id, expira_en)
  where usado_en is null and revocado_en is null;
create index codigo_actividad_usuario_emitido
  on public.codigo_actividad(usuario_id, emitido_en desc);

insert into public.campana (
  id, organizacion_id, nombre, descripcion, fecha_inicio, fecha_fin, estado,
  creada_en, actualizada_en
)
select
  c.id, c.organization_id, c.title, c.description, c.starts_at, c.ends_at,
  case c.status when 'active' then 'activa' when 'archived' then 'archivada'
    else 'borrador' end,
  c.created_at, c.updated_at
from public.ekaizen_campaigns c
on conflict (id) do nothing;


-- ===== Fuente: supabase/migrations/20261213000300_03_puntos.sql =====

create table public.transaccion_puntos (
  id uuid primary key default gen_random_uuid(),
  usuario_id uuid not null references public.usuario(actor_id) on delete cascade,
  puntos integer not null check (puntos <> 0),
  fecha timestamptz not null default now()
);

create index transaccion_puntos_usuario_fecha
  on public.transaccion_puntos(usuario_id, fecha desc);

create table public.recompensa (
  id uuid primary key default gen_random_uuid(),
  organizacion_id uuid not null references public.organizacion(actor_id) on delete cascade,
  nombre text not null check (length(trim(nombre)) between 2 and 160),
  descripcion text not null default '',
  categoria text not null default 'general',
  costo_puntos integer not null check (costo_puntos > 0),
  stock integer check (stock is null or stock >= 0),
  vigente boolean not null default true,
  creada_en timestamptz not null default now(),
  actualizada_en timestamptz not null default now()
);

create table public.canje (
  id uuid primary key default gen_random_uuid(),
  usuario_id uuid not null references public.usuario(actor_id) on delete cascade,
  recompensa_id uuid references public.recompensa(id) on delete set null,
  organizacion_id uuid not null references public.organizacion(actor_id) on delete restrict,
  recompensa_nombre text not null,
  puntos_usados integer not null check (puntos_usados > 0),
  estado_actual text not null default 'emitido'
    check (estado_actual in ('emitido', 'canjeado', 'cancelado')),
  fecha timestamptz not null default now(),
  verificado_en timestamptz,
  token uuid not null unique default gen_random_uuid(),
  verificado_por uuid references public.org_members(id) on delete set null
);

create index canje_usuario_fecha on public.canje(usuario_id, fecha desc);
create index canje_organizacion_fecha on public.canje(organizacion_id, fecha desc);

create table public.ganancia (
  transaccion_id uuid primary key references public.transaccion_puntos(id) on delete cascade,
  accion_id uuid not null unique references public.accion_sostenible(id) on delete restrict,
  regla_id uuid not null references public.regla_recompensa(id) on delete restrict
);

create table public.gasto (
  transaccion_id uuid primary key references public.transaccion_puntos(id) on delete cascade,
  canje_id uuid not null unique references public.canje(id) on delete restrict
);

create table public.ajuste (
  transaccion_id uuid primary key references public.transaccion_puntos(id) on delete cascade,
  motivo text not null,
  autorizado_por uuid references public.usuario(actor_id) on delete set null
);

create or replace function public.validar_tipo_transaccion_puntos()
returns trigger
language plpgsql
set search_path = pg_catalog, public
as $$
declare
  v_puntos integer;
begin
  select t.puntos into v_puntos
  from public.transaccion_puntos t
  where t.id = coalesce(new.transaccion_id, old.transaccion_id);

  if v_puntos is not null then
    if tg_table_name = 'ganancia' and v_puntos <= 0 then
      raise exception 'Una ganancia debe tener puntos positivos.';
    elsif tg_table_name = 'gasto' and v_puntos >= 0 then
      raise exception 'Un gasto debe tener puntos negativos.';
    end if;
  end if;
  return null;
end;
$$;

create constraint trigger ganancia_puntos_positivos
after insert or update on public.ganancia
deferrable initially deferred for each row
execute function public.validar_tipo_transaccion_puntos();
create constraint trigger gasto_puntos_negativos
after insert or update on public.gasto
deferrable initially deferred for each row
execute function public.validar_tipo_transaccion_puntos();

insert into public.recompensa (
  id, organizacion_id, nombre, descripcion, categoria, costo_puntos,
  stock, vigente, creada_en, actualizada_en
)
select
  r.id, r.organization_id, r.name, r.description, 'general', r.point_cost,
  null, r.is_active, r.created_at, r.updated_at
from public.ekaizen_rewards r
on conflict (id) do nothing;

create or replace function public.obtener_mis_puntos()
returns integer
language plpgsql
stable
security definer
set search_path = pg_catalog, public
as $$
declare
  v_usuario uuid;
  v_puntos integer;
begin
  select u.actor_id into v_usuario from public.usuario u where u.auth_user_id = auth.uid();
  if v_usuario is null then raise exception 'Sign in is required.'; end if;
  select coalesce(sum(t.puntos), 0)::integer into v_puntos
  from public.transaccion_puntos t where t.usuario_id = v_usuario;
  return v_puntos;
end;
$$;

create or replace function public.listar_recompensas_disponibles()
returns table(
  reward_id uuid,
  organization_name text,
  name text,
  description text,
  point_cost integer
)
language sql
stable
security definer
set search_path = pg_catalog, public
as $$
  select r.id, o.nombre, r.nombre, r.descripcion, r.costo_puntos
  from public.recompensa r
  join public.organizacion o on o.actor_id = r.organizacion_id
  where r.vigente and o.estado = 'aprobada' and (r.stock is null or r.stock > 0)
  order by r.costo_puntos, r.nombre
$$;

create or replace function public.reclamar_recompensa(p_reward_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
declare
  v_usuario uuid;
  v_recompensa public.recompensa%rowtype;
  v_nombre_org text;
  v_saldo bigint;
  v_canje public.canje%rowtype;
  v_transaccion uuid;
begin
  select u.actor_id into v_usuario
  from public.usuario u where u.auth_user_id = auth.uid() for update;
  if v_usuario is null then raise exception 'Sign in is required.'; end if;

  select r.* into v_recompensa
  from public.recompensa r
  join public.organizacion o on o.actor_id = r.organizacion_id
  where r.id = p_reward_id and r.vigente and o.estado = 'aprobada'
    and (r.stock is null or r.stock > 0)
  for update of r;
  if not found then raise exception 'This reward is no longer available.'; end if;

  select coalesce(sum(t.puntos), 0) into v_saldo
  from public.transaccion_puntos t where t.usuario_id = v_usuario;
  if v_saldo < v_recompensa.costo_puntos then
    raise exception 'You do not have enough EcoPoints for this reward.';
  end if;
  select o.nombre into v_nombre_org from public.organizacion o
  where o.actor_id = v_recompensa.organizacion_id;

  if v_recompensa.stock is not null then
    update public.recompensa set stock = stock - 1
    where id = v_recompensa.id and stock > 0;
    if not found then raise exception 'This reward is out of stock.'; end if;
  end if;

  insert into public.canje (
    usuario_id, recompensa_id, organizacion_id, recompensa_nombre, puntos_usados
  ) values (
    v_usuario, v_recompensa.id, v_recompensa.organizacion_id,
    v_recompensa.nombre, v_recompensa.costo_puntos
  ) returning * into v_canje;

  insert into public.transaccion_puntos(usuario_id, puntos)
  values (v_usuario, -v_recompensa.costo_puntos) returning id into v_transaccion;
  insert into public.gasto(transaccion_id, canje_id) values (v_transaccion, v_canje.id);

  return jsonb_build_object(
    'version', 1, 'app', 'eKaizen', 'kind', 'reward_redemption',
    'code', v_canje.token, 'redemption_id', v_canje.id,
    'rewardName', v_canje.recompensa_nombre, 'organizationName', v_nombre_org,
    'pointsCost', v_canje.puntos_usados, 'pointsRemaining', v_saldo - v_canje.puntos_usados
  );
end;
$$;

create or replace function public.listar_mis_canjes()
returns table(
  redemption_id uuid,
  token uuid,
  organization_name text,
  reward_name text,
  point_cost integer,
  status text,
  issued_at timestamptz,
  redeemed_at timestamptz
)
language sql
stable
security definer
set search_path = pg_catalog, public
as $$
  select
    c.id, case when c.estado_actual = 'emitido' then c.token else null end,
    o.nombre, c.recompensa_nombre, c.puntos_usados,
    case c.estado_actual when 'emitido' then 'issued'
      when 'canjeado' then 'redeemed' else 'cancelled' end,
    c.fecha, c.verificado_en
  from public.canje c
  join public.usuario u on u.actor_id = c.usuario_id
  join public.organizacion o on o.actor_id = c.organizacion_id
  where u.auth_user_id = auth.uid()
  order by c.fecha desc
$$;

create or replace function public.cancelar_canje(p_redemption_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
declare
  v_usuario uuid;
  v_canje public.canje%rowtype;
  v_transaccion uuid;
  v_saldo bigint;
begin
  select u.actor_id into v_usuario
  from public.usuario u where u.auth_user_id = auth.uid() for update;
  if v_usuario is null then raise exception 'Sign in is required.'; end if;
  select c.* into v_canje from public.canje c
  where c.id = p_redemption_id and c.usuario_id = v_usuario for update;
  if not found then raise exception 'Reward redemption was not found.'; end if;
  if v_canje.estado_actual <> 'emitido' then
    raise exception 'Only an unused reward code can be cancelled.';
  end if;

  update public.canje set estado_actual = 'cancelado' where id = v_canje.id;
  if v_canje.recompensa_id is not null then
    update public.recompensa set stock = stock + 1
    where id = v_canje.recompensa_id and stock is not null;
  end if;
  insert into public.transaccion_puntos(usuario_id, puntos)
  values (v_usuario, v_canje.puntos_usados) returning id into v_transaccion;
  insert into public.ajuste(transaccion_id, motivo, autorizado_por)
  values (v_transaccion, 'Reembolso por cancelación de canje ' || v_canje.id, v_usuario);
  select coalesce(sum(t.puntos), 0) into v_saldo
  from public.transaccion_puntos t where t.usuario_id = v_usuario;
  return jsonb_build_object('pointsRemaining', v_saldo);
end;
$$;

create or replace function public.verificar_canje(p_code uuid)
returns jsonb
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
declare
  v_org uuid := public.organizacion_actual_id();
  v_rol text := public.organizacion_actual_rol();
  v_member uuid;
  v_canje public.canje%rowtype;
begin
  if v_org is null or v_rol not in ('owner', 'admin', 'operator') then
    raise exception 'Organization verifier access is required.';
  end if;
  select m.id into v_member from public.org_members m
  join public.usuario u on u.actor_id = m.usuario_id
  where m.organizacion_id = v_org and u.auth_user_id = auth.uid()
    and m.estado = 'activo' for update of m;
  if v_member is null then raise exception 'Active organization membership is required.'; end if;

  select c.* into v_canje from public.canje c where c.token = p_code for update;
  if not found then raise exception 'Reward code not found.'; end if;
  if v_canje.organizacion_id <> v_org then
    raise exception 'This reward code belongs to a different organization.';
  end if;
  if v_canje.estado_actual <> 'emitido' then
    raise exception 'This reward code has already been used or cancelled.';
  end if;
  update public.canje set estado_actual = 'canjeado', verificado_en = now(),
    verificado_por = v_member where id = v_canje.id;
  return jsonb_build_object(
    'rewardName', v_canje.recompensa_nombre,
    'pointsCost', v_canje.puntos_usados, 'redeemedAt', now()
  );
end;
$$;


-- ===== Fuente: supabase/migrations/20261213000400_04_transporte.sql =====

create table public.ecocard (
  id uuid primary key default gen_random_uuid(),
  usuario_id uuid not null references public.usuario(actor_id) on delete cascade,
  numero_serie text not null unique,
  uid_chip text not null unique,
  estado text not null default 'activa'
    check (estado in ('activa', 'desactivada', 'perdida')),
  emitida_en timestamptz not null default now(),
  desactivada_en timestamptz
);

create table public.viaje (
  id uuid primary key default gen_random_uuid(),
  ecocard_id uuid not null references public.ecocard(id) on delete restrict,
  inicio timestamptz not null default now(),
  fin timestamptz,
  es_sostenible boolean not null default false,
  check (fin is null or fin >= inicio)
);

create table public.tramo_viaje (
  viaje_id uuid not null references public.viaje(id) on delete cascade,
  orden integer not null check (orden > 0),
  empresa_transporte_id uuid not null references public.empresa_transporte(organizacion_id)
    on delete restrict,
  ruta text not null default '',
  inicio_tramo timestamptz not null default now(),
  fin_tramo timestamptz,
  primary key (viaje_id, orden),
  check (fin_tramo is null or fin_tramo >= inicio_tramo)
);

alter table public.accion_movilidad
  add constraint accion_movilidad_viaje_fk
  foreign key (viaje_id) references public.viaje(id) on delete set null;
create unique index accion_movilidad_un_viaje on public.accion_movilidad(viaje_id)
  where viaje_id is not null;

create or replace function public.iniciar_viaje(p_ecocard_id uuid)
returns uuid
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
declare
  v_org uuid := public.organizacion_actual_id();
  v_rol text := public.organizacion_actual_rol();
  v_id uuid;
begin
  if v_org is null or v_rol not in ('owner', 'admin', 'operator')
     or not exists (select 1 from public.empresa_transporte e
                    where e.organizacion_id = v_org) then
    raise exception 'Transport operator access is required.';
  end if;
  if not exists (
    select 1 from public.ecocard e where e.id = p_ecocard_id and e.estado = 'activa'
  ) then
    raise exception 'Active EcoCard was not found.';
  end if;
  insert into public.viaje(ecocard_id) values (p_ecocard_id) returning id into v_id;
  return v_id;
end;
$$;

create or replace function public.agregar_tramo_viaje(
  p_viaje_id uuid,
  p_orden integer,
  p_ruta text default ''
)
returns void
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
declare
  v_org uuid := public.organizacion_actual_id();
  v_rol text := public.organizacion_actual_rol();
begin
  if v_org is null or v_rol not in ('owner', 'admin', 'operator')
     or not exists (select 1 from public.empresa_transporte e
                    where e.organizacion_id = v_org) then
    raise exception 'Transport operator access is required.';
  end if;
  if p_orden is null or p_orden < 1 then raise exception 'Segment order must be positive.'; end if;
  perform 1 from public.viaje v
  where v.id = p_viaje_id and v.fin is null for update;
  if not found then raise exception 'Open trip was not found.'; end if;

  insert into public.tramo_viaje (
    viaje_id, orden, empresa_transporte_id, ruta
  ) values (p_viaje_id, p_orden, v_org, coalesce(p_ruta, ''));
end;
$$;

create or replace function public.cerrar_viaje(p_viaje_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
declare
  v_org uuid := public.organizacion_actual_id();
  v_rol text := public.organizacion_actual_rol();
  v_viaje public.viaje%rowtype;
  v_usuario uuid;
  v_tipo_accion uuid;
  v_regla uuid;
  v_puntos integer;
  v_accion uuid;
  v_transaccion uuid;
begin
  if v_org is null or v_rol not in ('owner', 'admin', 'operator')
     or not exists (select 1 from public.empresa_transporte e
                    where e.organizacion_id = v_org) then
    raise exception 'Transport operator access is required.';
  end if;
  select v.* into v_viaje from public.viaje v
  where v.id = p_viaje_id and v.fin is null for update;
  if not found then raise exception 'Open trip was not found.'; end if;

  select e.usuario_id into v_usuario from public.ecocard e
  where e.id = v_viaje.ecocard_id and e.estado = 'activa';
  if v_usuario is null then raise exception 'Trip EcoCard is no longer active.'; end if;
  if not exists (select 1 from public.tramo_viaje t where t.viaje_id = p_viaje_id) then
    raise exception 'A trip must include at least one segment.';
  end if;

  select a.id into v_tipo_accion from public.tipo_accion a where a.nombre = 'movilidad';
  select r.id, round(r.puntos_por_unidad)::integer into v_regla, v_puntos
  from public.regla_recompensa r
  where r.tipo_accion_id = v_tipo_accion and r.vigente
    and (r.organizacion_id = v_org or r.organizacion_id is null)
  order by (r.organizacion_id is not null) desc
  limit 1;
  if v_regla is null then raise exception 'No active mobility reward rule is configured.'; end if;

  update public.viaje set fin = now(), es_sostenible = true where id = p_viaje_id;
  insert into public.accion_sostenible (
    usuario_id, organizacion_id, tipo_accion_id, verificada_en, cantidad
  ) values (v_usuario, v_org, v_tipo_accion, now(), 1) returning id into v_accion;
  insert into public.accion_movilidad(accion_id, viaje_id) values (v_accion, p_viaje_id);
  insert into public.transaccion_puntos(usuario_id, puntos)
  values (v_usuario, v_puntos) returning id into v_transaccion;
  insert into public.ganancia(transaccion_id, accion_id, regla_id)
  values (v_transaccion, v_accion, v_regla);

  return jsonb_build_object(
    'tripId', p_viaje_id, 'sustainable', true, 'pointsAwarded', v_puntos
  );
end;
$$;


-- ===== Fuente: supabase/migrations/20261213000500_05_monedero.sql =====

create table public.monedero (
  id uuid primary key default gen_random_uuid(),
  usuario_id uuid not null unique references public.usuario(actor_id) on delete cascade,
  saldo numeric(14, 2) not null default 0 check (saldo >= 0),
  moneda char(3) not null default 'MXN'
);

create table public.movimiento_saldo (
  id uuid primary key default gen_random_uuid(),
  monedero_id uuid not null references public.monedero(id) on delete cascade,
  monto numeric(14, 2) not null check (monto <> 0),
  fecha timestamptz not null default now()
);

create index movimiento_saldo_monedero_fecha
  on public.movimiento_saldo(monedero_id, fecha desc);

create table public.recarga (
  movimiento_id uuid primary key references public.movimiento_saldo(id) on delete cascade,
  institucion_id uuid not null references public.institucion_financiera(organizacion_id)
    on delete restrict,
  metodo_pago text not null,
  referencia_externa text not null unique
);

create table public.pago (
  movimiento_id uuid primary key references public.movimiento_saldo(id) on delete cascade,
  ecocard_id uuid not null references public.ecocard(id) on delete restrict,
  viaje_id uuid not null,
  tramo_orden integer not null,
  unique (viaje_id, tramo_orden),
  foreign key (viaje_id, tramo_orden)
    references public.tramo_viaje(viaje_id, orden) on delete restrict
);

create table public.reembolso (
  movimiento_id uuid primary key references public.movimiento_saldo(id) on delete cascade,
  pago_id uuid not null unique references public.pago(movimiento_id) on delete restrict,
  motivo text not null
);

create or replace function public.crear_monedero_usuario()
returns trigger
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
begin
  insert into public.monedero(usuario_id) values (new.actor_id)
  on conflict (usuario_id) do nothing;
  return new;
end;
$$;

create trigger usuario_crear_monedero
after insert on public.usuario
for each row execute function public.crear_monedero_usuario();

insert into public.monedero(usuario_id)
select u.actor_id from public.usuario u
on conflict (usuario_id) do nothing;

create or replace function public.recargar_monedero(
  p_monto numeric,
  p_institucion_id uuid,
  p_metodo_pago text,
  p_referencia_externa text default null
)
returns jsonb
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
declare
  v_usuario uuid;
  v_monedero public.monedero%rowtype;
  v_movimiento uuid;
  v_referencia text;
begin
  select u.actor_id into v_usuario from public.usuario u
  where u.auth_user_id = auth.uid();
  if v_usuario is null then raise exception 'Sign in is required.'; end if;
  if p_monto is null or p_monto <= 0 or p_monto > 100000 then
    raise exception 'Enter a simulated top-up amount between 0 and 100000.';
  end if;
  if p_metodo_pago is null or length(trim(p_metodo_pago)) not between 2 and 40 then
    raise exception 'Enter a valid simulated payment method.';
  end if;
  if not exists (
    select 1 from public.institucion_financiera i
    join public.organizacion o on o.actor_id = i.organizacion_id
    where i.organizacion_id = p_institucion_id and o.estado = 'aprobada'
  ) then raise exception 'Approved financial institution was not found.'; end if;

  select m.* into v_monedero from public.monedero m
  where m.usuario_id = v_usuario for update;
  if not found then raise exception 'Wallet was not found.'; end if;
  v_referencia := coalesce(nullif(trim(p_referencia_externa), ''), 'SIM-' || gen_random_uuid()::text);
  insert into public.movimiento_saldo(monedero_id, monto)
  values (v_monedero.id, p_monto) returning id into v_movimiento;
  insert into public.recarga(movimiento_id, institucion_id, metodo_pago, referencia_externa)
  values (v_movimiento, p_institucion_id, trim(p_metodo_pago), v_referencia);
  update public.monedero set saldo = saldo + p_monto where id = v_monedero.id
  returning * into v_monedero;
  return jsonb_build_object(
    'movementId', v_movimiento, 'balance', v_monedero.saldo,
    'simulated', true, 'reference', v_referencia
  );
end;
$$;

create or replace function public.pagar_tramo(
  p_ecocard_id uuid,
  p_viaje_id uuid,
  p_tramo_orden integer,
  p_monto numeric
)
returns jsonb
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
declare
  v_usuario uuid;
  v_monedero public.monedero%rowtype;
  v_movimiento uuid;
begin
  select u.actor_id into v_usuario from public.usuario u
  where u.auth_user_id = auth.uid();
  if v_usuario is null then raise exception 'Sign in is required.'; end if;
  if p_monto is null or p_monto <= 0 or p_monto > 10000 then
    raise exception 'Enter a valid simulated fare.';
  end if;
  if not exists (
    select 1 from public.ecocard e where e.id = p_ecocard_id
      and e.usuario_id = v_usuario and e.estado = 'activa'
  ) then raise exception 'Active EcoCard was not found for this account.'; end if;
  if not exists (
    select 1 from public.tramo_viaje t
    join public.viaje v on v.id = t.viaje_id
    where t.viaje_id = p_viaje_id and t.orden = p_tramo_orden
      and v.ecocard_id = p_ecocard_id and v.fin is null
  ) then raise exception 'Active trip segment was not found for this EcoCard.'; end if;

  select m.* into v_monedero from public.monedero m
  where m.usuario_id = v_usuario for update;
  if not found then raise exception 'Wallet was not found.'; end if;
  if v_monedero.saldo < p_monto then raise exception 'Insufficient wallet balance.'; end if;
  insert into public.movimiento_saldo(monedero_id, monto)
  values (v_monedero.id, -p_monto) returning id into v_movimiento;
  insert into public.pago(movimiento_id, ecocard_id, viaje_id, tramo_orden)
  values (v_movimiento, p_ecocard_id, p_viaje_id, p_tramo_orden);
  update public.monedero set saldo = saldo - p_monto where id = v_monedero.id
  returning * into v_monedero;
  return jsonb_build_object('movementId', v_movimiento, 'balance', v_monedero.saldo, 'simulated', true);
end;
$$;

create or replace function public.reembolsar_pago(p_pago_id uuid, p_motivo text)
returns jsonb
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
declare
  v_usuario uuid;
  v_monedero public.monedero%rowtype;
  v_pago uuid;
  v_monto numeric;
  v_movimiento uuid;
begin
  select u.actor_id into v_usuario from public.usuario u
  where u.auth_user_id = auth.uid();
  select m.id, -m.monto into v_pago, v_monto
  from public.pago p
  join public.movimiento_saldo m on m.id = p.movimiento_id
  join public.monedero w on w.id = m.monedero_id
  where p.movimiento_id = p_pago_id and w.usuario_id = v_usuario;
  if v_pago is null then raise exception 'Payment was not found for this wallet.'; end if;
  if p_motivo is null or length(trim(p_motivo)) < 3 then
    raise exception 'A refund reason is required.';
  end if;

  select w.* into v_monedero from public.monedero w
  where w.usuario_id = v_usuario for update;
  insert into public.movimiento_saldo(monedero_id, monto)
  values (v_monedero.id, v_monto) returning id into v_movimiento;
  insert into public.reembolso(movimiento_id, pago_id, motivo)
  values (v_movimiento, v_pago, trim(p_motivo));
  update public.monedero set saldo = saldo + v_monto where id = v_monedero.id
  returning * into v_monedero;
  return jsonb_build_object('movementId', v_movimiento, 'balance', v_monedero.saldo);
end;
$$;


-- ===== Fuente: supabase/migrations/20261213000600_06_api.sql =====

create extension if not exists pgcrypto with schema extensions;

create table public.api_credencial (
  id uuid primary key default gen_random_uuid(),
  organizacion_id uuid not null references public.organizacion(actor_id) on delete cascade,
  api_key_hash text not null unique,
  activa boolean not null default true,
  expira_en timestamptz not null,
  creada_en timestamptz not null default now()
);

create table public.api_credencial_permiso (
  credencial_id uuid not null references public.api_credencial(id) on delete cascade,
  permiso text not null check (permiso in ('campaigns:read', 'impact:read')),
  primary key (credencial_id, permiso)
);

create table public.bitacora_evento (
  id uuid primary key default gen_random_uuid(),
  actor_id uuid references public.actor(id) on delete set null,
  accion text not null,
  fecha timestamptz not null default now(),
  texto text not null
);

create index bitacora_evento_fecha on public.bitacora_evento(fecha desc);

create or replace function public.organizacion_actual_id()
returns uuid
language sql
stable
security definer
set search_path = pg_catalog, public
as $$
  select m.organizacion_id
  from public.org_members m
  join public.organizacion o on o.actor_id = m.organizacion_id
  join public.usuario u on u.actor_id = m.usuario_id
  where u.auth_user_id = auth.uid()
    and m.estado = 'activo'
    and o.estado = 'aprobada'
  limit 1
$$;

create or replace function public.organizacion_actual_rol()
returns text
language sql
stable
security definer
set search_path = pg_catalog, public
as $$
  select m.rol
  from public.org_members m
  join public.usuario u on u.actor_id = m.usuario_id
  where m.organizacion_id = public.organizacion_actual_id()
    and u.auth_user_id = auth.uid()
    and m.estado = 'activo'
  limit 1
$$;

create or replace function public.organizacion_contexto()
returns jsonb
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
declare
  v_auth uuid := auth.uid();
  v_email text;
  v_usuario uuid;
  v_context jsonb;
begin
  if v_auth is null then raise exception 'Sign in is required.'; end if;
  select lower(u.email) into v_email
  from auth.users u where u.id = v_auth and u.email_confirmed_at is not null;
  if v_email is null then return null; end if;
  select u.actor_id into v_usuario from public.usuario u where u.auth_user_id = v_auth;
  if v_usuario is null then raise exception 'User profile was not provisioned.'; end if;

  update public.org_members m
  set usuario_id = v_usuario, estado = 'activo', actualizado_en = now()
  from public.organizacion o
  where m.organizacion_id = o.actor_id and m.email = v_email
    and m.id = (
      select candidate.id
      from public.org_members candidate
      join public.organizacion candidate_org
        on candidate_org.actor_id = candidate.organizacion_id
      where candidate.email = v_email and candidate.usuario_id is null
        and candidate.estado = 'invitado'
        and candidate.invitacion_expira_en > now()
        and candidate_org.estado = 'aprobada'
        and candidate_org.email_contacto <> v_email
      order by candidate.creado_en
      limit 1
    )
    and m.usuario_id is null and m.estado = 'invitado'
    and m.invitacion_expira_en > now() and o.estado = 'aprobada'
    and o.email_contacto <> v_email
    and not exists (
      select 1 from public.org_members current
      where current.usuario_id = v_usuario and current.estado = 'activo'
    );

  insert into public.org_members (organizacion_id, usuario_id, email, rol, estado)
  select o.actor_id, v_usuario, v_email, 'owner', 'activo'
  from public.organizacion o
  where o.estado = 'aprobada' and o.email_contacto = v_email
    and not exists (
      select 1 from public.org_members current
      where current.usuario_id = v_usuario and current.estado = 'activo'
    )
  order by o.creada_en
  limit 1
  on conflict (organizacion_id, email) do update
  set usuario_id = excluded.usuario_id, rol = 'owner', estado = 'activo',
      actualizado_en = now()
  where org_members.usuario_id is null or org_members.usuario_id = excluded.usuario_id;

  select jsonb_build_object(
    'id', o.actor_id,
    'name', o.nombre,
    'type', o.tipo,
    'contactEmail', o.email_contacto,
    'details', jsonb_build_object(
      'description', o.detalles,
      'entidad_federativa', m.entidad_federativa,
      'clave_inegi', m.clave_inegi,
      'materiales_aceptados', er.materiales_aceptados,
      'capacidad_kg', er.capacidad_kg,
      'clave_regulatoria', fi.clave_regulatoria,
      'tipo_servicio', fi.tipo_servicio,
      'modo_transporte', et.modo_transporte,
      'concesion', et.concesion,
      'giro', co.giro,
      'rfc', co.rfc,
      'tipo_institucion', ong.tipo_institucion,
      'sector', ong.sector
    ),
    'role', om.rol,
    'allowedActivities', case o.tipo
      when 'EMPRESA_RECICLAJE' then jsonb_build_array('recycling')
      when 'EMPRESA_TRANSPORTE' then jsonb_build_array('public_transport')
      when 'MUNICIPIO' then jsonb_build_array('campaign')
      when 'ONG_UNIVERSIDAD' then jsonb_build_array('campaign')
      else '[]'::jsonb end
  ) into v_context
  from public.org_members om
  join public.organizacion o on o.actor_id = om.organizacion_id
  left join public.municipio m on m.organizacion_id = o.actor_id
  left join public.empresa_reciclaje er on er.organizacion_id = o.actor_id
  left join public.institucion_financiera fi on fi.organizacion_id = o.actor_id
  left join public.empresa_transporte et on et.organizacion_id = o.actor_id
  left join public.comercio co on co.organizacion_id = o.actor_id
  left join public.ong_universidad ong on ong.organizacion_id = o.actor_id
  where om.usuario_id = v_usuario and om.estado = 'activo' and o.estado = 'aprobada'
  limit 1;
  return v_context;
end;
$$;

create or replace function public.actualizar_perfil_organizacion(
  p_name text,
  p_contact_email text
)
returns void
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
begin
  if public.organizacion_actual_id() is null
     or public.organizacion_actual_rol() not in ('owner', 'admin') then
    raise exception 'Only organization owners and admins can edit the profile.';
  end if;
  if p_name is null or length(trim(p_name)) not between 2 and 200
     or p_contact_email is null or position('@' in p_contact_email) < 2 then
    raise exception 'Enter a valid organization name and contact email.';
  end if;
  update public.organizacion set nombre = trim(p_name),
    email_contacto = lower(trim(p_contact_email)), actualizada_en = now()
  where actor_id = public.organizacion_actual_id();
end;
$$;

create or replace function public.listar_miembros_organizacion()
returns table(member_id uuid, email text, role text, member_status text, created_at timestamptz)
language plpgsql
stable
security definer
set search_path = pg_catalog, public
as $$
begin
  if public.organizacion_actual_id() is null
     or public.organizacion_actual_rol() not in ('owner', 'admin') then
    raise exception 'Organization owner or admin access is required.';
  end if;
  return query
  select m.id, m.email, m.rol,
    case m.estado when 'activo' then 'active' else 'invited' end, m.creado_en
  from public.org_members m
  where m.organizacion_id = public.organizacion_actual_id()
  order by case m.rol when 'owner' then 0 when 'admin' then 1 else 2 end, m.creado_en;
end;
$$;

create or replace function public.invitar_miembro_organizacion(p_email text, p_role text)
returns uuid
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
declare
  v_id uuid;
  v_org uuid := public.organizacion_actual_id();
  v_actor_role text := public.organizacion_actual_rol();
begin
  if v_org is null or v_actor_role not in ('owner', 'admin') then
    raise exception 'Organization owner or admin access is required.';
  end if;
  if p_role not in ('admin', 'operator', 'analyst')
     or (v_actor_role = 'admin' and p_role = 'admin') then
    raise exception 'You cannot assign that organization role.';
  end if;
  if p_email is null or position('@' in p_email) < 2 then raise exception 'Enter a valid email.'; end if;
  insert into public.org_members as existing (
    organizacion_id, email, rol, estado, invitacion_expira_en
  ) values (v_org, lower(trim(p_email)), p_role, 'invitado', now() + interval '7 days')
  on conflict (organizacion_id, email) do update
  set rol = excluded.rol, usuario_id = null, estado = 'invitado',
    invitacion_expira_en = now() + interval '7 days', actualizado_en = now()
  where existing.estado = 'invitado'
  returning id into v_id;
  if v_id is null then raise exception 'That email is already an active organization member.'; end if;
  return v_id;
end;
$$;

create or replace function public.actualizar_rol_miembro(p_member_id uuid, p_role text)
returns void
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
declare
  v_rol text := public.organizacion_actual_rol();
begin
  if public.organizacion_actual_id() is null or v_rol not in ('owner', 'admin')
     or p_role not in ('admin', 'operator', 'analyst')
     or (v_rol = 'admin' and p_role = 'admin') then
    raise exception 'You cannot assign that organization role.';
  end if;
  update public.org_members set rol = p_role, actualizado_en = now()
  where id = p_member_id and organizacion_id = public.organizacion_actual_id()
    and rol <> 'owner';
  if not found then raise exception 'Organization member was not found or cannot be changed.'; end if;
end;
$$;

create or replace function public.eliminar_miembro_organizacion(p_member_id uuid)
returns void
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
declare
  v_target_role text;
  v_actor_role text := public.organizacion_actual_rol();
begin
  if public.organizacion_actual_id() is null or v_actor_role not in ('owner', 'admin') then
    raise exception 'Organization owner or admin access is required.';
  end if;
  select m.rol into v_target_role from public.org_members m
  where m.id = p_member_id and m.organizacion_id = public.organizacion_actual_id();
  if v_target_role is null or v_target_role = 'owner'
     or (v_actor_role = 'admin' and v_target_role = 'admin') then
    raise exception 'Organization member cannot be removed.';
  end if;
  delete from public.org_members where id = p_member_id;
end;
$$;

create or replace function public.listar_campanas_organizacion()
returns table(
  campaign_id uuid, title text, description text, starts_at timestamptz,
  ends_at timestamptz, status text
)
language sql
stable
security definer
set search_path = pg_catalog, public
as $$
  select c.id, c.nombre, c.descripcion, c.fecha_inicio, c.fecha_fin,
    case c.estado when 'activa' then 'active' when 'archivada' then 'archived'
      else 'draft' end
  from public.campana c
  where c.organizacion_id = public.organizacion_actual_id()
  order by c.fecha_inicio desc
$$;

create or replace function public.guardar_campana(
  p_campaign_id uuid, p_title text, p_description text,
  p_starts_at timestamptz, p_ends_at timestamptz, p_status text
)
returns uuid
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
declare
  v_org uuid := public.organizacion_actual_id();
  v_id uuid;
  v_estado text;
begin
  if v_org is null or public.organizacion_actual_rol() not in ('owner', 'admin', 'operator') then
    raise exception 'Organization manager access is required.';
  end if;
  if p_title is null or length(trim(p_title)) not between 2 and 160
     or p_ends_at <= p_starts_at then raise exception 'Enter valid campaign details.'; end if;
  v_estado := case p_status when 'active' then 'activa'
    when 'archived' then 'archivada' when 'draft' then 'borrador' else null end;
  if v_estado is null then raise exception 'Select a valid campaign status.'; end if;
  if p_campaign_id is null then
    insert into public.campana(organizacion_id, nombre, descripcion, fecha_inicio, fecha_fin, estado)
    values (v_org, trim(p_title), coalesce(p_description, ''), p_starts_at, p_ends_at, v_estado)
    returning id into v_id;
  else
    update public.campana set nombre = trim(p_title),
      descripcion = coalesce(p_description, ''), fecha_inicio = p_starts_at,
      fecha_fin = p_ends_at, estado = v_estado, actualizada_en = now()
    where id = p_campaign_id and organizacion_id = v_org returning id into v_id;
    if v_id is null then raise exception 'Campaign was not found.'; end if;
  end if;
  return v_id;
end;
$$;

create or replace function public.eliminar_campana(p_campaign_id uuid)
returns void
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
begin
  if public.organizacion_actual_id() is null
     or public.organizacion_actual_rol() not in ('owner', 'admin', 'operator') then
    raise exception 'Organization manager access is required.';
  end if;
  delete from public.campana where id = p_campaign_id
    and organizacion_id = public.organizacion_actual_id();
  if not found then raise exception 'Campaign was not found.'; end if;
end;
$$;

create or replace function public.listar_recompensas_organizacion()
returns table(reward_id uuid, name text, description text, point_cost integer, is_active boolean)
language sql
stable
security definer
set search_path = pg_catalog, public
as $$
  select r.id, r.nombre, r.descripcion, r.costo_puntos, r.vigente
  from public.recompensa r
  where r.organizacion_id = public.organizacion_actual_id()
  order by r.creada_en desc
$$;

create or replace function public.guardar_recompensa(
  p_reward_id uuid, p_name text, p_description text,
  p_point_cost integer, p_is_active boolean
)
returns uuid
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
declare
  v_org uuid := public.organizacion_actual_id();
  v_id uuid;
begin
  if v_org is null or public.organizacion_actual_rol() not in ('owner', 'admin', 'operator') then
    raise exception 'Organization manager access is required.';
  end if;
  if p_name is null or length(trim(p_name)) not between 2 and 160
     or p_point_cost is null or p_point_cost < 1 then
    raise exception 'Enter a valid reward name and point cost.';
  end if;
  if p_reward_id is null then
    insert into public.recompensa(organizacion_id, nombre, descripcion, costo_puntos, vigente)
    values (v_org, trim(p_name), coalesce(p_description, ''), p_point_cost,
      coalesce(p_is_active, true)) returning id into v_id;
  else
    update public.recompensa set nombre = trim(p_name),
      descripcion = coalesce(p_description, ''), costo_puntos = p_point_cost,
      vigente = coalesce(p_is_active, true), actualizada_en = now()
    where id = p_reward_id and organizacion_id = v_org returning id into v_id;
    if v_id is null then raise exception 'Reward was not found.'; end if;
  end if;
  return v_id;
end;
$$;

create or replace function public.eliminar_recompensa(p_reward_id uuid)
returns void
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
begin
  if public.organizacion_actual_id() is null
     or public.organizacion_actual_rol() not in ('owner', 'admin', 'operator') then
    raise exception 'Organization manager access is required.';
  end if;
  delete from public.recompensa where id = p_reward_id
    and organizacion_id = public.organizacion_actual_id();
  if not found then raise exception 'Reward was not found.'; end if;
end;
$$;

create or replace function public.obtener_impacto_organizacion()
returns jsonb
language plpgsql
stable
security definer
set search_path = pg_catalog, public
as $$
declare
  v_org uuid := public.organizacion_actual_id();
  v_total bigint;
  v_points bigint;
  v_breakdown jsonb;
begin
  if v_org is null then raise exception 'Organization access is required.'; end if;
  select count(*), coalesce(sum(t.puntos), 0)
  into v_total, v_points
  from public.accion_sostenible a
  join public.ganancia g on g.accion_id = a.id
  join public.transaccion_puntos t on t.id = g.transaccion_id
  where a.organizacion_id = v_org;
  select coalesce(jsonb_agg(jsonb_build_object(
    'activity', q.nombre, 'count', q.cantidad, 'points', q.puntos
  ) order by q.nombre), '[]'::jsonb)
  into v_breakdown
  from (
    select ta.nombre, count(*) as cantidad, sum(t.puntos) as puntos
    from public.accion_sostenible a
    join public.tipo_accion ta on ta.id = a.tipo_accion_id
    join public.ganancia g on g.accion_id = a.id
    join public.transaccion_puntos t on t.id = g.transaccion_id
    where a.organizacion_id = v_org group by ta.nombre
  ) q;
  return jsonb_build_object(
    'verifiedActivities', v_total, 'pointsAwarded', v_points, 'byActivity', v_breakdown
  );
end;
$$;

create or replace function public.emitir_codigo_actividad(p_activity_type text)
returns jsonb
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
declare
  v_usuario uuid;
  v_tipo uuid;
  v_codigo public.codigo_actividad%rowtype;
begin
  select u.actor_id into v_usuario from public.usuario u where u.auth_user_id = auth.uid();
  if v_usuario is null then raise exception 'Sign in is required.'; end if;
  select a.id into v_tipo from public.tipo_accion a where a.nombre =
    case p_activity_type when 'recycling' then 'reciclaje'
      when 'public_transport' then 'movilidad' when 'campaign' then 'campana' end;
  if v_tipo is null then raise exception 'Select a valid activity.'; end if;
  perform 1 from public.usuario u where u.actor_id = v_usuario for update;
  if (select count(*) from public.codigo_actividad c
      where c.usuario_id = v_usuario and c.emitido_en > now() - interval '10 minutes') >= 20 then
    raise exception 'Too many codes have been requested. Try again later.';
  end if;
  update public.codigo_actividad set revocado_en = now()
  where usuario_id = v_usuario and usado_en is null and revocado_en is null
    and expira_en > now();
  insert into public.codigo_actividad(usuario_id, tipo_accion_id, expira_en)
  values (v_usuario, v_tipo, now() + interval '5 minutes')
  returning * into v_codigo;
  return jsonb_build_object(
    'version', 1, 'app', 'eKaizen',
    'action', p_activity_type, 'accountId', auth.uid(),
    'code', v_codigo.token, 'expiresAt', v_codigo.expira_en
  );
end;
$$;

create or replace function public.verify_activity_code(
  p_code uuid,
  p_weight numeric default 1,
  p_material text default 'varios',
  p_pieces integer default null,
  p_campaign_id uuid default null
)
returns jsonb
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
declare
  v_org uuid := public.organizacion_actual_id();
  v_tipo_org text;
  v_rol text := public.organizacion_actual_rol();
  v_code public.codigo_actividad%rowtype;
  v_nombre_tipo text;
  v_tipo_accion uuid;
  v_regla uuid;
  v_rate numeric;
  v_puntos integer;
  v_campaign uuid := p_campaign_id;
  v_accion uuid;
  v_tx uuid;
begin
  if v_org is null or v_rol not in ('owner', 'admin', 'operator') then
    raise exception 'Organization verifier access is required.';
  end if;
  select o.tipo into v_tipo_org from public.organizacion o where o.actor_id = v_org;
  select c.* into v_code from public.codigo_actividad c
  where c.token = p_code for update;
  if not found then raise exception 'Code not found.'; end if;
  if v_code.usado_en is not null then raise exception 'This code has already been used.'; end if;
  if v_code.revocado_en is not null or v_code.expira_en <= now() then
    raise exception 'This code has expired.';
  end if;
  select a.nombre, a.id into v_nombre_tipo, v_tipo_accion
  from public.tipo_accion a where a.id = v_code.tipo_accion_id;
  if not (
    (v_nombre_tipo = 'reciclaje' and v_tipo_org = 'EMPRESA_RECICLAJE')
    or (v_nombre_tipo = 'movilidad' and v_tipo_org = 'EMPRESA_TRANSPORTE')
    or (v_nombre_tipo = 'campana' and v_tipo_org in ('MUNICIPIO', 'ONG_UNIVERSIDAD'))
  ) then raise exception 'Your organization is not authorized to verify this activity.'; end if;

  if v_nombre_tipo = 'reciclaje' and
     (p_weight is null or p_weight <= 0 or p_weight > 10000
      or p_material is null or length(trim(p_material)) < 2
      or (p_pieces is not null and p_pieces < 0)) then
    raise exception 'Enter valid recycling weight, material and piece count.';
  end if;
  if v_nombre_tipo = 'campana' and v_campaign is null then
    select c.id into v_campaign from public.campana c
    where c.organizacion_id = v_org and c.estado = 'activa'
      and now() between c.fecha_inicio and c.fecha_fin
    order by c.fecha_inicio limit 1;
  end if;
  if v_campaign is not null and not exists (
    select 1 from public.campana c where c.id = v_campaign
      and c.organizacion_id = v_org and c.estado = 'activa'
      and now() between c.fecha_inicio and c.fecha_fin
  ) then raise exception 'An active campaign from your organization is required.'; end if;

  select r.id, r.puntos_por_unidad into v_regla, v_rate
  from public.regla_recompensa r
  where r.tipo_accion_id = v_tipo_accion and r.vigente
    and (r.organizacion_id = v_org or r.organizacion_id is null)
    and (r.campana_id is null or r.campana_id = v_campaign)
  order by (r.organizacion_id is not null) desc, (r.campana_id is not null) desc
  limit 1;
  if v_regla is null then raise exception 'No active reward rule is configured.'; end if;

  insert into public.accion_sostenible(
    usuario_id, organizacion_id, tipo_accion_id, fecha_accion, verificada_en, cantidad
  ) values (
    v_code.usuario_id, v_org, v_tipo_accion, now(), now(),
    case when v_nombre_tipo = 'reciclaje' then p_weight else 1 end
  ) returning id into v_accion;
  if v_nombre_tipo = 'reciclaje' then
    insert into public.accion_reciclaje(accion_id, peso_kg, material, piezas, estado_verificacion)
    values (v_accion, p_weight, trim(p_material), p_pieces, 'verificada');
  elsif v_nombre_tipo = 'campana' then
    insert into public.accion_campana(accion_id, campana_id) values (v_accion, v_campaign);
  else
    insert into public.accion_movilidad(accion_id) values (v_accion);
  end if;
  v_puntos := greatest(1, round(v_rate * case
    when v_nombre_tipo = 'reciclaje' then p_weight else 1 end)::integer);
  insert into public.transaccion_puntos(usuario_id, puntos)
  values (v_code.usuario_id, v_puntos) returning id into v_tx;
  insert into public.ganancia(transaccion_id, accion_id, regla_id)
  values (v_tx, v_accion, v_regla);
  update public.codigo_actividad set usado_en = now(),
    verificado_por_organizacion_id = v_org, accion_id = v_accion
  where id = v_code.id;
  return jsonb_build_object(
    'accountId', v_code.usuario_id,
    'activity', case v_nombre_tipo when 'reciclaje' then 'recycling'
      when 'movilidad' then 'public_transport' else 'campaign' end,
    'pointsAwarded', v_puntos, 'verifiedAt', now()
  );
end;
$$;

create or replace function public.contar_heroes()
returns bigint
language sql
stable
security definer
set search_path = pg_catalog, public
as $$
  select count(*) from public.usuario
$$;

create or replace function public.generar_credencial_api(
  p_permisos text[],
  p_expira_en timestamptz
)
returns text
language plpgsql
security definer
set search_path = pg_catalog, public, extensions
as $$
declare
  v_org uuid := public.organizacion_actual_id();
  v_key text;
  v_hash text;
  v_id uuid;
  v_permiso text;
begin
  if v_org is null or public.organizacion_actual_rol() <> 'owner' then
    raise exception 'Only organization owners can create API credentials.';
  end if;
  if p_expira_en is null or p_expira_en <= now() or p_expira_en > now() + interval '1 year' then
    raise exception 'Credential expiry must be within the next year.';
  end if;
  if coalesce(cardinality(p_permisos), 0) = 0
     or exists (select 1 from unnest(p_permisos) p
       where p not in ('campaigns:read', 'impact:read')) then
    raise exception 'Select at least one valid API permission.';
  end if;
  v_key := 'ek_' || encode(gen_random_bytes(32), 'hex');
  v_hash := encode(digest(convert_to(v_key, 'UTF8'), 'sha256'), 'hex');
  insert into public.api_credencial(organizacion_id, api_key_hash, expira_en)
  values (v_org, v_hash, p_expira_en) returning id into v_id;
  foreach v_permiso in array p_permisos loop
    insert into public.api_credencial_permiso(credencial_id, permiso)
    values (v_id, v_permiso) on conflict do nothing;
  end loop;
  return v_key;
end;
$$;

create or replace function public.listar_credenciales_api()
returns table(credential_id uuid, active boolean, expires_at timestamptz, created_at timestamptz)
language plpgsql
stable
security definer
set search_path = pg_catalog, public
as $$
begin
  if public.organizacion_actual_id() is null
     or public.organizacion_actual_rol() <> 'owner' then
    raise exception 'Only organization owners can list API credentials.';
  end if;
  return query select c.id, c.activa, c.expira_en, c.creada_en
  from public.api_credencial c
  where c.organizacion_id = public.organizacion_actual_id()
  order by c.creada_en desc;
end;
$$;

create or replace function public.revocar_credencial_api(p_credential_id uuid)
returns void
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
begin
  if public.organizacion_actual_id() is null
     or public.organizacion_actual_rol() <> 'owner' then
    raise exception 'Only organization owners can revoke API credentials.';
  end if;
  update public.api_credencial set activa = false
  where id = p_credential_id and organizacion_id = public.organizacion_actual_id();
  if not found then raise exception 'API credential was not found.'; end if;
end;
$$;

create or replace function public.listar_mis_ecocards()
returns table(ecocard_id uuid, numero_serie text, uid_chip text, estado text, emitida_en timestamptz)
language sql
stable
security definer
set search_path = pg_catalog, public
as $$
  select e.id, e.numero_serie, e.uid_chip, e.estado, e.emitida_en
  from public.ecocard e join public.usuario u on u.actor_id = e.usuario_id
  where u.auth_user_id = auth.uid() order by e.emitida_en desc
$$;

create or replace function public.solicitar_ecocard()
returns jsonb
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
declare
  v_usuario uuid;
  v_card public.ecocard%rowtype;
begin
  select u.actor_id into v_usuario from public.usuario u where u.auth_user_id = auth.uid();
  if v_usuario is null then raise exception 'Sign in is required.'; end if;
  insert into public.ecocard(usuario_id, numero_serie, uid_chip)
  values (v_usuario, 'ECO-' || upper(substr(replace(gen_random_uuid()::text, '-', ''), 1, 16)),
    upper(substr(replace(gen_random_uuid()::text, '-', ''), 1, 16)))
  returning * into v_card;
  return jsonb_build_object(
    'id', v_card.id, 'numero_serie', v_card.numero_serie,
    'uid_chip', v_card.uid_chip, 'estado', v_card.estado
  );
end;
$$;

create or replace function public.listar_mis_viajes()
returns table(viaje_id uuid, numero_serie text, inicio timestamptz, fin timestamptz,
  es_sostenible boolean, tramos bigint)
language sql
stable
security definer
set search_path = pg_catalog, public
as $$
  select v.id, e.numero_serie, v.inicio, v.fin, v.es_sostenible, count(t.orden)
  from public.viaje v join public.ecocard e on e.id = v.ecocard_id
  join public.usuario u on u.actor_id = e.usuario_id
  left join public.tramo_viaje t on t.viaje_id = v.id
  where u.auth_user_id = auth.uid()
  group by v.id, e.numero_serie order by v.inicio desc
$$;

create or replace function public.listar_mis_movimientos()
returns table(movimiento_id uuid, monto numeric, fecha timestamptz, tipo text, detalle text)
language sql
stable
security definer
set search_path = pg_catalog, public
as $$
  select m.id, m.monto, m.fecha,
    case when r.movimiento_id is not null then 'recarga'
      when p.movimiento_id is not null then 'pago' else 'reembolso' end,
    coalesce(r.referencia_externa, p.viaje_id::text, re.motivo, '')
  from public.movimiento_saldo m
  join public.monedero w on w.id = m.monedero_id
  join public.usuario u on u.actor_id = w.usuario_id
  left join public.recarga r on r.movimiento_id = m.id
  left join public.pago p on p.movimiento_id = m.id
  left join public.reembolso re on re.movimiento_id = m.id
  where u.auth_user_id = auth.uid()
  order by m.fecha desc
$$;

create or replace function public.listar_instituciones_financieras()
returns table(institucion_id uuid, nombre text)
language sql
stable
security definer
set search_path = pg_catalog, public
as $$
  select o.actor_id, o.nombre from public.organizacion o
  join public.institucion_financiera i on i.organizacion_id = o.actor_id
  where o.estado = 'aprobada' order by o.nombre
$$;

create or replace function public.institucion_recargar_usuario(
  p_email text,
  p_monto numeric,
  p_metodo_pago text
)
returns jsonb
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
declare
  v_org uuid := public.organizacion_actual_id();
  v_role text := public.organizacion_actual_rol();
  v_usuario uuid;
  v_monedero public.monedero%rowtype;
  v_movimiento uuid;
  v_referencia text := 'SIM-' || gen_random_uuid()::text;
begin
  if v_org is null or v_role not in ('owner', 'admin', 'operator')
     or not exists (
       select 1 from public.institucion_financiera i
       where i.organizacion_id = v_org
     ) then
    raise exception 'Financial institution staff access is required.';
  end if;
  if p_email is null or position('@' in p_email) < 2
     or p_monto is null or p_monto <= 0 or p_monto > 100000
     or p_metodo_pago is null or length(trim(p_metodo_pago)) not between 2 and 40 then
    raise exception 'Enter a valid user email, amount and simulated method.';
  end if;
  select u.actor_id into v_usuario from public.usuario u
  where lower(u.email) = lower(trim(p_email));
  if v_usuario is null then raise exception 'eKaizen user was not found.'; end if;
  select w.* into v_monedero from public.monedero w
  where w.usuario_id = v_usuario for update;
  if not found then raise exception 'User wallet was not found.'; end if;

  insert into public.movimiento_saldo(monedero_id, monto)
  values (v_monedero.id, p_monto) returning id into v_movimiento;
  insert into public.recarga(movimiento_id, institucion_id, metodo_pago, referencia_externa)
  values (v_movimiento, v_org, trim(p_metodo_pago), v_referencia);
  update public.monedero set saldo = saldo + p_monto where id = v_monedero.id
  returning * into v_monedero;
  insert into public.bitacora_evento(actor_id, accion, texto)
  values (auth.uid(), 'recarga_simulada',
    'Recarga simulada para ' || v_usuario || ', movimiento ' || v_movimiento);
  return jsonb_build_object(
    'movementId', v_movimiento, 'balance', v_monedero.saldo,
    'simulated', true, 'reference', v_referencia
  );
end;
$$;

create or replace function public.historial_puntos()
returns table(fecha timestamptz, puntos integer, tipo text, descripcion text)
language sql
stable
security definer
set search_path = pg_catalog, public
as $$
  select t.fecha, t.puntos,
    case when g.transaccion_id is not null then 'ganancia'
      when s.transaccion_id is not null then 'gasto' else 'ajuste' end,
    coalesce(a.nombre, c.recompensa_nombre, j.motivo, '')
  from public.transaccion_puntos t
  join public.usuario u on u.actor_id = t.usuario_id
  left join public.ganancia g on g.transaccion_id = t.id
  left join public.accion_sostenible ac on ac.id = g.accion_id
  left join public.tipo_accion a on a.id = ac.tipo_accion_id
  left join public.gasto s on s.transaccion_id = t.id
  left join public.canje c on c.id = s.canje_id
  left join public.ajuste j on j.transaccion_id = t.id
  where u.auth_user_id = auth.uid()
  order by t.fecha desc
$$;

create or replace function public.puntos_rpc_monedero()
returns numeric
language sql
stable
security definer
set search_path = pg_catalog, public
as $$
  select coalesce(m.saldo, 0) from public.monedero m
  join public.usuario u on u.actor_id = m.usuario_id
  where u.auth_user_id = auth.uid()
$$;

create or replace function public.registrar_evento_bitacora()
returns trigger
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
declare
  v_actor uuid;
  v_action text;
  v_text text;
begin
  v_actor := auth.uid();
  if tg_table_name = 'canje' then
    v_action := 'canje_' || coalesce(new.estado_actual, 'creado');
    v_text := 'Canje ' || new.id || ' actualizado a ' || coalesce(new.estado_actual, 'creado');
  elsif tg_table_name = 'api_credencial' then
    v_action := case when new.activa then 'credencial_api_creada' else 'credencial_api_revocada' end;
    v_text := 'Credencial API ' || new.id || ' modificada';
  else
    v_action := 'estado_organizacion_actualizado';
    v_text := 'Organización ' || new.actor_id || ' actualizada a ' || new.estado;
  end if;
  insert into public.bitacora_evento(actor_id, accion, texto)
  values (v_actor, v_action, v_text);
  return new;
end;
$$;

do $$
declare
  v_record record;
  v_action_type text;
  v_action_id uuid;
  v_type_id uuid;
  v_rule_id uuid;
  v_tx uuid;
  v_campaign uuid;
begin
  insert into public.regla_recompensa(
    tipo_accion_id, organizacion_id, puntos_por_unidad, vigente
  )
  select
    ta.id,
    old_org.id,
    legacy_rule.points,
    true
  from public.ekaizen_activity_rules legacy_rule
  join public.ekaizen_organizations old_org
    on old_org.org_type = legacy_rule.org_type
  join public.tipo_accion ta
    on ta.nombre = case legacy_rule.activity_type
      when 'recycling' then 'reciclaje'
      when 'public_transport' then 'movilidad'
      else 'campana' end;

  insert into public.codigo_actividad(
    id, token, usuario_id, tipo_accion_id, emitido_en, expira_en, usado_en,
    revocado_en, verificado_por_organizacion_id
  )
  select c.id, c.token, c.user_id,
    a.id,
    c.issued_at, c.expires_at, c.used_at, c.revoked_at, c.verified_by_organization_id
  from public.ekaizen_activity_codes c
  join public.tipo_accion a on a.nombre = case c.activity_type
    when 'recycling' then 'reciclaje'
    when 'public_transport' then 'movilidad'
    else 'campana' end
  on conflict (id) do nothing;

  for v_record in
    select l.* from public.ekaizen_point_ledger l order by l.created_at
  loop
    v_action_type := case v_record.activity_type
      when 'recycling' then 'reciclaje'
      when 'public_transport' then 'movilidad'
      else 'campana' end;
    select a.id into v_type_id from public.tipo_accion a where a.nombre = v_action_type;
    v_action_id := v_record.id;

    if v_action_type = 'campana' and not exists (
      select 1 from public.campana c where c.organizacion_id = v_record.organization_id
    ) then
      insert into public.campana(
        organizacion_id, nombre, descripcion, fecha_inicio, fecha_fin, estado
      ) values (
        v_record.organization_id, 'Actividad histórica', 'Campaña asociada a actividad anterior',
        v_record.created_at - interval '1 day', v_record.created_at + interval '1 day', 'activa'
      );
    end if;
    select c.id into v_campaign from public.campana c
    where c.organizacion_id = v_record.organization_id
    order by c.fecha_inicio desc limit 1;

    insert into public.accion_sostenible(
      id, usuario_id, organizacion_id, tipo_accion_id, fecha_accion, verificada_en, cantidad
    ) values (
      v_action_id, v_record.user_id, v_record.organization_id, v_type_id,
      v_record.created_at, v_record.created_at, 1
    ) on conflict (id) do nothing;

    if v_action_type = 'reciclaje' then
      insert into public.accion_reciclaje(accion_id, peso_kg, material, estado_verificacion)
      values (v_action_id, 1, 'No especificado', 'verificada') on conflict do nothing;
    elsif v_action_type = 'movilidad' then
      insert into public.accion_movilidad(accion_id) values (v_action_id) on conflict do nothing;
    elsif v_campaign is not null then
      insert into public.accion_campana(accion_id, campana_id)
      values (v_action_id, v_campaign) on conflict do nothing;
    end if;

    select r.id into v_rule_id from public.regla_recompensa r
    where r.tipo_accion_id = v_type_id and r.vigente
      and (r.organizacion_id = v_record.organization_id or r.organizacion_id is null)
    order by (r.organizacion_id is not null) desc limit 1;
    if v_rule_id is null then
      insert into public.regla_recompensa(tipo_accion_id, puntos_por_unidad)
      values (v_type_id, v_record.points) returning id into v_rule_id;
    end if;
    insert into public.transaccion_puntos(id, usuario_id, puntos, fecha)
    values (v_record.id, v_record.user_id, v_record.points, v_record.created_at)
    on conflict (id) do nothing;
    insert into public.ganancia(transaccion_id, accion_id, regla_id)
    values (v_record.id, v_action_id, v_rule_id) on conflict do nothing;
    update public.codigo_actividad set accion_id = v_action_id
    where id = v_record.activity_code_id;
  end loop;

  for v_record in
    select d.* from public.ekaizen_reward_redemptions d order by d.issued_at
  loop
    insert into public.canje(
      id, token, usuario_id, recompensa_id, organizacion_id, recompensa_nombre,
      puntos_usados, estado_actual, fecha, verificado_en, verificado_por
    ) values (
      v_record.id, v_record.token, v_record.user_id, v_record.reward_id,
      v_record.organization_id, v_record.reward_name, v_record.point_cost,
      case v_record.status when 'redeemed' then 'canjeado'
        when 'cancelled' then 'cancelado' else 'emitido' end,
      v_record.issued_at, v_record.redeemed_at, v_record.verified_by_member_id
    ) on conflict (id) do nothing;

    v_tx := gen_random_uuid();
    insert into public.transaccion_puntos(id, usuario_id, puntos, fecha)
    values (v_tx, v_record.user_id, -v_record.point_cost, v_record.issued_at);
    insert into public.gasto(transaccion_id, canje_id) values (v_tx, v_record.id);
    if v_record.status = 'cancelled' then
      v_tx := gen_random_uuid();
      insert into public.transaccion_puntos(id, usuario_id, puntos, fecha)
      values (v_tx, v_record.user_id, v_record.point_cost, coalesce(v_record.redeemed_at, now()));
      insert into public.ajuste(transaccion_id, motivo, autorizado_por)
      select v_tx, 'Migración de reembolso por cancelación de canje ' || v_record.id,
        u.actor_id
      from public.usuario u where u.auth_user_id = v_record.user_id;
    end if;
  end loop;
end;
$$;

create trigger bitacora_canje
after insert or update on public.canje
for each row execute function public.registrar_evento_bitacora();
create trigger bitacora_credencial_api
after insert or update on public.api_credencial
for each row execute function public.registrar_evento_bitacora();
create trigger bitacora_aprobacion_organizacion
after update of estado on public.organizacion
for each row when (old.estado is distinct from new.estado)
execute function public.registrar_evento_bitacora();

create or replace function public.listar_recompensas_disponibles()
returns table(reward_id uuid, organization_name text, name text, description text, point_cost integer)
language sql
stable
security definer
set search_path = pg_catalog, public
as $$
  select r.id, o.nombre, r.nombre, r.descripcion, r.costo_puntos
  from public.recompensa r join public.organizacion o on o.actor_id = r.organizacion_id
  where r.vigente and o.estado = 'aprobada' and (r.stock is null or r.stock > 0)
  order by r.costo_puntos, r.nombre
$$;

do $$
declare
  r record;
begin
  for r in
    select p.oid::regprocedure as signature
    from pg_proc p join pg_namespace n on n.oid = p.pronamespace
    where n.nspname = 'public' and p.proname like 'ekaizen\_%' escape '\'
      and p.proname <> 'ekaizen_submit_organization_request'
  loop
    execute format('drop function %s cascade', r.signature);
  end loop;

  for r in
    select c.oid::regclass as relation
    from pg_class c join pg_namespace n on n.oid = c.relnamespace
    where n.nspname = 'public' and c.relkind in ('r', 'p')
      and c.relname like 'ekaizen\_%' escape '\'
  loop
    execute format('drop table %s cascade', r.relation);
  end loop;
end;
$$;

do $$
declare
  r record;
begin
  for r in select tablename from pg_tables
    where schemaname = 'public'
      and tablename in (
        'actor', 'usuario', 'organizacion', 'municipio', 'empresa_reciclaje',
        'institucion_financiera', 'empresa_transporte', 'comercio', 'ong_universidad',
        'org_members', 'dispositivo', 'tipo_accion', 'campana', 'regla_recompensa',
        'accion_sostenible', 'accion_reciclaje', 'accion_campana', 'accion_movilidad',
        'codigo_actividad', 'transaccion_puntos', 'ganancia', 'gasto', 'ajuste',
        'recompensa', 'canje', 'ecocard', 'viaje', 'tramo_viaje', 'monedero',
        'movimiento_saldo', 'recarga', 'pago', 'reembolso', 'api_credencial',
        'api_credencial_permiso', 'bitacora_evento'
      )
  loop
    execute format('alter table public.%I enable row level security', r.tablename);
    execute format('revoke all on public.%I from public, anon, authenticated', r.tablename);
  end loop;
end;
$$;

revoke all on function public.organizacion_actual_id() from public, anon, authenticated;
revoke all on function public.organizacion_actual_rol() from public, anon, authenticated;
revoke all on function public.registrar_evento_bitacora() from public, anon, authenticated;
revoke all on function public.generar_credencial_api(text[], timestamptz) from public, anon, authenticated;
grant execute on function public.generar_credencial_api(text[], timestamptz) to authenticated;

revoke all on function public.organizacion_contexto() from public, anon, authenticated;
revoke all on function public.actualizar_perfil_organizacion(text, text) from public, anon, authenticated;
revoke all on function public.listar_miembros_organizacion() from public, anon, authenticated;
revoke all on function public.invitar_miembro_organizacion(text, text) from public, anon, authenticated;
revoke all on function public.actualizar_rol_miembro(uuid, text) from public, anon, authenticated;
revoke all on function public.eliminar_miembro_organizacion(uuid) from public, anon, authenticated;
revoke all on function public.listar_campanas_organizacion() from public, anon, authenticated;
revoke all on function public.guardar_campana(uuid, text, text, timestamptz, timestamptz, text) from public, anon, authenticated;
revoke all on function public.eliminar_campana(uuid) from public, anon, authenticated;
revoke all on function public.listar_recompensas_organizacion() from public, anon, authenticated;
revoke all on function public.guardar_recompensa(uuid, text, text, integer, boolean) from public, anon, authenticated;
revoke all on function public.eliminar_recompensa(uuid) from public, anon, authenticated;
revoke all on function public.obtener_impacto_organizacion() from public, anon, authenticated;
revoke all on function public.emitir_codigo_actividad(text) from public, anon, authenticated;
revoke all on function public.verify_activity_code(uuid, numeric, text, integer, uuid) from public, anon, authenticated;
revoke all on function public.organizacion_contexto() from public, anon, authenticated;
revoke all on function public.verificar_canje(uuid) from public, anon, authenticated;
revoke all on function public.obtener_mis_puntos() from public, anon, authenticated;
revoke all on function public.listar_recompensas_disponibles() from public, anon, authenticated;
revoke all on function public.reclamar_recompensa(uuid) from public, anon, authenticated;
revoke all on function public.listar_mis_canjes() from public, anon, authenticated;
revoke all on function public.cancelar_canje(uuid) from public, anon, authenticated;
revoke all on function public.contar_heroes() from public, anon, authenticated;
revoke all on function public.listar_credenciales_api() from public, anon, authenticated;
revoke all on function public.revocar_credencial_api(uuid) from public, anon, authenticated;
revoke all on function public.solicitar_ecocard() from public, anon, authenticated;
revoke all on function public.listar_mis_ecocards() from public, anon, authenticated;
revoke all on function public.listar_mis_viajes() from public, anon, authenticated;
revoke all on function public.listar_mis_movimientos() from public, anon, authenticated;
revoke all on function public.listar_instituciones_financieras() from public, anon, authenticated;
revoke all on function public.historial_puntos() from public, anon, authenticated;
revoke all on function public.puntos_rpc_monedero() from public, anon, authenticated;
revoke all on function public.recargar_monedero(numeric, uuid, text, text) from public, anon, authenticated;
revoke all on function public.institucion_recargar_usuario(text, numeric, text) from public, anon, authenticated;
revoke all on function public.pagar_tramo(uuid, uuid, integer, numeric) from public, anon, authenticated;
revoke all on function public.reembolsar_pago(uuid, text) from public, anon, authenticated;
revoke all on function public.iniciar_viaje(uuid) from public, anon, authenticated;
revoke all on function public.agregar_tramo_viaje(uuid, integer, text) from public, anon, authenticated;
revoke all on function public.cerrar_viaje(uuid) from public, anon, authenticated;

grant execute on function public.organizacion_contexto() to authenticated;
grant execute on function public.actualizar_perfil_organizacion(text, text) to authenticated;
grant execute on function public.listar_miembros_organizacion() to authenticated;
grant execute on function public.invitar_miembro_organizacion(text, text) to authenticated;
grant execute on function public.actualizar_rol_miembro(uuid, text) to authenticated;
grant execute on function public.eliminar_miembro_organizacion(uuid) to authenticated;
grant execute on function public.listar_campanas_organizacion() to authenticated;
grant execute on function public.guardar_campana(uuid, text, text, timestamptz, timestamptz, text) to authenticated;
grant execute on function public.eliminar_campana(uuid) to authenticated;
grant execute on function public.listar_recompensas_organizacion() to authenticated;
grant execute on function public.guardar_recompensa(uuid, text, text, integer, boolean) to authenticated;
grant execute on function public.eliminar_recompensa(uuid) to authenticated;
grant execute on function public.obtener_impacto_organizacion() to authenticated;
grant execute on function public.emitir_codigo_actividad(text) to authenticated;
grant execute on function public.verify_activity_code(uuid, numeric, text, integer, uuid) to authenticated;
grant execute on function public.verificar_canje(uuid) to authenticated;
grant execute on function public.obtener_mis_puntos() to authenticated;
grant execute on function public.listar_recompensas_disponibles() to anon, authenticated;
grant execute on function public.reclamar_recompensa(uuid) to authenticated;
grant execute on function public.listar_mis_canjes() to authenticated;
grant execute on function public.cancelar_canje(uuid) to authenticated;
grant execute on function public.contar_heroes() to anon, authenticated;
grant execute on function public.listar_credenciales_api() to authenticated;
grant execute on function public.revocar_credencial_api(uuid) to authenticated;
grant execute on function public.solicitar_ecocard() to authenticated;
grant execute on function public.listar_mis_ecocards() to authenticated;
grant execute on function public.listar_mis_viajes() to authenticated;
grant execute on function public.listar_mis_movimientos() to authenticated;
grant execute on function public.listar_instituciones_financieras() to authenticated;
grant execute on function public.historial_puntos() to authenticated;
grant execute on function public.puntos_rpc_monedero() to authenticated;
grant execute on function public.recargar_monedero(numeric, uuid, text, text) to authenticated;
grant execute on function public.institucion_recargar_usuario(text, numeric, text) to authenticated;
grant execute on function public.pagar_tramo(uuid, uuid, integer, numeric) to authenticated;
grant execute on function public.reembolsar_pago(uuid, text) to authenticated;
grant execute on function public.iniciar_viaje(uuid) to authenticated;
grant execute on function public.agregar_tramo_viaje(uuid, integer, text) to authenticated;
grant execute on function public.cerrar_viaje(uuid) to authenticated;
grant execute on function public.ekaizen_submit_organization_request(text, text, text, jsonb)
  to anon, authenticated;

notify pgrst, 'reload schema';
