-- nysana:migration expand
-- Клубное соревнование (третья волна, часть 2, T33; спецификация
-- docs/superpowers/specs/2026-12-14-training-wave3-club-design.md).
-- Соревнование лежит в данных ведущего и ходит каналом тренировок (офлайн):
-- training_comp (настройки, перестрелки), training_comp_entry (участники:
-- член клуба или гость по имени), training_comp_end (подходы квалификации),
-- training_comp_match (матчи сетки, подходы сторон в jsonb).
--
-- Сервер принимает строки соревнования, только пока владелец — активный
-- глава или ведущий клуба (иначе club_not_leader); участник-член должен
-- быть активным членом этого клуба (иначе club_not_member).
-- Аддитивно: клиенты после 20261215 пропускают неизвестные таблицы.

-- 1. Таблицы.
create table public.training_comp (
  id uuid primary key,
  owner_id uuid not null references public.app_user (id) on delete cascade,
  -- Тренировка ведущего, в которой шёл вечер (необязательно).
  session_id uuid,
  club_id uuid not null references public.club (id),
  discipline_key text check (discipline_key ~ '^[a-z][a-z0-9_]{0,63}$'),
  discipline_label text check (char_length(discipline_label) <= 100),
  distance_m numeric(5, 1) check (distance_m > 0 and distance_m <= 150),
  -- Квалификация: подходов и стрел в подходе.
  ends smallint not null check (ends between 1 and 30),
  arrows smallint not null check (arrows between 1 and 36),
  scoring text not null check (scoring in ('hits', 'zones')),
  bracket_size smallint not null check (bracket_size in (4, 8, 16)),
  bronze boolean not null default true,
  status text not null default 'qual'
    check (status in ('qual', 'shootoff', 'bracket', 'finished')),
  -- Круги перестрелки на черте: [{arrows: {entry_id: очки}, closest}].
  shootoffs jsonb not null default '[]'
    check (jsonb_typeof(shootoffs) = 'array' and jsonb_array_length(shootoffs) <= 200),
  started_at timestamptz not null,
  finished_at timestamptz,
  client_updated_at timestamptz not null,
  deleted_at timestamptz,
  server_seq bigint not null,
  server_updated_at timestamptz not null default now(),
  unique (id, owner_id),
  foreign key (session_id, owner_id) references public.training_session (id, owner_id),
  check ((status = 'finished') = (finished_at is not null))
);
create index training_comp_seq on public.training_comp (owner_id, server_seq);
create index training_comp_club on public.training_comp (club_id);

create table public.training_comp_entry (
  id uuid primary key,
  owner_id uuid not null,
  comp_id uuid not null,
  -- Член клуба (его результат потом уйдёт в его тренировки) или гость.
  member_user_id uuid references public.app_user (id) on delete set null,
  display_name text not null check (char_length(btrim(display_name)) between 1 and 100),
  guest boolean not null,
  -- Посев в сетке (1 — первый); null — не прошёл или сетки ещё нет.
  seed smallint check (seed between 1 and 16),
  client_updated_at timestamptz not null,
  deleted_at timestamptz,
  server_seq bigint not null,
  server_updated_at timestamptz not null default now(),
  unique (id, owner_id),
  foreign key (comp_id, owner_id) references public.training_comp (id, owner_id) on delete cascade,
  check (guest = (member_user_id is null))
);
create index training_comp_entry_seq on public.training_comp_entry (owner_id, server_seq);
create index training_comp_entry_comp on public.training_comp_entry (comp_id);
create index training_comp_entry_member on public.training_comp_entry (member_user_id)
  where member_user_id is not null;

