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
