-- nysana:migration expand
-- Отметки стрел на мишени (задача T20 карты системы, часть 1; одобрено
-- Rakhat 2026-12-14). У подхода по желанию — где легла каждая стрела на
-- рисунке мишени. Счёт подхода отметки не меняют.
--
-- marks — jsonb-массив не длиннее arrows: элемент [x, y] — точка в тысячных
-- долях половины рисунка мишени от её центра (x вправо, y вверх; рисунок —
-- от −1000 до 1000, за краем до ±1500), null — «мимо» без места. Пусто
-- (null) — подход без отметок.
--
-- Аддитивно: старые клиенты колонку не шлют (jsonb_populate_record даёт
-- null) и при правке подхода отправляют строку целиком — со всеми ключами,
-- которые получили, так что чужие отметки не теряются.

-- 1. Проверка формы.
create function nysana_private.training_marks_ok(p_marks jsonb, p_arrows int)
returns boolean language sql immutable set search_path = '' as $$
  select p_marks is null or (
    jsonb_typeof(p_marks) = 'array'
    and jsonb_array_length(p_marks) <= p_arrows
    and not exists (
      select 1 from jsonb_array_elements(p_marks) m
      where not (
        jsonb_typeof(m) = 'null'
        or (jsonb_typeof(m) = 'array' and jsonb_array_length(m) = 2
            and jsonb_typeof(m -> 0) = 'number' and jsonb_typeof(m -> 1) = 'number'
            and (m ->> 0)::numeric = trunc((m ->> 0)::numeric)
            and (m ->> 1)::numeric = trunc((m ->> 1)::numeric)
            and abs((m ->> 0)::numeric) <= 1500 and abs((m ->> 1)::numeric) <= 1500))))
$$;
revoke execute on function nysana_private.training_marks_ok(jsonb, int) from public;

-- 2. Колонка.
alter table public.training_end
  add column marks jsonb check (nysana_private.training_marks_ok(marks, arrows));

