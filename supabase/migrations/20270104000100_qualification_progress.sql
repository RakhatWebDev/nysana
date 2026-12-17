-- nysana:migration expand
-- Турнирный день, шаг 3 (спек docs/superpowers/specs/2026-12-17-tournament-day-design.md, §4):
-- плашка «идёт на рекорд» считает на клиенте, сколько попаданий нужно из
-- оставшихся стрел; для этого нужно знать, сколько подходов квалификации
-- лучник уже отстрелял. Отдаём только это число — сами стрелы не нужны.

create function public.qualification_progress(p_tournament uuid)
returns table (stage_id uuid, entry_id uuid, ends_shot int)
language sql stable security definer set search_path = '' as $$
  select u.stage_id, u.entry_id, count(distinct u.id)::int
  from public.result_unit u
  join public.stage s on s.id = u.stage_id and s.kind = 'qualification'
  join public.proj_unit_score ps on ps.unit_id = u.id and ps.total is not null
  where u.tournament_id = p_tournament
    and u.kind = 'end'
    and nysana_private.is_public_tournament(p_tournament)
  group by u.stage_id, u.entry_id
  order by u.stage_id, u.entry_id
$$;
revoke execute on function public.qualification_progress(uuid) from public;
grant execute on function public.qualification_progress(uuid) to anon, authenticated;

insert into public.platform_setting (key, value) values ('schema_version', '"4.39"')
  on conflict (key) do update set value = excluded.value;
