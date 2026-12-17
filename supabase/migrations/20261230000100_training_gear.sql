-- nysana:migration expand
-- «Мой лук» (задача T26 карты системы; дизайн одобрен Rakhat 2026-12-17,
-- docs/superpowers/specs/2026-12-17-gear-club-events-coach-design.md, часть A):
-- луки и наборы стрел лучника, журнал настройки лука, лук и набор у блока
-- тренировки. Строки — как у остального дневника: id клиента, «последний
-- выигрывает», пометка удаления, читает только владелец, пишет только
-- training_push.
--
-- Аддитивно: клиенты до этой версии пропускают неизвестные разделы pull, а
-- блок без bow_id/arrow_set_id остаётся как был.

-- 1. Луки. Тип — для подписи и будущих разрезов; сила натяжения в фунтах на
-- своей длине растяжки (в дюймах), обе по желанию.
create table public.training_bow (
  id uuid primary key,
  owner_id uuid not null references public.app_user (id) on delete cascade,
  name text not null check (char_length(btrim(name)) between 1 and 60),
  bow_type text check (bow_type in ('kazakh', 'turkish', 'korean', 'mongolian', 'other')),
  draw_lbs numeric(4, 1) check (draw_lbs between 5 and 200),
  draw_length_in numeric(3, 1) check (draw_length_in between 15 and 40),
  note text check (char_length(note) <= 500),
  -- В архиве: не предлагается в тренировке, история остаётся.
  archived boolean not null default false,
  client_updated_at timestamptz not null,
  deleted_at timestamptz,
  server_seq bigint not null,
  server_updated_at timestamptz not null default now(),
  unique (id, owner_id)
);
create index training_bow_seq on public.training_bow (owner_id, server_seq);

-- 2. Наборы стрел. Обязательны только название и число стрел.
create table public.training_arrow_set (
  id uuid primary key,
  owner_id uuid not null references public.app_user (id) on delete cascade,
  name text not null check (char_length(btrim(name)) between 1 and 60),
  arrow_count smallint not null check (arrow_count between 1 and 100),
  material text check (material in ('bamboo', 'wood', 'carbon', 'aluminium', 'other')),
  length_in numeric(3, 1) check (length_in between 15 and 40),
  spine text check (char_length(spine) between 1 and 20),
  point_grains smallint check (point_grains between 0 and 1000),
  note text check (char_length(note) <= 500),
  archived boolean not null default false,
  client_updated_at timestamptz not null,
  deleted_at timestamptz,
  server_seq bigint not null,
  server_updated_at timestamptz not null default now(),
  unique (id, owner_id)
);
create index training_arrow_set_seq on public.training_arrow_set (owner_id, server_seq);

-- 3. Журнал настройки лука: что поменял и когда. «До и после» считает
-- приложение по блокам с этим луком.
create table public.training_bow_change (
  id uuid primary key,
  owner_id uuid not null,
  bow_id uuid not null,
  changed_on date not null,
  param text not null check (param in ('brace_height', 'nock_point', 'string', 'draw_weight',
                                       'tiller', 'other')),
  value text check (char_length(btrim(value)) between 1 and 60),
  note text check (char_length(note) <= 500),
  client_updated_at timestamptz not null,
  deleted_at timestamptz,
  server_seq bigint not null,
  server_updated_at timestamptz not null default now(),
  unique (id, owner_id),
  foreign key (bow_id, owner_id) references public.training_bow (id, owner_id) on delete cascade
);
create index training_bow_change_seq on public.training_bow_change (owner_id, server_seq);
create index training_bow_change_bow on public.training_bow_change (bow_id);

-- 4. Лук и набор у блока: только свои.
alter table public.training_block
  add column bow_id uuid,
  add column arrow_set_id uuid,
  add foreign key (bow_id, owner_id) references public.training_bow (id, owner_id),
  add foreign key (arrow_set_id, owner_id) references public.training_arrow_set (id, owner_id);
create index training_block_bow on public.training_block (bow_id) where bow_id is not null;
create index training_block_arrow_set on public.training_block (arrow_set_id)
  where arrow_set_id is not null;

create trigger training_stamp before insert or update on public.training_bow
  for each row execute function nysana_private.training_stamp();
create trigger training_stamp before insert or update on public.training_arrow_set
  for each row execute function nysana_private.training_stamp();