-- 3. Отправка: та же функция (20261221000100_training_comp_publish.sql, п. 4),
-- у подхода — ещё marks.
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
  v_club uuid;
  v_comps uuid[] := '{}';
  v_comp uuid;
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
  foreach v_key in array array['templates', 'sessions', 'blocks', 'ends', 'goals', 'routines', 'drill_log',
                             'comps', 'comp_entries', 'comp_ends', 'comp_matches'] loop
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

  foreach v_key in array array['templates', 'sessions', 'blocks', 'ends', 'goals', 'routines', 'drill_log',
                             'comps', 'comp_entries', 'comp_ends', 'comp_matches'] loop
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
          if exists (select 1 from public.training_session s
                      where s.id = v_id::uuid and s.owner_id = v_owner
                        and s.origin_comp_id is not null) then
            -- Копия клубного соревнования: участник меняет только
            -- «не учитывать в статистике».
            if v_row ->> 'deleted_at' is not null then
              raise exception 'training_read_only' using errcode = 'P0001';
            end if;
            update public.training_session t
               set stats_hidden = coalesce((v_row ->> 'stats_hidden')::boolean, false),
                   client_updated_at = (v_row ->> 'client_updated_at')::timestamptz
             where t.id = v_id::uuid and t.owner_id = v_owner;
          else
          insert into public.training_session as t
            (id, owner_id, started_at, ended_at, place, before_competition, tournament_id,
             competition_label, mood, mood_before, mood_after, note, template_id,
             stats_hidden, client_updated_at, deleted_at)
          select r.id, v_owner, r.started_at, r.ended_at, r.place,
                 coalesce(r.before_competition, false), r.tournament_id, r.competition_label,
                 r.mood, r.mood_before, r.mood_after, r.note, r.template_id,
                 coalesce(r.stats_hidden, false), r.client_updated_at, r.deleted_at
            from jsonb_populate_record(null::public.training_session, v_row) r
          on conflict (id) do update set
            started_at = excluded.started_at, ended_at = excluded.ended_at,
            place = excluded.place, before_competition = excluded.before_competition,
            tournament_id = excluded.tournament_id, competition_label = excluded.competition_label,
            mood = excluded.mood, mood_before = excluded.mood_before,
            mood_after = excluded.mood_after, note = excluded.note,
            template_id = excluded.template_id, stats_hidden = excluded.stats_hidden,
            client_updated_at = excluded.client_updated_at, deleted_at = excluded.deleted_at
          where t.owner_id = v_owner;
          end if;
        when 'blocks' then
          if exists (select 1 from public.training_block b
                      where b.id = v_id::uuid and b.owner_id = v_owner
                        and b.origin_comp_id is not null)
             or exists (select 1 from public.training_session s
                         where s.id = (v_row ->> 'session_id')::uuid and s.owner_id = v_owner
                           and s.origin_comp_id is not null) then
            raise exception 'training_read_only' using errcode = 'P0001';
          end if;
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
          if exists (select 1 from public.training_end e
                      where e.id = v_id::uuid and e.owner_id = v_owner
                        and e.origin_comp_id is not null)
             or exists (select 1 from public.training_block b
                         where b.id = (v_row ->> 'block_id')::uuid and b.owner_id = v_owner
                           and b.origin_comp_id is not null) then
            raise exception 'training_read_only' using errcode = 'P0001';
          end if;
          insert into public.training_end as t
            (id, owner_id, block_id, position, arrows, hits, scores, stance, marks,
             opponent_hits, opponent_scores, client_updated_at, deleted_at)
          select r.id, v_owner, r.block_id, r.position, r.arrows, r.hits, r.scores, r.stance,
                 r.marks, r.opponent_hits, r.opponent_scores, r.client_updated_at, r.deleted_at
            from jsonb_populate_record(null::public.training_end, v_row) r
          on conflict (id) do update set
            block_id = excluded.block_id, position = excluded.position, arrows = excluded.arrows,
            hits = excluded.hits, scores = excluded.scores, stance = excluded.stance,
            marks = excluded.marks,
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
        when 'routines' then
          insert into public.training_routine as t
            (id, owner_id, steps, anchor_phrase, client_updated_at, deleted_at)
          select r.id, v_owner, r.steps, r.anchor_phrase, r.client_updated_at, r.deleted_at
            from jsonb_populate_record(null::public.training_routine, v_row) r
          on conflict (id) do update set
            steps = excluded.steps, anchor_phrase = excluded.anchor_phrase,
            client_updated_at = excluded.client_updated_at, deleted_at = excluded.deleted_at
          where t.owner_id = v_owner;
        when 'drill_log' then
          insert into public.training_drill_log as t
            (id, owner_id, drill_id, done_on, session_id, client_updated_at, deleted_at)
          select r.id, v_owner, r.drill_id, r.done_on, r.session_id, r.client_updated_at,
                 r.deleted_at
            from jsonb_populate_record(null::public.training_drill_log, v_row) r
          on conflict (id) do update set
            drill_id = excluded.drill_id, done_on = excluded.done_on,
            session_id = excluded.session_id,
            client_updated_at = excluded.client_updated_at, deleted_at = excluded.deleted_at
          where t.owner_id = v_owner;
        when 'comps' then
          v_club := (v_row ->> 'club_id')::uuid;
          perform nysana_private.training_comp_require_leader(v_club, v_owner);
          if exists (select 1 from public.training_comp c
                      where c.id = v_id::uuid and c.owner_id = v_owner
                        and c.club_id is distinct from v_club) then
            raise exception 'training_invalid' using errcode = 'P0001';
          end if;
          insert into public.training_comp as t
            (id, owner_id, session_id, club_id, discipline_key, discipline_label, distance_m,
             ends, arrows, scoring, bracket_size, bronze, status, shootoffs, results,
             started_at, finished_at, client_updated_at, deleted_at)
          select r.id, v_owner, r.session_id, r.club_id, r.discipline_key, r.discipline_label,
                 r.distance_m, r.ends, r.arrows, r.scoring, r.bracket_size,
                 coalesce(r.bronze, true), coalesce(r.status, 'qual'),
                 coalesce(r.shootoffs, '[]'), r.results, r.started_at, r.finished_at,
                 r.client_updated_at, r.deleted_at
            from jsonb_populate_record(null::public.training_comp, v_row) r
          on conflict (id) do update set
            session_id = excluded.session_id,
            discipline_key = excluded.discipline_key, discipline_label = excluded.discipline_label,
            distance_m = excluded.distance_m, ends = excluded.ends, arrows = excluded.arrows,
            scoring = excluded.scoring, bracket_size = excluded.bracket_size,
            bronze = excluded.bronze, status = excluded.status, shootoffs = excluded.shootoffs,
            results = excluded.results,
            started_at = excluded.started_at, finished_at = excluded.finished_at,
            client_updated_at = excluded.client_updated_at, deleted_at = excluded.deleted_at
          where t.owner_id = v_owner;
          v_comps := v_comps || v_id::uuid;
        when 'comp_entries' then
          v_club := nysana_private.training_comp_club((v_row ->> 'comp_id')::uuid, v_owner);
          perform nysana_private.training_comp_require_leader(v_club, v_owner);
          if (v_row ->> 'member_user_id') is not null
             and not nysana_private.club_has(v_club, (v_row ->> 'member_user_id')::uuid) then
            raise exception 'club_not_member' using errcode = 'P0001';
          end if;
          insert into public.training_comp_entry as t
            (id, owner_id, comp_id, member_user_id, display_name, guest, seed,
             client_updated_at, deleted_at)
          select r.id, v_owner, r.comp_id, r.member_user_id, r.display_name,
                 r.member_user_id is null, r.seed, r.client_updated_at, r.deleted_at
            from jsonb_populate_record(null::public.training_comp_entry, v_row) r
          on conflict (id) do update set
            comp_id = excluded.comp_id, member_user_id = excluded.member_user_id,
            display_name = excluded.display_name, guest = excluded.guest, seed = excluded.seed,
            client_updated_at = excluded.client_updated_at, deleted_at = excluded.deleted_at
          where t.owner_id = v_owner;
          v_comps := v_comps || (v_row ->> 'comp_id')::uuid;
        when 'comp_ends' then
          v_club := nysana_private.training_comp_club(
            (select e.comp_id from public.training_comp_entry e
              where e.id = (v_row ->> 'entry_id')::uuid and e.owner_id = v_owner), v_owner);
          perform nysana_private.training_comp_require_leader(v_club, v_owner);
          insert into public.training_comp_end as t
            (id, owner_id, entry_id, end_no, arrows, hits, scores, client_updated_at, deleted_at)
          select r.id, v_owner, r.entry_id, r.end_no, r.arrows, r.hits, r.scores,
                 r.client_updated_at, r.deleted_at
            from jsonb_populate_record(null::public.training_comp_end, v_row) r
          on conflict (id) do update set
            entry_id = excluded.entry_id, end_no = excluded.end_no, arrows = excluded.arrows,
            hits = excluded.hits, scores = excluded.scores,
            client_updated_at = excluded.client_updated_at, deleted_at = excluded.deleted_at
          where t.owner_id = v_owner;
          v_comps := v_comps || (select e.comp_id from public.training_comp_entry e
                                  where e.id = (v_row ->> 'entry_id')::uuid
                                    and e.owner_id = v_owner);
        else
          v_club := nysana_private.training_comp_club((v_row ->> 'comp_id')::uuid, v_owner);
          perform nysana_private.training_comp_require_leader(v_club, v_owner);
          insert into public.training_comp_match as t
            (id, owner_id, comp_id, round, slot, entry_a, entry_b, ends_a, ends_b,
             shootoff_winner, client_updated_at, deleted_at)
          select r.id, v_owner, r.comp_id, r.round, r.slot, r.entry_a, r.entry_b,
                 coalesce(r.ends_a, '[]'), coalesce(r.ends_b, '[]'), r.shootoff_winner,
                 r.client_updated_at, r.deleted_at
            from jsonb_populate_record(null::public.training_comp_match, v_row) r
          on conflict (id) do update set
            comp_id = excluded.comp_id, round = excluded.round, slot = excluded.slot,
            entry_a = excluded.entry_a, entry_b = excluded.entry_b,
            ends_a = excluded.ends_a, ends_b = excluded.ends_b,
            shootoff_winner = excluded.shootoff_winner,
            client_updated_at = excluded.client_updated_at, deleted_at = excluded.deleted_at
          where t.owner_id = v_owner;
          v_comps := v_comps || (v_row ->> 'comp_id')::uuid;
        end case;
        -- Строка с этим id есть, но чужая: on conflict … where её не тронул.
        if v_key <> 'goals' then
          execute format('select count(*) from public.%I where id = $1 and owner_id <> $2',
                         case v_key when 'templates' then 'training_template'
                                    when 'sessions' then 'training_session'
                                    when 'blocks' then 'training_block'
                                    when 'routines' then 'training_routine'
                                    when 'drill_log' then 'training_drill_log'
                                    when 'comps' then 'training_comp'
                                    when 'comp_entries' then 'training_comp_entry'
                                    when 'comp_ends' then 'training_comp_end'
                                    when 'comp_matches' then 'training_comp_match'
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

  -- Завершённые (или удалённые) соревнования, которых коснулась пачка:
  -- копии участникам пересобираются.
  for v_comp in select distinct c from unnest(v_comps) c where c is not null loop
    perform nysana_private.training_comp_publish(v_comp);
  end loop;

  return jsonb_build_object('server_now', now(), 'rejected', v_rejected);
end $$;
revoke execute on function public.training_push(jsonb) from public, anon;
grant execute on function public.training_push(jsonb) to authenticated;

-- 4. Версия схемы: аддитивное изменение.
insert into public.platform_setting (key, value) values ('schema_version', '"4.20"')
  on conflict (key) do update set value = excluded.value;
