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
