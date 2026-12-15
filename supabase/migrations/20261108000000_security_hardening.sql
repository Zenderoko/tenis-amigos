-- Endurecimiento de seguridad (revisión de la Etapa 7).
--
-- Hallazgos de la auditoría de RLS y RPC:
--   1) Las funciones auxiliares SECURITY DEFINER heredan EXECUTE de PUBLIC,
--      así que el rol anon podía ejecutarlas y sondear amistades o
--      participación de partidos si conocía los UUIDs.
--   2) Varias políticas no declaran `to authenticated`, de modo que el rol
--      anon las evalúa. Tras quitar EXECUTE a las funciones auxiliares, esas
--      consultas fallarían con 42501 en vez de devolver 0 filas; con
--      `to authenticated` el rol anon simplemente no tiene políticas aplicables.
--   3) set_updated_at y handle_new_user no fijan pg_temp en search_path.
--
-- No cambia el comportamiento de la app: authenticated conserva todos los
-- permisos que usa.

-- 1) Funciones auxiliares: solo authenticated (y los roles que la heredan).
revoke execute on function public.is_match_participant(uuid, uuid)
  from public, anon;
revoke execute on function public.is_match_organizer(uuid, uuid)
  from public, anon;
revoke execute on function public.are_friends(uuid, uuid)
  from public, anon;
revoke execute on function public.share_match(uuid, uuid)
  from public, anon;
revoke execute on function public.is_accepted_participant(uuid, uuid)
  from public, anon;

grant execute on function public.is_match_participant(uuid, uuid)
  to authenticated, service_role;
grant execute on function public.is_match_organizer(uuid, uuid)
  to authenticated, service_role;
grant execute on function public.are_friends(uuid, uuid)
  to authenticated, service_role;
grant execute on function public.share_match(uuid, uuid)
  to authenticated, service_role;
grant execute on function public.is_accepted_participant(uuid, uuid)
  to authenticated, service_role;

-- 2) Políticas de lectura que faltaban: solo el rol autenticado las evalúa.
drop policy if exists "matches_select_participant" on public.matches;
create policy "matches_select_participant"
  on public.matches
  for select to authenticated
  using (
    organizer_id = auth.uid()
    or public.is_match_participant(id, auth.uid())
  );

drop policy if exists "match_participants_select_participant"
  on public.match_participants;
create policy "match_participants_select_participant"
  on public.match_participants
  for select to authenticated
  using (
    public.is_match_participant(match_id, auth.uid())
    or public.is_match_organizer(match_id, auth.uid())
  );

drop policy if exists "match_proposals_select_related"
  on public.match_proposals;
create policy "match_proposals_select_related"
  on public.match_proposals
  for select to authenticated
  using (
    proposed_by = auth.uid()
    or public.is_match_organizer(match_id, auth.uid())
    or public.is_match_participant(match_id, auth.uid())
  );

drop policy if exists "match_events_select_related"
  on public.match_events;
create policy "match_events_select_related"
  on public.match_events
  for select to authenticated
  using (
    public.is_match_organizer(match_id, auth.uid())
    or public.is_match_participant(match_id, auth.uid())
  );

-- 3) search_path explícito en las funciones con cuerpo sensible.
create or replace function public.set_updated_at()
returns trigger
language plpgsql
security definer
set search_path = public, pg_temp
as $$
begin
  new.updated_at = now();
  return new;
end;
$$;

create or replace function public.handle_new_user()
returns trigger
language plpgsql
security definer
set search_path = public, pg_temp
as $$
begin
  insert into public.profiles (id, display_name, avatar_url)
  values (
    new.id,
    coalesce(
      nullif(new.raw_user_meta_data->>'full_name', ''),
      nullif(new.raw_user_meta_data->>'name', ''),
      nullif(split_part(coalesce(new.email, ''), '@', 1), ''),
      'Jugador'
    ),
    coalesce(
      nullif(new.raw_user_meta_data->>'avatar_url', ''),
      nullif(new.raw_user_meta_data->>'picture', '')
    )
  )
  on conflict (id) do nothing;
  return new;
end;
$$;
