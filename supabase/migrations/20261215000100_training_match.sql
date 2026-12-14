-- nysana:migration expand
-- Матч один на один (вторая волна тренировок, часть 1; спецификация
-- docs/superpowers/specs/2026-12-14-training-wave2-design.md): блок
-- kind = 'match' ведёт себя как 'ends' (подходы с результатом) и хранит
-- соперника, ситуацию виртуального соперника, итог перестрелки и разбор
-- матча; подход матча — ещё и результат соперника.
--
-- Аддитивно: старые клиенты блок 'match' читают как блок с подходами
-- (BlockKind.fromWire), новые колонки не шлют (jsonb_populate_record даёт
-- null), training_pull отдаёт строки целиком.

-- 1. Блок.
alter table public.training_block drop constraint training_block_kind_check;
alter table public.training_block
  add constraint training_block_kind_check check (kind in ('count', 'ends', 'match')),
  add column opponent_kind text check (opponent_kind in ('person', 'virtual')),
  add column opponent_name text check (char_length(opponent_name) between 1 and 100),
  add column opponent_person_id text check (opponent_person_id ~ '^KZ-[0-9]{4,}$'),
  add column virtual_scenario text
    check (virtual_scenario in ('catch_up', 'pressure', 'hold', 'even')),
  add column virtual_level numeric(4, 3) check (virtual_level between 0 and 1),
  -- Стартовая разница очков (виртуальный «догоняю» −3, «удержи» +2).
  add column start_diff smallint not null default 0 check (start_diff between -20 and 20),
  -- Ничья после всех подходов: одна стрела, ближняя к центру.
  add column shootoff_winner text check (shootoff_winner in ('me', 'opponent')),
  add column reflection_tags text[] check (
    array_ndims(reflection_tags) = 1
    and reflection_tags operator(pg_catalog.<@)
        '{trailing,pressure,led_relaxed,target_panic,steady}'::text[]),
  add column routine_helped text check (routine_helped in ('yes', 'no', 'skipped')),
  add column reflection_note text check (char_length(reflection_note) <= 500),
  -- Соперник и всё матчевое — только у матча; у матча вид соперника
  -- обязателен, ситуация и уровень — только у виртуального.
  add constraint training_block_match_check check (
    case kind
      when 'match' then opponent_kind is not null
        and (opponent_kind = 'virtual'
             or (virtual_scenario is null and virtual_level is null))
      else opponent_kind is null and opponent_name is null
        and opponent_person_id is null and virtual_scenario is null
        and virtual_level is null and start_diff = 0 and shootoff_winner is null
        and reflection_tags is null and routine_helped is null
        and reflection_note is null
    end);

-- 2. Подход: результат соперника в той же форме, что свой.
alter table public.training_end
  add column opponent_hits smallint,
  add column opponent_scores smallint[],
  add constraint training_end_opponent_hits_check
    check (opponent_hits between 0 and arrows),
  add constraint training_end_opponent_scores_check check (
    array_ndims(opponent_scores) = 1
    and cardinality(opponent_scores) = arrows
    and opponent_scores operator(pg_catalog.<@) '{0,1,2,3,4,5,6,7,8,9,10}'::smallint[]),
  add constraint training_end_opponent_one_check
    check (opponent_hits is null or opponent_scores is null);

-- 3. Подход — у блока с подходами или у матча; у матча — с результатом
-- соперника в форме счёта блока, у остальных — без него.
create or replace function nysana_private.training_end_guard() returns trigger
language plpgsql security definer set search_path = '' as $$
declare
  v_kind text;
  v_scoring text;
begin
  select b.kind, b.scoring into v_kind, v_scoring
    from public.training_block b
   where b.id = new.block_id and b.owner_id = new.owner_id;
  if not found then
    return new; -- нет родителя — ответит внешний ключ
  end if;
  if v_kind not in ('ends', 'match') then
    raise exception 'training_end_on_count_block' using errcode = 'P0001';
  end if;
  if (v_scoring = 'hits') <> (new.hits is not null) then
    raise exception 'training_end_scoring_mismatch' using errcode = 'P0001';
  end if;
  if v_kind = 'match' then
    if (v_scoring = 'hits') <> (new.opponent_hits is not null)
       or (v_scoring = 'zones') <> (new.opponent_scores is not null) then
      raise exception 'training_invalid' using errcode = 'P0001';
    end if;
  elsif new.opponent_hits is not null or new.opponent_scores is not null then
    raise exception 'training_invalid' using errcode = 'P0001';
  end if;
  return new;
end $$;
revoke execute on function nysana_private.training_end_guard() from public;

-- 4. Отправка: та же функция (20261214000100_training_end_stance.sql, п. 2),
-- у блока и подхода — колонки матча.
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
  foreach v_key in array array['templates', 'sessions', 'blocks', 'ends', 'goals'] loop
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

  foreach v_key in array array['templates', 'sessions', 'blocks', 'ends', 'goals'] loop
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
        else
          insert into public.training_month_goal as t
            (owner_id, month, arrows, client_updated_at, deleted_at)
          select v_owner, r.month, r.arrows, r.client_updated_at, r.deleted_at
            from jsonb_populate_record(null::public.training_month_goal, v_row) r
          on conflict (owner_id, month) do update set
            arrows = excluded.arrows,
            client_updated_at = excluded.client_updated_at,
            deleted_at = excluded.deleted_at;
        end case;
        -- Строка с этим id есть, но чужая: on conflict … where её не тронул.
        if v_key <> 'goals' then
          execute format('select count(*) from public.%I where id = $1 and owner_id <> $2',
                         case v_key when 'templates' then 'training_template'
                                    when 'sessions' then 'training_session'
                                    when 'blocks' then 'training_block'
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


-- 5. Версия схемы: аддитивное изменение.
insert into public.platform_setting (key, value) values ('schema_version', '"4.10"')
  on conflict (key) do update set value = excluded.value;
