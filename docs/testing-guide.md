# Guía de prueba con un grupo pequeño

Esta guía sirve para validar TenisAmigos con 3-5 personas durante unos diez
minutos cada una (Etapa 7, Fase C). Quien organiza la prueba prepara el
entorno; cada probador solo sigue el checklist.

## Requisitos

- Proyecto Supabase activo con las 13 migraciones aplicadas
  (ver [`setup-supabase.md`](setup-supabase.md)) y `pg_cron` habilitado.
- La app instalada (APK de debug o build web) y `.env` configurado.
- Para cada probador: una cuenta nueva (Google o correo con confirmación) y,
  si es posible, otro probador con quien crear un partido.
- Si se va a probar el cierre de partidos jugados, aplica antes
  `20261109000000_complete_matches.sql`.

## Preparar la app para los probadores

No hace falta instalar Flutter en ningún otro sitio. Hay dos opciones:

### Opción A — APK en móvil Android (recomendada)

Prueba todo el alcance de la app (incluido inicio con Google).

1. Compilar una vez: `flutter build apk --debug --split-per-abi`. Los archivos
   quedan en `build/app/outputs/flutter-apk/`:

   | Archivo | Para quién |
   |---|---|
   | `app-arm64-v8a-debug.apk` (93 MB) | Móviles Android modernos (la mayoría, desde ~2017) |
   | `app-armeabi-v7a-debug.apk` (73 MB) | Móviles viejos de 32 bits (si dice "no compatible", envía este) |
   | `app-debug.apk` (140 MB) | Versión completa, para emulador o depuración |

2. Envía `app-arm64-v8a-debug.apk` a cada probador por **correo o Drive**
   (evita WhatsApp con archivos APK: puede dañarlos o dejarlos incompletos, y
   la app luego falla al abrir). **No se debe recompilar con firma de
   release**: el SHA-1 del debug keystore es el que está registrado en Google
   Cloud y permite el inicio con Google.
3. En el móvil: abrir el archivo → permitir "instalar de orígenes
   desconocidos" → instalar.
4. Cada probador entra con su propia cuenta (Google o correo).

**Mensaje listo para enviar al grupo:**

> ¡Hola! Estamos probando TenisAmigos, la app para organizar partidos de tenis
> entre amigos 🎾
>
> 1. Te mando el archivo .apk; tócalo para instalarlo (si te pide, permite
>    "instalar de orígenes desconocidas").
> 2. Abre la app y crea tu cuenta con Google o con tu correo.
> 3. Dedícale 10 minutos a esta lista: registro, tu perfil, agregar a un
>    amigo, crear un partido, el calendario y los avisos.
> 4. Cualquier cosa rara: mándame captura y dime en qué paso pasó.

### Opción B — Versión web (sin instalar nada)

1. En tu PC: `flutter run -d web-server --web-port=8080`.
2. Quienes estén en tu red local abren `http://<IP-de-tu-PC>:8080` (la IP se
   ve con `ipconfig`; si Windows pregunta, permite el puerto en el firewall).
3. Para gente remota: publica la carpeta `build/web` en cualquier hosting
   estático (Netlify Drop, Vercel o GitHub Pages) y añade su URL a
   **Site URL** y **Redirect URLs** en Supabase.
4. Consejo: en la web, para minimizar fricción, registren con correo y
   contraseña.

### Cómo cubrir los flujos de dos jugadores

- Ideal: dos probadores a la vez (uno envía la solicitud o invita, el otro
  acepta).
- Alternativa: tú con una segunda cuenta abierta en otro navegador o
  dispositivo como "comodín".

## Checklist del probador (~10 minutos)

### 1. Registro e inicio de sesión (2 min)

- [ ] Registro con correo: llega la confirmación y se puede entrar.
- [ ] O inicio de sesión con Google.
- [ ] El saludo de Inicio muestra tu nombre.

### 2. Perfil (1 min)

- [ ] Editar nombre, nivel o mano dominante y cerrar la app: al volver,
      los cambios siguen ahí.
- [ ] Cerrar sesión y volver a entrar: la sesión se conserva.

### 3. Amigos (2 min)

- [ ] Enviar una solicitud por correo exacto a otro probador.
- [ ] El receptor la ve, la acepta y aparece en "Mis amigos".
- [ ] Tocar el amigo: se abre su perfil con nivel y mano dominante.

### 4. Partidos (3 min)

- [ ] Crear un singles o un dobles invitando a un amigo.
- [ ] El invitado acepta desde la pestaña "Invitaciones" de Partidos.
- [ ] En el detalle: ver jugadores, estados, cupo e historial de eventos.
- [ ] El organizador cancela un partido de prueba y aparece en el Historial.

### 5. Calendario y avisos (2 min)

- [ ] Abrir el Calendario desde el icono de Inicio.
- [ ] Cambiar entre semana y mes, navegar de mes y tocar un día con partido.
- [ ] Abrir el detalle de un partido desde el calendario.
- [ ] Tocar la campana: ver la lista de avisos.
- [ ] Con dos probadores: al llegar una invitación, el receptor la ve sin
      refrescar y al tocarla se abre el partido.

## Cómo reportar

Por cada problema, indica:

1. Qué estabas haciendo (paso exacto del checklist).
2. Qué esperabas ver y qué pasó en su lugar.
3. Captura de pantalla y dispositivo/sistema operativo.
4. Severidad:
   - **Crítico**: no se puede completar el flujo.
   - **Mayor**: funciona pero con una molestia importante.
   - **Menor**: detalle visual o de texto.

## Notas para quien organiza

- **Confirmación de correo**: desactivada temporalmente
  (**Authentication → Providers → Email → "Confirm email"**) para que las
  pruebas internas se registren sin esperar enlaces. Mientras esté así, el
  paso de "Revisa tu correo" **no se ejecuta**: los probadores del grupo real
  sí lo verán, así que **reactívala antes de esa prueba**. Una cuenta creada
  mientras estaba desactivada se puede confirmar a posteriori desde el SQL
  Editor:

```sql
update auth.users
set email_confirmed_at = now()
where lower(email) = 'correo-de-prueba@ejemplo.com'
  and email_confirmed_at is null;
```

- **Datos de prueba existentes**: quedan partidos de las etapas anteriores con
  fecha pasada (10 y 11 de noviembre) y una amistad de prueba. Se comportan
  como "En curso" hasta aplicar la migración de cierre; después pasan al
  Historial como "Finalizado".
- **Cuentas de prueba**: `amonsalveru@gmail.com` (principal) y
  `amonsalveru+e2e@gmail.com` (secundaria, sin confirmar por correo; sirve
  para insertar solicitudes/partidos desde el SQL Editor).
- **Aviso con partido**: para probar que tocar un aviso abre el partido,
  inserta uno con `match_id` desde el SQL Editor o invita a otra cuenta real.
- **Limpieza opcional** de partidos de prueba (SQL Editor):

```sql
delete from public.matches
where location_name like 'Cancha E2E%' or location_name like 'SEC %';
```
