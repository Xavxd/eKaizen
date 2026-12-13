# eKaizen

eKaizen es una aplicación web para reconocer acciones sostenibles con EcoPoints y conectar a sus
miembros con recompensas ofrecidas por organizaciones asociadas. El proyecto incluye una página
pública, registro e inicio de sesión, un dashboard para miembros y otro para organizaciones.

Sitio publicado: <https://xavxd.github.io/eKaizen/>

## Arquitectura

La aplicación no tiene un servidor web propio ni un proceso de compilación. Las páginas HTML, los
estilos y el JavaScript se sirven como archivos estáticos (actualmente, desde GitHub Pages). El
navegador se conecta directamente a Supabase para autenticación y datos:

```mermaid
flowchart LR
    Browser["Navegador<br/>HTML · CSS · JavaScript"] -->|descarga archivos estáticos| Pages["GitHub Pages"]
    Browser -->|Supabase JS SDK| Auth["Supabase Auth"]
    Browser -->|db.rpc(...)| RPC["Funciones RPC de PostgreSQL"]
    RPC --> DB["Base de datos Supabase<br/>PostgreSQL + RLS"]
    Auth -->|identidad y sesión| RPC
```

El frontend envía las operaciones de negocio mediante funciones PostgreSQL invocadas con
`db.rpc(...)`. Las funciones aplican las validaciones y comprobaciones de sesión o permisos que
corresponden a cada operación. Las tablas de la funcionalidad de organizaciones tienen Row Level
Security (RLS) activado y los roles del navegador no tienen acceso directo a ellas; las operaciones
permitidas se exponen mediante RPC.

## Tecnologías

- **HTML5** para las páginas y formularios.
- **CSS3** para el diseño, más `normalize.css`.
- **JavaScript sin framework** para la interacción del navegador.
- **Supabase JavaScript SDK v2**, cargado desde jsDelivr, para Auth y llamadas a RPC.
- **Supabase Auth** para registro, inicio de sesión, confirmación de correo y enlaces de acceso.
- **Supabase Database / PostgreSQL** para datos, validaciones y lógica de negocio.
- **`qrcode-generator`** para representar códigos QR. El dashboard carga la copia local en
  `frontend/assets/js/vendor/`.
- **GitHub Pages** para publicar los archivos estáticos.

No hay un framework de frontend, API REST propia, backend Node.js ni pipeline de compilación
definido en el repositorio. `frontend/package.json` declara `qrcode-generator`, pero el sitio carga
la biblioteca desde el archivo local incluido.

## Estructura del repositorio

```text
.
├── index.html                         # Página pública e inicio de sesión
├── register.html                      # Registro de miembros y solicitud de organizaciones
├── dashboard.html                     # Dashboard personal
├── organization-dashboard.html        # Dashboard de organizaciones
├── frontend/
│   ├── assets/css/                    # Estilos y normalize.css
│   ├── assets/img/                    # Imágenes
│   └── assets/js/
│       ├── main.js                    # Inicio de sesión y navegación inicial
│       ├── register.js                # Registro y solicitud de organización
│       ├── dashboard.js               # EcoPoints, actividades y recompensas
│       ├── organization-dashboard.js  # Funciones del dashboard de organización
│       ├── supabase-client.js          # Cliente de Supabase
│       └── vendor/                    # Biblioteca QR local
└── supabase/
    ├── migrations/                    # SQL versionado para la base de datos
    └── README.md                      # Instrucciones operativas de Supabase
```

`backend/esquema.sql` está vacío actualmente. Para instalar la funcionalidad documentada de
organizaciones, la referencia vigente del esquema es la migración en `supabase/migrations/`.

## Cómo se conectan las partes

1. **Página pública:** `index.html` carga `main.js`, que abre el formulario de inicio de sesión y
   consulta `ekaizen_get_org_context` para dirigir al usuario autenticado a su dashboard personal
   o al de organización. La página también consulta `contar_heroes` para mostrar el contador.
2. **Registro:** `register.html` carga `register.js`. El formulario personal crea un usuario con
   Supabase Auth y solicita confirmación por correo. El formulario de organización invoca
   `ekaizen_submit_organization_request`.
3. **Dashboard personal:** `dashboard.html` carga `dashboard.js`, que usa RPC para emitir códigos de
   actividad, consultar puntos y recompensas, reclamar recompensas y gestionar canjes.
4. **Dashboard de organización:** `organization-dashboard.html` carga
   `organization-dashboard.js`, que obtiene el contexto y el rol de la organización y usa RPC para
   administrar perfil, campañas, recompensas, personal y verificaciones.
