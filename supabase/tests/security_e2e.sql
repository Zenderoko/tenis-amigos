-- E2E de seguridad (revisión de la Etapa 7).
-- Ejecutar completo (Ctrl+A) en el SQL Editor de Supabase.
--
-- Comprueba RLS, permisos de escritura revocados y autorización de las RPC
-- con sesiones simuladas (claims de Supabase Auth + `set local role
-- authenticated`), igual que los E2E de las etapas anteriores.
--
-- Requiere:
--   - Los usuarios amonsalveru@gmail.com y amonsalveru+e2e@gmail.com.
--   - La migración 20261108000000_security_hardening.sql aplicada (paso 28).
--
-- Todo el estado vive en variables locales de un único bloque DO y las
-- comprobaciones se guardan en public._security_e2e_results. Si algo falla,
-- la tabla contiene una fila ERROR con el mensaje de Postgres.

do $$
declare
  v_primary uuid;
  v_secondary uuid;
  v_random uuid;
  v_match uuid;
  v_notice uuid;
  v_friend_created boolean := false;
  v_count int;
  v_ok boolean;
  v_error text;
begin
  execute 'drop table if exists public._security_e2e_results';
  execute '
    create table public._security_e2e_results (
      step text primary key,
      ok boolean not null,
      detail text
    )
  ';
  execute
    'revoke all on public._security_e2e_results from anon, authenticated';

  -- Si algo falla, se limpia el rol y se guarda el error para el SELECT final.
  begin
    select id into v_primary
    from auth.users
    where email = 'amonsalveru@gmail.com'
    limit 1;

    select id into v_secondary
    from auth.users
    where email = 'amonsalveru+e2e@gmail.com'
    limit 1;

    if v_primary is null or v_secondary is null then
      raise exception
        'Faltan los usuarios E2E de las etapas anteriores (amonsalveru y amonsalveru+e2e).';
    end if;

    v_random := gen_random_uuid();

    -- Helper que devuelve true si la sentencia lanza el error esperado.
    execute $f$
      create or replace function public._sec_expect(
        p_sql text,
        p_error text
      ) returns boolean
      language plpgsql
      security invoker
      as $inner$
      begin
        execute p_sql;
        return false;
      exception when others then
        return SQLERRM like '%' || p_error || '%';
      end;
      $inner$
    $f$;
    execute
      'grant execute on function public._sec_expect(text, text) to authenticated';

    -- Datos de prueba (se crean como postgres, sin pasar por RLS).
    if not exists (
      select 1
      from public.friendships
      where (user_id = v_primary and friend_id = v_secondary)
         or (user_id = v_secondary and friend_id = v_primary)
    ) then
      insert into public.friendships (user_id, friend_id, status)
      values (v_primary, v_secondary, 'accepted');
      v_friend_created := true;
    end if;

    insert into public.matches (
      organizer_id, format, starts_at, timezone, duration_minutes,
      location_name, location_details, status
    ) values (
      v_primary, 'singles', now() + interval '3 days', 'America/Santiago', 90,
      'Cancha SEC', 'Prueba de seguridad', 'confirmed'
    )
    returning id into v_match;

    insert into public.match_participants (match_id, user_id, role, response)
    values (v_match, v_primary, 'organizer', 'accepted');

    insert into public.match_participants (match_id, user_id, role, response)
    values (v_match, v_secondary, 'player', 'accepted');

    insert into public.match_events (match_id, type, description)
    values (v_match, 'created', 'Partido de prueba de seguridad.');

    insert into public.notifications (
      user_id, type, match_id, title, body, dedupe_key
    ) values (
      v_secondary, 'match_reminder', v_match, 'Aviso SEC', 'Prueba', 'sec-aviso'
    )
    returning id into v_notice;

    insert into public._security_e2e_results (step, ok, detail)
    values (
      '01 datos de prueba',
      true,
      'partido ' || v_match::text || ' / aviso ' || v_notice::text
    );

    -- 2) RLS: un usuario ajeno no ve perfiles propios de otros.
    perform set_config('request.jwt.claim.sub', v_random::text, true);
    perform set_config(
      'request.jwt.claims',
      json_build_object('sub', v_random, 'role', 'authenticated')::text,
      true
    );

    execute 'set local role authenticated';
    select count(*) into v_count
    from public.profiles
    where id in (v_primary, v_secondary);
    execute 'reset role';

    insert into public._security_e2e_results (step, ok, detail)
    values ('02 RLS ajeno no ve perfiles', v_count = 0, v_count::text);

    -- 3) RLS: el ajeno no ve el partido, sus jugadores ni sus eventos.
    execute 'set local role authenticated';

    select count(*) into v_count from public.matches where id = v_match;
    execute 'reset role';
    insert into public._security_e2e_results (step, ok, detail)
    values ('03 RLS ajeno no ve partido', v_count = 0, v_count::text);

    execute 'set local role authenticated';
    select count(*) into v_count
    from public.match_participants where match_id = v_match;
    execute 'reset role';
    insert into public._security_e2e_results (step, ok, detail)
    values ('04 RLS ajeno no ve jugadores', v_count = 0, v_count::text);

    execute 'set local role authenticated';
    select count(*) into v_count
    from public.match_events where match_id = v_match;
    execute 'reset role';
    insert into public._security_e2e_results (step, ok, detail)
    values ('05 RLS ajeno no ve eventos', v_count = 0, v_count::text);

    -- 4) RLS: el ajeno no ve amistades y no ve avisos de nadie.
    execute 'set local role authenticated';
    select count(*) into v_count from public.friendships;
    execute 'reset role';
    insert into public._security_e2e_results (step, ok, detail)
    values ('06 RLS ajeno no ve amistades', v_count = 0, v_count::text);

    execute 'set local role authenticated';
    select count(*) into v_count from public.notifications;
    execute 'reset role';
    insert into public._security_e2e_results (step, ok, detail)
    values ('07 RLS ajeno no ve avisos', v_count = 0, v_count::text);

    -- 5) RLS: el dueño solo ve sus avisos, no los del otro usuario.
    perform set_config('request.jwt.claim.sub', v_secondary::text, true);
    perform set_config(
      'request.jwt.claims',
      json_build_object('sub', v_secondary, 'role', 'authenticated')::text,
      true
    );

    execute 'set local role authenticated';
    select count(*) into v_count
    from public.notifications
    where user_id <> v_secondary;
    execute 'reset role';
    insert into public._security_e2e_results (step, ok, detail)
    values ('08 RLS avisos solo propios', v_count = 0, v_count::text);

    -- 6) Escritura directa revocada en todas las tablas protegidas.
    execute 'set local role authenticated';
    v_ok := public._sec_expect(
      'insert into public.matches (organizer_id, format, starts_at, ' ||
      'duration_minutes, location_name, status) values (''' ||
      v_random || ''', ''singles'', now() + interval ''1 day'', 90, ''X'', ' ||
      '''awaiting_players'')',
      'permission denied'
    );
    execute 'reset role';
    insert into public._security_e2e_results (step, ok, detail)
    values ('09 no inserta en matches', v_ok, 'insert matches');

    execute 'set local role authenticated';
    v_ok := public._sec_expect(
      'update public.matches set location_name = ''Hacked'' where id = ''' ||
      v_match || '''',
      'permission denied'
    );
    execute 'reset role';
    insert into public._security_e2e_results (step, ok, detail)
    values ('10 no actualiza matches', v_ok, 'update matches');

    execute 'set local role authenticated';
    v_ok := public._sec_expect(
      'insert into public.match_participants (match_id, user_id, role, ' ||
      'response) values (''' || v_match || ''', ''' || v_random ||
      ''', ''player'', ''accepted'')',
      'permission denied'
    );
    execute 'reset role';
    insert into public._security_e2e_results (step, ok, detail)
    values ('11 no inserta participantes', v_ok, 'insert participants');

    execute 'set local role authenticated';
    v_ok := public._sec_expect(
      'insert into public.match_events (match_id, type, description) values (''' ||
      v_match || ''', ''created'', ''X'')',
      'permission denied'
    );
    execute 'reset role';
    insert into public._security_e2e_results (step, ok, detail)
    values ('12 no inserta eventos', v_ok, 'insert events');

    execute 'set local role authenticated';
    v_ok := public._sec_expect(
      'insert into public.friendships (user_id, friend_id, status) values (''' ||
      v_primary || ''', ''' || v_random || ''', ''accepted'')',
      'permission denied'
    );
    execute 'reset role';
    insert into public._security_e2e_results (step, ok, detail)
    values ('13 no inserta amistades', v_ok, 'insert friendships');

    execute 'set local role authenticated';
    v_ok := public._sec_expect(
      'insert into public.match_proposals (match_id, proposed_by, ' ||
      'proposed_starts_at, status) values (''' || v_match || ''', ''' ||
      v_random || ''', now() + interval ''5 days'', ''pending'')',
      'permission denied'
    );
    execute 'reset role';
    insert into public._security_e2e_results (step, ok, detail)
    values ('14 no inserta propuestas', v_ok, 'insert proposals');

    execute 'set local role authenticated';
    v_ok := public._sec_expect(
      'insert into public.match_proposal_votes (proposal_id, user_id, ' ||
      'response) values (gen_random_uuid(), ''' || v_random ||
      ''', ''accepted'')',
      'permission denied'
    );
    execute 'reset role';
    insert into public._security_e2e_results (step, ok, detail)
    values ('15 no inserta votos', v_ok, 'insert votes');

    execute 'set local role authenticated';
    v_ok := public._sec_expect(
      'insert into public.notifications (user_id, type, title, body, ' ||
      'dedupe_key) values (''' || v_primary || ''', ''match_reminder'', ' ||
      '''X'', ''Y'', ''sec-forged'')',
      'permission denied'
    );
    execute 'reset role';
    insert into public._security_e2e_results (step, ok, detail)
    values ('16 no inserta avisos', v_ok, 'insert notifications');

    execute 'set local role authenticated';
    v_ok := public._sec_expect(
      'update public.notifications set read_at = now() where id = ''' ||
      v_notice || '''',
      'permission denied'
    );
    execute 'reset role';
    insert into public._security_e2e_results (step, ok, detail)
    values ('17 no marca avisos a mano', v_ok, 'update notifications');

    execute 'set local role authenticated';
    v_ok := public._sec_expect(
      'insert into public.device_tokens (user_id, token, platform) values (''' ||
      v_primary || ''', ''sec-token'', ''android'')',
      'permission denied'
    );
    execute 'reset role';
    insert into public._security_e2e_results (step, ok, detail)
    values ('18 no inserta device tokens', v_ok, 'insert device_tokens');

    -- 7) Las RPC exigen sesión.
    perform set_config('request.jwt.claim.sub', null, true);
    perform set_config('request.jwt.claims', null, true);

    v_ok := public._sec_expect(
      'select * from public.create_match(''singles'', ' ||
      'now() + interval ''1 day'', ''America/Santiago'', 90, ''X'', null, ' ||
      'array[''' || v_secondary || ''']::uuid[])',
      'not_authenticated'
    );
    insert into public._security_e2e_results (step, ok, detail)
    values ('19 RPC sin sesión', v_ok, 'create_match sin sesión');

    -- 8) Solo el organizador puede organizar su partido.
    perform set_config('request.jwt.claim.sub', v_secondary::text, true);
    perform set_config(
      'request.jwt.claims',
      json_build_object('sub', v_secondary, 'role', 'authenticated')::text,
      true
    );

    v_ok := public._sec_expect(
      'select * from public.cancel_match(''' || v_match || ''')',
      'not_organizer'
    );
    insert into public._security_e2e_results (step, ok, detail)
    values ('20 ajeno no cancela partido', v_ok, 'cancel_match');

    v_ok := public._sec_expect(
      'select * from public.remove_match_player(''' || v_match || ''', ''' ||
      v_secondary || ''')',
      'not_organizer'
    );
    insert into public._security_e2e_results (step, ok, detail)
    values ('21 ajeno no elimina jugadores', v_ok, 'remove_match_player');

    v_ok := public._sec_expect(
      'select * from public.propose_reschedule(''' || v_match || ''', ' ||
      'now() + interval ''5 days'', ''America/Santiago'')',
      'not_organizer'
    );
    insert into public._security_e2e_results (step, ok, detail)
    values ('22 ajeno no propone horario', v_ok, 'propose_reschedule');

    v_ok := public._sec_expect(
      'select * from public.invite_match_players(''' || v_match || ''', ' ||
      'array[''' || v_random || ''']::uuid[])',
      'not_organizer'
    );
    insert into public._security_e2e_results (step, ok, detail)
    values ('23 ajeno no invita jugadores', v_ok, 'invite_match_players');

    -- 9) El organizador no puede retirarse de su propio partido.
    perform set_config('request.jwt.claim.sub', v_primary::text, true);
    perform set_config(
      'request.jwt.claims',
      json_build_object('sub', v_primary, 'role', 'authenticated')::text,
      true
    );

    v_ok := public._sec_expect(
      'select * from public.withdraw_from_match(''' || v_match || ''')',
      'cannot_withdraw_organizer'
    );
    insert into public._security_e2e_results (step, ok, detail)
    values ('24 organizador no se retira', v_ok, 'withdraw_from_match');

    -- 10) Marcar leído solo afecta a los avisos propios.
    execute 'set local role authenticated';
    perform public.mark_notification_read(v_notice);
    execute 'reset role';

    select (read_at is null) into v_ok
    from public.notifications
    where id = v_notice;
    insert into public._security_e2e_results (step, ok, detail)
    values ('25 RPC lectura no toca avisos ajenos', v_ok, 'mark read');

    -- 11) Privilegios de escritura: anon y authenticated no escriben.
    v_ok :=
      not has_table_privilege('anon', 'public.matches', 'insert')
      and not has_table_privilege('anon', 'public.matches', 'update')
      and not has_table_privilege('anon', 'public.matches', 'delete')
      and not has_table_privilege('authenticated', 'public.matches', 'insert')
      and not has_table_privilege('authenticated', 'public.matches', 'update')
      and not has_table_privilege('authenticated', 'public.matches', 'delete')
      and not has_table_privilege('authenticated', 'public.friendships', 'insert')
      and not has_table_privilege('authenticated', 'public.notifications', 'insert')
      and not has_table_privilege('authenticated', 'public.device_tokens', 'insert');
    insert into public._security_e2e_results (step, ok, detail)
    values ('26 sin privilegios de escritura', v_ok, 'table privileges');

    -- 12) Las RPC de negocio no se ejecutan como anon.
    v_ok :=
      not has_function_privilege(
        'anon',
        'public.create_match(text, timestamptz, text, int, text, text, uuid[])',
        'execute'
      )
      and not has_function_privilege('anon', 'public.cancel_match(uuid)', 'execute')
      and not has_function_privilege(
        'anon',
        'public.send_friend_request_by_email(text)',
        'execute'
      )
      and has_function_privilege(
        'authenticated',
        'public.create_match(text, timestamptz, text, int, text, text, uuid[])',
        'execute'
      );
    insert into public._security_e2e_results (step, ok, detail)
    values ('27 RPC acotadas a authenticated', v_ok, 'function privileges');

    -- 13) Funciones auxiliares: requiere la migración de endurecimiento.
    v_ok :=
      not has_function_privilege('anon', 'public.are_friends(uuid, uuid)', 'execute')
      and not has_function_privilege('public', 'public.are_friends(uuid, uuid)', 'execute')
      and not has_function_privilege('anon', 'public.share_match(uuid, uuid)', 'execute')
      and not has_function_privilege('anon', 'public.is_match_participant(uuid, uuid)', 'execute')
      and not has_function_privilege('anon', 'public.is_match_organizer(uuid, uuid)', 'execute')
      and not has_function_privilege('anon', 'public.is_accepted_participant(uuid, uuid)', 'execute')
      and has_function_privilege('authenticated', 'public.are_friends(uuid, uuid)', 'execute');
    insert into public._security_e2e_results (step, ok, detail)
    values (
      '28 funciones auxiliares sin anon',
      v_ok,
      'aplica 20261108000000_security_hardening.sql si falla'
    );

    -- Limpieza de los datos y el helper de prueba.
    delete from public.notifications where dedupe_key = 'sec-aviso';
    delete from public.matches where id = v_match;
    if v_friend_created then
      delete from public.friendships
      where user_id = v_primary and friend_id = v_secondary;
    end if;
    execute 'drop function if exists public._sec_expect(text, text)';

    insert into public._security_e2e_results (step, ok, detail)
    values ('29 limpieza', true, 'datos de prueba eliminados');

  exception when others then
    execute 'reset role';
    perform set_config('request.jwt.claim.sub', null, false);
    perform set_config('request.jwt.claims', null, false);
    v_error := SQLERRM;
    insert into public._security_e2e_results (step, ok, detail)
    values ('ERROR', false, v_error);
  end;

  perform set_config('request.jwt.claim.sub', null, false);
  perform set_config('request.jwt.claims', null, false);
end $$;

-- Resultado final: todas las filas deben salir en ok = true.
select step, ok, detail
from public._security_e2e_results
order by step;

