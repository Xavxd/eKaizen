-- Inventario real: 34 tablas del modelo base + org_members y codigo_actividad = 36.
select table_name
from information_schema.tables
where table_schema = 'public'
order by 1;

select count(*) as tablas_publicas
from information_schema.tables
where table_schema = 'public' and table_type = 'BASE TABLE';

-- Una fila por organización y subtipo presente: el resultado debe ser exactamente 1.
select
  o.actor_id,
  o.tipo,
  (
    (m.organizacion_id is not null)::integer
    + (r.organizacion_id is not null)::integer
    + (f.organizacion_id is not null)::integer
    + (t.organizacion_id is not null)::integer
    + (c.organizacion_id is not null)::integer
    + (n.organizacion_id is not null)::integer
  ) as subtipos
from public.organizacion o
left join public.municipio m on m.organizacion_id = o.actor_id
left join public.empresa_reciclaje r on r.organizacion_id = o.actor_id
left join public.institucion_financiera f on f.organizacion_id = o.actor_id
left join public.empresa_transporte t on t.organizacion_id = o.actor_id
left join public.comercio c on c.organizacion_id = o.actor_id
left join public.ong_universidad n on n.organizacion_id = o.actor_id
order by o.actor_id;

-- Prueba negativa: insertar una organización no municipio como municipio debe fallar por FK.
do $$
declare
  v_org uuid;
begin
  select actor_id into v_org
  from public.organizacion
  where tipo <> 'MUNICIPIO'
  limit 1;

  if v_org is null then
    raise notice 'Test de FK omitido: no existe una organización no municipio.';
    return;
  end if;

  begin
    insert into public.municipio(organizacion_id, entidad_federativa)
    values (v_org, 'PRUEBA');
    raise exception 'FALLO: se aceptó una FK de subtipo incompatible.';
  exception
    when foreign_key_violation then
      raise notice 'OK: la FK compuesta rechazó una organización de tipo incompatible.';
  end;
end;
$$;

-- Saldo calculado exclusivamente desde el ledger y saldo materializado del monedero.
select
  u.auth_user_id,
  coalesce(sum(t.puntos), 0) as saldo_puntos_ledger,
  'Comparar con obtener_mis_puntos() en el dashboard autenticado' as validacion
from public.usuario u
left join public.transaccion_puntos t on t.usuario_id = u.actor_id
group by u.auth_user_id;

-- Historial auditable: las ganancias y gastos enlazan cada transacción con su fuente.
select
  t.fecha,
  t.puntos,
  case
    when g.transaccion_id is not null then 'ganancia'
    when s.transaccion_id is not null then 'gasto'
    else 'ajuste'
  end as tipo,
  a.id as accion_id,
  c.id as canje_id,
  c.estado_actual,
  c.token,
  c.verificado_por
from public.transaccion_puntos t
left join public.ganancia g on g.transaccion_id = t.id
left join public.accion_sostenible a on a.id = g.accion_id
left join public.gasto s on s.transaccion_id = t.id
left join public.canje c on c.id = s.canje_id
where auth.uid() is null
   or t.usuario_id = (select actor_id from public.usuario where auth_user_id = auth.uid())
order by t.fecha;

-- Evidencia del flujo de reciclaje y puntos concedidos.
select
  a.id as accion_id,
  a.fecha_accion,
  r.peso_kg,
  r.material,
  r.piezas,
  t.puntos,
  a.organizacion_id
from public.accion_sostenible a
join public.accion_reciclaje r on r.accion_id = a.id
join public.ganancia g on g.accion_id = a.id
join public.transaccion_puntos t on t.id = g.transaccion_id
where auth.uid() is null
   or a.usuario_id = (select actor_id from public.usuario where auth_user_id = auth.uid())
order by a.fecha_accion desc;

-- Reembolso de canje: cancelado + gasto inicial + ajuste compensatorio positivo.
select c.id, c.estado_actual, c.puntos_usados, t.puntos, j.motivo
from public.canje c
join public.gasto g on g.canje_id = c.id
join public.transaccion_puntos t on t.id = g.transaccion_id
left join public.ajuste j
  on j.autorizado_por = c.usuario_id
 and j.motivo like '%' || c.id::text || '%'
where auth.uid() is null
   or c.usuario_id = (select actor_id from public.usuario where auth_user_id = auth.uid())
order by c.fecha desc;