5. **Base de datos:** la migración crea las tablas `ekaizen_organizations`,
   `ekaizen_org_members`, `ekaizen_activity_codes`, `ekaizen_point_ledger`,
   `ekaizen_campaigns`, `ekaizen_rewards`, `ekaizen_reward_redemptions` y
   `ekaizen_activity_rules`, además de sus funciones RPC y controles de acceso.

### Flujo de organizaciones

Una persona envía una solicitud con el nombre, tipo, correo de contacto y detalles opcionales. La
solicitud queda pendiente hasta que un administrador la apruebe desde Supabase. Tras la aprobación,
la persona de contacto debe tener una cuenta eKaizen con correo confirmado; al iniciar sesión con
ese mismo correo, la aplicación la asocia como propietaria de la organización.

Los tipos de organización disponibles son municipio, empresa de reciclaje, institución financiera,
empresa de transporte, comercio y ONG/universidad. El dashboard ofrece funciones según el rol
(propietario, administrador, operador o analista). Los propietarios y administradores pueden
gestionar el personal; propietarios, administradores y operadores pueden gestionar campañas y
recompensas. La aprobación de organizaciones es una tarea administrativa de Supabase, no una
operación pública del cliente.

### Puntos, códigos y canjes

- Los miembros generan códigos temporales para actividades sostenibles. La base de datos valida el
  código y su uso único al verificarlo y registra los puntos en el ledger.
- Las reglas iniciales asignan 10 puntos al reciclaje, 5 al transporte público y 15 a determinadas
  campañas. Los tipos habilitados y sus valores se configuran en `ekaizen_activity_rules`.
- Un miembro puede canjear puntos por una recompensa activa. La base de datos controla el saldo y
  emite un código de un solo uso; si se cancela antes de canjearlo, se reembolsan los puntos.
- El escaneo con cámara usa `BarcodeDetector`, disponible en navegadores compatibles y en un
  contexto seguro (HTTPS o `localhost`). También se puede introducir el código manualmente.

## Configuración y ejecución local

### Requisitos

- Un proyecto Supabase con Auth y PostgreSQL.
- Un servidor de archivos estáticos para servir el repositorio.
- Conexión a Internet para el SDK de Supabase que se carga desde jsDelivr.

### Pasos

1. Configura los proveedores de correo en Supabase Auth y las URL permitidas de tu entorno local y
   del sitio publicado. Los enlaces de confirmación y acceso deben poder volver a `index.html` o a
   `organization-dashboard.html`, según el flujo.
2. Ejecuta `supabase/migrations/20261210000000_organization_dashboard.sql` en el SQL Editor de
   Supabase antes de probar los dashboards, solicitudes de organizaciones, puntos o recompensas.
   La guía de operación y aprobación está en [`supabase/README.md`](./supabase/README.md).
3. Configura el URL del proyecto y su **publishable key** (o clave `anon` heredada) en
   `frontend/assets/js/supabase-client.js`. Esa configuración se entrega al navegador y no debe
   contener una `service_role` key ni otro secreto. La clave pública no sustituye a RLS ni a las
   validaciones de las funciones RPC.
4. Desde la raíz del repositorio, inicia un servidor estático, por ejemplo:

   ```bash
   python3 -m http.server 8000
   ```

   Abre <http://localhost:8000/>. No abras los archivos directamente con `file://`, porque Auth y
   las llamadas a Supabase requieren un origen HTTP.

5. Para publicar, sirve los archivos del repositorio desde GitHub Pages y asegúrate de que la URL
   publicada esté permitida en la configuración de Auth de Supabase.

No hay scripts de `build`, `test` o `start` configurados en `frontend/package.json`; el sitio se
ejecuta directamente desde los archivos estáticos.

## Configuración y dependencias que conviene conocer

- `frontend/assets/js/supabase-client.js` contiene actualmente la configuración del proyecto para
  el navegador. Si se conecta otro proyecto de Supabase, hay que actualizar sus valores.
- La página pública llama a `contar_heroes`, pero esa función no está definida en los archivos SQL
  incluidos en este repositorio. El contador requiere que exista una función RPC compatible en el
  proyecto Supabase; no forma parte de la migración del dashboard de organizaciones.
- La migración de organizaciones es necesaria para las funciones RPC de los dashboards. Si una
  llamada falla, revisa los mensajes de la consola del navegador y los registros de Supabase.
- La funcionalidad de cámara requiere HTTPS o `localhost`. En una conexión no segura se puede
  introducir el código manualmente.

## Documentación adicional

- [Configuración del dashboard y flujos de Supabase](./supabase/README.md)
- [Sitio eKaizen publicado](https://xavxd.github.io/eKaizen/)
