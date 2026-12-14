# Ficha de modelos de datos

**eKaizen · Diseño de datos**

Esta ficha presenta los modelos que describen la información y las relaciones de la plataforma
eKaizen. El modelo entidad-relación muestra los conceptos del dominio; el modelo relacional
organiza esos datos en tablas relacionadas.

**Convenciones:** PK = clave primaria · FK = clave foránea

## 1. Modelo entidad-relación extendido (EER)

Representa entidades, atributos, relaciones y cardinalidades del sistema, incluyendo usuarios,
organizaciones, acciones sostenibles, movilidad, puntos y recompensas.

[Abrir PDF](./eer_proyecto_propio-1.pdf) ·
[Descargar PNG](./eer_proyecto_propio-1.png)

[![Diagrama entidad-relación extendido de eKaizen con entidades, atributos y relaciones.](./eer_proyecto_propio-1.png)](./eer_proyecto_propio-1.png)

*Figura 1. EER de eKaizen: muestra las entidades, atributos, relaciones y cardinalidades principales del sistema.*

## 2. Modelo relacional

Muestra las tablas, sus campos y las claves primarias y foráneas que implementan la estructura de
datos de eKaizen.

[Abrir PDF](./Modelo_Relacional_Proyecto_Propio-1.pdf) ·
[Descargar PNG](./Modelo_Relacional_Proyecto_Propio-1.png)

[![Diagrama relacional de eKaizen con tablas y conexiones entre claves.](./Modelo_Relacional_Proyecto_Propio-1.png)](./Modelo_Relacional_Proyecto_Propio-1.png)

*Figura 2. Modelo relacional de eKaizen: muestra las tablas, sus campos y las claves que conectan los datos.*

## 3. DDL y correspondencia con el EER

El DDL ejecutable de PostgreSQL está organizado en las migraciones. Se enlaza la fuente canónica
en vez de copiarla aquí, para evitar mantener dos versiones del esquema.

Para consultar el SQL fuera de esta ficha, usa el [DDL consolidado de referencia](./ddl-modelos.sql).
Es una copia generada de las migraciones, no debe ejecutarse directamente; la fuente canónica sigue
siendo `supabase/migrations/`.

| Elementos del EER | Tablas del esquema actual | DDL |
| --- | --- | --- |
| ACTOR y USUARIOS | `actor`, `usuario` | [Identidad](../supabase/migrations/20261213000100_01_identidad.sql) |
| ORGANIZACION y sus subtipos (municipio, reciclaje, financiera, transporte, comercio, ONG/universidad) | `organizacion`, `municipio`, `empresa_reciclaje`, `institucion_financiera`, `empresa_transporte`, `comercio`, `ong_universidad` | [Identidad](../supabase/migrations/20261213000100_01_identidad.sql) |
| DISPOSITIVOS | `dispositivo` | [Identidad](../supabase/migrations/20261213000100_01_identidad.sql) |
| TIPO_ACCION, CAMPAÑA, REGLA_RECOMPENSA y ACCION_SOSTENIBLE con sus subtipos | `tipo_accion`, `campana`, `regla_recompensa`, `accion_sostenible`, `accion_reciclaje`, `accion_campana`, `accion_movilidad`, `codigo_actividad` | [Acciones](../supabase/migrations/20261213000200_02_acciones.sql) |
| TRANSACCION_PUNTOS, GANANCIA, GASTO, AJUSTE, RECOMPENSA y CANJE | `transaccion_puntos`, `ganancia`, `gasto`, `ajuste`, `recompensa`, `canje` | [Puntos](../supabase/migrations/20261213000300_03_puntos.sql) |
| ECOCARD, VIAJE y TRAMO_VIAJE | `ecocard`, `viaje`, `tramo_viaje` | [Transporte](../supabase/migrations/20261213000400_04_transporte.sql) |
| MONEDERO, MOVIMIENTO_SALDO, RECARGA, PAGO y REEMBOLSO | `monedero`, `movimiento_saldo`, `recarga`, `pago`, `reembolso` | [Monedero](../supabase/migrations/20261213000500_05_monedero.sql) |
| API_CREDENCIAL y sus permisos | `api_credencial`, `api_credencial_permiso` | [API y bitácora](../supabase/migrations/20261213000600_06_api.sql) |

