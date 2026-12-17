-- nysana:migration expand
-- Рекорды и звание рекордсмена (пакет «Клубная жизнь», часть 2; одобрено
-- Rakhat 2026-12-17, спецификация docs/superpowers/specs/2026-12-17-records-design.md).
--
-- Ничего не хранится: рекорды считаются на лету, как трофеи (20261222000300).
--   * Рекорд страны — квалификация больших (nysana_private.major_tournament)
--     публичных турниров, отдельно мужчины и женщины и каждая мишень.
--   * Рекорд клуба — завершённые доски и соревнования клуба.
--   * Лучшая официальная квалификация человека — для личных рекордов (сами
--     тренировки считает приложение из дневника).
-- Исправление протокола или доски сразу меняет рекорд.

-- 1. Категории рекордов: мишень каталога со стандартным раундом.
create table nysana_private.record_category (
  key text primary key check (key ~ '^[a-z][a-z0-9_]{0,63}$'),
  position smallint not null unique,
  name jsonb not null,
  distance_m numeric(5, 1) not null,
  ends smallint not null check (ends between 1 and 30),
  arrows smallint not null check (arrows between 1 and 36),
  max_zone smallint not null check (max_zone between 1 and 10)
);
revoke all on nysana_private.record_category from public, anon, authenticated;
insert into nysana_private.record_category (key, position, name, distance_m, ends, arrows, max_zone)
values
  ('jamby', 1, '{"kk": "Жамбы", "ru": "Жамбы", "en": "Jamby"}', 30, 5, 5, 1),
  ('qalqan', 2, '{"kk": "Қалқан қазақ", "ru": "Қалқан қазақ", "en": "Kazakh Qalqan"}',
   50, 7, 9, 1),
  ('qalqan_tr', 3, '{"kk": "Қалқан түрік", "ru": "Қалқан түрік", "en": "Turkish Qalqan"}',
   50, 7, 9, 2),
  ('puta', 4, '{"kk": "Пута", "ru": "Пута", "en": "Puta"}', 70, 7, 9, 1),
  ('orta_asia', 5, '{"kk": "«Орта Азия»", "ru": "«Орта Азия»", "en": "Orta Asia"}', 40, 9, 7, 5);

-- Категория квалификации турнира: ключ дисциплины — ключ категории, формат
-- (подходов, стрел, наибольшее очко стрелы) стандартный. Иначе null.
create function nysana_private.record_category_of(p_discipline_key text, p_stage_params jsonb)
returns text language sql stable security definer set search_path = '' as $$
  select c.key
  from nysana_private.record_category c
  cross join lateral (select p_stage_params -> 'params' as p) x
  where c.key = p_discipline_key
    and jsonb_typeof(x.p -> 'ends') = 'number'
    and jsonb_typeof(x.p -> 'arrows_per_end') = 'number'
    and jsonb_typeof(x.p -> 'arrow_values') = 'array'
    and (x.p ->> 'ends')::numeric = c.ends
    and (x.p ->> 'arrows_per_end')::numeric = c.arrows
    and (select max(v.value::numeric)
         from jsonb_array_elements_text(x.p -> 'arrow_values') v
         where v.value ~ '^[0-9]+$') = c.max_zone
$$;
revoke execute on function nysana_private.record_category_of(text, jsonb) from public;

-- 2. Официальные результаты: подписанная квалификация публичных турниров
-- (не черновик), участник индивидуальный и не снят, пол из категории
-- программы, человек — корень цепочки слияний.
create function nysana_private.official_results()
returns table (
  person_id uuid, entry_id uuid, tournament_id uuid, category_key text, sex text,
  total int, on_date date, major boolean)
language sql stable security definer set search_path = '' as $$
  select nysana_private.person_root(am.person_id), e.id, t.id, rc.key, cat.sex, ps.total,
         t.starts_on,
         exists (select 1 from nysana_private.major_tournament mt where mt.tournament_id = t.id)
  from public.proj_standing ps
  join public.stage s on s.id = ps.stage_id
  join public.entry e on e.id = ps.entry_id
  join public.tournament t on t.id = ps.tournament_id
  join public.competition c on c.id = e.competition_id
  join public.category cat on cat.id = c.category_id
  join public.tournament_discipline td on td.id = c.tournament_discipline_id
  join public.discipline d on d.id = td.discipline_id
  cross join lateral (select nysana_private.record_category_of(d.key, s.params) as key) rc
  cross join lateral (
    select m.person_id from public.entry_member m
    where m.entry_id = e.id and m.role = 'athlete'
    order by m.seq limit 1
  ) am
  where s.kind = 'qualification'
    and s.lifecycle in ('certified', 'published')
    and e.kind = 'individual' and e.status = 'active'
    and t.visibility = 'public' and t.status <> 'draft'
    and cat.sex in ('m', 'f')
    and rc.key is not null
    and ps.total is not null
