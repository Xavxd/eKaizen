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
    Browser["Navegador<br/>HTML · CSS · JavaScript"] -->|"descarga archivos estáticos"| Pages["GitHub Pages"]
    Browser -->|"Supabase JS SDK"| Auth["Supabase Auth"]
    Browser -->|"db.rpc()"| RPC["Funciones RPC de PostgreSQL"]
    RPC --> DB["Base de datos Supabase<br/>PostgreSQL + RLS"]
    Auth -->|"identidad y sesión"| RPC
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

No hay un framework de frontend, backend Node.js ni pipeline de compilación definido. La API abierta
se sirve mediante Supabase Edge Functions. `frontend/package.json` declara `qrcode-generator`, pero
el sitio carga la biblioteca desde el archivo local incluido.

## Estructura del repositorio

```text
.
├── index.html                         # Página pública e inicio de sesión
├── register.html                      # Registro de miembros y solicitud de organizaciones
├── dashboard.html                     # Dashboard personal
├── organization-dashboard.html        # Dashboard de organizaciones
├── frontend/
│   ├── package.json                   # Dependencias del frontend
│   ├── package-lock.json              # Versiones fijadas
│   └── assets/
│       ├── README.md                  # Notas de los recursos estáticos
│       ├── css/
│       │   ├── normalize.css          # Normalización de estilos
│       │   └── style.css              # Estilos de la aplicación
│       ├── img/                       # Imágenes de fondo
│       └── js/
│           ├── main.js                # Inicio de sesión y navegación
│           ├── register.js            # Registro de usuarios y organizaciones
│           ├── dashboard.js           # Dashboard personal
│           ├── organization-dashboard.js # Dashboard de organizaciones
│           ├── session.js             # Gestión de sesión
│           ├── supabase-client.js      # Cliente de Supabase
│           └── vendor/
│               └── qrcode-generator.js # Generación local de códigos QR
└── supabase/
    ├── migrations/
    │   ├── 20261210000000_organization_dashboard.sql # Esquema anterior, fuente para migrar datos
    │   ├── 20261213000100_01_identidad.sql           # Actores, usuarios, organizaciones y subtipos
    │   ├── 20261213000200_02_acciones.sql            # Catálogos, campañas y acciones
    │   ├── 20261213000300_03_puntos.sql              # Puntos, recompensas y canjes
    │   ├── 20261213000400_04_transporte.sql          # EcoCard, viajes y tramos
    │   ├── 20261213000500_05_monedero.sql            # Monedero, recargas, pagos y reembolsos
    │   └── 20261213000600_06_api.sql                 # API, bitácora, RPC y limpieza de datos anteriores
    ├── functions/
    │   └── open-api/
    │       └── index.ts               # Endpoints públicos protegidos por API key
    ├── evidencia_parcial3.sql         # Consultas de comprobación para el parcial
    └── README.md                      # Guía de migraciones y operación
```

El DDL canónico está en las migraciones de `supabase/migrations/`. Para consulta y entrega académica
hay una copia consolidada en [`docs/ddl-modelos.sql`](./docs/ddl-modelos.sql); es una referencia
generada, no se debe ejecutar ni usar en lugar de las migraciones.

## Cómo se conectan las partes

1. **Página pública:** `index.html` carga `main.js`, que abre el formulario de inicio de sesión y
   consulta `organizacion_contexto` para dirigir al usuario autenticado a su dashboard personal
   o al de organización. La página también consulta `contar_heroes` para mostrar el contador.
2. **Registro:** `register.html` carga `register.js`. El formulario personal crea un usuario con
   Supabase Auth y solicita confirmación por correo. El formulario de organización invoca
   `ekaizen_submit_organization_request`.
3. **Dashboard personal:** `dashboard.html` carga `dashboard.js`, que usa RPC para emitir códigos de
   actividad, consultar puntos y recompensas, reclamar recompensas y gestionar canjes.
4. **Dashboard de organización:** `organization-dashboard.html` carga
   `organization-dashboard.js`, que obtiene el contexto y el rol de la organización y usa RPC para
   administrar perfil, campañas, recompensas, personal y verificaciones.
5. **Base de datos:** las migraciones versionadas crean identidad, organizaciones especializadas,
   acciones verificadas, ledger de puntos, recompensas, transporte, monedero, bitácora y RPC.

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

- Los miembros generan códigos temporales para actividades sostenibles. La verificación crea la
  acción, su subtipo y los puntos en una sola transacción.
- Las reglas iniciales asignan 10 puntos por kg de reciclaje, 5 por viaje sostenible y 15 por
  campaña. Los valores se encuentran en `regla_recompensa`.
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
2. Ejecuta en orden todos los archivos SQL de `supabase/migrations/` en el SQL Editor de Supabase.
   La migración final convierte los datos del esquema anterior y elimina las tablas `ekaizen_*`.
   La guía, reglas del modelo y consultas de evidencia están en
   [`supabase/README.md`](./supabase/README.md) y
   [`supabase/evidencia_parcial3.sql`](./supabase/evidencia_parcial3.sql).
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

6. Despliega `supabase/functions/open-api` como Edge Function `open-api`. Sus endpoints
   `GET /campaigns` y `GET /impact` reciben la clave en `x-api-key`; la base conserva únicamente
   el hash SHA-256. No incluyas una service role key en el frontend.

No hay scripts de `build`, `test` o `start` configurados en `frontend/package.json`; el sitio se
ejecuta directamente desde los archivos estáticos.

## Configuración y dependencias que conviene conocer

- `frontend/assets/js/supabase-client.js` contiene actualmente la configuración del proyecto para
  el navegador. Si se conecta otro proyecto de Supabase, hay que actualizar sus valores.
- `contar_heroes` cuenta las filas en `usuario` y se define en las migraciones.
- Las migraciones nuevas deben ejecutarse en orden después de la migración inicial. Si una
  llamada falla, revisa los mensajes de la consola del navegador y los registros de Supabase.
- La funcionalidad de cámara requiere HTTPS o `localhost`. En una conexión no segura se puede
  introducir el código manualmente.

## Documentación adicional

- [Ficha de los modelos de datos](./docs/ficha-modelos.md)
- [DDL consolidado de referencia](./docs/ddl-modelos.sql)
- [Configuración del dashboard y flujos de Supabase](./supabase/README.md)
- [Sitio eKaizen publicado](https://xavxd.github.io/eKaizen/)

## Autores

- **Alvarez Cariño Jonathan Xavier**
- **Ramírez Rodríguez Andrés**
