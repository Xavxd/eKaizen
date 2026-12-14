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
