-- nysana:migration expand
-- Результат клубного соревнования участникам (третья волна, часть 3, T34;
-- спецификация docs/superpowers/specs/2026-12-14-training-wave3-club-design.md).
-- После «Завершить» сервер кладёт каждому участнику-члену клуба копию: одну
-- тренировку с блоком квалификации и блоками матчей. Копия только для чтения
-- (участник может лишь не учитывать её в статистике); правка или удаление
-- соревнования у ведущего пересобирают или удаляют копии. Гости ничего не
-- получают. Члены клуба видят список завершённых соревнований и места.
--
-- Аддитивно: новые колонки старым клиентам не нужны (training_pull отдаёт
-- строку целиком, неизвестные поля клиент хранит как есть).

-- 1. Колонки.
alter table public.training_session
  add column origin_comp_id uuid,
  add column stats_hidden boolean not null default false;
alter table public.training_block add column origin_comp_id uuid;
alter table public.training_end add column origin_comp_id uuid;
create index training_session_origin on public.training_session (origin_comp_id)
  where origin_comp_id is not null;
create index training_block_origin on public.training_block (origin_comp_id)
  where origin_comp_id is not null;
create index training_end_origin on public.training_end (origin_comp_id)
  where origin_comp_id is not null;

-- Итоговые места, которые посчитал телефон ведущего при «Завершить»:
-- [{entry_id, place}].
alter table public.training_comp
  add column results jsonb check (
    results is null
    or (jsonb_typeof(results) = 'array' and jsonb_array_length(results) <= 200));

-- 2. Детерминированный uuid из текста (md5): копия одной и той же строки
-- всегда получает тот же id.
create function nysana_private.uuid_from_text(p text) returns uuid
language sql immutable set search_path = '' as $$
  select md5(p)::uuid
$$;
revoke execute on function nysana_private.uuid_from_text(text) from public;

