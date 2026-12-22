-- nysana:migration expand
-- Рекорды: результаты турнира, снятые не со стандартной дистанции категории.
--
-- В протоколе турнира дистанции нет, поэтому record_category_of её не
-- проверяет. Такие результаты перечислены здесь: в рекорды и в личные
-- официальные лучшие они не идут, в таблице турнира остаются.
--
-- ALTYN ORDA (Атырау, 2026): по регламенту женщины стреляли Путу с 60 м, а
-- категория рекорда — 70 м (с 2027 года одна дистанция для всех). Решение
-- Rakhat 2026-12-22: женский рекорд Путы начинается с турниров 2027 года.

create table nysana_private.record_exclusion (
  tournament_id uuid not null references public.tournament (id) on delete cascade,
  category_key text not null references nysana_private.record_category (key),
  sex text not null check (sex in ('m', 'f')),
  reason text not null check (reason <> ''),
  primary key (tournament_id, category_key, sex)
);
revoke all on nysana_private.record_exclusion from public, anon, authenticated;

insert into nysana_private.record_exclusion (tournament_id, category_key, sex, reason)
select t.id, 'puta', 'f', 'Женщины стреляли с 60 м, категория рекорда — 70 м'
from public.tournament t
where t.slug = 'altyn-orda-atyrau-2026';

-- Тело из 20270101000100_records.sql плюс исключения.
create or replace function nysana_private.official_results()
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
    and not exists (
      select 1 from nysana_private.record_exclusion x
      where x.tournament_id = t.id and x.category_key = rc.key and x.sex = cat.sex)
$$;
revoke execute on function nysana_private.official_results() from public;

insert into public.platform_setting (key, value) values ('schema_version', '"4.48"')
  on conflict (key) do update set value = excluded.value;
