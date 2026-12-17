-- nysana:migration expand
-- Турнирный день, шаг 1 (спек docs/superpowers/specs/2026-12-17-tournament-day-design.md):
-- карточка матча и «Моё выступление». Только чтение, новых таблиц нет.

-- 1. Формат программ: сколько подходов и стрел в квалификации и в матче
-- сетки и сколько стоит лучшая стрела. Клиент считает из этого максимум и
-- точность («процент попаданий»). Параметры дисциплины целиком наружу не
-- отдаются — только эти числа. Нет поля — null.
create function public.program_formats(p_tournament uuid)
returns table (
  competition_id uuid,
  qual_ends int,
  qual_arrows int,
  match_rounds int,
  match_arrows int,
  arrow_max int
)
language sql stable security definer set search_path = '' as $$
  select c.id,
         case when jsonb_typeof(q -> 'ends') = 'number' then (q ->> 'ends')::int end,
         case when jsonb_typeof(q -> 'arrows_per_end') = 'number'
              then (q ->> 'arrows_per_end')::int end,
         case when jsonb_typeof(mp -> 'rounds') = 'number' then (mp ->> 'rounds')::int end,
         case when jsonb_typeof(mp -> 'arrows_per_round') = 'number'
              then (mp ->> 'arrows_per_round')::int end,
         (select max(v::int) from jsonb_array_elements_text(
            case when jsonb_typeof(coalesce(q -> 'arrow_values', mp -> 'arrow_values')) = 'array'
                 then coalesce(q -> 'arrow_values', mp -> 'arrow_values')
                 else '[]'::jsonb end) v
          where v ~ '^[0-9]+$')
  from public.competition c
  join public.tournament_discipline td on td.id = c.tournament_discipline_id
  cross join lateral (select
      case when jsonb_typeof(td.params -> 'stages' -> 0 -> 'params') = 'object'
           then td.params -> 'stages' -> 0 -> 'params' end as q,
      case when jsonb_typeof(td.params -> 'stages' -> 1 -> 'params' -> 'match' -> 'params') = 'object'
           then td.params -> 'stages' -> 1 -> 'params' -> 'match' -> 'params' end as mp) f
  where c.tournament_id = p_tournament
    and nysana_private.is_public_tournament(p_tournament)
  order by c.id
$$;
revoke execute on function public.program_formats(uuid) from public;
grant execute on function public.program_formats(uuid) to anon, authenticated;

-- 2. Человек индивидуальной заявки, только если его имя в этом турнире
-- показано (entry_display не placeholder): корень дерева слияний. Иначе
-- null — межтурнирные данные о нём не отдаются.
create function nysana_private.shown_person_of_entry(p_entry uuid) returns uuid
language sql stable security definer set search_path = '' as $$
  select nysana_private.person_root(m.person_id)
  from public.entry e
  join public.entry_member m on m.entry_id = e.id and m.role = 'athlete'
  where e.id = p_entry
    and e.kind = 'individual'
    and not coalesce((nysana_private.entry_display(e.id) ->> 'placeholder')::boolean, false)
  order by m.seq
  limit 1
$$;
revoke execute on function nysana_private.shown_person_of_entry(uuid) from public;

-- Все заявки дерева человека (корень и слитые в него).
create function nysana_private.entries_of_root(p_root uuid)
returns table (entry_id uuid, tournament_id uuid)
language sql stable security definer set search_path = '' as $$
  with recursive chain (id) as (
    select p_root
    union
    select p.id from public.person p join chain c on p.merged_into = c.id
  )
  select distinct e.id, e.tournament_id
  from chain c
  join public.entry_member m on m.person_id = c.id and m.role = 'athlete'
  join public.entry e on e.id = m.entry_id and e.kind = 'individual'
$$;
revoke execute on function nysana_private.entries_of_root(uuid) from public;

-- 3. Карточка матча: трофеи каждой стороны (кроме этого турнира) и личные
-- встречи пары в сетках публичных турниров (кроме этого матча).
create function public.match_preview(p_match uuid) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare
  v_match public.match;
  v_pm public.proj_match;
  v_p1 uuid;
  v_p2 uuid;
  v_h2h jsonb;
begin
  select * into v_match from public.match m where m.id = p_match;
  if v_match.id is null or not nysana_private.is_public_tournament(v_match.tournament_id) then
    return null;
  end if;
  select * into v_pm from public.proj_match pm where pm.match_id = p_match;
  v_p1 := case when v_pm.entry1 is not null
               then nysana_private.shown_person_of_entry(v_pm.entry1) end;
  v_p2 := case when v_pm.entry2 is not null
               then nysana_private.shown_person_of_entry(v_pm.entry2) end;

  if v_p1 is not null and v_p2 is not null and v_p1 <> v_p2 then
    with a as (select * from nysana_private.entries_of_root(v_p1)),
         b as (select * from nysana_private.entries_of_root(v_p2)),
         met as (
           select pm.match_id, t.slug, t.name, t.starts_on,
                  case when pm.winner_entry in (select entry_id from a) then 1
                       when pm.winner_entry in (select entry_id from b) then 2 end as winner_side
           from public.proj_match pm
           join public.match m on m.id = pm.match_id
           join public.tournament t on t.id = pm.tournament_id
           where pm.match_id <> p_match
             and pm.status = 'decided'
             and t.visibility = 'public' and t.status <> 'draft'
             and ((pm.entry1 in (select entry_id from a) and pm.entry2 in (select entry_id from b))
               or (pm.entry1 in (select entry_id from b) and pm.entry2 in (select entry_id from a)))
         )
    select jsonb_build_object(
             'played', count(*),
             'won1', count(*) filter (where winner_side = 1),
             'won2', count(*) filter (where winner_side = 2),
             'last', (select jsonb_build_object(
                        'tournament_slug', x.slug, 'tournament_name', x.name,
                        'starts_on', x.starts_on, 'winner_side', x.winner_side)
                      from met x order by x.starts_on desc, x.match_id desc limit 1))
      into v_h2h
    from met;
  end if;

  return jsonb_build_object(
    'side1', jsonb_build_object('trophies', nysana_private.match_trophies(v_p1, v_match.tournament_id)),
    'side2', jsonb_build_object('trophies', nysana_private.match_trophies(v_p2, v_match.tournament_id)),
    'h2h', coalesce(v_h2h, jsonb_build_object('played', 0, 'won1', 0, 'won2', 0)));
end $$;

-- Трофеи человека для карточки (как в профиле, T17), без текущего турнира.
create function nysana_private.match_trophies(p_person uuid, p_tournament uuid)
returns jsonb language sql stable security definer set search_path = '' as $$
  select coalesce(jsonb_agg(jsonb_build_object(
           'kind', t.kind, 'tournament_id', t.tournament_id,
           'tournament_slug', t.tournament_slug, 'tournament_name', t.tournament_name,
           'starts_on', t.starts_on, 'competition_id', t.competition_id,
           'discipline_name', t.discipline_name, 'category_name', t.category_name,
           'place', t.place)), '[]'::jsonb)
  from nysana_private.trophies_of(p_person) t
  where p_person is not null and t.tournament_id <> p_tournament
$$;
revoke execute on function nysana_private.match_trophies(uuid, uuid) from public;

revoke execute on function public.match_preview(uuid) from public;
grant execute on function public.match_preview(uuid) to anon, authenticated;

-- 4. Версия схемы: аддитивное изменение.
insert into public.platform_setting (key, value) values ('schema_version', '"4.38"')
  on conflict (key) do update set value = excluded.value;
