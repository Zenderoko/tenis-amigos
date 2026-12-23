# Mantenimiento diario

Guía breve para mantener TenisAmigos en marcha. La configuración inicial del
entorno está en [`setup-supabase.md`](setup-supabase.md).

## Añadir una funcionalidad con cambios de base de datos

1. Crear `supabase/migrations/<fecha>_<descripcion>.sql` con fecha
   cronológica (se aplican en orden).
2. Aplicarla en el **SQL Editor** de Supabase (el proyecto no usa el CLI).
3. Si la funcionalidad tiene reglas de negocio, añadir o ampliar un E2E en
   `supabase/tests/` con el patrón de los existentes: un bloque `DO` con las
   comprobaciones en una tabla `_xxx_e2e_results`, sesiones simuladas con
   `set_config('request.jwt.claim.sub', ...)` y `set local role authenticated`.
4. Actualizar la documentación que cambie (`business-rules.md`,
   `setup-supabase.md`, `README.md` y este roadmap).
5. Ejecutar las verificaciones de abajo antes de commitear.

## Verificaciones antes de cada entrega

```powershell
flutter analyze      # sin issues
flutter test         # todas en verde
```

- **E2E de backend**: ejecutar en el SQL Editor los `.sql` de
  `supabase/tests/` (stage4, stage5, remove_player, notifications, security y
  complete_match). Todas las filas deben salir en `ok = true`.
- **Builds**: `flutter build apk --debug` y `flutter build web`.

### Validación local sin tocar Supabase (opcional)

Para probar migraciones y E2E sin arriesgar el proyecto real:

1. Descargar los binarios de PostgreSQL para Windows de
   [enterprisedb.com](https://www.enterprisedb.com/downloads/postgres-postgresql-downloads)
   y extraerlos en una carpeta temporal.
2. `initdb -D data -U postgres -A trust` y arrancar en un puerto libre (por
   ejemplo `port = 5433` en `postgresql.conf`).
3. Crear un *stub* con los roles `anon`, `authenticated` y `service_role`,
   el esquema `auth` (tabla `users` y función `uid()`), el esquema `storage`
   (`buckets`, `objects`, `foldername()`) y la publicación `supabase_realtime`.
4. Ejecutar las migraciones en orden y después los E2E con `psql -f`.

## Generar builds

```powershell
flutter build apk --debug    # APK de desarrollo
flutter build web            # versión web en build/web
```

- La app aún **no tiene firma de release** (keystore); para publicar hay que
  configurar la firma de Android y, si aplica, iOS.

## Reglas que no se deben romper

- **Nunca** usar la clave `service_role` dentro de Flutter.
- El cliente **no escribe directamente** en tablas protegidas: todo pasa por
  RPC `SECURITY DEFINER` con permisos revocados a `anon`/`authenticated`.
- Los horarios se guardan en UTC y se muestran en `America/Santiago` con el
  paquete `timezone`, sin calcular el horario de verano a mano.
- No afirmar que el push (Firebase) funciona mientras no esté configurado.
- Actualizar `docs/development-roadmap.md` antes de cerrar cada etapa.
