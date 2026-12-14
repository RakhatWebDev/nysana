-- nysana:migration expand
-- Ритуал перед выстрелом (вторая волна тренировок, часть 2; спецификация
-- docs/superpowers/specs/2026-12-14-training-wave2-design.md): свои 3–8
-- шагов стрелка и фраза-якорь для сброса между подходами матча. Один
-- ритуал на аккаунт (клиент правит одну строку), но таблица — как у
-- остальных строк дневника: id, «последний выигрывает», пометка удаления.
--
-- Аддитивно: training_push принимает раздел routines, training_pull отдаёт
-- его; клиенты до 20261215 (задача 1 волны 2) пропускают неизвестную
-- таблицу в pull и дотягивают её после обновления.

-- 1. Шаги: массив 1..8 объектов {title: 1..60 символов, seconds: 1..60 или
-- null}. Проверка — функцией (check не умеет подзапросы).
create function nysana_private.training_routine_steps_ok(p jsonb) returns boolean
language sql immutable set search_path = '' as $$
  select jsonb_typeof(p) = 'array'
     and jsonb_array_length(p) between 1 and 8
     and not exists (
       select 1 from jsonb_array_elements(p) s
        where jsonb_typeof(s) <> 'object'
           or jsonb_typeof(s -> 'title') is distinct from 'string'
           or char_length(btrim(s ->> 'title')) not between 1 and 60
           or (s ? 'seconds' and jsonb_typeof(s -> 'seconds') <> 'null'
               and (jsonb_typeof(s -> 'seconds') <> 'number'
                    or (s ->> 'seconds')::numeric <> trunc((s ->> 'seconds')::numeric)
                    or (s ->> 'seconds')::numeric not between 1 and 60)))
$$;
revoke execute on function nysana_private.training_routine_steps_ok(jsonb) from public;

create table public.training_routine (
  id uuid primary key,
  owner_id uuid not null references public.app_user (id) on delete cascade,
  steps jsonb not null check (nysana_private.training_routine_steps_ok(steps)),
  anchor_phrase text check (char_length(anchor_phrase) between 1 and 120),
  client_updated_at timestamptz not null,
  deleted_at timestamptz,
  server_seq bigint not null,
  server_updated_at timestamptz not null default now(),
  unique (id, owner_id)
);
create index training_routine_seq on public.training_routine (owner_id, server_seq);
create trigger training_stamp before insert or update on public.training_routine
  for each row execute function nysana_private.training_stamp();

-- 2. Права — как у остальных таблиц дневника: читает только владелец,
-- пишет только training_push.
alter table public.training_routine enable row level security;
revoke all on public.training_routine from anon, authenticated;
grant select on public.training_routine to authenticated;
create policy training_owner_read on public.training_routine
  for select to authenticated using (owner_id = (select auth.uid()));

-- 3. Отправка: та же функция (20261215000100_training_match.sql, п. 4) с
-- разделом routines после goals.
create or replace function public.training_push(p_changes jsonb) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  v_owner uuid := auth.uid();
  v_total int := 0;
  v_rejected jsonb := '[]';
  v_key text;
  v_row jsonb;
  v_id text;
  v_reason text;
  v_n int;
