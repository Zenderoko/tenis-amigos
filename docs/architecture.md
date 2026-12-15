# Arquitectura

## Visión general

TenisAmigos es un **monolito móvil** con backend administrado (Supabase). No
usa microservicios. La app se organiza **por funcionalidades (features)**, con
responsabilidades separadas.

## Stack

| Capa | Tecnología | Notas |
|------|------------|-------|
| UI | Flutter + Dart | Android e iOS (iOS no compila en Windows) |
| Estado | Riverpod | `flutter_riverpod` 3.x |
| Navegación | GoRouter | `StatefulShellRoute` para las 4 secciones |
| Fechas | `intl` | Formato en español (`es`) |
| Zonas horarias | `timezone` | UTC ↔ `America/Santiago` con DST |
| Backend | Supabase (PostgreSQL + Auth + Storage + Realtime) | A partir de la Etapa 2 |
| Imágenes | `image_picker` | Selección de la foto de perfil |

## Capas por feature

Cada funcionalidad agrupa lo que necesita; **no se crean carpetas vacías**:

- **presentation**: pantallas, widgets y providers de estado de interfaz.
- **domain**: modelos y reglas de negocio (por ejemplo, reglas de un partido).
- **data**: repositorios y acceso a datos (Supabase y Realtime).

La interfaz **no** ejecuta consultas directas a la base de datos: siempre pasa
por un repositorio o un notifier. Esto mantiene las pantallas desacopladas del
backend y permite sustituir implementaciones en las pruebas.

## Flujo de dependencias

```
presentation  →  data (repositorio)  →  Supabase
      │
      └──────────→  domain (modelos/reglas)
```

## Navegación

`lib/app/router.dart` define:

- `StatefulShellRoute.indexedStack` con cuatro ramas (Inicio, Partidos,
  Amigos, Perfil) para conservar el estado de cada pestaña. La rama de Partidos
  (`MatchesScreen`) usa pestañas internas En curso / Invitaciones / Historial.
- Rutas de detalle y creación (`/partido/:id`, `/nuevo-partido`) fuera del
  shell, para que se abran por encima sin barra inferior. La ruta `/avisos`
  también se abre fuera del shell desde la campana de Inicio.
- Rutas de autenticación (`/login`, `/registro`, `/recuperar-contrasena`,
  `/restablecer-contrasena`) y edición de perfil (`/perfil/editar`).
- El `redirect` protege las rutas sin sesión, evita que un usuario autenticado
  vuelva a login/registro y fuerza `/restablecer-contrasena` mientras haya un
  evento `passwordRecovery` pendiente.
- `refreshListenable` combina el cambio de sesión con `AuthLinkEvents.latest`.

## Decisiones registradas

- **Riverpod 3.4.3**: los providers son *autoDispose = false* por defecto; el
  estado se cachea. `AsyncValue.value` es la forma de leer el valor actual.
- **Identidad de usuario**: el usuario actual se referencia por `id`, nunca por
  correo o nombre. Desde la Etapa 2 es el `id` de Supabase Auth.
- **Partidos**: el cliente lee `matches`, `match_participants`,
  `match_events`, `match_proposals` y `match_proposal_votes` según RLS. Crear
  partidos, responder invitaciones, invitar jugadores, cancelar, retirarse,
  eliminar jugadores y gestionar reprogramaciones pasa por RPC `SECURITY
  DEFINER` (`create_match`, `respond_match_invitation`,
  `invite_match_players`, `cancel_match`, `withdraw_from_match`,
  `remove_match_player`, `propose_reschedule`, `respond_reschedule`,
  `cancel_reschedule`); se revocaron las escrituras directas. Las RPC validan
  amistad, cupos, estados y concurrencia con `for update`, y todas las reglas
  están en `docs/business-rules.md`.
- **Reprogramación**: solo el organizador propone un nuevo horario. La fecha
  oficial no cambia hasta que todos los jugadores confirmados aprueben; un
  rechazo descarta la propuesta. Solo hay una propuesta pendiente por partido
  (`match_proposals.status = 'pending'`); una nueva la marca como `superseded`.
  Los votos viven en `match_proposal_votes`. Cada cambio de propuesta incrementa
  `matches.version`, así que el Realtime existente refresca la interfaz sin
  canales adicionales.
- **Notificaciones**: los avisos in-app se generan en el backend con triggers
  sobre `match_participants`, `match_proposals` y `matches`, fuera de las RPC de
  partidos. `notifications.dedupe_key` es única y el insert usa
  `on conflict do nothing`, así un reintento no duplica avisos. El cliente solo
  lee sus filas por RLS y marca como leído con RPC. Realtime publica
  `notifications` y el notifier recarga la lista; la campana lee el contador de
  no leídos y un listener muestra el aviso corto. La lógica vive en
  `features/notifications/` (domain, data, presentation), separada de partidos.
  `NotificationService` es el punto de extensión para FCM; hoy es no-op y no
  simula un token, aunque `PUSH_NOTIFICATIONS_ENABLED` esté activo.
- **Recordatorios**: `pg_cron` ejecuta `create_match_reminders()` cada hora y
  encola avisos para partidos confirmados que empiezan en ~24 horas. La clave
  de dedupe incluye `starts_at`, por lo que reprogramar genera un aviso nuevo.
- **Horarios**: `starts_at` se guarda en UTC y `timezone` contiene la zona IANA.
  `MatchTime` convierte con `timezone`, por lo que `America/Santiago` cambia de
  UTC-4 a UTC-3 sin cálculos manuales. La app inicializa la base IANA en `main`.
- **Realtime de partidos**: `matches` y `match_participants` se publican en
  `supabase_realtime` con `replica identity full`. El notifier de partidos
  refresca la lista y el detalle cuando cambia una invitación o un cupo.
