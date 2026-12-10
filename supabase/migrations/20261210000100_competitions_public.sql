-- nysana:migration expand
-- Раздел «Соревнования» приложения (страница турнира и «я в турнире»,
-- спецификация docs/superpowers/specs/2026-12-10-nysana-competitions-section-design.md).
-- Всё только для чтения и только для публичных турниров
-- (nysana_private.is_public_tournament), как остальные public_* снимки
-- (20260924002100_public_realtime.sql).

-- 1. Программы турнира с названием дисциплины и категории.
-- tournament_discipline и discipline anon не читает (в параметрах формата
-- лежит больше, чем нужно странице), поэтому — функция владельца, которая
-- отдаёт только ключи и названия. Пустой ответ — турнира нет или он не
-- публичный.
create function public.tournament_programs(p_tournament uuid)
returns table (
  competition_id uuid,
  kind public.competition_kind,
  discipline_key text,
  discipline_name jsonb,
  category_key text,
  category_name jsonb,
  sex text,
  age_class text,
  distance text
)
language sql stable security definer set search_path = '' as $$
  select c.id, c.kind, d.key, d.name, cat.key, cat.name, cat.sex, cat.age_class,
         -- Описательное поле дисциплины (платформа §5.1); в подсчёте не участвует.
         nullif(td.params ->> 'distance', '')
  from public.competition c
  join public.tournament_discipline td on td.id = c.tournament_discipline_id
  join public.discipline d on d.id = td.discipline_id
  join public.category cat on cat.id = c.category_id
  where c.tournament_id = p_tournament
    and nysana_private.is_public_tournament(p_tournament)
  order by d.key, cat.key, c.id
$$;
revoke execute on function public.tournament_programs(uuid) from public;
grant execute on function public.tournament_programs(uuid) to anon, authenticated;

-- 2. Матч сетки целиком: место в сетке (match) + его расчёт (proj_match).
-- Обе таблицы anon уже читает с политикой public_read, поэтому — обычное
-- представление с правами читающего. Матч без расчёта (ещё не начат) тоже
-- виден: у него null в entry1/entry2/state.
create view public.public_bracket_match with (security_invoker = true) as
  select m.id as match_id, m.stage_id, m.tournament_id, m.kind, m.round, m.position,
         pm.entry1, pm.entry2, pm.state, pm.status, pm.winner_entry, pm.live,
         pm.computed_at_seq
  from public.match m
  left join public.proj_match pm on pm.match_id = m.id
  where nysana_private.is_public_tournament(m.tournament_id);
grant select on public.public_bracket_match to anon, authenticated;

-- 3. «Я в турнире»: заявки человека в публичных турнирах.
-- p_person null — свой профиль вызывающего (app_user.person_id); иначе —
-- профиль, которым вызывающий вправе управлять (подопечный,
-- nysana_private.can_manage_person). Заявки записей, слитых в этот профиль
-- (merged_into, по цепочкам), — тоже его: слияние не переносит
-- entry_member. Чужие заявки не отдаются никому: связь «человек — заявка»
-- по-прежнему закрыта (review round 1, #1/#2 в public_realtime).
create function public.person_competition_entries(p_person uuid default null)
returns table (tournament_id uuid, competition_id uuid, entry_id uuid)
language plpgsql stable security definer set search_path = '' as $$
declare
  v_person uuid;
begin
  if auth.uid() is null then
    raise exception 'not_authorized' using errcode = '42501';
  end if;
  if p_person is null then
    select u.person_id into v_person from public.app_user u where u.id = auth.uid();
    if v_person is null then
      return;
    end if;
  elsif nysana_private.can_manage_person(p_person) then
    v_person := p_person;
  else
    raise exception 'not_authorized' using errcode = '42501';
  end if;
  return query
    with recursive chain (id) as (
      select v_person
      union
      select p.id from public.person p join chain c on p.merged_into = c.id
    )
    select distinct e.tournament_id, e.competition_id, e.id
    from chain c
    join public.entry_member m on m.person_id = c.id
    join public.entry e on e.id = m.entry_id
    where nysana_private.is_public_tournament(e.tournament_id)
    order by e.tournament_id, e.competition_id, e.id;
end $$;
revoke execute on function public.person_competition_entries(uuid) from public, anon;
grant execute on function public.person_competition_entries(uuid) to authenticated;

-- 4. Версия схемы: аддитивное изменение (представление и две функции).
insert into public.platform_setting (key, value) values ('schema_version', '"4.4"')
  on conflict (key) do update set value = excluded.value;