begin
  if v_owner is null then
    raise exception 'not_authenticated' using errcode = 'P0001';
  end if;
  if not exists (select 1 from public.app_user u where u.id = v_owner) then
    raise exception 'no_app_user' using errcode = 'P0001';
  end if;
  if jsonb_typeof(p_changes) is distinct from 'object' then
    raise exception 'training_bad_changes' using errcode = 'P0001';
  end if;
  foreach v_key in array array['templates', 'sessions', 'blocks', 'ends', 'goals', 'routines'] loop
    if p_changes ? v_key and jsonb_typeof(p_changes -> v_key) <> 'array' then
      raise exception 'training_bad_changes' using errcode = 'P0001';
    end if;
    v_total := v_total + coalesce(jsonb_array_length(p_changes -> v_key), 0);
  end loop;
  if v_total > 500 then
    raise exception 'training_batch_too_large' using errcode = 'P0001';
  end if;

  -- Одна отправка владельца за раз: номера server_seq его строк растут в
  -- порядке фиксации (см. п. 1).
  perform pg_advisory_xact_lock(hashtextextended('nysana.training:' || v_owner::text, 0));

  foreach v_key in array array['templates', 'sessions', 'blocks', 'ends', 'goals', 'routines'] loop
    for v_row in select r from jsonb_array_elements(coalesce(p_changes -> v_key, '[]')) r loop
      v_id := case when v_key = 'goals' then v_row ->> 'month' else v_row ->> 'id' end;
      begin
        if jsonb_typeof(v_row) <> 'object' or v_id is null then
          raise exception 'training_bad_row' using errcode = 'P0001';
        end if;
        case v_key
        when 'templates' then
          insert into public.training_template as t
            (id, owner_id, name, blocks, client_updated_at, deleted_at)
          select r.id, v_owner, r.name, r.blocks, r.client_updated_at, r.deleted_at
            from jsonb_populate_record(null::public.training_template, v_row) r
          on conflict (id) do update set
            name = excluded.name, blocks = excluded.blocks,
            client_updated_at = excluded.client_updated_at, deleted_at = excluded.deleted_at
          where t.owner_id = v_owner;
        when 'sessions' then
          insert into public.training_session as t
            (id, owner_id, started_at, ended_at, place, before_competition, tournament_id,
             competition_label, mood, note, template_id, client_updated_at, deleted_at)
          select r.id, v_owner, r.started_at, r.ended_at, r.place,
                 coalesce(r.before_competition, false), r.tournament_id, r.competition_label,
                 r.mood, r.note, r.template_id, r.client_updated_at, r.deleted_at
            from jsonb_populate_record(null::public.training_session, v_row) r
          on conflict (id) do update set
            started_at = excluded.started_at, ended_at = excluded.ended_at,
            place = excluded.place, before_competition = excluded.before_competition,
            tournament_id = excluded.tournament_id, competition_label = excluded.competition_label,
            mood = excluded.mood, note = excluded.note, template_id = excluded.template_id,
            client_updated_at = excluded.client_updated_at, deleted_at = excluded.deleted_at
          where t.owner_id = v_owner;
        when 'blocks' then
          insert into public.training_block as t
            (id, owner_id, session_id, position, kind, purpose, discipline_key, discipline_label,
             distance_m, scoring, arrows_per_end, planned_ends, arrow_count,
             opponent_kind, opponent_name, opponent_person_id, virtual_scenario,
             virtual_level, start_diff, shootoff_winner, reflection_tags, routine_helped,
             reflection_note, client_updated_at, deleted_at)
          select r.id, v_owner, r.session_id, r.position, r.kind, r.purpose, r.discipline_key,
                 r.discipline_label, r.distance_m, r.scoring, r.arrows_per_end, r.planned_ends,
                 r.arrow_count, r.opponent_kind, r.opponent_name, r.opponent_person_id,
                 r.virtual_scenario, r.virtual_level, coalesce(r.start_diff, 0),
                 r.shootoff_winner, r.reflection_tags, r.routine_helped, r.reflection_note,
                 r.client_updated_at, r.deleted_at
            from jsonb_populate_record(null::public.training_block, v_row) r
          on conflict (id) do update set
            session_id = excluded.session_id, position = excluded.position,
            kind = excluded.kind, purpose = excluded.purpose,
            discipline_key = excluded.discipline_key, discipline_label = excluded.discipline_label,
            distance_m = excluded.distance_m, scoring = excluded.scoring,
            arrows_per_end = excluded.arrows_per_end, planned_ends = excluded.planned_ends,
            arrow_count = excluded.arrow_count,
            opponent_kind = excluded.opponent_kind, opponent_name = excluded.opponent_name,
            opponent_person_id = excluded.opponent_person_id,
            virtual_scenario = excluded.virtual_scenario, virtual_level = excluded.virtual_level,
            start_diff = excluded.start_diff, shootoff_winner = excluded.shootoff_winner,
            reflection_tags = excluded.reflection_tags, routine_helped = excluded.routine_helped,
            reflection_note = excluded.reflection_note,
            client_updated_at = excluded.client_updated_at, deleted_at = excluded.deleted_at
          where t.owner_id = v_owner;
        when 'ends' then
          insert into public.training_end as t
            (id, owner_id, block_id, position, arrows, hits, scores, stance,
             opponent_hits, opponent_scores, client_updated_at, deleted_at)
          select r.id, v_owner, r.block_id, r.position, r.arrows, r.hits, r.scores, r.stance,
                 r.opponent_hits, r.opponent_scores, r.client_updated_at, r.deleted_at
            from jsonb_populate_record(null::public.training_end, v_row) r
          on conflict (id) do update set
            block_id = excluded.block_id, position = excluded.position, arrows = excluded.arrows,
            hits = excluded.hits, scores = excluded.scores, stance = excluded.stance,
            opponent_hits = excluded.opponent_hits, opponent_scores = excluded.opponent_scores,
            client_updated_at = excluded.client_updated_at, deleted_at = excluded.deleted_at
          where t.owner_id = v_owner;
        when 'goals' then
          insert into public.training_month_goal as t
            (owner_id, month, arrows, client_updated_at, deleted_at)
          select v_owner, r.month, r.arrows, r.client_updated_at, r.deleted_at
            from jsonb_populate_record(null::public.training_month_goal, v_row) r
          on conflict (owner_id, month) do update set
            arrows = excluded.arrows,
            client_updated_at = excluded.client_updated_at,
            deleted_at = excluded.deleted_at;
        else
          insert into public.training_routine as t
            (id, owner_id, steps, anchor_phrase, client_updated_at, deleted_at)
          select r.id, v_owner, r.steps, r.anchor_phrase, r.client_updated_at, r.deleted_at
            from jsonb_populate_record(null::public.training_routine, v_row) r
          on conflict (id) do update set
            steps = excluded.steps, anchor_phrase = excluded.anchor_phrase,
            client_updated_at = excluded.client_updated_at, deleted_at = excluded.deleted_at
          where t.owner_id = v_owner;
        end case;
        -- Строка с этим id есть, но чужая: on conflict … where её не тронул.
        if v_key <> 'goals' then
          execute format('select count(*) from public.%I where id = $1 and owner_id <> $2',
                         case v_key when 'templates' then 'training_template'
                                    when 'sessions' then 'training_session'
                                    when 'blocks' then 'training_block'
                                    when 'routines' then 'training_routine'
                                    else 'training_end' end)
            into v_n using v_id::uuid, v_owner;
          if v_n > 0 then
            raise exception 'training_foreign_id' using errcode = 'P0001';
          end if;
        end if;
      exception when others then
        v_reason := case
          when sqlstate = 'P0001' then sqlerrm
          when sqlstate = '23503' then 'training_parent_missing'
          when sqlstate in ('23514', '23502', '22P02', '22003', '22007', '22008', '2202E', '22023')
            then 'training_invalid'
          else 'training_error_' || sqlstate
        end;
        v_rejected := v_rejected || jsonb_build_object(
          'table', v_key, 'id', v_id, 'reason', v_reason);
      end;
    end loop;
  end loop;

  return jsonb_build_object('server_now', now(), 'rejected', v_rejected);
