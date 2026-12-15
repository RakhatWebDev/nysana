-- nysana:migration expand
-- T22 часть 5: очередь спорного для пульта главного судьи.
--
-- console_queue(программа) — что ждёт решения главного судьи в этапах
-- программы:
--   * quarantined — события в карантине без решения (вне назначения,
--     исправление закрытой единицы без основания …): главный судья
--     принимает или отклоняет их событием quarantine.resolved;
--   * conflicts — единицы, где воркер нашёл конфликт значений
--     (score_conflict: двое ввели разное) или недопустимое значение
--     (invalid_value): главный судья исправляет score.corrected поверх
--     одного из кандидатов.
-- Читает тот же круг людей, что console_competition.

create function public.console_queue(p_competition uuid, p_locale text default 'ru')
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare
  c public.competition;
begin
  select * into c from public.competition where id = p_competition;
  if c.id is null then
    raise exception 'not_found' using errcode = '22023';
  end if;
  if not nysana_private.is_platform_operator()
     and cardinality(nysana_private.console_my_roles(c.tournament_id)) = 0 then
    raise exception 'not_authorized' using errcode = '42501';
  end if;
  return jsonb_build_object(
    'quarantined', coalesce((
      select jsonb_agg(jsonb_build_object(
        'event_id', ev.event_id,
        'type', ev.type,
        'stage_id', ev.stage_id,
        'stage_kind', s.kind,
        'reason', ev.ingest_reason,
        'received_at', ev.server_received_at,
        'author', public.person_display_name(ev.author_person_id, p_locale),
        'subject', ev.payload -> 'subject',
        'value', ev.payload -> 'value',
        'unit_kind', ru.kind,
        'seq', ru.seq,
        'side', ev.side,
        'entry_name', (
          select public.person_display_name(em.person_id, p_locale)
          from public.entry_member em
          where em.entry_id = coalesce(
            (ev.payload #>> '{subject,entry_id}')::uuid,
            (ev.payload ->> 'entry_id')::uuid,
            ru.entry_id)
          limit 1))
        order by ev.seq)
      from public.event_log ev
      join public.stage s on s.id = ev.stage_id and s.competition_id = c.id
      left join public.result_unit ru on ru.id = ev.unit_id
      where ev.ingest_status = 'quarantined'
        and not exists (select 1 from public.quarantine_outcome q
                        where q.event_id = ev.event_id)), '[]'::jsonb),
    'conflicts', coalesce((
      select jsonb_agg(jsonb_build_object(
        'unit_id', ru.id,
        'stage_id', ru.stage_id,
        'stage_kind', s.kind,
        'unit_kind', ru.kind,
        'seq', ru.seq,
        'side', pu.side,
        'match_id', ru.match_id,
        'flags', pu.flags,
        'entry_name', (
          select public.person_display_name(em.person_id, p_locale)
          from public.entry_member em
          where em.entry_id = coalesce(ru.entry_id, (
            select case pu.side when 1 then pm.entry1 else pm.entry2 end
            from public.proj_match pm where pm.match_id = ru.match_id))
          limit 1),
        -- последнее действующее значение каждого автора этой стороны
        'candidates', coalesce((
          select jsonb_agg(jsonb_build_object(
            'event_id', x.event_id,
            'author', public.person_display_name(x.author, p_locale),
            'value', x.payload -> 'value',
            'subject', x.payload -> 'subject',
            'received_at', x.server_received_at) order by x.seq)
          from (
            select distinct on (coalesce(l.on_behalf_of_person_id, l.author_person_id))
              l.event_id, l.payload, l.seq, l.server_received_at,
              coalesce(l.on_behalf_of_person_id, l.author_person_id) as author
            from public.event_log l
            where l.unit_id = ru.id and l.side = pu.side
              and l.type in ('score.entered', 'score.corrected')
              and nysana_private.in_force(l)
            order by coalesce(l.on_behalf_of_person_id, l.author_person_id), l.seq desc
          ) x), '[]'::jsonb))
        order by s.seq, ru.kind, ru.seq, pu.side)
      from public.proj_unit_score pu
      join public.result_unit ru on ru.id = pu.unit_id
      join public.stage s on s.id = ru.stage_id and s.competition_id = c.id
      where pu.flags @> '[{"code": "score_conflict"}]'::jsonb
         or pu.flags @> '[{"code": "invalid_value"}]'::jsonb), '[]'::jsonb));
end $$;
revoke execute on function public.console_queue(uuid, text) from public, anon;
grant execute on function public.console_queue(uuid, text) to authenticated;

insert into public.platform_setting (key, value) values ('schema_version', '"4.26"')
  on conflict (key) do update set value = excluded.value;