Las relaciones se implementan principalmente con claves foráneas, claves primarias compuestas,
restricciones `CHECK`, índices únicos y funciones o triggers. La correspondencia es conceptual:
los nombres y la normalización del esquema actual no siempre son idénticos a los del diagrama.

### Relaciones rastreables

| Relación en el EER | Implementación en el DDL |
| --- | --- |
| USUARIOS usa DISPOSITIVOS | `dispositivo.usuario_id` referencia `usuario.actor_id`. |
| USUARIOS hace TRANSACCION_PUNTOS | `transaccion_puntos.usuario_id` referencia `usuario.actor_id`. |
| USUARIOS tiene MONEDERO | `monedero.usuario_id` referencia `usuario.actor_id` y es `UNIQUE` (1:1). |
| USUARIOS tiene ECOCARD | `ecocard.usuario_id` referencia `usuario.actor_id`. |
| USUARIOS realiza ACCION_SOSTENIBLE | `accion_sostenible.usuario_id` referencia `usuario.actor_id`. |
| ORGANIZACION lanza CAMPAÑA y ofrece RECOMPENSA | `campana.organizacion_id` y `recompensa.organizacion_id` referencian `organizacion.actor_id`. |
| ORGANIZACION define REGLA_RECOMPENSA | `regla_recompensa.organizacion_id` y `campana_id` conectan la regla con su ámbito. |
| USUARIOS canjea RECOMPENSA | `canje.usuario_id` y `canje.recompensa_id` representan el canje. |
| ORGANIZACION opera TRAMO_VIAJE | `tramo_viaje.empresa_transporte_id` referencia `empresa_transporte.organizacion_id`. |
| ECOCARD registra VIAJE y VIAJE genera ACCION_MOVILIDAD | `viaje.ecocard_id` y `accion_movilidad.viaje_id` implementan esos enlaces. |
| MONEDERO realiza MOVIMIENTO_SALDO y este registra RECARGA, PAGO o REEMBOLSO | `movimiento_saldo.monedero_id` y las PK/FK de cada subtipo implementan los enlaces. |
| ORGANIZACION tiene API_CREDENCIAL y esta agrupa permisos | `api_credencial.organizacion_id` y `api_credencial_permiso.credencial_id`. |
| ACTOR audita eventos | `bitacora_evento.actor_id` guarda el actor del evento; no existe una FK polimórfica al registro auditado. |

Esta tabla rastrea las relaciones principales; falta cotejar una por una las cardinalidades y
restricciones de todas las líneas del diagrama. Diferencias de cardinalidad detectadas en las
generalizaciones se detallan abajo.

### Diferencias de atributos y representación

- `ACCION_RECICLAJE.punto_acopio` aparece en el EER, pero no existe en `accion_reciclaje`.
- `TRAMO_VIAJE.tarifa` y `es_trasbordo` aparecen en el EER y no están en `tramo_viaje`. El EER
  también coloca `modo_transporte` en el tramo; el DDL lo guarda en `empresa_transporte`, por lo que
  no representa el modo por tramo.
- El EER muestra dos subtipos de `ECOCARD` con el mismo rótulo (`ECOCARD_DIGITAL`); el DDL actual
  solo tiene `ecocard`, sin tablas de subtipo. Hay que corregir/confirmar el nombre de esos subtipos.
- `API_CREDENCIAL.permisos` se representa como una relación normalizada en `api_credencial_permiso`,
  no como una columna de texto en `api_credencial`.
- El atributo compuesto/agrupado de fechas de CAMPAÑA se almacena como `fecha_inicio` y `fecha_fin`.

