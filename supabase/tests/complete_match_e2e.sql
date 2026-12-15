-- E2E del cierre automático de partidos (Etapa 7).
-- Ejecutar completo (Ctrl+A) en el SQL Editor de Supabase.
--
-- Comprueba que complete_finished_matches() marca como 'completed' solo los
-- partidos activos cuyo horario ya terminó, descarta propuestas pendientes,
-- registra el evento y es idempotente. Los datos de prueba se crean y se
-- borran en la misma ejecución.
--
-- Requiere: las migraciones aplicadas y los usuarios de las etapas anteriores.

do $$
declare
  v_primary uuid;
  v_finished uuid;
  v_future uuid;
  v_cancelled uuid;
  v_awaiting uuid;
  v_version int;
  v_count int;
  v_ok boolean;
  v_error text;
begin
  execute 'drop table if exists public._complete_e2e_results';
  execute '
    create table public._complete_e2e_results (
      step text primary key,
      ok boolean not null,
      detail text
    )
  ';
  execute 'revoke all on public._complete_e2e_results from anon, authenticated';

  begin
    select id into v_primary
    from auth.users
    where email = 'amonsalveru@gmail.com'
    limit 1;

    if v_primary is null then
      raise exception 'No existe el usuario amonsalveru@gmail.com';
    end if;

    -- Datos de prueba: un partido ya jugado, uno futuro, uno cancelado y uno
    -- sin cupo cuyo horario también pasó.
    insert into public.matches (
      organizer_id, format, starts_at, timezone, duration_minutes,
      location_name, status, version
    ) values (
      v_primary, 'singles', now() - interval '2 hours', 'America/Santiago', 90,
      'SEC Jugado', 'confirmed', 1
    )
    returning id into v_finished;

    insert into public.matches (
      organizer_id, format, starts_at, timezone, duration_minutes,
      location_name, status, version
    ) values (
      v_primary, 'singles', now() + interval '2 days', 'America/Santiago', 90,
      'SEC Futuro', 'confirmed', 1
    )
    returning id into v_future;

    insert into public.matches (
      organizer_id, format, starts_at, timezone, duration_minutes,
      location_name, status, version
    ) values (
      v_primary, 'singles', now() - interval '3 days', 'America/Santiago', 90,
      'SEC Cancelado', 'cancelled', 1
    )
    returning id into v_cancelled;

    insert into public.matches (
      organizer_id, format, starts_at, timezone, duration_minutes,
      location_name, status, version
    ) values (
      v_primary, 'doubles', now() - interval '1 day', 'America/Santiago', 60,
      'SEC Sin cupo', 'awaiting_players', 1
    )
    returning id into v_awaiting;

    insert into public.match_participants (match_id, user_id, role, response)
    values (v_finished, v_primary, 'organizer', 'accepted');

    insert into public.match_participants (match_id, user_id, role, response)
    values (v_future, v_primary, 'organizer', 'accepted');

    -- Propuesta pendiente sobre el partido ya jugado: debe descartarse.
    insert into public.match_proposals (
      match_id, proposed_by, proposed_starts_at, status
    ) values (
      v_finished, v_primary, now() + interval '5 days', 'pending'
    );

    select version into v_version from public.matches where id = v_finished;

    insert into public._complete_e2e_results (step, ok, detail)
    values ('01 datos de prueba', true, v_finished::text);

    -- 2) La función cierra solo los partidos activos cuya fecha ya pasó.
    select public.complete_finished_matches() into v_count;
    insert into public._complete_e2e_results (step, ok, detail)
    values ('02 cierra dos partidos', v_count = 2, v_count::text);

    -- 3) El partido jugado queda completed, con versión y evento.
    select (status = 'completed' and version = v_version + 1) into v_ok
    from public.matches
    where id = v_finished;
    insert into public._complete_e2e_results (step, ok, detail)
    values ('03 partido jugado completado', v_ok, 'status + version');

    select count(*) into v_count
    from public.match_events
    where match_id = v_finished and type = 'completed';
    insert into public._complete_e2e_results (step, ok, detail)
    values ('04 evento completed registrado', v_count = 1, v_count::text);

    -- 4) La propuesta pendiente queda descartada.
    select (status = 'superseded') into v_ok
    from public.match_proposals
    where match_id = v_finished;
    insert into public._complete_e2e_results (step, ok, detail)
    values ('05 propuesta pendiente descartada', v_ok, 'superseded');

    -- 6) El partido sin cupo también se cierra.
    select (status = 'completed') into v_ok
    from public.matches
    where id = v_awaiting;
    insert into public._complete_e2e_results (step, ok, detail)
    values ('06 sin cupo tambien se cierra', v_ok, 'awaiting_players');

    -- 7) El futuro y el cancelado no se tocan.
    select (status = 'confirmed') into v_ok
    from public.matches
    where id = v_future;
    insert into public._complete_e2e_results (step, ok, detail)
    values ('07 futuro sigue confirmado', v_ok, 'confirmed');

    select (status = 'cancelled') into v_ok
    from public.matches
    where id = v_cancelled;
    insert into public._complete_e2e_results (step, ok, detail)
    values ('08 cancelado intacto', v_ok, 'cancelled');

    -- 7) Idempotencia: una segunda ejecución no cierra nada más.
    select public.complete_finished_matches() into v_count;
    insert into public._complete_e2e_results (step, ok, detail)
    values ('09 idempotente', v_count = 0, v_count::text);

    -- 8) Permisos: anon no la puede ejecutar, authenticated sí.
    v_ok :=
      not has_function_privilege(
        'anon',
        'public.complete_finished_matches()',
        'execute'
      )
      and has_function_privilege(
        'authenticated',
        'public.complete_finished_matches()',
        'execute'
      );
    insert into public._complete_e2e_results (step, ok, detail)
    values ('10 permisos acotados', v_ok, 'function privileges');

    -- Limpieza.
    delete from public.matches
    where id in (v_finished, v_future, v_cancelled, v_awaiting);

    insert into public._complete_e2e_results (step, ok, detail)
    values ('11 limpieza', true, 'datos de prueba eliminados');

  exception when others then
    v_error := SQLERRM;
    insert into public._complete_e2e_results (step, ok, detail)
    values ('ERROR', false, v_error);
  end;
end $$;

-- Resultado final: todas las filas deben salir en ok = true.
select step, ok, detail
from public._complete_e2e_results
order by step;

