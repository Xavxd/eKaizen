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