-- 3. Раздача копий соревнования [p_comp].
create function nysana_private.training_comp_publish(p_comp uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare
  c record;
  e record;
  m record;
  v_live boolean;
  v_club text;
  v_session uuid;
  v_block uuid;
  v_pos int;
  v_keep uuid[] := '{}';
  v_users uuid[] := '{}';
  v_side text;
  v_mine jsonb;
  v_theirs jsonb;
  v_other record;
  v_now timestamptz := now();
  i int;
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
    loop
      v_users := v_users || e.member_user_id;
      perform pg_advisory_xact_lock(
        hashtextextended('nysana.training:' || e.member_user_id::text, 0));
      -- Тренировка.
      v_session := nysana_private.uuid_from_text(c.id || ':' || e.id || ':' || e.member_user_id || ':session');
      v_keep := v_keep || v_session;
      insert into public.training_session as t
        (id, owner_id, started_at, ended_at, place, origin_comp_id, client_updated_at)
      values (v_session, e.member_user_id, c.started_at, greatest(c.finished_at, c.started_at),
              left(v_club, 200), c.id, v_now)
      on conflict (id) do update set
        started_at = excluded.started_at, ended_at = excluded.ended_at,
        place = excluded.place, -- Часы телефона участника могут спешить: копия всё равно новее.
        client_updated_at = greatest(excluded.client_updated_at,
                                     t.client_updated_at + interval '1 millisecond'),
        deleted_at = null
      where t.owner_id = excluded.owner_id;

      -- Квалификация.
      v_block := nysana_private.uuid_from_text(c.id || ':' || e.id || ':' || e.member_user_id || ':qual');
      v_keep := v_keep || v_block;
      insert into public.training_block as t
        (id, owner_id, session_id, position, kind, purpose, discipline_key, discipline_label,
         distance_m, scoring, arrows_per_end, planned_ends, origin_comp_id, client_updated_at)
      values (v_block, e.member_user_id, v_session, 1, 'ends', 'work', c.discipline_key,
              c.discipline_label, c.distance_m, c.scoring, c.arrows, c.ends, c.id, v_now)
      on conflict (id) do update set
        discipline_key = excluded.discipline_key, discipline_label = excluded.discipline_label,
        distance_m = excluded.distance_m, arrows_per_end = excluded.arrows_per_end,
        planned_ends = excluded.planned_ends, -- Часы телефона участника могут спешить: копия всё равно новее.
        client_updated_at = greatest(excluded.client_updated_at,
                                     t.client_updated_at + interval '1 millisecond')
      where t.owner_id = excluded.owner_id;
      for m in
        select x.* from public.training_comp_end x
         where x.entry_id = e.id and x.owner_id = c.owner_id and x.deleted_at is null
         order by x.end_no
      loop
        v_keep := v_keep || nysana_private.uuid_from_text(
          c.id || ':' || e.id || ':' || e.member_user_id || ':qual:' || m.end_no);
        insert into public.training_end as t
          (id, owner_id, block_id, position, arrows, hits, scores, origin_comp_id,
           client_updated_at)
        values (v_keep[cardinality(v_keep)], e.member_user_id, v_block, m.end_no, m.arrows,
                m.hits, m.scores, c.id, v_now)
        on conflict (id) do update set
          position = excluded.position, arrows = excluded.arrows, hits = excluded.hits,
          scores = excluded.scores, -- Часы телефона участника могут спешить: копия всё равно новее.
        client_updated_at = greatest(excluded.client_updated_at,
                                     t.client_updated_at + interval '1 millisecond')
        where t.owner_id = excluded.owner_id;
      end loop;

      -- Матчи сетки, где участник стрелял против соперника.
      v_pos := 1;
      for m in
        select x.* from public.training_comp_match x
         where x.comp_id = c.id and x.owner_id = c.owner_id and x.deleted_at is null
           and (x.entry_a = e.id or x.entry_b = e.id)
           and x.entry_a is not null and x.entry_b is not null
           and jsonb_array_length(x.ends_a) > 0
         order by x.round, x.slot
      loop
        v_pos := v_pos + 1;
        v_side := case when m.entry_a = e.id then 'a' else 'b' end;
        v_mine := case v_side when 'a' then m.ends_a else m.ends_b end;
        v_theirs := case v_side when 'a' then m.ends_b else m.ends_a end;
        select o.display_name,
               (select public.nysana_no_text(p.nysana_no)
                  from public.app_user u join public.person p on p.id = u.person_id
                 where u.id = o.member_user_id) as kz
          into v_other
          from public.training_comp_entry o
         where o.id = case v_side when 'a' then m.entry_b else m.entry_a end;
        v_block := nysana_private.uuid_from_text(
          c.id || ':' || e.id || ':' || e.member_user_id || ':match:' || m.round || ':' || m.slot);
        v_keep := v_keep || v_block;
        insert into public.training_block as t
          (id, owner_id, session_id, position, kind, purpose, discipline_key, discipline_label,
           distance_m, scoring, arrows_per_end, planned_ends, opponent_kind, opponent_name,
           opponent_person_id, shootoff_winner, origin_comp_id, client_updated_at)
        values (v_block, e.member_user_id, v_session, v_pos, 'match', 'work', c.discipline_key,
                c.discipline_label, c.distance_m, c.scoring, c.arrows, 3, 'person',
                left(v_other.display_name, 100), v_other.kz,
                case when m.shootoff_winner is null then null
                     when m.shootoff_winner = v_side then 'me' else 'opponent' end,
                c.id, v_now)
        on conflict (id) do update set
          position = excluded.position, opponent_name = excluded.opponent_name,
          opponent_person_id = excluded.opponent_person_id,
          shootoff_winner = excluded.shootoff_winner,
          -- Часы телефона участника могут спешить: копия всё равно новее.
        client_updated_at = greatest(excluded.client_updated_at,
                                     t.client_updated_at + interval '1 millisecond')
        where t.owner_id = excluded.owner_id;
        for i in 1 .. least(jsonb_array_length(v_mine), jsonb_array_length(v_theirs)) loop
          v_keep := v_keep || nysana_private.uuid_from_text(
            c.id || ':' || e.id || ':' || e.member_user_id || ':match:' || m.round || ':'
              || m.slot || ':' || i);
          insert into public.training_end as t
            (id, owner_id, block_id, position, arrows, hits, scores, opponent_hits,
             opponent_scores, origin_comp_id, client_updated_at)
          values (v_keep[cardinality(v_keep)], e.member_user_id, v_block, i, c.arrows,
                  (v_mine -> (i - 1) ->> 'hits')::smallint,
                  (select array_agg(x::smallint) from jsonb_array_elements_text(
                     v_mine -> (i - 1) -> 'scores') x),
                  (v_theirs -> (i - 1) ->> 'hits')::smallint,
                  (select array_agg(x::smallint) from jsonb_array_elements_text(
                     v_theirs -> (i - 1) -> 'scores') x),
                  c.id, v_now)
          on conflict (id) do update set
            hits = excluded.hits, scores = excluded.scores,
            opponent_hits = excluded.opponent_hits, opponent_scores = excluded.opponent_scores,
            -- Часы телефона участника могут спешить: копия всё равно новее.
        client_updated_at = greatest(excluded.client_updated_at,
                                     t.client_updated_at + interval '1 millisecond')
          where t.owner_id = excluded.owner_id;
        end loop;
      end loop;
    end loop;
  end if;

  -- Лишние копии (подход удалён, участник убран, соревнование удалено или
  -- снова не завершено) — удалены.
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
revoke execute on function nysana_private.training_comp_publish(uuid) from public;

-- 4. Отправка: та же функция (20261220000100_training_comp.sql, п. 3) с
-- копиями только для чтения, stats_hidden, results и раздачей в конце.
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

-- 5. Соревнования клуба для его членов: завершённые, новые сверху.
create function public.club_competitions(p_club uuid)
returns table (comp_id uuid, started_at timestamptz, finished_at timestamptz,
               discipline_key text, discipline_label text, distance_m numeric,
               entrants int, winner text)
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
                            where (r ->> 'place')::int = 1 limit 1))
      from public.training_comp c
     where c.club_id = p_club and c.status = 'finished' and c.deleted_at is null
     order by c.started_at desc;
end $$;
revoke execute on function public.club_competitions(uuid) from public, anon;
grant execute on function public.club_competitions(uuid) to authenticated;

-- Одно соревнование: участники с итогом квалификации, матчи сетки, места.
create function public.club_competition(p_comp uuid) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare
  c record;
begin
  select * into c from public.training_comp t
   where t.id = p_comp and t.status = 'finished' and t.deleted_at is null;
  if not found or not nysana_private.club_has(c.club_id, auth.uid()) then
    raise exception 'club_not_found' using errcode = 'P0001';
  end if;
  return jsonb_build_object(
    'comp_id', c.id, 'club_id', c.club_id, 'started_at', c.started_at,
    'finished_at', c.finished_at, 'discipline_key', c.discipline_key,
    'discipline_label', c.discipline_label, 'distance_m', c.distance_m,
    'ends', c.ends, 'arrows', c.arrows, 'bracket_size', c.bracket_size,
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
grant execute on function public.club_competition(uuid) to authenticated;

-- 6. Версия схемы: аддитивное изменение.
insert into public.platform_setting (key, value) values ('schema_version', '"4.16"')
  on conflict (key) do update set value = excluded.value;
