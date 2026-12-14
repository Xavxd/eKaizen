# Supabase: esquema y operación

Ejecuta todas las migraciones de `migrations/` en orden ascendente, incluyendo primero la
migración histórica `20261210000000_organization_dashboard.sql`. La última migración convierte
las organizaciones, campañas, recompensas, actividades y canjes existentes y después elimina las
tablas `ekaizen_*`. Haz una copia de seguridad antes de aplicar cambios a un proyecto con datos.

## Reglas del modelo de organizaciones

- **Identidad:** `actor.id` es el supertipo. `usuario` referencia `actor` y `auth.users`; un trigger
  `AFTER INSERT` en `auth.users` crea ambas filas con metadatos de nombre, apellidos y teléfono.
  Los triggers de inserción en `usuario` y `organizacion` comprueban `actor_tipo`.
- **Especialización disjunta:** `organizacion.tipo` tiene `UNIQUE (actor_id, tipo)`. Cada subtipo
  fija su propio tipo con `CHECK` y usa FK compuesta `(organizacion_id, tipo)`; una organización no
  puede insertarse en una tabla de subtipo de otro tipo.
- **Especialización total:** un constraint trigger `DEFERRABLE INITIALLY DEFERRED` comprueba al
  confirmar la transacción que cada organización tenga una fila de subtipo. La solicitud RPC crea
  supertipo y subtipo dentro de la misma transacción.
- **Diferencia con el [EER entregado](../docs/eer_proyecto_propio-1.pdf):** el diagrama muestra la
  especialización de organización como solapada (`o`) y parcial (línea sencilla), mientras que este
  DDL la implementa como disjunta y total. Hay que reconciliar el diagrama y la implementación antes
  de afirmar que representan exactamente las mismas reglas.
- **Puntos:** el saldo es `SUM(transaccion_puntos.puntos)`. `ganancia` exige transacción positiva,
  `gasto` exige puntos negativos y `ajuste` describe compensaciones/reembolsos.
- **Concurrencia:** `reclamar_recompensa` bloquea la fila del usuario y la recompensa con
  `FOR UPDATE`, y actualiza stock, canje y gasto en la misma transacción. La cancelación emite una
  transacción positiva compensatoria.
- **Movilidad y monedero:** iniciar/agregar/cerrar viaje y recargar/pagar son RPC. Los pagos son
  simulados, actualizan `monedero.saldo` y registran el movimiento atómicamente. No existe
  integración con una pasarela financiera real.
- **Bitácora:** triggers registran cambios en canjes, credenciales API y aprobación de organizaciones.

`org_members` conserva roles e invitaciones; `codigo_actividad` es el código temporal de
verificación; `canje.token` y `canje.verificado_por` conservan el código QR y quién lo validó.

## Solicitudes y administración de organizaciones

El formulario actual continúa llamando a `ekaizen_submit_organization_request`; la función inserta
en `organizacion` y en la tabla de subtipo apropiada, sin guardar los atributos tipados en JSONB.
Para aprobar una solicitud, un administrador cambia `organizacion.estado` a `aprobada` en Supabase.
El propietario accede al dashboard con una cuenta confirmada cuyo correo coincida con
`email_contacto`. Las invitaciones de personal vencen en siete días.

## Códigos, acciones y canjes

- `emitir_codigo_actividad` genera códigos de cinco minutos.
- `verify_activity_code` consume el código, crea `accion_sostenible`, el subtipo y `ganancia` en una
  sola transacción. El formulario de reciclaje envía kg, material y piezas.
- `reclamar_recompensa` descuenta puntos y stock, crea un `canje` con token y guarda `gasto`.
- `cancelar_canje` marca el canje y crea una transacción de puntos positiva como reembolso.
- Los primeros valores son 10 por kg reciclado, 5 por viaje sostenible y 15 por campaña.

## API abierta

La función `generar_credencial_api` crea una clave con aleatoriedad criptográfica y devuelve el
texto secreto una sola vez. `api_credencial` conserva solo su hash SHA-256. El propietario puede
revocar o listar metadatos de claves, pero nunca volver a leer el secreto.

Despliega la función:

```sh
supabase functions deploy open-api
```

Configura `SUPABASE_URL` y `SUPABASE_SERVICE_ROLE_KEY` como secretos del runtime de Edge Functions,
nunca en el sitio web. La función expone `GET /campaigns` y `GET /impact`, valida la clave recibida
en `x-api-key`, su vigencia, que la organización esté aprobada y el permiso específico del endpoint.

## Validación y evidencia

`evidencia_parcial3.sql` contiene la consulta de inventario de tablas, la comprobación de subtipo,
el test de FK cruzada y consultas para comparar la suma de puntos con el saldo. Para probar ida y
vuelta, usa una cuenta de prueba y ejecuta el flujo registro → verificación de reciclaje → canje →
cancelación; luego vuelve a ejecutar las consultas del archivo.