create trigger training_stamp before insert or update on public.training_bow_change
  for each row execute function nysana_private.training_stamp();

alter table public.training_bow enable row level security;
alter table public.training_arrow_set enable row level security;
alter table public.training_bow_change enable row level security;
revoke all on public.training_bow, public.training_arrow_set, public.training_bow_change
  from anon, authenticated;
grant select on public.training_bow, public.training_arrow_set, public.training_bow_change
  to authenticated;
create policy training_owner_read on public.training_bow
  for select to authenticated using (owner_id = (select auth.uid()));
create policy training_owner_read on public.training_arrow_set
  for select to authenticated using (owner_id = (select auth.uid()));
create policy training_owner_read on public.training_bow_change
  for select to authenticated using (owner_id = (select auth.uid()));

-- 5. Обезличивание (operator_anonymize_person) гасит вход так же, как мягкое
-- удаление GoTrue: auth.users.deleted_at. Тогда же уходит снаряжение —
-- триггер, а не правка функции обезличивания, чтобы не переписывать её тело.
-- Блоки тренировок к этому моменту уже удалены функцией.
create function nysana_private.training_gear_purge() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  update public.training_block b set bow_id = null, arrow_set_id = null
   where b.owner_id = new.id and (b.bow_id is not null or b.arrow_set_id is not null);
  delete from public.training_bow_change t where t.owner_id = new.id;
  delete from public.training_bow t where t.owner_id = new.id;
  delete from public.training_arrow_set t where t.owner_id = new.id;
  return null;
end $$;
revoke execute on function nysana_private.training_gear_purge() from public;
create trigger training_gear_purge after update of deleted_at on auth.users
  for each row when (old.deleted_at is null and new.deleted_at is not null)
  execute function nysana_private.training_gear_purge();

-- 6. Отправка: та же функция (20261229000100_board_bracket.sql, п. 3),
-- разделы bows, arrow_sets, bow_changes; у блока — bow_id, arrow_set_id
-- (в копии клубного соревнования — только они).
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
             kind, rounds, origin_board_id, started_at, finished_at, client_updated_at,
             deleted_at)
          select r.id, v_owner, r.session_id, r.club_id, r.discipline_key, r.discipline_label,
                 r.distance_m, r.ends, r.arrows, r.scoring, r.bracket_size,
                 coalesce(r.bronze, true), coalesce(r.status, 'qual'),
                 coalesce(r.shootoffs, '[]'), r.results, v_kind, coalesce(r.rounds, 1),
                 v_board, r.started_at, r.finished_at, r.client_updated_at, r.deleted_at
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



-- 7. Получение: + три раздела (тело как в 20261220000100_training_comp.sql, п. 4).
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
    select 'bows', t.server_seq, to_jsonb(t) - 'owner_id'
      from public.training_bow t
     where t.owner_id = v_owner and t.server_seq > coalesce(p_after, 0)
    union all
    select 'arrow_sets', t.server_seq, to_jsonb(t) - 'owner_id'
      from public.training_arrow_set t
     where t.owner_id = v_owner and t.server_seq > coalesce(p_after, 0)
    union all
    select 'bow_changes', t.server_seq, to_jsonb(t) - 'owner_id'
      from public.training_bow_change t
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
    union all
    select 'drill_log', t.server_seq, to_jsonb(t) - 'owner_id'
      from public.training_drill_log t
     where t.owner_id = v_owner and t.server_seq > coalesce(p_after, 0)
    union all
    select 'comps', t.server_seq, to_jsonb(t) - 'owner_id'
      from public.training_comp t
     where t.owner_id = v_owner and t.server_seq > coalesce(p_after, 0)
    union all
    select 'comp_entries', t.server_seq, to_jsonb(t) - 'owner_id'
      from public.training_comp_entry t
     where t.owner_id = v_owner and t.server_seq > coalesce(p_after, 0)
    union all
    select 'comp_ends', t.server_seq, to_jsonb(t) - 'owner_id'
      from public.training_comp_end t
     where t.owner_id = v_owner and t.server_seq > coalesce(p_after, 0)
    union all
    select 'comp_matches', t.server_seq, to_jsonb(t) - 'owner_id'
      from public.training_comp_match t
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


-- 8. Версия схемы: аддитивное изменение.
insert into public.platform_setting (key, value) values ('schema_version', '"4.33"')
  on conflict (key) do update set value = excluded.value;
