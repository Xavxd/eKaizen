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
