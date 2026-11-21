-- Notificaciones in-app y andamiaje de push (Etapa 6).
--
-- Los avisos se generan con triggers sobre los eventos de partidos, separados
-- de la lógica de las RPC. El cliente nunca inserta ni modifica notificaciones:
-- solo lee las propias y marca como leídas mediante RPC.
--
-- Antiduplicados: dedupe_key es única y el insert usa ON CONFLICT DO NOTHING,
-- así un reintento de una operación no crea avisos repetidos.
--
-- Push: se prepara device_tokens y register_device_token, pero FCM NO está
-- activado. No se envía nada a proveedores externos desde esta migración.

-- ---------------------------------------------------------------------------
-- Tabla de notificaciones
-- ---------------------------------------------------------------------------

create table if not exists public.notifications (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references public.profiles(id) on delete cascade,
  type text not null,
  match_id uuid references public.matches(id) on delete cascade,
  title text not null,
  body text not null,
  data jsonb not null default '{}'::jsonb,
  dedupe_key text not null,
  read_at timestamptz,
  created_at timestamptz not null default now()
);

alter table public.notifications drop constraint if exists notifications_type_check;
alter table public.notifications
  add constraint notifications_type_check check (type in (
    'invitation_received',
    'invitation_accepted',
    'invitation_declined',
    'player_withdrawn',
    'player_removed',
    'reschedule_proposed',
    'reschedule_accepted',
    'reschedule_rejected',
    'match_cancelled',
    'match_reminder'
  ));

create unique index if not exists notifications_dedupe_key_key
  on public.notifications (dedupe_key);
create index if not exists notifications_user_created_idx
  on public.notifications (user_id, created_at desc);
create index if not exists notifications_user_unread_idx
  on public.notifications (user_id, read_at, created_at desc);

alter table public.notifications enable row level security;

drop policy if exists notifications_select_own on public.notifications;
create policy notifications_select_own on public.notifications
  for select to authenticated
  using (user_id = auth.uid());

revoke insert, update, delete on public.notifications from anon, authenticated;
grant select on public.notifications to authenticated;

-- ---------------------------------------------------------------------------
-- Cola de avisos (idempotente)
-- ---------------------------------------------------------------------------

create or replace function public.enqueue_notification(
  p_user_id uuid,
  p_type text,
  p_match_id uuid,
  p_title text,
  p_body text,
  p_source text,
  p_data jsonb default '{}'::jsonb
) returns void
language plpgsql
security definer
set search_path = public, pg_temp
as $$
begin
  if p_user_id is null then
    return;
  end if;

  insert into public.notifications (
    user_id, type, match_id, title, body, data, dedupe_key
  )
  values (
    p_user_id,
    p_type,
    p_match_id,
    p_title,
    p_body,
    coalesce(p_data, '{}'::jsonb),
    p_user_id::text || ':' || p_type || ':' ||
      coalesce(p_match_id::text, '-') || ':' || coalesce(p_source, '-')
  )
  on conflict (dedupe_key) do nothing;
end; $$;

revoke all on function public.enqueue_notification(uuid, text, uuid, text, text, text, jsonb)
  from public, anon, authenticated;

-- ---------------------------------------------------------------------------
-- Participantes: invitación, respuesta y eliminación
-- ---------------------------------------------------------------------------

create or replace function public.notify_match_participant_changes()
returns trigger
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_organizer uuid;
  v_organizer_name text;
  v_player_name text;
  v_type text;
  v_title text;
  v_body text;
  v_source text;
begin
  select m.organizer_id, p.display_name
    into v_organizer, v_organizer_name
    from public.matches m
    join public.profiles p on p.id = m.organizer_id
   where m.id = new.match_id;

  select display_name into v_player_name
    from public.profiles
   where id = new.user_id;

  -- Invitación nueva o re-invitación de quien había rechazado.
  if new.role = 'player' and new.response = 'invited'
     and (tg_op = 'INSERT' or old.response is distinct from 'invited') then
    v_source := new.id::text || ':invited:' || coalesce(new.invited_at::text, '-');
    perform public.enqueue_notification(
      new.user_id,
      'invitation_received',
      new.match_id,
      'Nueva invitación',
      coalesce(v_organizer_name, 'Un jugador') || ' te invitó a un partido de tenis.',
      v_source,
      jsonb_build_object('matchId', new.match_id)
    );
    return new;
  end if;

  -- La respuesta del jugador se avisa al organizador.
  if tg_op = 'UPDATE'
     and new.role = 'player'
     and old.response is distinct from new.response
     and new.response in ('accepted', 'declined', 'withdrawn') then

    v_type := case new.response
      when 'accepted' then 'invitation_accepted'
      when 'declined' then 'invitation_declined'
      else 'player_withdrawn'
    end;
    v_title := case new.response
      when 'accepted' then 'Invitación aceptada'
      when 'declined' then 'Invitación rechazada'
      else 'Jugador retirado'
    end;
    v_body := coalesce(v_player_name, 'Un jugador') || case new.response
      when 'accepted' then ' aceptó tu invitación.'
      when 'declined' then ' rechazó tu invitación.'
      else ' se retiró del partido.'
    end;
    v_source := new.id::text || ':' || new.response || ':' || coalesce(new.responded_at::text, '-');

    perform public.enqueue_notification(
      v_organizer, v_type, new.match_id, v_title, v_body, v_source,
      jsonb_build_object('matchId', new.match_id, 'playerId', new.user_id)
    );
    return new;
  end if;

  -- El organizador elimina a un jugador: se avisa a quien se eliminó.
  if tg_op = 'UPDATE'
     and new.role = 'player'
     and old.response is distinct from new.response
     and new.response = 'removed' then
    v_source := new.id::text || ':removed:' || coalesce(new.responded_at::text, '-');
    perform public.enqueue_notification(
      new.user_id,
      'player_removed',
      new.match_id,
      'Te eliminaron de un partido',
      'El organizador te eliminó del partido.',
      v_source,
      jsonb_build_object('matchId', new.match_id)
    );
  end if;

  return new;
