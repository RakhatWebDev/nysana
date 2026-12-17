-- nysana:migration expand
-- Открытый тур недели и кубок областей (спецификация
-- docs/superpowers/specs/2026-12-17-open-round-design.md, одобрено Rakhat
-- 2026-12-17). Каждую неделю все клубы стреляют на общей доске один раунд —
-- Жамбы, 30 м, 5×5; таблицы недели и сезона считаются на лету из досок.
-- У клуба появляется область; кубок областей — число засчитанных участий.
--
-- Аддитивно: новая колонка доски и клуба со значением null, training_pull
-- отдаёт строки целиком, старые клиенты новые поля хранят как есть.

-- 1. Понедельник недели по времени Казахстана (UTC+5).
create function nysana_private.kz_monday(p_at timestamptz) returns date
language sql immutable set search_path = '' as $$
  select d - (extract(isodow from d)::int - 1)
    from (select ((p_at at time zone 'UTC') + interval '5 hours')::date as d) x
$$;
revoke execute on function nysana_private.kz_monday(timestamptz) from public;

create function nysana_private.monday_of(p_day date) returns date
language sql immutable set search_path = '' as $$
  select p_day - (extract(isodow from p_day)::int - 1)
$$;
revoke execute on function nysana_private.monday_of(date) from public;

-- 2. Доска открытого тура: понедельник недели. Ставится при создании и не
-- меняется; формат стандартный и тоже не меняется.
alter table public.training_comp add column open_week date;
create index training_comp_open_week on public.training_comp (open_week)
  where open_week is not null;

create function nysana_private.training_comp_open_week() returns trigger
language plpgsql set search_path = '' as $$
begin
  if tg_op = 'UPDATE' and new.open_week is distinct from old.open_week then
    raise exception 'open_week_invalid' using errcode = 'P0001';
  end if;
  if new.open_week is null then
    return new;
  end if;
  if new.kind <> 'board' or new.discipline_key is distinct from 'jamby'
     or new.distance_m is distinct from 30 or new.ends <> 5 or new.arrows <> 5
     or new.rounds <> 1 or new.scoring <> 'hits'
     or new.open_week <> nysana_private.kz_monday(new.started_at) then
    raise exception 'open_week_invalid' using errcode = 'P0001';
  end if;
  -- Новая доска — этой недели или прошлой (снятая в воскресенье без сети
  -- дойдёт в понедельник), не из будущего.
  if tg_op = 'INSERT'
     and (new.open_week < nysana_private.kz_monday(now()) - 7
          or new.open_week > nysana_private.kz_monday(now())) then
    raise exception 'open_week_invalid' using errcode = 'P0001';
  end if;
  return new;
end $$;
revoke execute on function nysana_private.training_comp_open_week() from public;
create trigger training_comp_open_week before insert or update on public.training_comp
  for each row execute function nysana_private.training_comp_open_week();

