-- nysana:migration expand
-- «Твой рекорд побит» в сводке недели (продолжение рекордов 20270101000100).
--
-- Сводку телефон собирает сам и ставит заранее (понедельник 9:00); ему нужен
-- один вызов: какие рекорды, что держал этот человек, побил кто-то другой за
-- неделю. Как и рекорды, ничего не хранится — считается из летописи.
--
--   * Рекорд страны — человек пользователя (корень слияний).
--   * Рекорд клуба — клубы, где пользователь сейчас активный член.
--   * Побит — лучший рекорд человека в категории и поле (его последняя
--     строка летописи) перестал быть рекордом в окне [p_from, p_to), и в тот
--     момент рекорд поставил не он сам (свой рекорд улучшил — не новость).
--     Повторение рекорда не «побит»: держат оба.

-- 1. Летопись рекордов клуба отдельной функцией: её читают club_records и
-- my_records_beaten. Тело — прежнее из club_records.
create function nysana_private.club_record_log(p_club uuid)
returns table (
  holder text, category_key text, sex text, total int, at timestamptz, ref jsonb,
  kind text, until timestamptz, current boolean)
language sql stable security definer set search_path = '' as $$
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
  )
  select l.*
  from nysana_private.record_log(array(
    select row(a.user_id::text, a.category_key, a.sex, a.total, a.finished_at,
               jsonb_build_object('comp', a.comp_id, 'comp_kind', a.comp_kind,
                                  'display_name', a.display_name))::nysana_private.record_attempt
    from att a)) l
$$;
revoke execute on function nysana_private.club_record_log(uuid) from public;

create or replace function public.club_records(p_club uuid)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare
  v_result jsonb;
begin
  if auth.uid() is null or not nysana_private.club_has(p_club, auth.uid()) then
    raise exception 'not_authorized' using errcode = '42501';
  end if;
  with rows as (
    select l.*, jsonb_build_object(
             'user_id', l.holder, 'display_name', l.ref ->> 'display_name',
             'total', l.total, 'at', l.at, 'kind', l.kind, 'until', l.until,
             'comp_id', l.ref ->> 'comp', 'comp_kind', l.ref ->> 'comp_kind') as j
    from nysana_private.club_record_log(p_club) l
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

-- 2. Из летописи (holder — текст) — рекорды, которые держал p_holder и побил
-- другой в окне. Момент рекорда страны — дата; полдень UTC (17:00 в
-- Казахстане) держит её в том же дне недели.
create function nysana_private.records_beaten_in(
  p_log jsonb, p_holder text, p_from timestamptz, p_to timestamptz)
returns table (category_key text, sex text, total int, beaten_by int, beaten_at timestamptz)
language sql immutable set search_path = '' as $$
  with l as (
    select x.holder, x.category_key, x.sex, x.total, x.at, x.until
    from jsonb_to_recordset(p_log)
      as x (holder text, category_key text, sex text, total int, at timestamptz,
            until timestamptz)
  ),
  mine as (
    select distinct on (l.category_key, l.sex) l.*
    from l
    where l.holder = p_holder
    order by l.category_key, l.sex, l.total desc, l.at desc
  )
  select m.category_key, m.sex, m.total,
         (select max(y.total) from l y
          where y.category_key = m.category_key and y.sex = m.sex and y.at = m.until),
         m.until
  from mine m
  where m.until >= p_from and m.until < p_to
    and not exists (select 1 from l y
                    where y.category_key = m.category_key and y.sex = m.sex
                      and y.at = m.until and y.holder = p_holder)
$$;
revoke execute on function nysana_private.records_beaten_in(jsonb, text, timestamptz, timestamptz)
  from public;

create function public.my_records_beaten(p_from timestamptz, p_to timestamptz)
returns table (
  scope text, club_id uuid, club_name text, category_key text, category_name jsonb,
  sex text, total int, beaten_by int, max int, beaten_at timestamptz)
language plpgsql stable security definer set search_path = '' as $$
declare
  v_person uuid;
begin
  if auth.uid() is null then
    raise exception 'not_authorized' using errcode = '42501';
  end if;
  if p_from is null or p_to is null or p_to <= p_from or p_to - p_from > interval '35 days' then
    raise exception 'bad_window' using errcode = '22023';
  end if;
  select u.person_id into v_person from public.app_user u where u.id = auth.uid();
  return query
    with country as (
      select 'country'::text as scope, null::uuid as club_id, null::text as club_name, b.*
      from nysana_private.records_beaten_in(
             (select coalesce(jsonb_agg(jsonb_build_object(
                       'holder', l.person_id, 'category_key', l.category_key, 'sex', l.sex,
                       'total', l.total,
                       'at', (l.on_date + time '12:00') at time zone 'UTC',
                       'until', (l.until + time '12:00') at time zone 'UTC')), '[]'::jsonb)
              from nysana_private.country_record_log() l),
             nysana_private.person_root(v_person)::text, p_from, p_to) b
      where v_person is not null
    ),
    club as (
      select 'club'::text, k.id, k.name, b.*
      from public.club_member cm
      join public.club k on k.id = cm.club_id
      cross join lateral nysana_private.records_beaten_in(
             (select coalesce(jsonb_agg(jsonb_build_object(
                       'holder', l.holder, 'category_key', l.category_key, 'sex', l.sex,
                       'total', l.total, 'at', l.at, 'until', l.until)), '[]'::jsonb)
              from nysana_private.club_record_log(k.id) l),
             auth.uid()::text, p_from, p_to) b
      where cm.user_id = auth.uid() and cm.status = 'active'
    ),
    all_rows as (
      select * from country
      union all
      select * from club
    )
    select a.scope, a.club_id, a.club_name, a.category_key, c.name, a.sex, a.total,
           a.beaten_by, (c.ends * c.arrows * c.max_zone)::int, a.beaten_at
    from all_rows a
    join nysana_private.record_category c on c.key = a.category_key
    order by a.scope desc, a.club_name nulls first, c.position, a.sex;
end $$;
revoke execute on function public.my_records_beaten(timestamptz, timestamptz) from public, anon;
grant execute on function public.my_records_beaten(timestamptz, timestamptz) to authenticated;

insert into public.platform_setting (key, value) values ('schema_version', '"4.45"')
  on conflict (key) do update set value = excluded.value;