$$;
revoke execute on function nysana_private.official_results() from public;

-- 3. Летопись рекорда по попыткам: попытка входит, если она лучшая в свой
-- момент и не хуже всего, что было раньше. set — улучшение, equal —
-- повторение (держатель, повторивший свой же рекорд, не повторяется).
-- until — момент следующего улучшения; current — держит сейчас.
create type nysana_private.record_attempt as (
  holder text, category_key text, sex text, total int, at timestamptz, ref jsonb);

create function nysana_private.record_log(p_attempts nysana_private.record_attempt[])
returns table (
  holder text, category_key text, sex text, total int, at timestamptz, ref jsonb,
  kind text, until timestamptz, current boolean)
language sql immutable set search_path = '' as $$
  with a as (
    select * from unnest(p_attempts)
  ),
  b as (
    select a.*,
           (select max(x.total) from a x
            where x.category_key = a.category_key and x.sex = a.sex and x.at < a.at) as prev,
           max(a.total) over (partition by a.category_key, a.sex, a.at) as moment_best
    from a
  ),
  c as (
    select distinct on (b.category_key, b.sex, b.holder, b.total) b.*
    from b
    where b.total = b.moment_best and (b.prev is null or b.total >= b.prev)
    order by b.category_key, b.sex, b.holder, b.total, b.at, b.ref::text
  )
  select c.holder, c.category_key, c.sex, c.total, c.at, c.ref,
         case when c.prev is null or c.total > c.prev then 'set' else 'equal' end,
         (select min(y.at) from c y
          where y.category_key = c.category_key and y.sex = c.sex and y.total > c.total),
         c.total = max(c.total) over (partition by c.category_key, c.sex)
  from c
$$;
revoke execute on function nysana_private.record_log(nysana_private.record_attempt[]) from public;

-- Летопись рекордов страны.
create function nysana_private.country_record_log()
returns table (
  person_id uuid, category_key text, sex text, total int, on_date date,
  entry_id uuid, tournament_id uuid, kind text, until date, current boolean)
language sql stable security definer set search_path = '' as $$
  select l.holder::uuid, l.category_key, l.sex, l.total, (l.at at time zone 'UTC')::date,
         (l.ref ->> 'entry')::uuid, (l.ref ->> 'tournament')::uuid, l.kind,
         (l.until at time zone 'UTC')::date, l.current
  from nysana_private.record_log(array(
    select row(r.person_id::text, r.category_key, r.sex, r.total,
               r.on_date::timestamp at time zone 'UTC',
               jsonb_build_object('entry', r.entry_id, 'tournament', r.tournament_id)
           )::nysana_private.record_attempt
    from nysana_private.official_results() r
    where r.major)) l
$$;
revoke execute on function nysana_private.country_record_log() from public;

-- Строка летописи для показа: имя как в таблице турнира, номер страницы
-- — только у открытой, турнир.
create function nysana_private.country_record_row(
  p_person uuid, p_entry uuid, p_tournament uuid, p_total int, p_on date,
  p_kind text, p_until date)
returns jsonb language sql stable security definer set search_path = '' as $$
  select jsonb_build_object(
    'total', p_total,
    'on_date', p_on,
    'kind', p_kind,
    'until', p_until,
    'display', nysana_private.entry_display(p_entry),
    'nysana_no', (select s.nysana_no from nysana_private.person_public_source s
                  where s.person_id = p_person),
    'tournament_slug', t.slug,
    'tournament_name', t.name)
  from public.tournament t where t.id = p_tournament
$$;
revoke execute on function nysana_private.country_record_row(uuid, uuid, uuid, int, date, text, date)
  from public;

-- 4. Публичная страница рекордов страны.
create function public.public_country_records()
returns jsonb language sql stable security definer set search_path = '' as $$
  with log as (select * from nysana_private.country_record_log())
  select jsonb_build_object(
    'categories', (
      select coalesce(jsonb_agg(jsonb_build_object(
               'key', c.key, 'name', c.name, 'distance_m', c.distance_m,
               'max', (c.ends * c.arrows * c.max_zone)::int) order by c.position), '[]'::jsonb)
      from nysana_private.record_category c),
    'records', (
      select coalesce(jsonb_agg(jsonb_build_object(
               'category', g.category_key,
               'sex', g.sex,
               'total', g.total,
               'holders', (
                 select jsonb_agg(nysana_private.country_record_row(
                          l.person_id, l.entry_id, l.tournament_id, l.total, l.on_date,
                          l.kind, l.until) order by l.on_date, l.entry_id)
                 from log l
                 where l.category_key = g.category_key and l.sex = g.sex and l.current),
               'history', (
                 select jsonb_agg(nysana_private.country_record_row(
                          l.person_id, l.entry_id, l.tournament_id, l.total, l.on_date,
                          l.kind, l.until) order by l.on_date desc, l.total desc, l.entry_id)
                 from log l
                 where l.category_key = g.category_key and l.sex = g.sex))
             order by c.position, g.sex), '[]'::jsonb)
      from (select distinct l.category_key, l.sex, l.total from log l where l.current) g
      join nysana_private.record_category c on c.key = g.category_key))
