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
