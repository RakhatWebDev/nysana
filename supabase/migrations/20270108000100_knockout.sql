-- nysana:migration expand
-- Жамбы на выбывание (спецификация
-- docs/superpowers/specs/2026-12-17-ladder-knockout-design.md, п. 2; одобрено
-- Rakhat 2026-12-17). Все стреляют по стреле, промах — выбыл, после каждого
-- круга дистанция растёт на шаг. Вечерняя игра клуба, как общая доска.
--
-- Устройство: строка training_comp с kind = 'knockout':
--   * ведёт любой активный член клуба (как доску);
--   * distance_m — стартовая дистанция, distance_step_m — шаг (0–50 м),
--     arrows — стрел за круг, ends = 1, сетки и матчей нет;
--   * круг — подход training_comp_end с end_no = номер круга (теперь до 60);
--   * дистанция круга не хранится: круг, где промахнулись все оставшиеся,
--     повторяется на той же дистанции; потолок 150 м;
--   * results — места с «дошёл до N м» (пишет телефон ведущего);
--   * копия участнику — тренировка со скрытой статистикой (stats_hidden),
--     блок на каждую дистанцию, origin_kind = 'knockout'.

-- 1. Колонки и проверки.
alter table public.training_comp
  drop constraint training_comp_kind_check,
  add constraint training_comp_kind_check check (kind in ('comp', 'board', 'knockout')),
  add column distance_step_m numeric(4, 1) check (distance_step_m between 0 and 50),
  drop constraint training_comp_board_shape,
  add constraint training_comp_board_shape check (
    kind in ('board', 'knockout') or bracket_size is not null),
  add constraint training_comp_knockout_shape check (
    kind <> 'knockout' or (distance_m is not null and distance_step_m is not null
                           and scoring = 'hits' and ends = 1 and bracket_size is null));
alter table public.training_comp_end
  drop constraint training_comp_end_end_no_check,
  add constraint training_comp_end_end_no_check check (end_no between 1 and 60);
alter table public.training_session
  drop constraint training_session_origin_kind_check,
  add constraint training_session_origin_kind_check check (
    origin_kind in ('comp', 'board', 'knockout'));

-- 2. Выбывание пишет любой член клуба, как доску.
create or replace function nysana_private.training_comp_require_writer(
  p_club uuid, p_owner uuid, p_kind text)
returns void language plpgsql stable security definer set search_path = '' as $$
begin
  -- Нет соревнования (родителя) — пусть решит внешний ключ.
  if p_club is null then
    return;
  end if;
  if p_kind in ('board', 'knockout') then
    if not nysana_private.club_has(p_club, p_owner) then
      raise exception 'club_not_member' using errcode = 'P0001';
    end if;
    return;
  end if;
  perform nysana_private.training_comp_require_leader(p_club, p_owner);
end $$;

-- 3. Дистанции кругов выбывания: круг, где все оставшиеся промахнулись,
-- не двигает дистанцию. Оставшиеся — кто не промахнулся раньше.
create function nysana_private.knockout_rounds(p_comp uuid)
returns table (round_no int, distance_m numeric) language plpgsql stable
security definer set search_path = '' as $$
declare
  c record;
  v_alive uuid[];
  v_max int;
  v_step int := 0;
  v_shot uuid[];
  v_hit uuid[];
begin
  select * into c from public.training_comp t where t.id = p_comp;
  select array_agg(x.id) into v_alive from public.training_comp_entry x
   where x.comp_id = c.id and x.owner_id = c.owner_id and x.deleted_at is null;
  select max(d.end_no) into v_max from public.training_comp_end d
    join public.training_comp_entry x on x.id = d.entry_id
   where x.comp_id = c.id and d.owner_id = c.owner_id and d.deleted_at is null
     and x.deleted_at is null;
  for r in 1 .. coalesce(v_max, 0) loop
    round_no := r;
    distance_m := least(150, c.distance_m + c.distance_step_m * v_step);
    return next;
    select array_agg(d.entry_id), array_agg(d.entry_id) filter (where d.hits > 0)
      into v_shot, v_hit
      from public.training_comp_end d
     where d.entry_id = any (v_alive) and d.owner_id = c.owner_id
       and d.end_no = r and d.deleted_at is null;
    -- Попал хоть кто-то: промахнувшиеся выбыли, дистанция дальше.
    if coalesce(cardinality(v_hit), 0) > 0 then
      v_alive := array(select a from unnest(v_alive) a
                        where not (a = any (v_shot)) or a = any (v_hit));
      v_step := v_step + 1;
    end if;
  end loop;