create table public.training_comp_end (
  id uuid primary key,
  owner_id uuid not null,
  entry_id uuid not null,
  end_no smallint not null check (end_no between 1 and 30),
  arrows smallint not null check (arrows between 1 and 36),
  -- Ровно одно из двух, по scoring соревнования (как training_end).
  hits smallint check (hits between 0 and arrows),
  scores smallint[] check (
    array_ndims(scores) = 1
    and cardinality(scores) = arrows
    and scores operator(pg_catalog.<@) '{0,1,2,3,4,5,6,7,8,9,10}'::smallint[]),
  client_updated_at timestamptz not null,
  deleted_at timestamptz,
  server_seq bigint not null,
  server_updated_at timestamptz not null default now(),
  foreign key (entry_id, owner_id) references public.training_comp_entry (id, owner_id) on delete cascade,
  check ((hits is null) <> (scores is null))
);
create index training_comp_end_seq on public.training_comp_end (owner_id, server_seq);
create index training_comp_end_entry on public.training_comp_end (entry_id);

create table public.training_comp_match (
  id uuid primary key,
  owner_id uuid not null,
  comp_id uuid not null,
  -- Круг (0 — первый) и место в нём; матч за 3-е — последний круг, место 1.
  round smallint not null check (round between 0 and 4),
  slot smallint not null check (slot between 0 and 7),
  entry_a uuid,
  entry_b uuid,
  -- Подходы сторон по порядку: [{hits} | {scores: [...]}], не больше трёх.
  ends_a jsonb not null default '[]'
    check (jsonb_typeof(ends_a) = 'array' and jsonb_array_length(ends_a) <= 3),
  ends_b jsonb not null default '[]'
    check (jsonb_typeof(ends_b) = 'array' and jsonb_array_length(ends_b) <= 3),
  shootoff_winner text check (shootoff_winner in ('a', 'b')),
  client_updated_at timestamptz not null,
  deleted_at timestamptz,
  server_seq bigint not null,
  server_updated_at timestamptz not null default now(),
  foreign key (comp_id, owner_id) references public.training_comp (id, owner_id) on delete cascade,
  foreign key (entry_a, owner_id) references public.training_comp_entry (id, owner_id),
  foreign key (entry_b, owner_id) references public.training_comp_entry (id, owner_id)
);
create index training_comp_match_seq on public.training_comp_match (owner_id, server_seq);
create index training_comp_match_comp on public.training_comp_match (comp_id);

create trigger training_stamp before insert or update on public.training_comp
  for each row execute function nysana_private.training_stamp();
create trigger training_stamp before insert or update on public.training_comp_entry
  for each row execute function nysana_private.training_stamp();
create trigger training_stamp before insert or update on public.training_comp_end
  for each row execute function nysana_private.training_stamp();
create trigger training_stamp before insert or update on public.training_comp_match
  for each row execute function nysana_private.training_stamp();

-- Подход квалификации — в форме счёта соревнования (hits или scores).
create function nysana_private.training_comp_end_guard() returns trigger
language plpgsql security definer set search_path = '' as $$
declare
  v_scoring text;
begin
  select c.scoring into v_scoring
    from public.training_comp_entry e
    join public.training_comp c on c.id = e.comp_id
   where e.id = new.entry_id;
  if (v_scoring = 'zones') <> (new.scores is not null) then
    raise exception 'training_invalid' using errcode = 'P0001';
  end if;
  return new;
end $$;
revoke execute on function nysana_private.training_comp_end_guard() from public;
create trigger training_comp_end_guard before insert or update on public.training_comp_end
  for each row execute function nysana_private.training_comp_end_guard();

-- 2. Права — как у остальных таблиц дневника: читает только владелец.
alter table public.training_comp enable row level security;
alter table public.training_comp_entry enable row level security;
alter table public.training_comp_end enable row level security;
alter table public.training_comp_match enable row level security;
revoke all on public.training_comp, public.training_comp_entry, public.training_comp_end,
  public.training_comp_match from anon, authenticated;
grant select on public.training_comp, public.training_comp_entry, public.training_comp_end,
  public.training_comp_match to authenticated;
create policy training_owner_read on public.training_comp
  for select to authenticated using (owner_id = (select auth.uid()));
create policy training_owner_read on public.training_comp_entry
  for select to authenticated using (owner_id = (select auth.uid()));
create policy training_owner_read on public.training_comp_end
  for select to authenticated using (owner_id = (select auth.uid()));
