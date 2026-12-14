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