end; $$;

drop trigger if exists notify_match_participants_changes on public.match_participants;
create trigger notify_match_participants_changes
after insert or update of response, invited_at on public.match_participants
for each row execute function public.notify_match_participant_changes();

revoke all on function public.notify_match_participant_changes() from public, anon, authenticated;

-- ---------------------------------------------------------------------------
-- Propuestas de reprogramación
-- ---------------------------------------------------------------------------

create or replace function public.notify_match_proposal_changes()
returns trigger
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_rec record;
  v_proposer_name text;
  v_when text;
  v_type text;
  v_title text;
  v_body text;
  v_source text;
begin
  select display_name into v_proposer_name
    from public.profiles
   where id = new.proposed_by;

  -- Nueva propuesta: avisa a los jugadores confirmados distintos del proponente.
  if tg_op = 'INSERT' and new.status = 'pending' then
    for v_rec in
      select user_id
        from public.match_participants
       where match_id = new.match_id
         and response = 'accepted'
         and user_id <> new.proposed_by
    loop
      perform public.enqueue_notification(
        v_rec.user_id,
        'reschedule_proposed',
        new.match_id,
        'Propuesta de nuevo horario',
        coalesce(v_proposer_name, 'El organizador') || ' propuso cambiar la hora del partido.',
        new.id::text || ':proposed',
        jsonb_build_object('matchId', new.match_id, 'proposalId', new.id)
      );
    end loop;
    return new;
  end if;

  if tg_op = 'UPDATE' and old.status is distinct from new.status then
    select to_char(
      m.starts_at at time zone coalesce(m.timezone, 'America/Santiago'),
      'DD/MM HH24:MI'
    ) into v_when
    from public.matches m
    where m.id = new.match_id;

    if new.status = 'accepted' then
      v_type := 'reschedule_accepted';
      v_title := 'Horario actualizado';
      v_body := 'El nuevo horario del partido quedó aprobado: ' ||
        coalesce(v_when, 'fecha por confirmar') || '.';
      v_source := new.id::text || ':accepted';

      for v_rec in
        select user_id
          from public.match_participants
         where match_id = new.match_id
           and response in ('accepted', 'invited')
           and user_id <> new.proposed_by
      loop
        perform public.enqueue_notification(
          v_rec.user_id, v_type, new.match_id, v_title, v_body, v_source,
          jsonb_build_object('matchId', new.match_id, 'proposalId', new.id)
        );
      end loop;
    elsif new.status = 'rejected' then
      v_type := 'reschedule_rejected';
      v_title := 'Propuesta rechazada';
      v_body := 'Se rechazó la propuesta de cambio de horario.';
      v_source := new.id::text || ':rejected';

      perform public.enqueue_notification(
        new.proposed_by, v_type, new.match_id, v_title, v_body, v_source,
        jsonb_build_object('matchId', new.match_id, 'proposalId', new.id)
      );
    end if;
  end if;

  return new;
end; $$;

drop trigger if exists notify_match_proposal_changes on public.match_proposals;
create trigger notify_match_proposal_changes
after insert or update of status on public.match_proposals
for each row execute function public.notify_match_proposal_changes();

revoke all on function public.notify_match_proposal_changes() from public, anon, authenticated;

-- ---------------------------------------------------------------------------
-- Cancelación de partidos
-- ---------------------------------------------------------------------------

create or replace function public.notify_match_cancelled()
returns trigger
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_rec record;
begin
  if new.status = 'cancelled' and old.status is distinct from 'cancelled' then
    for v_rec in
      select user_id
        from public.match_participants
       where match_id = new.id
         and user_id <> new.organizer_id
         and response in ('accepted', 'invited')
    loop
      perform public.enqueue_notification(
        v_rec.user_id,
        'match_cancelled',
        new.id,
        'Partido cancelado',
        'El organizador canceló el partido.',
        new.id::text || ':cancelled:' || new.version::text,
        jsonb_build_object('matchId', new.id)
      );
    end loop;
  end if;
  return new;
end; $$;