end $$;
revoke execute on function nysana_private.knockout_rounds(uuid) from public;

-- 4. Копии участникам: тренировка со скрытой статистикой, блок на каждую
-- дистанцию, подход на каждый круг.
create function nysana_private.training_knockout_publish(p_comp uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare
  c record;
  e record;
  m record;
  v_live boolean;
  v_club text;
  v_session uuid;
  v_block uuid;
  v_end uuid;
  v_keep uuid[] := '{}';
  v_pos int;
  v_dist numeric;
  v_now timestamptz := now();
begin
  select * into c from public.training_comp t where t.id = p_comp;
  if not found then
    return;
  end if;
  v_live := c.status = 'finished' and c.deleted_at is null;
  select name into v_club from public.club where id = c.club_id;

  if v_live then
    for e in
      select x.* from public.training_comp_entry x
       where x.comp_id = c.id and x.owner_id = c.owner_id
         and x.deleted_at is null and x.member_user_id is not null
         and exists (select 1 from public.app_user u where u.id = x.member_user_id)
         and exists (select 1 from public.training_comp_end d
                      where d.entry_id = x.id and d.owner_id = c.owner_id
                        and d.deleted_at is null)
    loop
      perform pg_advisory_xact_lock(
        hashtextextended('nysana.training:' || e.member_user_id::text, 0));
      v_session := nysana_private.uuid_from_text(
        c.id || ':' || e.id || ':' || e.member_user_id || ':session');
      v_keep := v_keep || v_session;
      -- Стрелы на растущей дистанции не портят точность: статистика скрыта.
      insert into public.training_session as t
        (id, owner_id, started_at, ended_at, place, origin_comp_id, origin_kind,
         stats_hidden, client_updated_at)
      values (v_session, e.member_user_id, c.started_at, greatest(c.finished_at, c.started_at),
              left(v_club, 200), c.id, 'knockout', true, v_now)
      on conflict (id) do update set
        started_at = excluded.started_at, ended_at = excluded.ended_at,
        place = excluded.place, origin_kind = excluded.origin_kind,
        client_updated_at = greatest(excluded.client_updated_at,
                                     t.client_updated_at + interval '1 millisecond'),
        deleted_at = null
      where t.owner_id = excluded.owner_id;

      v_pos := 0;
      for v_dist in
        select distinct k.distance_m from nysana_private.knockout_rounds(c.id) k
          join public.training_comp_end d on d.end_no = k.round_no
         where d.entry_id = e.id and d.owner_id = c.owner_id and d.deleted_at is null
         order by k.distance_m
      loop
        v_pos := v_pos + 1;
        v_block := nysana_private.uuid_from_text(
          c.id || ':' || e.id || ':' || e.member_user_id || ':distance:' || v_dist);
        v_keep := v_keep || v_block;
        insert into public.training_block as t
          (id, owner_id, session_id, position, kind, purpose, discipline_key, discipline_label,
           distance_m, scoring, arrows_per_end, planned_ends, origin_comp_id, client_updated_at)
        values (v_block, e.member_user_id, v_session, v_pos, 'ends', 'work', c.discipline_key,
                c.discipline_label, v_dist, c.scoring, c.arrows,
                least(30, (select count(*) from nysana_private.knockout_rounds(c.id) k
                             join public.training_comp_end d on d.end_no = k.round_no
                            where d.entry_id = e.id and d.owner_id = c.owner_id
                              and d.deleted_at is null and k.distance_m = v_dist)),
                c.id, v_now)
        on conflict (id) do update set
          position = excluded.position,
          discipline_key = excluded.discipline_key, discipline_label = excluded.discipline_label,
          distance_m = excluded.distance_m, arrows_per_end = excluded.arrows_per_end,
          planned_ends = excluded.planned_ends,
          client_updated_at = greatest(excluded.client_updated_at,
                                       t.client_updated_at + interval '1 millisecond')
        where t.owner_id = excluded.owner_id;
        for m in
          select d.*, row_number() over (order by d.end_no) as pos
            from public.training_comp_end d
            join nysana_private.knockout_rounds(c.id) k on k.round_no = d.end_no
           where d.entry_id = e.id and d.owner_id = c.owner_id and d.deleted_at is null
             and k.distance_m = v_dist
           order by d.end_no
        loop
          v_end := nysana_private.uuid_from_text(
            c.id || ':' || e.member_user_id || ':end:' || m.id);
          v_keep := v_keep || v_end;
          insert into public.training_end as t
            (id, owner_id, block_id, position, arrows, hits, scores, origin_comp_id,
             client_updated_at)
          values (v_end, e.member_user_id, v_block, m.pos, m.arrows, m.hits, null,
                  c.id, v_now)
          on conflict (id) do update set
            block_id = excluded.block_id, position = excluded.position,
            arrows = excluded.arrows, hits = excluded.hits,
            client_updated_at = greatest(excluded.client_updated_at,
                                         t.client_updated_at + interval '1 millisecond')
          where t.owner_id = excluded.owner_id;
        end loop;
      end loop;
    end loop;
  end if;

  update public.training_end t set deleted_at = v_now,
       client_updated_at = greatest(v_now, t.client_updated_at + interval '1 millisecond')
   where t.origin_comp_id = c.id and t.deleted_at is null and not (t.id = any (v_keep));
  update public.training_block t set deleted_at = v_now,
       client_updated_at = greatest(v_now, t.client_updated_at + interval '1 millisecond')
   where t.origin_comp_id = c.id and t.deleted_at is null and not (t.id = any (v_keep));
  update public.training_session t set deleted_at = v_now,
       client_updated_at = greatest(v_now, t.client_updated_at + interval '1 millisecond')
   where t.origin_comp_id = c.id and t.deleted_at is null and not (t.id = any (v_keep));
end $$;
revoke execute on function nysana_private.training_knockout_publish(uuid) from public;

-- 5. Отправка: та же функция (20270105000100_comp_ladder.sql, п. 2) с шагом
-- дистанции, без матчей у выбывания и с его копиями.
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
             kind, rounds, origin_board_id, open_week, final_format, distance_step_m,
             started_at, finished_at,
             client_updated_at, deleted_at)
          select r.id, v_owner, r.session_id, r.club_id, r.discipline_key, r.discipline_label,
                 r.distance_m, r.ends, r.arrows, r.scoring, r.bracket_size,
                 coalesce(r.bronze, true), coalesce(r.status, 'qual'),
                 coalesce(r.shootoffs, '[]'), r.results, v_kind, coalesce(r.rounds, 1),
                 v_board, r.open_week,
                 -- Старый клиент поля не знает и не присылает: формат не трогаем.
                 coalesce(r.final_format,
                          (select c.final_format from public.training_comp c
                            where c.id = v_id::uuid and c.owner_id = v_owner),
                          'bracket'),
                 r.distance_step_m, r.started_at,
                 r.finished_at, r.client_updated_at, r.deleted_at
            from jsonb_populate_record(null::public.training_comp, v_row) r
          on conflict (id) do update set
            session_id = excluded.session_id,
            discipline_key = excluded.discipline_key, discipline_label = excluded.discipline_label,
            distance_m = excluded.distance_m, ends = excluded.ends, arrows = excluded.arrows,
            scoring = excluded.scoring, bracket_size = excluded.bracket_size,
            bronze = excluded.bronze, status = excluded.status, shootoffs = excluded.shootoffs,
            results = excluded.results, rounds = excluded.rounds,
            final_format = excluded.final_format, distance_step_m = excluded.distance_step_m,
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
          if nysana_private.training_comp_kind((v_row ->> 'comp_id')::uuid, v_owner)
             in ('board', 'knockout') then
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
    v_kind := (select c.kind from public.training_comp c where c.id = v_comp);
    if v_kind = 'board' then
      perform nysana_private.training_board_publish(v_comp);
    elsif v_kind = 'knockout' then
      perform nysana_private.training_knockout_publish(v_comp);
    else
      perform nysana_private.training_comp_publish(v_comp);
    end if;
  end loop;

  return jsonb_build_object('server_now', now(), 'rejected', v_rejected);