Por estas diferencias, la correspondencia no es todavía una certificación de cobertura exacta:
quedan por validar todas las relaciones, atributos y cardinalidades restantes contra el EER.

## 4. Generalizaciones: notación y garantías

En el diagrama, `d` indica especialización disjunta, `o` indica solapada, una línea doble indica
especialización total y una línea sencilla indica parcial. La columna de garantía distingue lo que
el diagrama plantea de lo que efectivamente impone el DDL:

| Generalización | Regla indicada por el EER | Garantía en el DDL actual |
| --- | --- | --- |
| `ACTOR` (marcado con `U`) | Es una categoría/unión; no usa la notación `d`/`o` de las especializaciones. | `actor.actor_tipo` restringe el tipo a usuario u organización, y triggers validan el tipo al insertar/actualizar `usuario` u `organizacion`. No hay un constraint diferido que garantice que cada fila de `actor` tenga una fila hija correspondiente; además, el DDL modela `actor` como supertipo, no como categoría de unión. |
| `ORGANIZACION` → sus seis subtipos | Solapada (`o`) y parcial (línea sencilla). | **No coincide:** el DDL la hace disjunta y total. `organizacion.tipo`, los `CHECK` de cada subtipo y sus FK compuestas impiden subtipos de tipo distinto; `verificar_organizacion_total` y los constraint triggers diferidos exigen que exista un subtipo. |
| `ACCION_SOSTENIBLE` → reciclaje, campaña y movilidad | Disjunta (`d`) y total (línea doble). | Las tablas de subtipo tienen PK/FK a `accion_sostenible`, pero no hay una restricción global que impida que una acción aparezca en varios subtipos o que exija exactamente uno. Los flujos RPC crean el subtipo correspondiente; eso no equivale a una garantía para cualquier escritura SQL. |
| `TRANSACCION_PUNTOS` → ganancia, gasto y ajuste | Disjunta (`d`) y total (línea doble). | Cada subtipo referencia la transacción con su PK, y triggers diferidos validan el signo de ganancia y gasto. No hay una restricción que exija un subtipo por transacción ni que evite que una transacción figure en varios subtipos. |
| `ECOCARD` → subtipos dibujados | Disjunta (`d`) y total (línea doble). | No hay tablas de subtipo en el DDL actual; solo existe `ecocard`. El diagrama también repite el nombre `ECOCARD_DIGITAL`, así que hay que aclarar los nombres antes de cerrar esta correspondencia. |
| `MOVIMIENTO_SALDO` → recarga, pago y reembolso | Disjunta (`d`) y total (línea doble). | Cada tabla de subtipo tiene PK/FK a `movimiento_saldo`, y el reembolso referencia un pago; no hay una restricción global que exija exactamente un subtipo por movimiento. Las RPC crean los movimientos según su operación. |

Por tanto, el DDL actual sí documenta e impone algunas reglas, pero no todas las reglas de
generalización dibujadas. Las diferencias se señalan en vez de atribuir al esquema garantías que
no tiene; para cerrar el punto, habría que decidir si se corrige el EER o si se modifica el DDL.

## 5. Capturas de la interfaz

### Página principal

![Página principal pública de eKaizen.](./web_eKaizen.png)

*Figura 3. Landing de eKaizen: presenta la página pública, la propuesta de valor y las opciones de acceso y registro.*

### Inicio de sesión

![Ventana de inicio de sesión de eKaizen.](./loginsc.png)

*Figura 4. Inicio de sesión de eKaizen: muestra el formulario para ingresar con correo y contraseña.*

### Panel de usuario

![Dashboard de usuario con EcoPoints, recompensas y opciones para obtener puntos.](./UI.png)

*Figura 5. Panel de usuario de eKaizen: muestra el saldo de EcoPoints, las recompensas y las opciones para obtener puntos.*

### Panel de organización

![Dashboard de organización con indicadores, actividades y herramientas de gestión.](./UIorg.png)

*Figura 6. Panel de organización de eKaizen: muestra indicadores e interfaces de gestión para la organización.*
