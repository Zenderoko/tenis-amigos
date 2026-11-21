-- E2E de backend para la Etapa 6 (notificaciones).
-- Ejecutar completo (Ctrl+A) en el SQL Editor de Supabase.
--
-- Todo el estado vive en variables locales de un único bloque DO y las
-- comprobaciones se guardan en public._stage6_e2e_results. Si algo falla, la
-- tabla contiene una fila ERROR con el mensaje de Postgres.
--
-- Requiere los usuarios:
--   amonsalveru@gmail.com
--   amonsalveru+e2e@gmail.com
-- No hace falta que la cuenta secundaria esté confirmada: se simulan las
-- sesiones con los claims de Supabase Auth.

do $$
declare
  v_primary uuid;
  v_secondary uuid;
  v_match uuid;
  v_match_removal uuid;
  v_proposal uuid;
  v_starts timestamptz;
  v_count int;
  v_visible int;
  v_error text;
begin
  execute 'drop table if exists public._stage6_e2e_results';
  execute '
    create table public._stage6_e2e_results (
      step text primary key,
      ok boolean not null,
      detail text
    )
  ';
  execute 'revoke all on public._stage6_e2e_results from anon, authenticated';

  begin
    -- Limpieza previa (los avisos se borran por cascade al borrar el partido).
    delete from public.matches
    where location_name like 'Cancha E2E-N%'
      and organizer_id in (
        select id from auth.users
        where email in ('amonsalveru@gmail.com', 'amonsalveru+e2e@gmail.com')
      );

    delete from public.device_tokens
    where token like 'e2e-notif-%'
      and user_id in (
        select id from auth.users
        where email in ('amonsalveru@gmail.com', 'amonsalveru+e2e@gmail.com')
      );

    select id into v_primary
    from auth.users where email = 'amonsalveru@gmail.com' limit 1;
    select id into v_secondary
    from auth.users where email = 'amonsalveru+e2e@gmail.com' limit 1;

    if v_primary is null then
      raise exception 'No existe el usuario amonsalveru@gmail.com';
    end if;
    if v_secondary is null then
      raise exception 'No existe amonsalveru+e2e@gmail.com.';
    end if;

    v_starts := date_trunc('minute', now()) + interval '3 days';

    -- 1) Partido con invitación: dispara el trigger de participantes.
    insert into public.matches (
      organizer_id, format, starts_at, timezone, duration_minutes,
      location_name, status, version
    )
    values (
      v_primary, 'singles', v_starts, 'America/Santiago', 90,
      'Cancha E2E-NOTIF', 'awaiting_players', 1
    )
    returning id into v_match;

    insert into public.match_participants (match_id, user_id, role, response)
    values (v_match, v_primary, 'organizer', 'accepted');

    insert into public.match_participants (match_id, user_id, role, response)
    values (v_match, v_secondary, 'player', 'invited');

    insert into public._stage6_e2e_results (step, ok, detail)
    select
      '01 invitación recibida',
      count(*) = 1,
      'avisos invitation_received: ' || count(*)
    from public.notifications
    where user_id = v_secondary
      and match_id = v_match
      and type = 'invitation_received';

    -- 2) Un reintento con la misma clave no duplica el aviso.
    perform public.enqueue_notification(
      v_secondary, 'match_reminder', v_match,
      'Deduplicación E2E', 'Mensaje de prueba', 'e2e-dedupe'
    );
    perform public.enqueue_notification(
      v_secondary, 'match_reminder', v_match,
      'Deduplicación E2E', 'Mensaje de prueba', 'e2e-dedupe'
    );

    select count(*) into v_count
    from public.notifications
    where user_id = v_secondary
      and match_id = v_match
      and type = 'match_reminder'
      and title = 'Deduplicación E2E';

    insert into public._stage6_e2e_results (step, ok, detail)
    values ('02 dedupe por clave', v_count = 1, 'filas: ' || v_count);

    -- 3) El jugador acepta: se avisa al organizador.
    update public.match_participants
       set response = 'accepted', responded_at = now()
     where match_id = v_match and user_id = v_secondary;

    insert into public._stage6_e2e_results (step, ok, detail)
    select
      '03 invitación aceptada',
      count(*) = 1,
      'avisos invitation_accepted: ' || count(*)
    from public.notifications
    where user_id = v_primary
      and match_id = v_match
      and type = 'invitation_accepted';

    -- 4) Propuesta de horario: se avisa al jugador confirmado.
    insert into public.match_proposals (
      match_id, proposed_by, proposed_starts_at, proposed_timezone, status
    )
    values (
      v_match, v_primary, v_starts + interval '1 day', 'America/Santiago', 'pending'
    )
    returning id into v_proposal;

    insert into public._stage6_e2e_results (step, ok, detail)
    select
      '04 propuesta de horario',
      count(*) = 1,
      'avisos reschedule_proposed: ' || count(*)
    from public.notifications
    where user_id = v_secondary
      and match_id = v_match
      and type = 'reschedule_proposed';

    -- 5) Horario aprobado.
    update public.matches
       set starts_at = v_starts + interval '1 day', version = version + 1
     where id = v_match;

    update public.match_proposals
       set status = 'accepted', resolved_at = now()
     where id = v_proposal;

    insert into public._stage6_e2e_results (step, ok, detail)
    select
      '05 horario aprobado',
      count(*) = 1,
      'avisos reschedule_accepted: ' || count(*)
    from public.notifications
    where user_id = v_secondary
      and match_id = v_match
      and type = 'reschedule_accepted';

    -- 6) Cancelación: se avisa al jugador.
    update public.matches
       set status = 'cancelled', version = version + 1
     where id = v_match;

    insert into public._stage6_e2e_results (step, ok, detail)
    select
      '06 partido cancelado',
      count(*) = 1,
      'avisos match_cancelled: ' || count(*)
    from public.notifications
    where user_id = v_secondary
      and match_id = v_match
      and type = 'match_cancelled';

    -- 7) Eliminación de jugador: se avisa a quien se eliminó.
    insert into public.matches (
      organizer_id, format, starts_at, timezone, duration_minutes,
      location_name, status, version
    )
    values (
      v_primary, 'doubles', v_starts, 'America/Santiago', 120,
      'Cancha E2E-NOTIF RM', 'confirmed', 1
    )
    returning id into v_match_removal;

    insert into public.match_participants (match_id, user_id, role, response)
    values
      (v_match_removal, v_primary, 'organizer', 'accepted'),
      (v_match_removal, v_secondary, 'player', 'accepted');

    update public.match_participants
       set response = 'removed', responded_at = now()
     where match_id = v_match_removal and user_id = v_secondary;

    insert into public._stage6_e2e_results (step, ok, detail)
    select
      '07 jugador eliminado',
      count(*) = 1,
      'avisos player_removed: ' || count(*)
    from public.notifications
    where user_id = v_secondary
      and match_id = v_match_removal
      and type = 'player_removed';

    -- 8) Recordatorios: una llamada crea avisos y la segunda no los duplica.
    insert into public.matches (
      organizer_id, format, starts_at, timezone, duration_minutes,
      location_name, status, version
    )
    values (
      v_primary, 'singles', now() + interval '24 hours', 'America/Santiago', 90,
      'Cancha E2E-NOTIF REC', 'confirmed', 1
    )
    returning id into v_match;

    insert into public.match_participants (match_id, user_id, role, response)
    values
      (v_match, v_primary, 'organizer', 'accepted'),
      (v_match, v_secondary, 'player', 'accepted');

    perform public.create_match_reminders();
    select count(*) into v_count
    from public.notifications
    where user_id = v_secondary and match_id = v_match and type = 'match_reminder';

    perform public.create_match_reminders();
    insert into public._stage6_e2e_results (step, ok, detail)
    select
      '08 recordatorio idempotente',
      v_count = 1 and (
        select count(*)
        from public.notifications
        where user_id = v_secondary and match_id = v_match and type = 'match_reminder'
      ) = 1,
      'avisos match_reminder: ' || v_count;

    -- 9) RLS: la cuenta secundaria solo ve sus avisos.
    perform set_config('request.jwt.claim.sub', v_secondary::text, true);
    perform set_config(
      'request.jwt.claims',
      json_build_object('sub', v_secondary, 'role', 'authenticated')::text,
      true
    );
    execute 'set local role authenticated';

    select count(*) into v_visible from public.notifications;
    select count(*) into v_count
      from public.notifications where user_id = v_secondary;

    insert into public._stage6_e2e_results (step, ok, detail)
    values (
      '09 RLS solo propios',
      v_visible = v_count and v_visible > 0,
      'visibles: ' || v_visible || ' / propios: ' || v_count
    );

    -- 10) Marcar como leído y registrar token de push (andamiaje).
    select id into v_proposal
      from public.notifications
     where user_id = v_secondary and read_at is null
     limit 1;

    perform public.mark_notification_read(v_proposal);
    select count(*) into v_count
      from public.notifications
     where id = v_proposal and read_at is not null;

    insert into public._stage6_e2e_results (step, ok, detail)
    values ('10 marcar leído', v_count = 1, 'filas actualizadas: ' || v_count);

    perform public.register_device_token('e2e-notif-token-1', 'android');
    select count(*) into v_count
      from public.device_tokens
     where user_id = v_secondary and token = 'e2e-notif-token-1';

    insert into public._stage6_e2e_results (step, ok, detail)
    values ('11 registrar dispositivo', v_count = 1, 'filas: ' || v_count);

    execute 'reset role';

    -- 12) Realtime y job de recordatorios.
    insert into public._stage6_e2e_results (step, ok, detail)
    select
      '12 realtime notificaciones',
      exists (
        select 1 from pg_publication_tables
        where pubname = 'supabase_realtime'
          and schemaname = 'public'
          and tablename = 'notifications'
      ),
      'publicación supabase_realtime';

    if exists (select 1 from pg_extension where extname = 'pg_cron') then
      insert into public._stage6_e2e_results (step, ok, detail)
      select
        '13 job recordatorios',
        exists (
          select 1 from cron.job where jobname = 'tenis-amigos-match-reminders'
        ),
        'job tenis-amigos-match-reminders';
    else
      insert into public._stage6_e2e_results (step, ok, detail)
      values (
        '13 job recordatorios',
        true,
        'pg_cron no instalado: activa la extensión para programar recordatorios'
      );
    end if;

    -- Limpieza.
    perform set_config('request.jwt.claim.sub', null, false);
    perform set_config('request.jwt.claims', null, false);

    delete from public.device_tokens where token like 'e2e-notif-%';
    delete from public.matches
    where organizer_id in (v_primary, v_secondary)
      and location_name like 'Cancha E2E-N%';
  exception when others then
    execute 'reset role';
    perform set_config('request.jwt.claim.sub', null, false);
    perform set_config('request.jwt.claims', null, false);
    v_error := SQLERRM;
    insert into public._stage6_e2e_results (step, ok, detail)
    values ('ERROR', false, v_error);
  end;
end $$;

select step, ok, detail
from public._stage6_e2e_results
order by step;

-- La tabla de resultados se elimina al inicio de la próxima ejecución.
-- Para borrarla ahora: drop table if exists public._stage6_e2e_results;