$$;
revoke execute on function public.public_country_records() from public;
grant execute on function public.public_country_records() to anon, authenticated;

-- 5. Значок рекордсмена в таблице турнира: заявки турнира, чей человек
-- сейчас держит рекорд страны (в любой категории).
create function public.public_tournament_record_holders(p_tournament uuid)
returns table (entry_id uuid, category_key text, sex text, total int, max int)
language sql stable security definer set search_path = '' as $$
  select distinct e.id, h.category_key, h.sex, h.total, (c.ends * c.arrows * c.max_zone)::int
  from public.entry e
  join public.entry_member m on m.entry_id = e.id and m.role = 'athlete'
  join nysana_private.country_record_log() h
    on h.current and h.person_id = nysana_private.person_root(m.person_id)
  join nysana_private.record_category c on c.key = h.category_key
  where e.tournament_id = p_tournament
    and e.kind = 'individual'
    and nysana_private.is_public_tournament(p_tournament)
$$;
revoke execute on function public.public_tournament_record_holders(uuid) from public;
grant execute on function public.public_tournament_record_holders(uuid) to anon, authenticated;

-- 6. Звание человека: рекорды страны, которые он держит сейчас.
create function nysana_private.record_titles_of(p_person uuid)
returns table (
  category_key text, category_name jsonb, sex text, total int, max int, on_date date,
  tournament_slug text, tournament_name jsonb)
language sql stable security definer set search_path = '' as $$
  select distinct on (c.position, h.sex)
         h.category_key, c.name, h.sex, h.total, (c.ends * c.arrows * c.max_zone)::int, h.on_date,
         t.slug, t.name
  from nysana_private.country_record_log() h
  join nysana_private.record_category c on c.key = h.category_key
  join public.tournament t on t.id = h.tournament_id
  where h.current and h.person_id = nysana_private.person_root(p_person)
  order by c.position, h.sex, h.on_date
$$;
revoke execute on function nysana_private.record_titles_of(uuid) from public;

-- Свои (p_person null) или подопечного — как person_trophies.
create function nysana_private.records_person_or_self(p_person uuid) returns uuid
language plpgsql stable security definer set search_path = '' as $$
declare
  v_person uuid;
begin
  if auth.uid() is null then
    raise exception 'not_authorized' using errcode = '42501';
  end if;
  if p_person is null then
    select u.person_id into v_person from public.app_user u where u.id = auth.uid();
    return v_person;
  elsif nysana_private.can_manage_person(p_person) then
    return p_person;
  end if;
  raise exception 'not_authorized' using errcode = '42501';
end $$;
revoke execute on function nysana_private.records_person_or_self(uuid) from public;

create function public.person_record_titles(p_person uuid default null)
returns table (
  category_key text, category_name jsonb, sex text, total int, max int, on_date date,
  tournament_slug text, tournament_name jsonb)
language plpgsql stable security definer set search_path = '' as $$
declare
  v_person uuid := nysana_private.records_person_or_self(p_person);
begin
  if v_person is null then
    return;
  end if;
  return query select * from nysana_private.record_titles_of(v_person);
end $$;
revoke execute on function public.person_record_titles(uuid) from public, anon;
grant execute on function public.person_record_titles(uuid) to authenticated;

-- Публичная страница /p/: только у тех, чья страница открыта.
create function public.public_person_record_titles(p_nysana_no bigint)
returns table (
  category_key text, category_name jsonb, sex text, total int, max int, on_date date,
  tournament_slug text, tournament_name jsonb)
language sql stable security definer set search_path = '' as $$
  select t.*
  from nysana_private.person_public_source s
  cross join lateral nysana_private.record_titles_of(s.person_id) t
  where s.nysana_no = p_nysana_no
$$;
revoke execute on function public.public_person_record_titles(bigint) from public;
grant execute on function public.public_person_record_titles(bigint) to anon, authenticated;