-- 3. Отправка: та же функция (20261230000100_training_gear.sql, п. 6) с
-- open_week во вставке доски (в обновлении его нет: неделя не меняется).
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
  v_kind text;
  v_board uuid;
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
  foreach v_key in array array['templates', 'bows', 'arrow_sets', 'bow_changes', 'sessions', 'blocks', 'ends',
                             'goals', 'routines', 'drill_log',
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

  foreach v_key in array array['templates', 'bows', 'arrow_sets', 'bow_changes', 'sessions', 'blocks', 'ends',
                             'goals', 'routines', 'drill_log',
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
        when 'bows' then
          insert into public.training_bow as t
            (id, owner_id, name, bow_type, draw_lbs, draw_length_in, note, archived,
             client_updated_at, deleted_at)
          select r.id, v_owner, r.name, r.bow_type, r.draw_lbs, r.draw_length_in, r.note,
                 coalesce(r.archived, false), r.client_updated_at, r.deleted_at
            from jsonb_populate_record(null::public.training_bow, v_row) r
          on conflict (id) do update set
            name = excluded.name, bow_type = excluded.bow_type, draw_lbs = excluded.draw_lbs,
            draw_length_in = excluded.draw_length_in, note = excluded.note,
            archived = excluded.archived,
            client_updated_at = excluded.client_updated_at, deleted_at = excluded.deleted_at
          where t.owner_id = v_owner;
        when 'arrow_sets' then
          insert into public.training_arrow_set as t
            (id, owner_id, name, arrow_count, material, length_in, spine, point_grains, note,
             archived, client_updated_at, deleted_at)
          select r.id, v_owner, r.name, r.arrow_count, r.material, r.length_in, r.spine,
                 r.point_grains, r.note, coalesce(r.archived, false), r.client_updated_at,
                 r.deleted_at
            from jsonb_populate_record(null::public.training_arrow_set, v_row) r
          on conflict (id) do update set
            name = excluded.name, arrow_count = excluded.arrow_count,
            material = excluded.material, length_in = excluded.length_in,
            spine = excluded.spine, point_grains = excluded.point_grains, note = excluded.note,
            archived = excluded.archived,
            client_updated_at = excluded.client_updated_at, deleted_at = excluded.deleted_at
          where t.owner_id = v_owner;
        when 'bow_changes' then
          insert into public.training_bow_change as t
            (id, owner_id, bow_id, changed_on, param, value, note, client_updated_at,
             deleted_at)
          select r.id, v_owner, r.bow_id, r.changed_on, r.param, r.value, r.note,
                 r.client_updated_at, r.deleted_at
            from jsonb_populate_record(null::public.training_bow_change, v_row) r
          on conflict (id) do update set
            bow_id = excluded.bow_id, changed_on = excluded.changed_on, param = excluded.param,
            value = excluded.value, note = excluded.note,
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
                        and b.origin_comp_id is not null) then
            -- Блок копии клубного соревнования: участник ставит только своё
            -- снаряжение; любая другая правка — только чтение.
            if v_row ->> 'deleted_at' is not null or exists (
                 select 1 from public.training_block b
                  where b.id = v_id::uuid and b.owner_id = v_owner
                    and (to_jsonb(jsonb_populate_record(b, v_row))
                           - array['bow_id', 'arrow_set_id', 'client_updated_at',
                                   'server_seq', 'server_updated_at', 'owner_id'])
                        is distinct from
                        (to_jsonb(b) - array['bow_id', 'arrow_set_id', 'client_updated_at',
                                             'server_seq', 'server_updated_at', 'owner_id'])) then
              raise exception 'training_read_only' using errcode = 'P0001';
            end if;
            update public.training_block t
               set bow_id = (v_row ->> 'bow_id')::uuid,
                   arrow_set_id = (v_row ->> 'arrow_set_id')::uuid,
                   client_updated_at = (v_row ->> 'client_updated_at')::timestamptz
             where t.id = v_id::uuid and t.owner_id = v_owner;
          elsif exists (select 1 from public.training_session s
                         where s.id = (v_row ->> 'session_id')::uuid and s.owner_id = v_owner
                           and s.origin_comp_id is not null) then
            raise exception 'training_read_only' using errcode = 'P0001';
          else
          insert into public.training_block as t
            (id, owner_id, session_id, position, kind, purpose, discipline_key, discipline_label,
             distance_m, scoring, arrows_per_end, planned_ends, arrow_count,
             opponent_kind, opponent_name, opponent_person_id, virtual_scenario,
             virtual_level, start_diff, shootoff_winner, reflection_tags, routine_helped,
             reflection_note, bow_id, arrow_set_id, client_updated_at, deleted_at)
          select r.id, v_owner, r.session_id, r.position, r.kind, r.purpose, r.discipline_key,
                 r.discipline_label, r.distance_m, r.scoring, r.arrows_per_end, r.planned_ends,
                 r.arrow_count, r.opponent_kind, r.opponent_name, r.opponent_person_id,
                 r.virtual_scenario, r.virtual_level, coalesce(r.start_diff, 0),
                 r.shootoff_winner, r.reflection_tags, r.routine_helped, r.reflection_note,
                 r.bow_id, r.arrow_set_id, r.client_updated_at, r.deleted_at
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
            bow_id = excluded.bow_id, arrow_set_id = excluded.arrow_set_id,
            client_updated_at = excluded.client_updated_at, deleted_at = excluded.deleted_at
          where t.owner_id = v_owner;
          end if;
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
            (id, owner_id, block_id, position, arrows, hits, scores, stance, marks, photo,
             opponent_hits, opponent_scores, client_updated_at, deleted_at)
          select r.id, v_owner, r.block_id, r.position, r.arrows, r.hits, r.scores, r.stance,
                 r.marks, r.photo, r.opponent_hits, r.opponent_scores, r.client_updated_at,
                 r.deleted_at
            from jsonb_populate_record(null::public.training_end, v_row) r
          on conflict (id) do update set
            block_id = excluded.block_id, position = excluded.position, arrows = excluded.arrows,
            hits = excluded.hits, scores = excluded.scores, stance = excluded.stance,
            marks = excluded.marks, photo = excluded.photo,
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
          -- Вид (соревнование или общая доска) задаётся при создании и не
          -- меняется: доску ведёт любой член клуба, соревнование — ведущий.
          v_kind := coalesce(
            (select c.kind from public.training_comp c
              where c.id = v_id::uuid and c.owner_id = v_owner),
            v_row ->> 'kind', 'comp');
          if coalesce(v_row ->> 'kind', v_kind) <> v_kind then
            raise exception 'training_invalid' using errcode = 'P0001';
          end if;
          -- Соревнование из общей доски («Сыграть сетку») ведёт любой член
          -- клуба, как и доску (решение Rakhat 2026-12-17); метка доски
          -- ставится при создании и не меняется.
          v_board := coalesce(
            (select c.origin_board_id from public.training_comp c
              where c.id = v_id::uuid and c.owner_id = v_owner),
            case when not exists (select 1 from public.training_comp c
                                   where c.id = v_id::uuid and c.owner_id = v_owner)
                 then (v_row ->> 'origin_board_id')::uuid end);
          perform nysana_private.training_comp_require_writer(v_club, v_owner,
            case when v_board is not null then 'board' else v_kind end);
          if exists (select 1 from public.training_comp c
                      where c.id = v_id::uuid and c.owner_id = v_owner
                        and c.club_id is distinct from v_club) then
            raise exception 'training_invalid' using errcode = 'P0001';
          end if;
          insert into public.training_comp as t
            (id, owner_id, session_id, club_id, discipline_key, discipline_label, distance_m,
             ends, arrows, scoring, bracket_size, bronze, status, shootoffs, results,
             kind, rounds, origin_board_id, open_week, started_at, finished_at,
             client_updated_at, deleted_at)
          select r.id, v_owner, r.session_id, r.club_id, r.discipline_key, r.discipline_label,
                 r.distance_m, r.ends, r.arrows, r.scoring, r.bracket_size,
                 coalesce(r.bronze, true), coalesce(r.status, 'qual'),
                 coalesce(r.shootoffs, '[]'), r.results, v_kind, coalesce(r.rounds, 1),
                 v_board, r.open_week, r.started_at, r.finished_at, r.client_updated_at,
                 r.deleted_at
            from jsonb_populate_record(null::public.training_comp, v_row) r
          on conflict (id) do update set
            session_id = excluded.session_id,
            discipline_key = excluded.discipline_key, discipline_label = excluded.discipline_label,
            distance_m = excluded.distance_m, ends = excluded.ends, arrows = excluded.arrows,
            scoring = excluded.scoring, bracket_size = excluded.bracket_size,
            bronze = excluded.bronze, status = excluded.status, shootoffs = excluded.shootoffs,
            results = excluded.results, rounds = excluded.rounds,
            started_at = excluded.started_at, finished_at = excluded.finished_at,
            client_updated_at = excluded.client_updated_at, deleted_at = excluded.deleted_at
          where t.owner_id = v_owner;
          v_comps := v_comps || v_id::uuid;
        when 'comp_entries' then
          v_club := nysana_private.training_comp_club((v_row ->> 'comp_id')::uuid, v_owner);
          perform nysana_private.training_comp_require_writer(v_club, v_owner,
            nysana_private.training_comp_access((v_row ->> 'comp_id')::uuid, v_owner));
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
          perform nysana_private.training_comp_require_writer(v_club, v_owner,
            nysana_private.training_comp_access(
              (select e.comp_id from public.training_comp_entry e
                where e.id = (v_row ->> 'entry_id')::uuid and e.owner_id = v_owner), v_owner));
          insert into public.training_comp_end as t
            (id, owner_id, entry_id, round_no, end_no, arrows, hits, scores, client_updated_at,
             deleted_at)
          select r.id, v_owner, r.entry_id, coalesce(r.round_no, 1), r.end_no, r.arrows, r.hits,
                 r.scores, r.client_updated_at, r.deleted_at
            from jsonb_populate_record(null::public.training_comp_end, v_row) r
          on conflict (id) do update set
            entry_id = excluded.entry_id, round_no = excluded.round_no,
            end_no = excluded.end_no, arrows = excluded.arrows,
            hits = excluded.hits, scores = excluded.scores,
            client_updated_at = excluded.client_updated_at, deleted_at = excluded.deleted_at
          where t.owner_id = v_owner;
          v_comps := v_comps || (select e.comp_id from public.training_comp_entry e
                                  where e.id = (v_row ->> 'entry_id')::uuid
                                    and e.owner_id = v_owner);
        else
          v_club := nysana_private.training_comp_club((v_row ->> 'comp_id')::uuid, v_owner);
          -- У общей доски сетки нет: «Сыграть сетку» заводит соревнование.
          if nysana_private.training_comp_kind((v_row ->> 'comp_id')::uuid, v_owner) = 'board' then
            raise exception 'training_invalid' using errcode = 'P0001';
          end if;
          perform nysana_private.training_comp_require_writer(v_club, v_owner,
            nysana_private.training_comp_access((v_row ->> 'comp_id')::uuid, v_owner));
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
                                    when 'bows' then 'training_bow'
                                    when 'arrow_sets' then 'training_arrow_set'
                                    when 'bow_changes' then 'training_bow_change'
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
    if (select c.kind from public.training_comp c where c.id = v_comp) = 'board' then
      perform nysana_private.training_board_publish(v_comp);
    else
      perform nysana_private.training_comp_publish(v_comp);
    end if;
  end loop;

  return jsonb_build_object('server_now', now(), 'rejected', v_rejected);
end $$;
revoke execute on function public.training_push(jsonb) from public, anon;
grant execute on function public.training_push(jsonb) to authenticated;

-- 4. Уровень доверия тренировки: «записал сам» или «записано в клубе»
-- (копия общей доски или клубного соревнования). Официальные результаты —
-- турниры, у них своя таблица (proj_standing).
create function nysana_private.training_trust(p_session uuid) returns text
language sql stable security definer set search_path = '' as $$
  select case when s.origin_comp_id is not null then 'club' else 'self' end
    from public.training_session s where s.id = p_session
$$;
revoke execute on function nysana_private.training_trust(uuid) from public;

-- 5. Область клуба: 17 областей и три города республиканского значения.
alter table public.club add column region text check (region in (
  'abai', 'akmola', 'aktobe', 'almaty_region', 'atyrau', 'east_kz', 'zhambyl',
  'zhetisu', 'west_kz', 'karaganda', 'kostanay', 'kyzylorda', 'mangystau',
  'pavlodar', 'north_kz', 'turkistan', 'ulytau', 'astana', 'almaty', 'shymkent'));

create function public.club_set_region(p_club uuid, p_region text)
returns void language plpgsql volatile security definer set search_path = '' as $$
begin
  perform nysana_private.club_require_head(p_club);
  begin
    update public.club set region = nullif(btrim(p_region), '') where id = p_club;
  exception when check_violation then
    raise exception 'club_invalid' using errcode = 'P0001';
  end;
end $$;

-- my_clubs: + область (тело как в 20261219000100_club.sql, п. 6).
drop function public.my_clubs();
create function public.my_clubs()
returns table (club_id uuid, name text, city text, logo_url text, join_code text,
               roles text[], status text, region text)
language plpgsql stable security definer set search_path = '' as $$
declare
  v_me uuid := nysana_private.club_me();
begin
  return query
    select c.id, c.name, c.city, c.logo_url,
           case when 'head' = any (m.roles) or 'leader' = any (m.roles)
                then c.join_code end,
           m.roles, m.status, c.region
      from public.club_member m join public.club c on c.id = m.club_id
     where m.user_id = v_me and m.status in ('pending', 'active')
     order by c.name;
end $$;

-- 6. Сезоны (даты по календарю федерации задаёт оператор) и снятые
-- оператором результаты. Только через функции.
create table nysana_private.open_round_season (
  id uuid primary key default nysana_private.uuid_v7(),
  name text not null check (char_length(btrim(name)) between 1 and 80),
  starts_on date not null,
  ends_on date not null,
  best_weeks smallint not null check (best_weeks between 1 and 60),
  check (ends_on > starts_on and ends_on - starts_on <= 400)
);

create table nysana_private.open_round_exclusion (
  comp_id uuid not null references public.training_comp (id) on delete cascade,
  user_id uuid not null references public.app_user (id) on delete cascade,
  reason text not null check (char_length(btrim(reason)) between 1 and 500),
  excluded_by uuid not null references public.app_user (id),
  excluded_at timestamptz not null default now(),
  primary key (comp_id, user_id)
);

-- 7. Попытки открытого тура недель [p_from, p_to] (понедельники).
-- Попытка — член клуба (не гость) с хоть одной серией на неудалённой доске
-- тура. Засчитана только первая попытка недели (по началу доски), если
-- доска завершена, у человека все 5 серий, на доске не меньше трёх полных
-- результатов членов клуба и оператор результат не снял.
create function nysana_private.open_round_results(p_from date, p_to date)
returns table (week date, user_id uuid, person_id uuid, sex text, comp_id uuid,
               club_id uuid, hits int, attempt int, full_round boolean, witnesses int,
               finished boolean, excluded boolean, exclusion_reason text, counted boolean)
language sql stable security definer set search_path = '' as $$
  with e as (
    select x.comp_id, x.id as entry_id, x.member_user_id as user_id,
           count(distinct d.end_no) filter (where d.end_no between 1 and 5) as n,
           coalesce(sum(d.hits) filter (where d.end_no between 1 and 5), 0) as hits
      from public.training_comp c
      join public.training_comp_entry x on x.comp_id = c.id and x.owner_id = c.owner_id
      join public.training_comp_end d on d.entry_id = x.id and d.owner_id = c.owner_id
     where c.open_week between p_from and p_to and c.kind = 'board'
       and c.deleted_at is null and x.deleted_at is null
       and x.member_user_id is not null and d.deleted_at is null and d.round_no = 1
     group by x.comp_id, x.id, x.member_user_id
  ), b as (
    select c.id, c.open_week, c.club_id, c.started_at, c.status = 'finished' as finished,
           (select count(distinct w.user_id) from e w
             where w.comp_id = c.id and w.n = 5)::int as witnesses
      from public.training_comp c
     where c.id in (select e.comp_id from e)
  ), a as (
    select b.open_week as week, e.user_id, b.id as comp_id, b.club_id, e.hits::int as hits,
           e.n = 5 as full_round, b.witnesses, b.finished,
           row_number() over (partition by b.open_week, e.user_id
                              order by b.started_at, b.id, e.entry_id)::int as attempt
      from e join b on b.id = e.comp_id
  )
  select a.week, a.user_id, u.person_id, p.sex, a.comp_id, a.club_id, a.hits, a.attempt,
         a.full_round, a.witnesses, a.finished, x.comp_id is not null, x.reason,
         a.attempt = 1 and a.full_round and a.finished and a.witnesses >= 3
           and x.comp_id is null
    from a
    join public.app_user u on u.id = a.user_id
    left join public.person p on p.id = u.person_id
    left join nysana_private.open_round_exclusion x
      on x.comp_id = a.comp_id and x.user_id = a.user_id
$$;
revoke execute on function nysana_private.open_round_results(date, date) from public;

-- Строка таблицы: имя (скрытое оператором — null), номер Nysana, клуб.
create function nysana_private.open_round_who(
  p_user uuid, p_person uuid, p_club uuid, p_locale text, p_operator boolean default false)
returns jsonb language sql stable security definer set search_path = '' as $$
  select jsonb_build_object(
    'user_id', case when p_operator then p_user end,
    'name', case when not p_operator and nysana_private.name_hidden(p_person) then null
                 else public.person_display_name(p_person, p_locale) end,
    'name_hidden', nysana_private.name_hidden(p_person),
    'nysana_no', (select public.nysana_no_text(p.nysana_no) from public.person p
                   where p.id = p_person),
    'club', (select c.name from public.club c where c.id = p_club),
    'region', (select c.region from public.club c where c.id = p_club))
$$;
revoke execute on function nysana_private.open_round_who(uuid, uuid, uuid, text, boolean)
  from public;

-- Почему первая попытка не засчитана.
create function nysana_private.open_round_reason(
  p_finished boolean, p_full boolean, p_witnesses int, p_excluded boolean, p_sex text)
returns text language sql immutable set search_path = '' as $$
  select case when p_excluded then 'excluded'
              when not p_finished then 'not_finished'
              when not p_full then 'not_full'
              when p_witnesses < 3 then 'few_witnesses'
              when p_sex is null then 'no_sex' end
$$;
revoke execute on function nysana_private.open_round_reason(boolean, boolean, int, boolean, text)
  from public;

-- 8. Таблица недели (p_week — любой день недели; null — текущая). Места
-- отдельно у мужчин и женщин, равные делят место. me — своя первая попытка.
create function public.open_round_week(p_week date default null) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare
  v_me uuid := nysana_private.club_me();
  v_now date := nysana_private.kz_monday(now());
  v_week date := coalesce(nysana_private.monday_of(p_week), v_now);
  v_locale text;
  v_rows jsonb;
  v_mine jsonb;
  v_shot boolean;
begin
  select u.locale into v_locale from public.app_user u where u.id = v_me;
  select coalesce(jsonb_agg(r order by r ->> 'sex', (r ->> 'place')::int, r ->> 'name'), '[]')
    into v_rows
    from (select jsonb_build_object(
                   'sex', t.sex, 'hits', t.hits, 'me', t.user_id = v_me,
                   'place', rank() over (partition by t.sex order by t.hits desc))
                 || nysana_private.open_round_who(t.user_id, t.person_id, t.club_id, v_locale) r
            from nysana_private.open_round_results(v_week, v_week) t
           where t.counted and t.sex is not null) x;

  select jsonb_build_object(
           'hits', t.hits, 'counted', t.counted and t.sex is not null,
           'reason', nysana_private.open_round_reason(t.finished, t.full_round, t.witnesses,
                                                      t.excluded, t.sex),
           'sex', t.sex,
           'place', (select (r ->> 'place')::int from jsonb_array_elements(v_rows) r
                      where (r ->> 'me')::boolean),
           'of', (select count(*) from jsonb_array_elements(v_rows) r
                   where r ->> 'sex' = t.sex))
    into v_mine
    from nysana_private.open_round_results(v_week, v_week) t
   where t.user_id = v_me and t.attempt = 1;

  select exists (
    select 1 from public.training_comp c
      join public.club_member m on m.club_id = c.club_id
     where m.user_id = v_me and m.status = 'active' and c.open_week = v_week
       and c.kind = 'board' and c.deleted_at is null
       and exists (select 1 from public.training_comp_entry x
                     join public.training_comp_end d on d.entry_id = x.id
                    where x.comp_id = c.id and x.deleted_at is null and d.deleted_at is null))
    into v_shot;

  return jsonb_build_object(
    'week', v_week,
    'current_week', v_now,
    'ends_at', ((v_week + 7)::timestamp at time zone 'UTC') - interval '5 hours',
    'my_sex', (select p.sex from public.app_user u join public.person p on p.id = u.person_id
                where u.id = v_me),
    'club_shot', v_shot,
    'me', v_mine,
    'rows', v_rows);
end $$;

-- Сезон: заданный или идущий сегодня (иначе последний начавшийся).
create function nysana_private.open_round_pick_season(p_season uuid)
returns nysana_private.open_round_season
language sql stable security definer set search_path = '' as $$
  select s.* from nysana_private.open_round_season s
   where (p_season is not null and s.id = p_season)
      or (p_season is null
          and s.starts_on <= ((now() at time zone 'UTC') + interval '5 hours')::date)
   order by (s.id = p_season) desc nulls last,
            (((now() at time zone 'UTC') + interval '5 hours')::date <= s.ends_on) desc,
            s.starts_on desc
   limit 1
$$;
revoke execute on function nysana_private.open_round_pick_season(uuid) from public;

-- 9. Таблица сезона: сумма best_weeks лучших недель. Неделя в сезоне, если
-- её понедельник не раньше недели начала и не позже конца сезона.
create function public.open_round_season(p_season uuid default null) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare
  v_me uuid := nysana_private.club_me();
  v_locale text;
  s nysana_private.open_round_season;
  v_rows jsonb := '[]';
begin
  select u.locale into v_locale from public.app_user u where u.id = v_me;
  s := nysana_private.open_round_pick_season(p_season);
  if s.id is not null then
    with r as (
      select t.* from nysana_private.open_round_results(
               nysana_private.monday_of(s.starts_on), s.ends_on) t
       where t.counted and t.sex is not null
    ), n as (
      select r.*, row_number() over (partition by r.user_id order by r.hits desc, r.week) k
        from r
    ), agg as (
      select n.user_id, n.person_id, n.sex,
             sum(n.hits) filter (where n.k <= s.best_weeks)::int as points,
             count(*)::int as weeks,
             (array_agg(n.club_id order by n.week desc))[1] as club_id
        from n group by n.user_id, n.person_id, n.sex
    )
    select coalesce(jsonb_agg(x.r order by x.r ->> 'sex', (x.r ->> 'place')::int,
                              x.r ->> 'name'), '[]')
      into v_rows
      from (select jsonb_build_object(
                     'sex', a.sex, 'points', a.points, 'weeks', a.weeks,
                     'me', a.user_id = v_me,
                     'place', rank() over (partition by a.sex order by a.points desc))
                   || nysana_private.open_round_who(a.user_id, a.person_id, a.club_id,
                                                    v_locale) r
              from agg a) x;
  end if;
  return jsonb_build_object(
    'season', case when s.id is null then null else jsonb_build_object(
      'id', s.id, 'name', s.name, 'starts_on', s.starts_on, 'ends_on', s.ends_on,
      'best_weeks', s.best_weeks) end,
    'seasons', (select coalesce(jsonb_agg(jsonb_build_object(
                  'id', z.id, 'name', z.name, 'starts_on', z.starts_on, 'ends_on', z.ends_on,
                  'best_weeks', z.best_weeks) order by z.starts_on desc), '[]')
                  from nysana_private.open_round_season z),
    'rows', v_rows);
end $$;

-- 10. Кубок областей за месяц (p_month — любой день; null — текущий):
-- очки — засчитанные участия, неделя — в месяце своего понедельника,
-- область — у клуба доски. Пока клубов нет хотя бы из трёх областей,
-- кубок скрыт.
create function public.region_cup(p_month date default null) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare
  v_me uuid := nysana_private.club_me();
  v_month date := date_trunc('month', coalesce(
    p_month, ((now() at time zone 'UTC') + interval '5 hours')::date))::date;
  v_regions int;
  v_rows jsonb := '[]';
begin
  select count(distinct c.region) into v_regions from public.club c
   where c.region is not null;
  if v_regions >= 3 then
    with r as (
      select t.user_id, t.hits, c.region
        from nysana_private.open_round_results(
               v_month, (v_month + interval '1 month')::date - 1) t
        join public.club c on c.id = t.club_id
       where t.counted and c.region is not null
    ), best as (
      select r.region, r.user_id, max(r.hits) as hits,
             row_number() over (partition by r.region order by max(r.hits) desc) k
        from r group by r.region, r.user_id
    ), agg as (
      select r.region, count(*)::int as points, count(distinct r.user_id)::int as people,
             (select round(avg(b.hits), 1) from best b
               where b.region = r.region and b.k <= 5) as top5
        from r group by r.region
    )
    select coalesce(jsonb_agg(jsonb_build_object(
             'region', a.region, 'points', a.points, 'people', a.people,
             'top5_avg', a.top5, 'place', a.place) order by a.place, a.region), '[]')
      into v_rows
      from (select agg.*, rank() over (order by agg.points desc) as place from agg) a;
  end if;
  return jsonb_build_object('month', v_month, 'visible', v_regions >= 3,
                            'regions', v_regions, 'rows', v_rows);
end $$;

-- 11. Оператор: сезоны, результаты недели, снять / вернуть результат.
-- Ошибки: 42501 not_authorized, 22023 season_invalid / season_overlap.
create function public.operator_open_round_seasons() returns jsonb
language plpgsql stable security definer set search_path = '' as $$
begin
  perform nysana_private.setup_require_operator();
  return (select coalesce(jsonb_agg(jsonb_build_object(
            'id', s.id, 'name', s.name, 'starts_on', s.starts_on, 'ends_on', s.ends_on,
            'best_weeks', s.best_weeks) order by s.starts_on desc), '[]')
            from nysana_private.open_round_season s);
end $$;

create function public.operator_open_round_season_save(
  p_id uuid, p_name text, p_starts_on date, p_ends_on date, p_best_weeks int)
returns uuid language plpgsql volatile security definer set search_path = '' as $$
declare
  v_id uuid;
begin
  perform nysana_private.setup_require_operator();
  if exists (select 1 from nysana_private.open_round_season s
              where s.id is distinct from p_id
                and s.starts_on <= p_ends_on and p_starts_on <= s.ends_on) then
    raise exception 'season_overlap' using errcode = '22023';
  end if;
  begin
    if p_id is null then
      insert into nysana_private.open_round_season (name, starts_on, ends_on, best_weeks)
      values (btrim(p_name), p_starts_on, p_ends_on, p_best_weeks)
      returning id into v_id;
    else
      update nysana_private.open_round_season
         set name = btrim(p_name), starts_on = p_starts_on, ends_on = p_ends_on,
             best_weeks = p_best_weeks
       where id = p_id returning id into v_id;
      if v_id is null then
        raise exception 'season_invalid' using errcode = '22023';
      end if;
    end if;
  exception when check_violation or not_null_violation or numeric_value_out_of_range then
    raise exception 'season_invalid' using errcode = '22023';
  end;
  return v_id;
end $$;

create function public.operator_open_round_season_delete(p_id uuid) returns void
language plpgsql volatile security definer set search_path = '' as $$
begin
  perform nysana_private.setup_require_operator();
  delete from nysana_private.open_round_season where id = p_id;
end $$;

-- Все попытки недели с причиной, почему не засчитана, и именами.
create function public.operator_open_round_week(p_week date default null) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare
  v_week date := coalesce(nysana_private.monday_of(p_week),
                          nysana_private.kz_monday(now()));
begin
  perform nysana_private.setup_require_operator();
  return jsonb_build_object('week', v_week, 'rows', (
    select coalesce(jsonb_agg(jsonb_build_object(
             'comp_id', t.comp_id, 'sex', t.sex, 'hits', t.hits, 'attempt', t.attempt,
             'counted', t.counted and t.sex is not null,
             'reason', case when t.attempt > 1 then 'later_attempt'
                            else nysana_private.open_round_reason(
                                   t.finished, t.full_round, t.witnesses, t.excluded,
                                   t.sex) end,
             'exclusion_reason', t.exclusion_reason)
           || nysana_private.open_round_who(t.user_id, t.person_id, t.club_id, 'ru', true)
           order by t.sex, t.hits desc, t.attempt), '[]')
      from nysana_private.open_round_results(v_week, v_week) t));
end $$;

create function public.operator_open_round_exclude(
  p_comp uuid, p_user uuid, p_excluded boolean, p_reason text default null)
returns void language plpgsql volatile security definer set search_path = '' as $$
begin
  perform nysana_private.setup_require_operator();
  if not p_excluded then
    delete from nysana_private.open_round_exclusion
     where comp_id = p_comp and user_id = p_user;
    return;
  end if;
  if not exists (select 1 from public.training_comp c
                  where c.id = p_comp and c.open_week is not null) then
    raise exception 'not_found' using errcode = '22023';
  end if;
  begin
    insert into nysana_private.open_round_exclusion (comp_id, user_id, reason, excluded_by)
    values (p_comp, p_user, btrim(coalesce(p_reason, '')), auth.uid())
    on conflict (comp_id, user_id) do update set
      reason = excluded.reason, excluded_by = excluded.excluded_by, excluded_at = now();
  exception when check_violation or foreign_key_violation then
    raise exception 'exclusion_invalid' using errcode = '22023';
  end;
end $$;

do $$
declare
  f text;
begin
  foreach f in array array[
    'club_set_region(uuid, text)', 'my_clubs()',
    'open_round_week(date)', 'open_round_season(uuid)', 'region_cup(date)',
    'operator_open_round_seasons()',
    'operator_open_round_season_save(uuid, text, date, date, int)',
    'operator_open_round_season_delete(uuid)', 'operator_open_round_week(date)',
    'operator_open_round_exclude(uuid, uuid, boolean, text)']
  loop
    execute format('revoke execute on function public.%s from public, anon', f);
    execute format('grant execute on function public.%s to authenticated', f);
  end loop;
end $$;

-- 12. Версия схемы: аддитивное изменение (4.34 — события клуба, PR 88).
insert into public.platform_setting (key, value) values ('schema_version', '"4.35"')
  on conflict (key) do update set value = excluded.value;
