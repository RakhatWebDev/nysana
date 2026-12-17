-- nysana:migration expand
-- Тренер (T21): ученик открывает тренерам клуба свои тренировки, тренер
-- видит прогресс ученика и даёт ему задания.
-- Спецификация: docs/superpowers/specs/2026-12-17-gear-club-events-coach-design.md, часть C.
--
-- Доступ: ученик сам включает «Показывать тренеру» в клубе (видят все
-- активные тренеры клуба); заметки — только со второй галочкой «и мои
-- заметки». Ушёл из клуба, сняли роль тренера, выключил — доступа нет
-- сразу: всё проверяется при каждом вызове. Таблицы только через функции.

-- 1. Кто кому открыт.
create table public.coach_share (
  club_id uuid not null,
  user_id uuid not null,
  with_notes boolean not null default false,
  updated_at timestamptz not null default now(),
  primary key (club_id, user_id),
  foreign key (club_id, user_id) references public.club_member (club_id, user_id)
    on delete cascade
);
alter table public.coach_share enable row level security;

-- 2. Задания тренера. id задаёт телефон тренера (повтор без дублей).
create table public.coach_task (
  id uuid primary key,
  club_id uuid not null references public.club (id) on delete cascade,
  coach_id uuid not null references public.app_user (id) on delete cascade,
  student_id uuid not null references public.app_user (id) on delete cascade,
  kind text not null check (kind in ('volume', 'result', 'drill', 'free')),
  title text check (char_length(btrim(title)) between 1 and 120),
  -- volume: сколько стрел; result: не меньше скольких стрел в счёт.
  arrows int check (arrows between 1 and 100000),
  -- result: процент попаданий на мишени target_key.
  percent int check (percent between 1 and 100),
  target_key text check (target_key ~ '^[a-z0-9_]{1,40}$'),
  -- drill: упражнение каталога и сколько раз.
  drill_id text check (drill_id ~ '^[a-z0-9_]{1,64}$'),
  times int check (times between 1 and 100),
  comment text check (char_length(comment) <= 500),
  starts_on date not null,
  due_on date not null,
  -- «Сделал» ставит ученик (для свободного задания — единственный счёт).
  done_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  deleted_at timestamptz,
  check (due_on >= starts_on and due_on <= starts_on + 366),
  check (coach_id <> student_id),
  check (case kind
    when 'volume' then arrows is not null
    when 'result' then arrows is not null and percent is not null and target_key is not null
    when 'drill' then drill_id is not null and times is not null
    else title is not null end)
);
create index coach_task_student on public.coach_task (student_id, due_on desc);
create index coach_task_club_student on public.coach_task (club_id, student_id, due_on desc);
alter table public.coach_task enable row level security;

-- 3. Проверки.
create function nysana_private.coach_shared(p_club uuid, p_student uuid)
returns boolean language sql stable security definer set search_path = '' as $$
  select nysana_private.club_has(p_club, p_student)
     and exists (select 1 from public.coach_share s
                  where s.club_id = p_club and s.user_id = p_student)
$$;
revoke execute on function nysana_private.coach_shared(uuid, uuid) from public;

-- Тренер клуба смотрит открытого ученика (не себя).
create function nysana_private.coach_check(p_club uuid, p_student uuid)
returns uuid language plpgsql stable security definer set search_path = '' as $$
declare
  v_me uuid := nysana_private.club_me();
begin
  if not nysana_private.club_has(p_club, v_me, 'coach') then
    raise exception 'club_not_coach' using errcode = 'P0001';
  end if;
  if p_student = v_me or not nysana_private.coach_shared(p_club, p_student) then
    raise exception 'coach_not_shared' using errcode = 'P0001';
  end if;
  return v_me;
end $$;
revoke execute on function nysana_private.coach_check(uuid, uuid) from public;

-- 4. Ученик: включить / выключить.
create function public.coach_share_set(p_club uuid, p_share boolean, p_notes boolean)
returns void language plpgsql security definer set search_path = '' as $$
declare
  v_me uuid := nysana_private.club_me();
begin
  if not nysana_private.club_has(p_club, v_me) then
    raise exception 'club_not_found' using errcode = 'P0001';
  end if;
  if coalesce(p_share, false) then
    insert into public.coach_share (club_id, user_id, with_notes)
    values (p_club, v_me, coalesce(p_notes, false))
    on conflict (club_id, user_id) do update
      set with_notes = excluded.with_notes, updated_at = now();
  else
    delete from public.coach_share s where s.club_id = p_club and s.user_id = v_me;
  end if;
end $$;

create function public.my_coach_shares()
returns table (club_id uuid, with_notes boolean)
language sql stable security definer set search_path = '' as $$
  select s.club_id, s.with_notes
    from public.coach_share s
   where s.user_id = nysana_private.club_me()
     and nysana_private.club_has(s.club_id, s.user_id)
$$;

-- 5. Тренер: «Мои ученики» клуба.
create function public.coach_students(p_club uuid)
returns table (user_id uuid, nysana_no text, display_name text, with_notes boolean)
language plpgsql stable security definer set search_path = '' as $$
declare
  v_me uuid := nysana_private.club_me();
  v_locale text;