-- 7. Лучшая официальная квалификация человека в каждой категории (любой
-- публичный турнир, не только большой) — третий уровень личных рекордов.
create function public.person_official_bests(p_person uuid default null)
returns table (
  category_key text, total int, max int, on_date date,
  tournament_slug text, tournament_name jsonb)
language plpgsql stable security definer set search_path = '' as $$
declare
  v_person uuid := nysana_private.records_person_or_self(p_person);
begin
  if v_person is null then
    return;
  end if;
  return query
    select distinct on (c.position) r.category_key, r.total, (c.ends * c.arrows * c.max_zone)::int,
           r.on_date, t.slug, t.name
    from nysana_private.official_results() r
    join nysana_private.record_category c on c.key = r.category_key
    join public.tournament t on t.id = r.tournament_id
    where r.person_id = nysana_private.person_root(v_person)
    order by c.position, r.total desc, r.on_date;
end $$;
revoke execute on function public.person_official_bests(uuid) from public, anon;
grant execute on function public.person_official_bests(uuid) to authenticated;

-- 8. Рекорды клуба: завершённые доски и соревнования клуба, мишень каталога
-- со стандартной дистанцией и форматом; у доски каждый круг — попытка,
-- засчитывается полный круг. Гости не держат рекорд; пол — из профиля.
-- Видят активные члены клуба.
create function public.club_records(p_club uuid)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare
  v_result jsonb;
begin
  if auth.uid() is null or not nysana_private.club_has(p_club, auth.uid()) then
    raise exception 'not_authorized' using errcode = '42501';
  end if;
  with att as (
    select x.member_user_id as user_id, rc.key as category_key, p.sex, c.finished_at,
           c.id as comp_id, c.kind as comp_kind, d.round_no,
           max(x.display_name) as display_name,
           sum(coalesce(d.hits::int,
                        (select sum(v)::int from unnest(d.scores) v)))::int as total
    from public.training_comp c
    join nysana_private.record_category rc
      on rc.key = c.discipline_key and rc.distance_m = c.distance_m
     and rc.arrows = c.arrows and rc.ends = c.ends
     and (rc.max_zone = 1) = (c.scoring = 'hits')
    join public.training_comp_entry x
      on x.comp_id = c.id and x.owner_id = c.owner_id and x.deleted_at is null
     and not x.guest and x.member_user_id is not null
    join public.training_comp_end d
      on d.entry_id = x.id and d.owner_id = c.owner_id and d.deleted_at is null
     and d.arrows = c.arrows
    join public.app_user u on u.id = x.member_user_id
    join public.person p on p.id = u.person_id
    where c.club_id = p_club and c.status = 'finished' and c.deleted_at is null
      and p.sex in ('m', 'f')
      and (c.scoring <> 'zones' or d.scores is not null)
      and (d.scores is null or (select max(v) from unnest(d.scores) v) <= rc.max_zone)
    group by x.member_user_id, rc.key, rc.ends, p.sex, c.finished_at, c.id, c.kind, d.round_no
    having count(distinct d.end_no) = rc.ends and count(*) = rc.ends
  ),
  log as (
    select l.*
    from nysana_private.record_log(array(
      select row(a.user_id::text, a.category_key, a.sex, a.total, a.finished_at,
                 jsonb_build_object('comp', a.comp_id, 'comp_kind', a.comp_kind,
                                    'display_name', a.display_name))::nysana_private.record_attempt
      from att a)) l
  ),
  rows as (
    select l.*, jsonb_build_object(
             'user_id', l.holder, 'display_name', l.ref ->> 'display_name',
             'total', l.total, 'at', l.at, 'kind', l.kind, 'until', l.until,
             'comp_id', l.ref ->> 'comp', 'comp_kind', l.ref ->> 'comp_kind') as j
    from log l
  )
  select coalesce(jsonb_agg(jsonb_build_object(
           'category', g.category_key,
           'sex', g.sex,
           'total', g.total,
           'max', (c.ends * c.arrows * c.max_zone)::int,
           'holders', (select jsonb_agg(r.j order by r.at, r.holder) from rows r
                       where r.category_key = g.category_key and r.sex = g.sex and r.current),
           'history', (select jsonb_agg(r.j order by r.at desc, r.total desc, r.holder) from rows r
                       where r.category_key = g.category_key and r.sex = g.sex))
         order by c.position, g.sex), '[]'::jsonb)
    into v_result
  from (select distinct r.category_key, r.sex, r.total from rows r where r.current) g
  join nysana_private.record_category c on c.key = g.category_key;
  return v_result;
end $$;
revoke execute on function public.club_records(uuid) from public, anon;
grant execute on function public.club_records(uuid) to authenticated;

insert into public.platform_setting (key, value) values ('schema_version', '"4.36"')
  on conflict (key) do update set value = excluded.value;
