-- nysana:migration expand
-- Public video link only. Existing broadcast_state remains private.
-- Canonicalise to a YouTube watch URL; no secrets, query parameters,
-- arbitrary hosts, HTML, redirects or embedded credentials.
create function nysana_private.arena_video_url(p_url text) returns text
language sql immutable set search_path = '' as $$
  select 'https://www.youtube.com/watch?v=' || (regexp_match(
    p_url, '^https://(www[.]youtube[.]com/watch[?]v=|www[.]youtube[.]com/live/|youtu[.]be/)([A-Za-z0-9_-]{11})$'))[2]
$$;
revoke execute on function nysana_private.arena_video_url(text) from public, anon, authenticated;

create function public.arena_video(p_tournament uuid) returns text
language sql stable security definer set search_path = '' as $$
  select nysana_private.arena_video_url(b.program->>'arena_video_url')
  from public.broadcast_state b
  join public.tournament t on t.id = b.tournament_id
  where b.tournament_id = p_tournament and t.visibility = 'public'
    and t.status = 'running'
$$;
revoke execute on function public.arena_video(uuid) from public;
grant execute on function public.arena_video(uuid) to anon, authenticated;

-- The link is public tournament metadata, not scoring or broadcast control.
-- Permit only existing tournament configurers or broadcast controllers;
-- no extra access to the raw broadcast configuration or other tournaments.
create function public.arena_video_settings(p_tournament uuid) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
begin
  if auth.uid() is null or not coalesce(nysana_private.can_configure(p_tournament)
      or nysana_private.has_perm(p_tournament, 'broadcast.control'), false)
      or not exists (select 1 from public.tournament where id = p_tournament) then
    raise exception 'not_authorized' using errcode = '42501';
  end if;
  return jsonb_build_object('url', (
    select nysana_private.arena_video_url(program->>'arena_video_url')
    from public.broadcast_state where tournament_id = p_tournament));
end $$;
revoke execute on function public.arena_video_settings(uuid) from public, anon;
grant execute on function public.arena_video_settings(uuid) to authenticated;

create function public.arena_video_save(p_tournament uuid, p_url text) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare v_url text; v_org uuid;
begin
  perform public.arena_video_settings(p_tournament);
  select org_id into v_org from public.tournament where id = p_tournament;
  if p_url is null then
    update public.broadcast_state
      set program = program - 'arena_video_url', updated_by = auth.uid()
      where tournament_id = p_tournament and jsonb_typeof(program) = 'object';
  else
    v_url := nysana_private.arena_video_url(p_url);
    if v_url is null then
      raise exception 'invalid_video_url' using errcode = '22023';
    end if;
    insert into public.broadcast_state as b(tournament_id, org_id, program, updated_by)
      values (p_tournament, v_org, jsonb_build_object('arena_video_url', v_url), auth.uid())
      on conflict (tournament_id) do update
        set program = b.program || excluded.program,
            updated_by = excluded.updated_by
        where jsonb_typeof(b.program) = 'object';
    if not found then
      raise exception 'invalid_broadcast_configuration' using errcode = '22023';
    end if;
  end if;
  return jsonb_build_object('url', v_url);
end $$;
revoke execute on function public.arena_video_save(uuid,text) from public, anon;
grant execute on function public.arena_video_save(uuid,text) to authenticated;

-- v3.0 RC1: протокол программы (20270111000100) и Live Arena — схема 4.46.
insert into public.platform_setting (key, value) values ('schema_version', '"4.46"')
  on conflict (key) do update set value = excluded.value;
