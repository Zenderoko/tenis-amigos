-- Cierre automático de partidos jugados (Etapa 7).
--
-- Regla: un partido activo (awaiting_players o confirmed) cuyo horario ya
-- terminó pasa a 'completed'. Se descartan las propuestas de reprogramación
-- pendientes, se registra el evento 'completed' y se incrementa
-- matches.version, de modo que Realtime refresca listas y detalle.
--
-- La función es idempotente y no recibe parámetros: solo puede marcar partidos
-- cuya fecha ya pasó. La ejecuta pg_cron cada5 minutos y también el cliente al
-- cargar la lista (best-effort), para no depender solo de la extensión.

create or replace function public.complete_finished_matches()
returns integer
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_match record;
  v_count integer := 0;
begin
  for v_match in
    select id
      from public.matches
     where status in ('awaiting_players', 'confirmed')
       and starts_at + make_interval(mins => duration_minutes) <= now()
     order by starts_at
  loop
    update public.match_proposals
       set status = 'superseded',
           resolved_at = now()
     where match_id = v_match.id
       and status = 'pending';

    update public.matches
       set status = 'completed',
           version = version + 1
     where id = v_match.id;

    insert into public.match_events (match_id, type, description)
    values (v_match.id, 'completed', 'Partido finalizado.');

    v_count := v_count + 1;
  end loop;

  return v_count;
end; $$;

revoke all on function public.complete_finished_matches()
  from public, anon;
grant execute on function public.complete_finished_matches()
  to authenticated, service_role;

-- Cierre inmediato de los partidos existentes que ya terminaron.
select public.complete_finished_matches();

-- Respaldo con pg_cron si la extensión está disponible.
do $$
begin
  begin
    create extension if not exists pg_cron with schema extensions;
  exception when others then
    raise notice
      'pg_cron no disponible: %. Activa la extensión en Supabase para cerrar los partidos jugados automáticamente.',
      sqlerrm;
  end;

  if exists (select 1 from pg_extension where extname = 'pg_cron') then
    begin
      perform cron.unschedule('tenis-amigos-complete-matches');
    exception when others then
      null;
    end;
    perform cron.schedule(
      'tenis-amigos-complete-matches',
      '*/5 * * * *',
      'select public.complete_finished_matches()'
    );
  end if;
end $$;