begin
  if not nysana_private.club_has(p_club, v_me, 'coach') then
    raise exception 'club_not_coach' using errcode = 'P0001';
  end if;
  select u.locale into v_locale from public.app_user u where u.id = v_me;
  return query
    select s.user_id,
           public.nysana_no_text(p.nysana_no),
           case when nysana_private.name_hidden(p.id) then null
                else public.person_display_name(p.id, v_locale) end,
           s.with_notes
      from public.coach_share s
      join public.club_member m on m.club_id = s.club_id and m.user_id = s.user_id
      join public.app_user u on u.id = s.user_id
      join public.person p on p.id = u.person_id
     where s.club_id = p_club and m.status = 'active' and s.user_id <> v_me
     order by public.person_display_name(p.id, v_locale);
end $$;

-- 6. Тренер: тренировки ученика (только чтение), тем же форматом, что
-- training_pull: тренировки, блоки, серии, отметки упражнений. Без
-- «и мои заметки» — без заметок и разбора матча; фото — никогда.
create function public.coach_student_pull(
  p_club uuid, p_student uuid, p_after bigint default 0, p_limit int default 500)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare
  v_notes boolean;
  v_rows jsonb;
  v_count int;
  v_cursor bigint;
begin
  perform nysana_private.coach_check(p_club, p_student);
  if p_limit is null or p_limit < 1 or p_limit > 1000 then
    raise exception 'training_bad_limit' using errcode = 'P0001';
  end if;
  select s.with_notes into v_notes from public.coach_share s
   where s.club_id = p_club and s.user_id = p_student;
  with changes as (
    select 'sessions' as tbl, t.server_seq as seq,
           case when v_notes then to_jsonb(t) - 'owner_id'
                else to_jsonb(t) - 'owner_id' - 'note' end as row
      from public.training_session t
     where t.owner_id = p_student and t.server_seq > coalesce(p_after, 0)
    union all
    select 'blocks', t.server_seq,
           case when v_notes then to_jsonb(t) - 'owner_id'
                else to_jsonb(t) - 'owner_id' - 'reflection_note' - 'reflection_tags' end
      from public.training_block t
     where t.owner_id = p_student and t.server_seq > coalesce(p_after, 0)
    union all
    select 'ends', t.server_seq, to_jsonb(t) - 'owner_id' - 'photo'
      from public.training_end t
     where t.owner_id = p_student and t.server_seq > coalesce(p_after, 0)
    union all
    select 'drill_log', t.server_seq, to_jsonb(t) - 'owner_id'
      from public.training_drill_log t
     where t.owner_id = p_student and t.server_seq > coalesce(p_after, 0)
  ), page as (
    select * from changes order by seq limit p_limit + 1
  ), numbered as (
    select page.*, row_number() over (order by seq) as n from page
  )
  select coalesce(jsonb_agg(jsonb_build_object('table', tbl, 'row', row) order by seq)
                    filter (where n <= p_limit), '[]'),
         count(*)::int,
         max(seq) filter (where n <= p_limit)
    into v_rows, v_count, v_cursor
    from numbered;
  return jsonb_build_object(
    'rows', v_rows,
    'cursor', coalesce(v_cursor, coalesce(p_after, 0)),
    'more', v_count > p_limit);
end $$;

-- 7. Задания.
create function nysana_private.coach_task_json(t public.coach_task, p_locale text)
returns jsonb language sql stable security definer set search_path = '' as $$
  select (to_jsonb(t) - 'coach_id' - 'student_id' - 'deleted_at')
    || jsonb_build_object(
         'coach_id', t.coach_id,
         'student_id', t.student_id,
         'coach_name', (select case when nysana_private.name_hidden(p.id) then null
                                    else public.person_display_name(p.id, p_locale) end
                          from public.app_user u join public.person p on p.id = u.person_id
                         where u.id = t.coach_id),
         'club_name', (select c.name from public.club c where c.id = t.club_id))
$$;
revoke execute on function nysana_private.coach_task_json(public.coach_task, text) from public;

-- Тренер сохраняет задание (новое или своё). Отвечает id.
create function public.coach_task_save(p_task jsonb)
returns uuid language plpgsql security definer set search_path = '' as $$
declare
  v_id uuid := (p_task->>'id')::uuid;
  v_club uuid := (p_task->>'club_id')::uuid;
  v_student uuid := (p_task->>'student_id')::uuid;
  v_me uuid;