end $$;
revoke execute on function public.training_push(jsonb) from public, anon;
grant execute on function public.training_push(jsonb) to authenticated;

-- 4. Получение: та же функция (20261211001000_training.sql, п. 7) с
-- разделом routines.
create or replace function public.training_pull(p_after bigint default 0, p_limit int default 500)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare
  v_owner uuid := auth.uid();
  v_rows jsonb;
  v_count int;
  v_cursor bigint;
begin
  if v_owner is null then
    raise exception 'not_authenticated' using errcode = 'P0001';
  end if;
  if p_limit is null or p_limit < 1 or p_limit > 1000 then
    raise exception 'training_bad_limit' using errcode = 'P0001';
  end if;
  with changes as (
    select 'templates' as tbl, t.server_seq as seq, to_jsonb(t) - 'owner_id' as row
      from public.training_template t
     where t.owner_id = v_owner and t.server_seq > coalesce(p_after, 0)
    union all
    select 'sessions', t.server_seq, to_jsonb(t) - 'owner_id'
      from public.training_session t
     where t.owner_id = v_owner and t.server_seq > coalesce(p_after, 0)
    union all
    select 'blocks', t.server_seq, to_jsonb(t) - 'owner_id'
      from public.training_block t
     where t.owner_id = v_owner and t.server_seq > coalesce(p_after, 0)
    union all
    select 'ends', t.server_seq, to_jsonb(t) - 'owner_id'
      from public.training_end t
     where t.owner_id = v_owner and t.server_seq > coalesce(p_after, 0)
    union all
    select 'goals', t.server_seq, to_jsonb(t) - 'owner_id'
      from public.training_month_goal t
     where t.owner_id = v_owner and t.server_seq > coalesce(p_after, 0)
    union all
    select 'routines', t.server_seq, to_jsonb(t) - 'owner_id'
      from public.training_routine t
     where t.owner_id = v_owner and t.server_seq > coalesce(p_after, 0)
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
    'server_now', now(),
    'cursor', coalesce(v_cursor, coalesce(p_after, 0)),
    'more', v_count > p_limit,
    'rows', v_rows);
end $$;
revoke execute on function public.training_pull(bigint, int) from public, anon;
grant execute on function public.training_pull(bigint, int) to authenticated;

-- 5. Версия схемы: аддитивное изменение.
insert into public.platform_setting (key, value) values ('schema_version', '"4.11"')
  on conflict (key) do update set value = excluded.value;