create policy training_owner_read on public.training_comp_match
  for select to authenticated using (owner_id = (select auth.uid()));

-- Помощники отправки.
create function nysana_private.training_comp_club(p_comp uuid, p_owner uuid) returns uuid
language sql stable security definer set search_path = '' as $$
  select c.club_id from public.training_comp c where c.id = p_comp and c.owner_id = p_owner
$$;
revoke execute on function nysana_private.training_comp_club(uuid, uuid) from public;

create function nysana_private.training_comp_require_leader(p_club uuid, p_owner uuid)
returns void language plpgsql stable security definer set search_path = '' as $$
begin
  -- Нет соревнования (родителя) — пусть решит внешний ключ.
  if p_club is null then
    return;
  end if;
  if not (nysana_private.club_has(p_club, p_owner, 'leader')
          or nysana_private.club_has(p_club, p_owner, 'head')) then
    raise exception 'club_not_leader' using errcode = 'P0001';
  end if;
end $$;
revoke execute on function nysana_private.training_comp_require_leader(uuid, uuid) from public;

-- 3. Отправка: та же функция (20261218000100_training_mood_scale.sql, п. 2)
-- с разделами comps, comp_entries, comp_ends, comp_matches после drill_log.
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
          insert into public.training_session as t
            (id, owner_id, started_at, ended_at, place, before_competition, tournament_id,
             competition_label, mood, mood_before, mood_after, note, template_id,
             client_updated_at, deleted_at)
          select r.id, v_owner, r.started_at, r.ended_at, r.place,
                 coalesce(r.before_competition, false), r.tournament_id, r.competition_label,
                 r.mood, r.mood_before, r.mood_after, r.note, r.template_id,
                 r.client_updated_at, r.deleted_at
            from jsonb_populate_record(null::public.training_session, v_row) r
          on conflict (id) do update set
            started_at = excluded.started_at, ended_at = excluded.ended_at,
            place = excluded.place, before_competition = excluded.before_competition,
            tournament_id = excluded.tournament_id, competition_label = excluded.competition_label,
            mood = excluded.mood, mood_before = excluded.mood_before,
            mood_after = excluded.mood_after, note = excluded.note,
            template_id = excluded.template_id,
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
             ends, arrows, scoring, bracket_size, bronze, status, shootoffs, started_at,
             finished_at, client_updated_at, deleted_at)
          select r.id, v_owner, r.session_id, r.club_id, r.discipline_key, r.discipline_label,
                 r.distance_m, r.ends, r.arrows, r.scoring, r.bracket_size,
                 coalesce(r.bronze, true), coalesce(r.status, 'qual'),
                 coalesce(r.shootoffs, '[]'), r.started_at, r.finished_at,
                 r.client_updated_at, r.deleted_at
            from jsonb_populate_record(null::public.training_comp, v_row) r
          on conflict (id) do update set
            session_id = excluded.session_id,
            discipline_key = excluded.discipline_key, discipline_label = excluded.discipline_label,
            distance_m = excluded.distance_m, ends = excluded.ends, arrows = excluded.arrows,
            scoring = excluded.scoring, bracket_size = excluded.bracket_size,
            bronze = excluded.bronze, status = excluded.status, shootoffs = excluded.shootoffs,
            started_at = excluded.started_at, finished_at = excluded.finished_at,
            client_updated_at = excluded.client_updated_at, deleted_at = excluded.deleted_at
          where t.owner_id = v_owner;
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

  return jsonb_build_object('server_now', now(), 'rejected', v_rejected);
end $$;
revoke execute on function public.training_push(jsonb) from public, anon;
grant execute on function public.training_push(jsonb) to authenticated;

-- 4. Получение: та же функция (20261217000100_training_drill_log.sql, п. 4)
-- с четырьмя таблицами соревнования.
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

-- 5. Версия схемы: аддитивное изменение.
insert into public.platform_setting (key, value) values ('schema_version', '"4.15"')
  on conflict (key) do update set value = excluded.value;