begin
  v_me := nysana_private.coach_check(v_club, v_student);
  if exists (select 1 from public.coach_task t
              where t.id = v_id
                and (t.coach_id <> v_me or t.club_id <> v_club
                     or t.student_id <> v_student or t.deleted_at is not null)) then
    raise exception 'coach_task_foreign' using errcode = 'P0001';
  end if;
  begin
    insert into public.coach_task (id, club_id, coach_id, student_id, kind, title,
                                   arrows, percent, target_key, drill_id, times,
                                   comment, starts_on, due_on)
    values (v_id, v_club, v_me, v_student, p_task->>'kind',
            nullif(btrim(p_task->>'title'), ''),
            (p_task->>'arrows')::int, (p_task->>'percent')::int,
            p_task->>'target_key', p_task->>'drill_id', (p_task->>'times')::int,
            nullif(btrim(p_task->>'comment'), ''),
            (p_task->>'starts_on')::date, (p_task->>'due_on')::date)
    on conflict (id) do update
      set kind = excluded.kind, title = excluded.title, arrows = excluded.arrows,
          percent = excluded.percent, target_key = excluded.target_key,
          drill_id = excluded.drill_id, times = excluded.times,
          comment = excluded.comment, starts_on = excluded.starts_on,
          due_on = excluded.due_on, updated_at = now();
  exception when check_violation or not_null_violation
                 or invalid_text_representation or invalid_datetime_format
                 or datetime_field_overflow or numeric_value_out_of_range then
    raise exception 'coach_task_invalid' using errcode = 'P0001';
  end;
  return v_id;
end $$;

-- Тренер удаляет своё задание.
create function public.coach_task_delete(p_id uuid)
returns void language plpgsql security definer set search_path = '' as $$
declare
  v_me uuid := nysana_private.club_me();
begin
  update public.coach_task t set deleted_at = now(), updated_at = now()
   where t.id = p_id and t.coach_id = v_me and t.deleted_at is null;
  if not found then
    raise exception 'coach_task_not_found' using errcode = 'P0001';
  end if;
end $$;

-- Тренер: задания ученика от всех тренеров клуба, новые первыми.
create function public.coach_tasks(p_club uuid, p_student uuid)
returns setof jsonb language plpgsql stable security definer set search_path = '' as $$
declare
  v_me uuid;
  v_locale text;
begin
  v_me := nysana_private.coach_check(p_club, p_student);
  select u.locale into v_locale from public.app_user u where u.id = v_me;
  return query
    select nysana_private.coach_task_json(t, v_locale)
      from public.coach_task t
     where t.club_id = p_club and t.student_id = p_student and t.deleted_at is null
     order by t.due_on desc, t.created_at desc;
end $$;

-- Ученик: свои задания из клубов, где он состоит.
create function public.my_coach_tasks()
returns setof jsonb language plpgsql stable security definer set search_path = '' as $$
declare
  v_me uuid := nysana_private.club_me();
  v_locale text;
begin
  select u.locale into v_locale from public.app_user u where u.id = v_me;
  return query
    select nysana_private.coach_task_json(t, v_locale)
      from public.coach_task t
     where t.student_id = v_me and t.deleted_at is null
       and nysana_private.club_has(t.club_id, v_me)
     order by t.due_on desc, t.created_at desc;
end $$;

-- Ученик отмечает «Сделал» / снимает отметку.
create function public.coach_task_done(p_id uuid, p_done boolean)
returns void language plpgsql security definer set search_path = '' as $$
declare
  v_me uuid := nysana_private.club_me();
begin
  update public.coach_task t
     set done_at = case when coalesce(p_done, false) then coalesce(t.done_at, now()) end,
         updated_at = now()
   where t.id = p_id and t.student_id = v_me and t.deleted_at is null;
  if not found then
    raise exception 'coach_task_not_found' using errcode = 'P0001';
  end if;
end $$;

-- 8. Ушёл из клуба — доступ закрыт и после возвращения не открывается
-- сам; обезличивание удаляет доступ и задания человека.
create function nysana_private.coach_share_on_leave() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  delete from public.coach_share s where s.club_id = new.club_id and s.user_id = new.user_id;
  return null;
end $$;
revoke execute on function nysana_private.coach_share_on_leave() from public;
create trigger coach_share_on_leave after update of status on public.club_member
  for each row when (new.status <> 'active')
  execute function nysana_private.coach_share_on_leave();

create function nysana_private.coach_purge() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  delete from public.coach_share s where s.user_id = new.id;
  delete from public.coach_task t where t.student_id = new.id or t.coach_id = new.id;
  return null;
end $$;
revoke execute on function nysana_private.coach_purge() from public;
create trigger coach_purge after update of deleted_at on auth.users
  for each row when (old.deleted_at is null and new.deleted_at is not null)
  execute function nysana_private.coach_purge();

do $$
declare
  f text;
begin
  foreach f in array array[
    'coach_share_set(uuid, boolean, boolean)', 'my_coach_shares()',
    'coach_students(uuid)', 'coach_student_pull(uuid, uuid, bigint, int)',
    'coach_task_save(jsonb)', 'coach_task_delete(uuid)',
    'coach_tasks(uuid, uuid)', 'my_coach_tasks()', 'coach_task_done(uuid, boolean)']
  loop
    execute format('revoke execute on function public.%s from public, anon', f);
    execute format('grant execute on function public.%s to authenticated', f);
  end loop;
end $$;

-- 9. Версия схемы: аддитивное изменение.
insert into public.platform_setting (key, value) values ('schema_version', '"4.33"')
  on conflict (key) do update set value = excluded.value;
