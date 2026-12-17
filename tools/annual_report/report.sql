-- Ежегодный отчёт «Традиционная стрельба Казахстана в цифрах»: агрегаты за год.
--
-- Только числа и названия публичных турниров: ни имён, ни идентификаторов
-- людей. Запуск (только чтение):
--   psql "$DB_URL" -v year=2026 -tA -f tools/annual_report/report.sql > report.json
-- В облаке — workflow annual-report.yml (кнопка Run workflow, год на входе).
\set ON_ERROR_STOP on
\set QUIET on
begin read only;
set local search_path = '';

with
params as (
  select make_date(:year, 1, 1) as y0, make_date(:year + 1, 1, 1) as y1
),
-- Турниры года (не черновики). Публичные — с названием, остальные только в счёте.
t as (
  select t.*, (t.visibility = 'public') as is_public
  from public.tournament t, params p
  where t.status <> 'draft' and t.starts_on >= p.y0 and t.starts_on < p.y1
),
-- Индивидуальные участия: дисциплина, пол категории, страна делегации, человек.
e as (
  select e.id as entry_id, e.tournament_id, d.key as discipline, cat.sex,
         dl.country, dl.name as delegation_name,
         m.person_id, pr.birth_date, pr.sex as person_sex, tt.starts_on
  from public.entry e
  join t tt on tt.id = e.tournament_id
  join public.competition c on c.id = e.competition_id
  join public.category cat on cat.id = c.category_id
  join public.tournament_discipline td on td.id = c.tournament_discipline_id
  join public.discipline d on d.id = td.discipline_id
  join public.delegation dl on dl.id = e.delegation_id
  join lateral (
    select em.person_id from public.entry_member em
    where em.entry_id = e.id and em.role = 'athlete' order by em.seq limit 1
  ) m on true
  join public.person pr on pr.id = m.person_id
  where e.kind = 'individual' and e.status <> 'withdrawn'
),
people as (
  select distinct on (person_id) person_id, birth_date,
         coalesce(person_sex, sex) as sex, country, starts_on
  from e order by person_id, starts_on
),
-- Квалификация: итог каждого участия и формат (подходов × стрел, наибольшее очко).
q as (
  select e.discipline, e.sex, ps.total,
         (s.params -> 'params' ->> 'ends')::int as ends,
         (s.params -> 'params' ->> 'arrows_per_end')::int as arrows,
         (select max(v::int) from jsonb_array_elements_text(s.params -> 'params' -> 'arrow_values') v
           where v ~ '^[0-9]+$') as max_zone,
         ps.seed
  from public.proj_standing ps
  join public.stage s on s.id = ps.stage_id and s.kind = 'qualification'
  join e on e.entry_id = ps.entry_id
  where ps.total is not null
),
-- Матчи плей-офф: счёт сторон = сумма подходов матча, посев — из квалификации.
mt as (
  select pm.match_id, pm.winner_entry, pm.entry1, pm.entry2, d.key as discipline, s.bracket_size,
         mm.round, mm.kind
  from public.proj_match pm
  join public.match mm on mm.id = pm.match_id
  join public.stage s on s.id = mm.stage_id
  join public.competition c on c.id = s.competition_id
  join public.tournament_discipline td on td.id = c.tournament_discipline_id
  join public.discipline d on d.id = td.discipline_id
  join t on t.id = pm.tournament_id
  where pm.entry1 is not null and pm.entry2 is not null
),
mscore as (
  select ru.match_id, rs.entry_id, sum(pus.total) as pts
  from public.result_unit ru
  join mt on mt.match_id = ru.match_id
  join public.result_unit_side rs on rs.unit_id = ru.id
  join public.proj_unit_score pus on pus.unit_id = ru.id and pus.side = rs.side
  where ru.kind = 'round'
  group by ru.match_id, rs.entry_id
),
seeds as (
  select ps.entry_id, ps.seed
  from public.proj_standing ps
  join public.stage s on s.id = ps.stage_id and s.kind = 'qualification'
  where ps.seed is not null and ps.tournament_id in (select id from t)
),
mx as (
  select mt.*, s1.seed as seed1, s2.seed as seed2, a.pts as pts1, b.pts as pts2
  from mt
  left join seeds s1 on s1.entry_id = mt.entry1
  left join seeds s2 on s2.entry_id = mt.entry2
  left join mscore a on a.match_id = mt.match_id and a.entry_id = mt.entry1
  left join mscore b on b.match_id = mt.match_id and b.entry_id = mt.entry2
),
-- Платформа: тренировки и клубы за год (живые, не удалённые).
ts as (
  select s.* from public.training_session s, params p
  where s.deleted_at is null and s.started_at >= p.y0 and s.started_at < p.y1
),
tend as (
  select te.*, s.owner_id as s_owner, s.started_at
  from public.training_end te
  join public.training_block b on b.id = te.block_id and b.owner_id = te.owner_id
  join ts s on s.id = b.session_id
  where te.deleted_at is null
)
select jsonb_pretty(jsonb_build_object(
  'year', :year,
  'generated_at', now(),
  'tournaments', jsonb_build_object(
    'total', (select count(*) from t),
    'public', (select count(*) from t where is_public),
    'list', coalesce((select jsonb_agg(jsonb_build_object(
        'slug', t.slug, 'name', t.name, 'starts_on', t.starts_on, 'ends_on', t.ends_on,
        'venue', t.venue,
        'entries', (select count(*) from e where e.tournament_id = t.id),
        'people', (select count(distinct person_id) from e where e.tournament_id = t.id),
        'countries', (select count(distinct country) from e where e.tournament_id = t.id),
        'disciplines', (select jsonb_agg(distinct discipline) from e where e.tournament_id = t.id)
      ) order by t.starts_on) from t where t.is_public), '[]')
  ),
  'people', jsonb_build_object(
    'total', (select count(*) from people),
    'entries', (select count(*) from e),
    'by_sex', (select jsonb_object_agg(coalesce(sex, '?'), n) from
                (select sex, count(*) n from people group by sex) x),
    'by_country', (select jsonb_object_agg(coalesce(country, '?'), n) from
                (select country, count(*) n from people group by country) x),
    'birth_known', (select count(*) from people where birth_date is not null),
    'by_age', (select jsonb_object_agg(b, n) from (
        select case when a < 18 then 'u18' when a < 30 then '18_29' when a < 45 then '30_44'
                    when a < 60 then '45_59' else '60p' end b, count(*) n
        from (select extract(year from age(starts_on, birth_date))::int a
              from people where birth_date is not null) y group by 1) x),
    'disciplines_per_person', (select jsonb_object_agg(k, n) from (
        select k, count(*) n from (select person_id, count(distinct discipline) k from e group by person_id) z
        group by k) x),
    'delegations_kz', (select jsonb_agg(jsonb_build_object('name', name, 'people', n) order by n desc) from (
        select delegation_name as name, count(distinct person_id) n from e
        where country = 'KZ' group by delegation_name order by n desc limit 40) x)
  ),
  'qualification', coalesce((select jsonb_agg(jsonb_build_object(
      'discipline', discipline, 'sex', sex, 'ends', ends, 'arrows', arrows, 'max_zone', max_zone,
      'n', n, 'max', mx, 'avg', av, 'median', md, 'totals', totals) order by discipline, sex)
    from (select discipline, sex, ends, arrows, max_zone, count(*) n, max(total) mx,
                 round(avg(total), 2) av,
                 percentile_cont(0.5) within group (order by total) md,
                 jsonb_agg(total order by total desc) totals
          from q group by discipline, sex, ends, arrows, max_zone) x), '[]'),
  'matches', jsonb_build_object(
    'total', (select count(*) from mx),
    'decided', (select count(*) from mx where winner_entry is not null),
    'with_scores', (select count(*) from mx where pts1 is not null and pts2 is not null),
    'by_discipline', (select jsonb_object_agg(discipline, n) from
        (select discipline, count(*) n from mx group by discipline) x),
    'upsets', (select count(*) from mx where winner_entry is not null and seed1 is not null and seed2 is not null
        and ((winner_entry = entry1 and seed1 > seed2) or (winner_entry = entry2 and seed2 > seed1))),
    'seeded_decided', (select count(*) from mx where winner_entry is not null and seed1 is not null and seed2 is not null),
    'margins', (select jsonb_object_agg(m, n) from (
        select least(abs(pts1 - pts2), 5)::text m, count(*) n from mx
        where pts1 is not null and pts2 is not null group by 1) x)
  ),
  'platform', jsonb_build_object(
    'persons_registry', (select count(*) from public.person where merged_into is null and anonymized_at is null),
    'app_users', (select count(*) from public.app_user),
    'app_users_with_id', (select count(*) from public.app_user where person_id is not null),
    'clubs', (select count(*) from public.club),
    'club_members_active', (select count(*) from public.club_member where status = 'active'),
    'training_sessions', (select count(*) from ts),
    'training_people', (select count(distinct owner_id) from ts),
    'training_ends', (select count(*) from tend),
    'training_arrows', (select coalesce(sum(arrows), 0) from tend),
    'training_hits', (select coalesce(sum(coalesce(hits, (select count(*) from unnest(scores) v where v > 0))), 0) from tend),
    'arrows_by_month', (select jsonb_object_agg(mon, n) from (
        select to_char(started_at at time zone 'Asia/Almaty', 'MM') mon, sum(arrows) n from tend group by 1) x)
  )
));
commit;
