# Configuración de Supabase, correo y Google OAuth

Esta guía deja el proyecto listo para registrarse e iniciar sesión con Google o
con correo/contraseña, confirmar el correo y recuperar la contraseña. Los IDs
concretos del entorno están en `google_oauth_config.txt` (archivo local, no
versionado) y en `.env`.

## 1) Proyecto Supabase

1. Ve a [supabase.com](https://supabase.com) y crea o abre el proyecto.
2. En **Settings → API** copia:
   - **Project URL** → `SUPABASE_URL`
   - **Publishable key** → `SUPABASE_PUBLISHABLE_KEY`
3. Copia `.env.example` a `.env` y completa esos valores.

## 2) Migraciones

En **SQL Editor** ejecuta, en este orden:

1. `supabase/migrations/20261028000000_init_schema.sql`
2. `supabase/migrations/20261028000001_rls_policies.sql`
3. `supabase/migrations/20261030000000_profile_on_signup.sql`
4. `supabase/migrations/20261030000001_fix_rls_recursion.sql`
5. `supabase/migrations/20261101000000_profile_fields_and_avatars.sql`
6. `supabase/migrations/20261103000000_friendships.sql`
7. `supabase/migrations/20261103000001_remove_friend_realtime.sql`
8. `supabase/migrations/20261104000000_matches.sql`
9. `supabase/migrations/20261105000000_cancel_reschedule.sql`
10. `supabase/migrations/20261106000000_remove_player.sql`
11. `supabase/migrations/20261107000000_notifications.sql`
12. `supabase/migrations/20261108000000_security_hardening.sql`
13. `supabase/migrations/20261109000000_complete_matches.sql`

La tercera migración crea un trigger en `auth.users` que inserta el perfil en
`public.profiles` automáticamente al registrar una cuenta (incluido Google).
La cuarta corrige una recursión infinita de las políticas RLS que impedía
consultar `profiles`. La quinta normaliza los valores de nivel y mano dominante,
añade restricciones de validación y crea el bucket `avatars` con sus políticas.
La sexta normaliza las amistades (una fila por pareja, sin autosolicitudes),
limita la escritura directa y crea las RPC para enviar, aceptar/rechazar y
cancelar solicitudes. Depende de las funciones `are_friends` y `share_match` de
la cuarta migración, así que respeta el orden. La séptima añade la RPC
`remove_friend`, configura `replica identity full` y publica `friendships` en
`supabase_realtime` para que ambos usuarios vean los cambios sin refrescar. La
octava crea las RPC de partidos, ajusta las políticas de jugadores, añade
restricciones e índices y publica `matches` y `match_participants` en Realtime.
La novena añade la cancelación, el retiro y la reprogramación: crea la tabla
`match_proposal_votes`, las RPC `cancel_match`, `withdraw_from_match`,
`propose_reschedule`, `respond_reschedule` y `cancel_reschedule`, amplía los
tipos de evento y publica las propuestas en Realtime.
La décima añade la RPC `remove_match_player` para que el organizador elimine a
un jugador, con las respuestas `removed` y el evento `removed`. La undécima
crea la tabla `notifications` con los triggers que generan avisos y el job de
recordatorios. La duodécima endurece los permisos de las funciones auxiliares
y las políticas de lectura. La decimotercera cierra los partidos jugados.
La app también verifica el perfil después del login como respaldo.

## 3) Correo, confirmación y enlaces profundos

En Supabase → **Authentication → URL Configuration**:

1. **Site URL**: la URL web del proyecto o `http://localhost:3000` en
   desarrollo.
2. **Redirect URLs**: añade exactamente
   `tenisamigos://auth-callback` (Android/iOS) y, si usas web, la URL del
   origen (por ejemplo `http://localhost:3000/`).

En **Authentication → Providers → Email**:

1. Verifica que el proveedor esté habilitado.
2. Decide si **Confirm email** estará activo. Si lo está, tras registrarse la
   app muestra la pantalla "Revisa tu correo" y permite reenviar el enlace.
3. Revisa las plantillas **Confirm signup** y **Reset password**. Deben incluir
   el enlace `{{ .ConfirmationURL }}` que Supabase genera con la Redirect URL.

El esquema `tenisamigos` está registrado en
`android/app/src/main/AndroidManifest.xml` y en `ios/Runner/Info.plist`. Al
abrir el enlace, Supabase procesa el `code` y la app muestra la pantalla para
crear la contraseña nueva.

## 4) Credenciales en Google Cloud

Entra a [Google Cloud Console](https://console.cloud.google.com/) → **APIs &
Services → Credentials** y crea dos OAuth client IDs.

### a) Cliente Web (obligatorio)

- Tipo: **Web application**
- Nombre: `TenisAmigos Web`
- **Authorized redirect URIs**:
  `https://<project-ref>.supabase.co/auth/v1/callback`
- Copia el **Client ID** → `GOOGLE_WEB_CLIENT_ID`

Este Client ID se usa como `serverClientId` en Android y debe ser el mismo que
se configure en Supabase.

### b) Cliente Android (obligatorio)

- Tipo: **Android**
- Nombre: `TenisAmigos Android`
- **Package name**: `com.tenisamigos.tenis_amigos`
- **SHA-1 certificate fingerprint**: el valor de `google_oauth_config.txt`
  (`F0:AA:C4:5C:97:11:3D:9B:24:5A:48:69:03:A6:46:CB:BE:24:23:FE`)
- Copia el **Client ID** → `GOOGLE_ANDROID_CLIENT_ID`

El Client ID de Android se vincula al SHA-1 y al package name. La app no lo envía
desde Dart; Google lo resuelve en el dispositivo.

> Si cambias de keystore (por ejemplo, al firmar release), debes registrar el
> nuevo SHA-1 en este mismo cliente de Android.

## 5) Proveedor Google en Supabase

En Supabase → **Authentication → Providers → Google**:

1. Activa el proveedor.
2. Pega el **Client ID** del cliente Web.
3. Pega el **Client Secret** del cliente Web (solo está en Google Cloud; no se
   guarda en el repositorio).
4. Guarda los cambios.

## 6) Variables locales

En `.env`:

```env
SUPABASE_URL=https://<project-ref>.supabase.co
SUPABASE_PUBLISHABLE_KEY=<publishable-key>
GOOGLE_WEB_CLIENT_ID=<web-client-id>.apps.googleusercontent.com
GOOGLE_ANDROID_CLIENT_ID=<android-client-id>.apps.googleusercontent.com
```

`.env` se incluye como asset en tiempo de compilación y está en `.gitignore`.
El código lo lee con `flutter_dotenv` en `lib/main.dart`.

## 7) Emulador Android

AVD usada en las pruebas: `flutter_emulator`. Al iniciarla, el ID de ADB es
`emulator-5554`; los comandos de este documento asumen ese ID.

El flujo de Google necesita una cuenta de Google en el dispositivo:

1. Abre **Settings → Passwords & accounts → Add account → Google** en el
   emulador.
2. Inicia sesión con una cuenta real.
3. Usa una imagen de emulador con **Google Play Services** (por ejemplo,
   Pixel API 35).

## 8) Storage de fotos de perfil

La migración `20261101000000_profile_fields_and_avatars.sql` crea el bucket
público `avatars` con límite de 5 MB y tipos `image/jpeg`, `image/png`,
`image/webp`, `image/gif` e `image/heic`. Las políticas permiten escribir solo
dentro de la carpeta con el id del usuario (`<user-id>/...`) y la lectura
pública se hace por URL.

Si el bucket ya existe, la migración actualiza su configuración y las políticas
sin borrar los archivos.

La app sube cada foto con un nombre único (`avatar-<timestamp>`) y sin
sobrescribir. Las políticas actuales no incluyen SELECT para el dueño, así que
listar, borrar o reemplazar archivos desde el cliente requiere añadir esa
política en el dashboard.

## 9) Amigos

La migración `20261103000000_friendships.sql` busca a la otra persona por su
correo exacto en `auth.users` y usa su perfil de `public.profiles`. No hay un
directorio público de usuarios: para agregar a alguien necesitas su correo.

La app no escribe directamente en `friendships`. Las operaciones pasan por
`send_friend_request_by_email`, `respond_friend_request`,
`cancel_friend_request` y `remove_friend`, que comprueban quién envía, quién
responde y el estado de la solicitud. Al tocar un amigo se abre su perfil y
desde ahí se puede eliminar la amistad; la fila única desaparece para ambos.

La séptima migración también publica `friendships` en Supabase Realtime. Si la
lista no se actualiza sola cuando la otra persona envía, acepta o elimina una
amistad, revisa que esa migración se haya aplicado y que la tabla aparezca en
la publicación `supabase_realtime`.

## 10) Partidos

La migración `20261104000000_matches.sql` crea `create_match`,
`respond_match_invitation` e `invite_match_players`. Las tres son
`SECURITY DEFINER`: validan amistades aceptadas, cupos, estados, fechas y
concurrencia, y revocan las escrituras directas del cliente sobre `matches`,
`match_participants` y `match_events`. El detalle de las reglas está en
[`business-rules.md`](business-rules.md).

La migración también permite que cualquier participante lea a todos los
jugadores del partido (antes solo se veía la fila propia o el organizador),
agrega restricciones de duración/lugar e índices, y publica `matches` y
`match_participants` en `supabase_realtime`. Si no aparece la migración en el
SQL Editor, recarga el proyecto y confirma que ejecutaste la octava antes de
probar la app.

Los horarios se guardan en UTC y se muestran en `America/Santiago` con el
paquete `timezone`. Si pruebas desde otra zona horaria, la app mantiene la hora
de Chile como referencia del MVP.

La novena migración agrega la cancelación (organizador), el retiro de jugadores
confirmados y las propuestas de reprogramación. Solo el organizador propone un
nuevo horario; la fecha oficial cambia cuando todos los jugadores confirmados
aprueban, y un rechazo la descarta. Las reglas completas están en
[`business-rules.md`](business-rules.md). Después de aplicarla, el E2E de
backend se ejecuta con `supabase/tests/stage5_e2e.sql`.

La décima migración permite que el organizador elimine a un jugador activo
(invitado o confirmado) que ya no podrá asistir. El E2E de backend de esta
función se ejecuta con `supabase/tests/remove_player_e2e.sql`.

La undécima migración crea la tabla `notifications` y los triggers que generan
los avisos a partir de participantes, propuestas y cancelaciones. El cliente
solo lee y marca como leído mediante RPC. Los avisos tienen `dedupe_key` única,
así que reintentar una operación no duplica avisos. También crea
`device_tokens` y la RPC `register_device_token`, pero **no activa Firebase**:
el push sigue sin funcionar y la app no simula un token.

Para verificar el backend, ejecuta `supabase/tests/notifications_e2e.sql` en el
SQL Editor: todas las filas deben quedar en `ok = true`. Requiere los usuarios
`amonsalveru@gmail.com` y `amonsalveru+e2e@gmail.com`.

### Recordatorios con pg_cron

La migración intenta activar la extensión `pg_cron` y crear el job
`tenis-amigos-match-reminders`, que ejecuta `create_match_reminders()` cada
hora. Si la extensión no está disponible, la migración termina igual y avisa
por `NOTICE`. Para activarlo:

1. En Supabase, abre **Database → Extensions** y habilita `pg_cron`.
2. Vuelve a ejecutar la undécima migración (es idempotente) o crea el job a
   mano:

```sql
select cron.schedule(
  'tenis-amigos-match-reminders',
  '0 * * * *',
  'select public.create_match_reminders()'
);
```

`create_match_reminders()` crea avisos para partidos confirmados que empiezan
entre 23 y 25 horas después. La clave de dedupe incluye la hora de inicio, así
que reprogramar un partido genera un recordatorio nuevo sin repetir el viejo.

## 11) Endurecimiento de seguridad

La migración `20261108000000_security_hardening.sql` cierra los hallazgos de la
revisión de seguridad de la Etapa 7:

- Quita el `EXECUTE` de `anon` y `public` a las funciones auxiliares
  (`are_friends`, `share_match`, `is_match_participant`, `is_match_organizer` e
  `is_accepted_participant`). Antes cualquiera podía invocarlas y sondear
  amistades o participación en partidos conociendo los UUIDs.
- Declara `to authenticated` en las políticas de lectura de `matches`,
  `match_participants`, `match_proposals` y `match_events`, para que el rol
  `anon` no las evalúe.
- Fija `search_path` con `pg_temp` en `set_updated_at` y `handle_new_user`.

No cambia el comportamiento de la app: `authenticated` conserva todos los
permisos que usa.

Para verificarlo, ejecuta `supabase/tests/security_e2e.sql` en el SQL Editor:
crea unos datos temporales, comprueba RLS, permisos revocados y autorización de
las RPC con sesiones simuladas, y los borra. Todas las filas deben salir en
`ok = true`. Requiere los usuarios `amonsalveru@gmail.com` y
`amonsalveru+e2e@gmail.com` y las migraciones anteriores aplicadas.

## 12) Cierre de partidos jugados

La migración `20261109000000_complete_matches.sql` crea
`complete_finished_matches()`, que marca como `completed` los partidos activos
cuyo horario ya terminó: descarta las propuestas pendientes, registra el evento
`completed` e incrementa `matches.version` para que Realtime refresque la
interfaz. Se ejecuta una vez al aplicarla (cierra los partidos existentes ya
jugados) y después con `pg_cron` cada cinco minutos
(`tenis-amigos-complete-matches`). El cliente también la invoca al cargar la
lista de partidos, de forma best-effort, así que funciona aunque `pg_cron` no
esté activo.

El E2E `supabase/tests/complete_match_e2e.sql` comprueba el cierre, el evento,
el descarte de propuestas, la idempotencia y los permisos: todas las filas
deben salir en `ok = true`.

## 13) Ejecutar

```powershell
flutter pub get
flutter run -d emulator-5554 --debug
```

En el primer inicio de sesión Supabase crea el usuario en `auth.users` y la app
guarda su perfil en `public.profiles` con nombre y foto. Con correo/contraseña,
si la confirmación está activa, el usuario debe abrir el enlace del correo antes
de entrar. La recuperación de contraseña abre la app mediante
`tenisamigos://auth-callback`.

## Problemas frecuentes

| Síntoma | Causa probable |
|---------|----------------|
| `clientConfigurationError` | SHA-1 o package name incorrectos en el cliente Android. |
| `providerConfigurationError` | Google Play Services no disponible o cliente mal configurado. |
| `provider is not enabled` | El proveedor Google no está activo en Supabase. |
| `invalid token` | El `GOOGLE_WEB_CLIENT_ID` no coincide con el de Supabase. |
| `Could not find the table 'public.profiles'` | Faltan las migraciones. |
| No aparece ninguna cuenta | El emulador no tiene una cuenta de Google añadida. |
| El enlace de correo no vuelve a la app | Falta `tenisamigos://auth-callback` en Redirect URLs. |
| `No encontramos el bucket avatars` | Falta aplicar la quinta migración. |
| `new row violates row-level security policy` al subir la foto | El cliente intenta sobrescribir (`upsert`) o listar/borrar sin política SELECT; la app actual sube con `upsert: false`. |
| `Could not find the function public.send_friend_request_by_email` | Falta aplicar la sexta migración. |
| `Could not find the function public.remove_friend` | Falta aplicar la séptima migración. |
| `permission denied for table friendships` | El cliente intenta escribir directamente; usa las RPC de las migraciones sexta y séptima. |
| `Could not find the function public.create_match` | Falta aplicar la octava migración. |
| `permission denied for table matches` | El cliente intenta escribir directamente; usa las RPC de partidos. |
| Solo aparece el organizador en un partido | Falta aplicar la octava migración o no se actualizó la política de `match_participants`. |
| La lista de partidos no se actualiza sola | Falta aplicar la octava migración o `matches`/`match_participants` no están en `supabase_realtime`. |
| `Could not find the function public.cancel_match` | Falta aplicar la novena migración. |
| `permission denied for table match_proposals` | El cliente intenta escribir directamente; usa las RPC de la novena migración. |
| `Could not find the function public.remove_match_player` | Falta aplicar la décima migración. |
| `Could not find the table 'public.notifications'` | Falta aplicar la undécima migración. |
| `Could not find the function public.mark_notification_read` | Falta aplicar la undécima migración. |
| `permission denied for table notifications` | El cliente intenta escribir directamente; usa las RPC de la undécima migración. |
| Los avisos no se actualizan solos | Falta aplicar la undécima migración o `notifications` no está en `supabase_realtime`. |
| No llegan recordatorios | Activa `pg_cron` y comprueba el job `tenis-amigos-match-reminders`. |
| El paso 28 del E2E de seguridad sale en `ok = false` | Falta aplicar `20261108000000_security_hardening.sql`. |
| Un partido jugado sigue en "En curso" | Falta aplicar `20261109000000_complete_matches.sql` o activa `pg_cron`. |
| La solicitud de amistad no aparece | El receptor debe confirmar su correo y tener perfil; revisa que el correo sea exacto. |
| La lista de amigos no se actualiza sola | Falta aplicar la séptima migración o `friendships` no está en la publicación `supabase_realtime`. |
| El correo de confirmación no llega | Revisa el proveedor Email y la bandeja de spam. |