drop trigger if exists notify_match_cancelled on public.matches;
create trigger notify_match_cancelled
after update of status on public.matches
for each row execute function public.notify_match_cancelled();

revoke all on function public.notify_match_cancelled() from public, anon, authenticated;

-- ---------------------------------------------------------------------------
-- Recordatorios (pg_cron)
-- ---------------------------------------------------------------------------

create or replace function public.create_match_reminders()
returns integer
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_rec record;
  v_count integer := 0;
begin
  for v_rec in
    select m.id, m.location_name, m.starts_at, p.user_id
      from public.matches m
      join public.match_participants p on p.match_id = m.id
     where m.status = 'confirmed'
       and p.response = 'accepted'
       and m.starts_at > now()
       and m.starts_at between now() + interval '23 hours'
                           and now() + interval '25 hours'
  loop
    perform public.enqueue_notification(
      v_rec.user_id,
      'match_reminder',
      v_rec.id,
      'Tu partido es pronto',
      'Partido en ' || coalesce(v_rec.location_name, 'la cancha') || '. ¡Prepara tu raqueta!',
      'reminder:' || extract(epoch from v_rec.starts_at)::text,
      jsonb_build_object('matchId', v_rec.id)
    );
    v_count := v_count + 1;
  end loop;
  return v_count;
end; $$;

revoke all on function public.create_match_reminders() from public, anon, authenticated;

do $$
begin
  begin
    create extension if not exists pg_cron with schema extensions;
  exception when others then
    raise notice 'pg_cron no disponible: %. Activa la extensión en Supabase y vuelve a ejecutar esta migración para crear el job.', sqlerrm;
  end;

  if exists (select 1 from pg_extension where extname = 'pg_cron') then
    begin
      perform cron.unschedule('tenis-amigos-match-reminders');
    exception when others then
      null;
    end;
    perform cron.schedule(
      'tenis-amigos-match-reminders',
      '0 * * * *',
      'select public.create_match_reminders()'
    );
  end if;
end $$;

-- ---------------------------------------------------------------------------
-- Marcado de leídos
-- ---------------------------------------------------------------------------

create or replace function public.mark_notification_read(p_notification_id uuid)
returns void
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_user uuid := auth.uid();
begin
  if v_user is null then
    raise exception 'not_authenticated' using errcode = '28000';
  end if;

  update public.notifications
     set read_at = now()
   where id = p_notification_id
     and user_id = v_user
     and read_at is null;
end; $$;

create or replace function public.mark_all_notifications_read()
returns void
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_user uuid := auth.uid();
begin
  if v_user is null then
    raise exception 'not_authenticated' using errcode = '28000';
  end if;

  update public.notifications
     set read_at = now()
   where user_id = v_user
     and read_at is null;
end; $$;

revoke all on function public.mark_notification_read(uuid) from public, anon;
grant execute on function public.mark_notification_read(uuid) to authenticated;
revoke all on function public.mark_all_notifications_read() from public, anon;
grant execute on function public.mark_all_notifications_read() to authenticated;

-- ---------------------------------------------------------------------------
-- Andamiaje de push (sin proveedor externo activado)
-- ---------------------------------------------------------------------------

create table if not exists public.device_tokens (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references public.profiles(id) on delete cascade,
  token text not null,
  platform text not null,
  created_at timestamptz not null default now(),
  constraint device_tokens_platform_check check (platform in ('android', 'ios')),
  constraint device_tokens_user_token_key unique (user_id, token)
);

alter table public.device_tokens enable row level security;

drop policy if exists device_tokens_select_own on public.device_tokens;
create policy device_tokens_select_own on public.device_tokens
  for select to authenticated
  using (user_id = auth.uid());

revoke insert, update, delete on public.device_tokens from anon, authenticated;
grant select on public.device_tokens to authenticated;

create or replace function public.register_device_token(
  p_token text,
  p_platform text
) returns void
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  v_user uuid := auth.uid();
  v_token text := nullif(btrim(coalesce(p_token, '')), '');
begin
  if v_user is null then
    raise exception 'not_authenticated' using errcode = '28000';
  end if;
  if v_token is null or length(v_token) > 2048 then
    raise exception 'invalid_token' using errcode = '22023';
  end if;
  if p_platform not in ('android', 'ios') then
    raise exception 'invalid_platform' using errcode = '22023';
  end if;

  insert into public.device_tokens (user_id, token, platform)
  values (v_user, v_token, p_platform)
  on conflict (user_id, token)
  do update set platform = excluded.platform, created_at = now();
end; $$;

revoke all on function public.register_device_token(text, text) from public, anon;
grant execute on function public.register_device_token(text, text) to authenticated;

-- ---------------------------------------------------------------------------
-- Realtime
-- ---------------------------------------------------------------------------

alter table public.notifications replica identity full;

do $$
begin
  if not exists (
    select 1
      from pg_publication_tables
     where pubname = 'supabase_realtime'
       and schemaname = 'public'
       and tablename = 'notifications'
  ) then
    alter publication supabase_realtime add table public.notifications;
  end if;
end $$;