end $$;
revoke execute on function public.training_push(jsonb) from public, anon;
grant execute on function public.training_push(jsonb) to authenticated;

-- 6. Список соревнований клуба: и выбывание (вид в kind, победитель — по
-- местам, как у соревнования).
drop function public.club_competitions(uuid);
create function public.club_competitions(p_club uuid)
returns table (comp_id uuid, started_at timestamptz, finished_at timestamptz,
               discipline_key text, discipline_label text, distance_m numeric,
               entrants int, winner text, kind text)
language plpgsql stable security definer set search_path = '' as $$
begin
  if not nysana_private.club_has(p_club, auth.uid()) then
    raise exception 'club_not_found' using errcode = 'P0001';
  end if;
  return query
    select c.id, c.started_at, c.finished_at, c.discipline_key, c.discipline_label,
           c.distance_m,
           (select count(*)::int from public.training_comp_entry e
             where e.comp_id = c.id and e.deleted_at is null),
           (select e.display_name from public.training_comp_entry e
             where e.id = (select (r ->> 'entry_id')::uuid
                             from jsonb_array_elements(coalesce(c.results, '[]')) r
                            where (r ->> 'place')::int = 1 limit 1)),
           c.kind
      from public.training_comp c
     where c.club_id = p_club and c.status = 'finished' and c.deleted_at is null
       and c.kind in ('comp', 'knockout')
     order by c.started_at desc;
