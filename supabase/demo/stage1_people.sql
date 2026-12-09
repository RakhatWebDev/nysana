-- Тестовые люди для показа этапа 1 (план этапа 1, задача 9).
--
-- Запуск (локально или на облачной базе показа, НЕ на рабочей):
--   psql "$DB_URL" -v operator_email=you@example.kz -f supabase/demo/stage1_people.sql
--
-- operator_email — учётка, которая уже хотя бы раз вошла в приложение или
-- админку (есть строка в auth.users). Скрипт:
--   * делает её оператором платформы (админка пускает только оператора);
--   * от её имени, через обычный create_managed_person, создаёт двух
--     подопечных: пожилого спортсмена и ребёнка (с отметкой согласия
--     представителя) — они видны в «Мои подопечные» этой учётки;
--   * включает публичную страницу пожилому спортсмену (/p/KZ-…);
--   * создаёт запись без владельца, которую спортсмен на показе находит
--     через «Найдём вас в реестре» → «Это я» (заявка оператору);
--   * создаёт пару дублей для слияния в админке.
-- Имена вымышленные. Повторный запуск ничего не дублирует: человек с тем же
-- латинским именем и датой рождения пропускается.

\set ON_ERROR_STOP on
begin;

create temp table demo_arg on commit drop as
select u.id as uid from auth.users u where lower(u.email) = lower(:'operator_email');

do $$
begin
  if not exists (select 1 from demo_arg) then
    raise exception 'Учётки с этой почтой нет в auth.users: сначала войдите ею в приложение или админку';
  end if;
end $$;

-- 1. Оператор платформы.
insert into public.app_user (id) select uid from demo_arg on conflict (id) do nothing;
insert into public.platform_staff (user_id, role)
select uid, 'operator' from demo_arg
where not exists (select 1 from public.platform_staff s, demo_arg a
                  where s.user_id = a.uid and s.role = 'operator');

-- Вспомогательное: есть ли уже человек с таким латинским именем и датой.
create function pg_temp.demo_exists(p_latin text, p_birth date) returns boolean
language sql as $$
  select exists (select 1 from public.person p
                 where p.latin_name = p_latin and p.birth_date = p_birth
                   and p.merged_into is null and p.anonymized_at is null)
$$;

-- 2. Записи без владельца: цель «Это я» и пара дублей. Создаются напрямую
-- (так их создаёт импорт протоколов), без управляющего.
do $$
declare
  r record;
begin
  for r in
    select * from (values
      ('{"kk":{"family_name":"Жұмабаев","given_name":"Ерлан"},"ru":{"family_name":"Жумабаев","given_name":"Ерлан"},"latin":{"family_name":"Zhumabayev","given_name":"Yerlan"}}'::jsonb,
       date '1990-04-12', 'm'),
      ('{"kk":{"family_name":"Оспанов","given_name":"Дәулет"},"ru":{"family_name":"Оспанов","given_name":"Даулет"},"latin":{"family_name":"Ospanov","given_name":"Daulet"}}'::jsonb,
       date '1985-08-03', 'm'),
      -- дубль: та же дата, другое написание латиницей и только русская форма
      ('{"ru":{"family_name":"Оспанов","given_name":"Даулет"},"latin":{"family_name":"Ospanov","given_name":"Dauletjan"}}'::jsonb,
       date '1985-08-03', 'm')
    ) v(names, birth, sex)
  loop
    if not pg_temp.demo_exists(
         (r.names #>> '{latin,family_name}') || ' ' || (r.names #>> '{latin,given_name}'), r.birth) then
      perform nysana_private.create_person(
        nysana_private.names_forms(r.names), r.birth, r.sex, 'KZ', false);
    end if;
  end loop;
end $$;

-- 3. Подопечные оператора — через то же API, что вызывает приложение.
-- Функции security definer и берут вызывающего из auth.uid(), то есть из
-- request.jwt.claims; смена роли не нужна.
select set_config('request.jwt.claims',
  json_build_object('sub', uid, 'role', 'authenticated')::text, true)
from demo_arg;

do $$
declare
  v jsonb;
begin
  if not pg_temp.demo_exists('Seitov Bakyt', date '1952-11-20') then
    v := public.create_managed_person(
      '{"kk":{"family_name":"Сейітов","given_name":"Бақыт"},"ru":{"family_name":"Сеитов","given_name":"Бакыт"},"latin":{"family_name":"Seitov","given_name":"Bakyt"}}'::jsonb,
      date '1952-11-20', 'm', 'KZ', 'coach', false, false, true);
    perform public.set_publication_consent((v ->> 'person_id')::uuid, true);
  end if;
  if not pg_temp.demo_exists('Nurlanqyzy Aiym', date '2014-05-07') then
    perform public.create_managed_person(
      '{"kk":{"family_name":"Нұрланқызы","given_name":"Айым"},"ru":{"family_name":"Нурланкызы","given_name":"Айым"},"latin":{"family_name":"Nurlanqyzy","given_name":"Aiym"}}'::jsonb,
      date '2014-05-07', 'f', 'KZ', 'parent', true, true, true);
  end if;
end $$;

-- Итог: кто есть для показа.
select public.nysana_no_text(p.nysana_no) as "номер", p.latin_name as "имя",
       p.birth_date as "рождение",
       case when p.is_minor_profile then 'ребёнок'
            when exists (select 1 from public.person_manager m
                         where m.person_id = p.id and m.ended_at is null) then 'подопечный'
            else 'без владельца' end as "кто",
       p.consent_status as "публичность"
from public.person p
where p.latin_name in ('Zhumabayev Yerlan', 'Ospanov Daulet', 'Ospanov Dauletjan',
                       'Seitov Bakyt', 'Nurlanqyzy Aiym')
  and p.merged_into is null
order by p.nysana_no;

commit;
