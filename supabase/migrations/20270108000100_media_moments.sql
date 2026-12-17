-- nysana:migration expand
-- Медиа-помощник турнира, шаг 1 (спек docs/superpowers/specs/2026-12-17-media-kit-design.md):
-- список моментов со временем для мобилографа и названия видео. Только
-- чтение, новых таблиц нет. Счёт, посевы и имена клиент берёт из тех же
-- публичных снимков, что страница турнира; здесь — только то, чего в них
-- нет: когда записан каждый подход (журнал событий) и рекорды турнира.

-- Время — местное время турнира (tournament.timezone) без смещения:
-- «2027-01-28T14:32:05». Клиенту не нужна база часовых поясов.
create function nysana_private.media_local(p_at timestamptz, p_tz text) returns text
language sql immutable set search_path = '' as $$
  select to_char(p_at at time zone p_tz, 'YYYY-MM-DD"T"HH24:MI:SS')
$$;
revoke execute on function nysana_private.media_local(timestamptz, text) from public;

-- Ввод счёта: события, у которых есть подход (unit_id). Исправления тоже
-- считаются — момент «когда закончили подход» сдвигается к последней записи.
create function public.operator_media_feed(p_tournament uuid) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare
  v_t public.tournament;
begin
  if not nysana_private.is_platform_operator() then
    raise exception 'not_authorized' using errcode = '42501';
  end if;
  select * into v_t from public.tournament t where t.id = p_tournament;
  if v_t.id is null then
    raise exception 'unknown_tournament' using errcode = '22023';
  end if;

  return jsonb_build_object(
    'slug', v_t.slug,
    'timezone', v_t.timezone,
    'visibility', v_t.visibility,
    -- Подходы матчей сетки: раунды и перестрелки, первая и последняя запись.
    'units', (
      select coalesce(jsonb_agg(jsonb_build_object(
               'match_id', x.match_id, 'kind', x.kind, 'seq', x.seq,
               'first_at', nysana_private.media_local(x.first_at, v_t.timezone),
               'last_at', nysana_private.media_local(x.last_at, v_t.timezone))
             order by x.match_id, x.kind, x.seq), '[]'::jsonb)
      from (
        select u.match_id, u.kind::text as kind, u.seq,
               min(l.effective_at) as first_at, max(l.effective_at) as last_at
        from public.result_unit u
        join public.event_log l on l.unit_id = u.id
        where u.tournament_id = p_tournament
          and u.kind in ('round', 'shootoff')
          and l.tournament_id = p_tournament
          and l.ingest_status = 'accepted'
          and l.type like 'score.%' and l.type <> 'score.voided'
        group by u.match_id, u.kind, u.seq) x),
    -- Квалификация: когда у лучника записан последний подход.
    'qualification', (
      select coalesce(jsonb_agg(jsonb_build_object(
               'entry_id', x.entry_id, 'ends', x.ends,
               'last_at', nysana_private.media_local(x.last_at, v_t.timezone))
             order by x.entry_id), '[]'::jsonb)
      from (
        select u.entry_id, count(distinct u.id)::int as ends, max(l.effective_at) as last_at
        from public.result_unit u
        join public.stage s on s.id = u.stage_id and s.kind = 'qualification'
        join public.event_log l on l.unit_id = u.id
        where u.tournament_id = p_tournament
          and u.kind = 'end'
          and l.tournament_id = p_tournament
          and l.ingest_status = 'accepted'
          and l.type like 'score.%' and l.type <> 'score.voided'
        group by u.entry_id) x),
    -- Рекорды страны, поставленные или повторённые на этом турнире
    -- (официальные результаты больших турниров, как на странице рекордов).
    'records', (
      select coalesce(jsonb_agg(jsonb_build_object(
               'entry_id', h.entry_id, 'category_key', h.category_key, 'sex', h.sex,
               'total', h.total, 'kind', h.kind, 'current', h.current)
             order by h.entry_id, h.category_key), '[]'::jsonb)
      from nysana_private.country_record_log() h
      where h.tournament_id = p_tournament));
end $$;
revoke execute on function public.operator_media_feed(uuid) from public, anon;
grant execute on function public.operator_media_feed(uuid) to authenticated;

-- Версия схемы: аддитивное изменение.
insert into public.platform_setting (key, value) values ('schema_version', '"4.43"')
  on conflict (key) do update set value = excluded.value;