end $$;
revoke execute on function public.club_competitions(uuid) from public, anon;
grant execute on function public.club_competitions(uuid) to authenticated;

-- 7. Одно соревнование клуба: и выбывание (вид, шаг дистанции, стрел за
-- круг; места с «дошёл до» — в places).
create or replace function public.club_competition(p_comp uuid) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare
  c record;
begin
  select * into c from public.training_comp t
   where t.id = p_comp and t.status = 'finished' and t.deleted_at is null
     and t.kind in ('comp', 'knockout');
  if not found or not nysana_private.club_has(c.club_id, auth.uid()) then
    raise exception 'club_not_found' using errcode = 'P0001';
  end if;
  return jsonb_build_object(
    'comp_id', c.id, 'club_id', c.club_id, 'started_at', c.started_at,
    'finished_at', c.finished_at, 'discipline_key', c.discipline_key,
    'discipline_label', c.discipline_label, 'distance_m', c.distance_m,
    'ends', c.ends, 'arrows', c.arrows, 'bracket_size', c.bracket_size,
    'final_format', c.final_format, 'kind', c.kind, 'distance_step_m', c.distance_step_m,
    'entries', coalesce((
      select jsonb_agg(jsonb_build_object(
               'entry_id', e.id, 'name', e.display_name, 'guest', e.guest,
               'seed', e.seed,
               'total', coalesce((
                 select sum(coalesce(x.hits, (select sum(s) from unnest(x.scores) s)))
                   from public.training_comp_end x
                  where x.entry_id = e.id and x.deleted_at is null), 0))
             order by e.display_name)
        from public.training_comp_entry e
       where e.comp_id = c.id and e.deleted_at is null), '[]'),
    'matches', coalesce((
      select jsonb_agg(jsonb_build_object(
               'round', m.round, 'slot', m.slot, 'entry_a', m.entry_a, 'entry_b', m.entry_b,
               'sum_a', (select coalesce(sum(coalesce((j ->> 'hits')::int,
                           (select sum(s::int) from jsonb_array_elements_text(j -> 'scores') s))), 0)
                           from jsonb_array_elements(m.ends_a) j),
               'sum_b', (select coalesce(sum(coalesce((j ->> 'hits')::int,
                           (select sum(s::int) from jsonb_array_elements_text(j -> 'scores') s))), 0)
                           from jsonb_array_elements(m.ends_b) j),
               'shootoff_winner', m.shootoff_winner)
             order by m.round, m.slot)
        from public.training_comp_match m
       where m.comp_id = c.id and m.deleted_at is null), '[]'),
    'places', coalesce(c.results, '[]'));
end $$;
revoke execute on function public.club_competition(uuid) from public, anon;

-- 8. Версия схемы: аддитивное изменение (4.40 — финал лесенкой, 4.41 — уроки, 4.42 — голосование).
insert into public.platform_setting (key, value) values ('schema_version', '"4.43"')
  on conflict (key) do update set value = excluded.value;