- **Selector de jugadores**: tanto la creación como el detalle usan
  `showFriendPickerSheet`, que solo muestra amistades aceptadas y excluye a
  quienes ya ocupan una plaza activa.
- **Localización**: la app fuerza `es` y usa `flutter_localizations` +
  `initializeDateFormatting('es')`.
- **Configuración**: `.env` se empaqueta como asset y se lee con
  `flutter_dotenv`. `AppConfig` expone las claves de Supabase y los client IDs
  de Google. El archivo está en `.gitignore`.
- **Autenticación**: las pantallas solo llaman a `AuthController`; este usa
  `GoogleAuthService` (token nativo), `AuthRepository` (sesión de Supabase) y
  `ProfileRepository` (perfil). Ninguna pantalla accede a Supabase directamente.
- **Google OAuth**: Google Sign-In 7.x obtiene un ID token y se canjea con
  `signInWithIdToken` de Supabase. En Android se usa el Web Client ID como
  `serverClientId`; el cliente Android se valida por package name + SHA-1.
- **Correo/contraseña**: `signUp` envía `full_name` en los metadatos y usa
  `emailRedirectTo`. Si Supabase exige confirmación no devuelve sesión y la app
  muestra "Revisa tu correo"; si no, inicia sesión directamente.
- **Recuperación**: `resetPasswordForEmail` usa el esquema propio
  `tenisamigos://auth-callback`. `AuthLinkEvents` escucha `onAuthStateChange`
  desde `main` para no perder el evento `passwordRecovery` durante el arranque.
  La pantalla de nueva contraseña limpia el evento al guardar o cancelar.
- **Errores de auth**: el repositorio traduce códigos de Supabase (credenciales,
  correo sin confirmar, contraseña débil, rate limit, enlace expirado, etc.) a
  `AppFailure` con mensajes en español.
- **Perfil**: nombre, nivel y mano dominante se guardan en `profiles`. Los
  enums `TennisLevel` y `DominantHand` usan claves estables (`beginner`,
  `right`, etc.) y etiquetas en español; los valores antiguos se normalizan en
  la migración.
- **Foto de perfil**: se sube al bucket público `avatars` en
  `<user-id>/avatar-<timestamp>.<ext>` y se guarda la URL pública en
  `profiles.avatar_url`. Las políticas RLS limitan la escritura a la carpeta del
  usuario. Se usa `upsert: false` porque el bucket no tiene política SELECT: la
  sobrescritura, el listado y el borrado desde el cliente requieren ese permiso.
  Los nombres únicos evitan colisiones sin necesidad de sobrescribir.
- **Amistades**: una fila por pareja con índice único sobre
  `(least(user_id, friend_id), greatest(user_id, friend_id))` y estados
  `pending`, `accepted` y `rejected`. El cliente solo lee sus filas; enviar,
  responder, cancelar y eliminar pasa por RPC `SECURITY DEFINER`, y se revocan
  los permisos de escritura directa. Para agregar se busca por correo exacto, sin
  directorio público. Al tocar un amigo se abre su perfil y se puede eliminar la
  relación, lo que borra la fila para ambos. `friendships` se publica en
  `supabase_realtime` con `replica identity full` para refrescar la lista de las
  dos personas sin intervención manual. La invitación por enlace queda pendiente
  de una URL pública de la app. El provider de amigos depende de
  `authControllerProvider` para no reutilizar los datos de otra cuenta tras
  cerrar e iniciar sesión.
- **RLS de perfiles**: además del perfil propio, amigos aceptados y personas con
  partidos en común, se permite ver el perfil de quien tiene una solicitud
  pendiente con el usuario. Así el receptor puede aceptar o rechazar.
- **Endurecimiento (Etapa 7)**: las funciones auxiliares `SECURITY DEFINER` de
  las políticas pierden el `EXECUTE` de `anon` y `public` (solo
  `authenticated`), las políticas de lectura de partidos declaran
  `to authenticated`, y `set_updated_at`/`handle_new_user` fijan `pg_temp` en
  `search_path`. La verificación está en `supabase/tests/security_e2e.sql`.
- **Cierre de partidos (Etapa 7)**: `complete_finished_matches()` marca como
  `completed` los partidos activos cuyo horario venció, descarta propuestas
  pendientes, registra el evento `completed` e incrementa `matches.version`.
  La ejecuta `pg_cron` cada cinco minutos y `fetchMatches` de forma
  best-effort, así el historial se actualiza sin depender de la extensión.
- **Calendario**: `CalendarScreen` (semanal y mensual) vivía sin enlace; ahora
  se abre desde el icono del AppBar de Inicio con la ruta `/calendario`,
  fuera del shell, como el detalle de partido.
- **Sesión**: Supabase restaura la sesión al iniciar. El router decide la
  pantalla inicial de forma perezosa, después de `Supabase.initialize`.
- **Validadores y pruebas**: `AuthValidators` centraliza las reglas de los
  formularios. Las pruebas cubren validadores, enums, navegación, formularios,
  amistades, perfil de amigo, eliminación con Realtime, reglas de partidos y
  conversión de zonas horarias.

## Pendiente (etapas siguientes)

- Configuración de Firebase Cloud Messaging y envío real de push: requiere
  proyecto Firebase, `google-services.json` y la integración del token en
  `NotificationService`. No se afirma que el push funcione hasta entonces.
- Preferencias de avisos por tipo (el interruptor de Perfil es solo local).
- Invitación de amistades por enlace, cuando exista una URL pública de la app.
- Opcional: política SELECT para que el dueño pueda listar, borrar o
  sobrescribir sus fotos desde el cliente.
