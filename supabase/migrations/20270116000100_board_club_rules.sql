-- nysana:migration expand
-- Правила общей доски и клуба (схема 4.50).
--
--   * Открытый тур: удалённая доска остаётся попыткой недели; порядок
--     попыток — по приходу серий на сервер, а не по часам телефона.
--   * Рекорд клуба — на доске или соревновании, где полный раунд есть
--     не меньше чем у трёх членов клуба (как в открытом туре).
--   * «Это не я»: человек убирает себя с чужой общей доски.
--   * Клуб: руководитель возвращает отклонённого или исключённого; клуб не
--     остаётся без руководителя; код приглашения — только через my_clubs;
--     соревнование «из доски» требует настоящую доску этого клуба.
--
-- Аддитивно: старые клиенты работают как прежде.

-- 1. «Это не я»: кто убрал себя с какой доски. Отдельно от строк ведущего:
-- если тот впишет человека снова, отказ остаётся в силе.
create table nysana_private.board_disown (
  comp_id uuid not null references public.training_comp (id) on delete cascade,
  user_id uuid not null references public.app_user (id) on delete cascade,
  at timestamptz not null default now(),
  primary key (comp_id, user_id)
);
revoke all on nysana_private.board_disown from public, anon, authenticated;

create function nysana_private.board_disowned(p_comp uuid, p_user uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (select 1 from nysana_private.board_disown d
                  where d.comp_id = p_comp and d.user_id = p_user)
$$;
revoke execute on function nysana_private.board_disowned(uuid, uuid) from public;

-- 2. Раздача копий доски: тело прежнее (20261226000100_training_board.sql,
-- п. 3), отказавшийся копию не получает.
create or replace function nysana_private.training_board_publish(p_comp uuid) returns void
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
  v_round int;
  v_planned int;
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
         and not nysana_private.board_disowned(c.id, x.member_user_id)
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
      insert into public.training_session as t
        (id, owner_id, started_at, ended_at, place, origin_comp_id, origin_kind,
         client_updated_at)
      values (v_session, e.member_user_id, c.started_at, greatest(c.finished_at, c.started_at),
              left(v_club, 200), c.id, 'board', v_now)
      on conflict (id) do update set
        started_at = excluded.started_at, ended_at = excluded.ended_at,
        place = excluded.place, origin_kind = excluded.origin_kind,
        -- Часы телефона участника могут спешить: копия всё равно новее.
        client_updated_at = greatest(excluded.client_updated_at,
                                     t.client_updated_at + interval '1 millisecond'),
        deleted_at = null
      where t.owner_id = excluded.owner_id;

      for v_round in
        select distinct d.round_no from public.training_comp_end d
         where d.entry_id = e.id and d.owner_id = c.owner_id and d.deleted_at is null
         order by d.round_no
      loop
        -- Серий в круге: последний круг — как у доски, прошлые — сколько
        -- записано у кого-нибудь.
        select greatest(case when v_round = c.rounds then c.ends else 0 end,
                        coalesce(max(d.end_no), 0))
          into v_planned
          from public.training_comp_end d
          join public.training_comp_entry x on x.id = d.entry_id
         where x.comp_id = c.id and d.owner_id = c.owner_id and d.round_no = v_round
           and d.deleted_at is null and x.deleted_at is null;
        v_block := nysana_private.uuid_from_text(
          c.id || ':' || e.id || ':' || e.member_user_id || ':round:' || v_round);
        v_keep := v_keep || v_block;
        insert into public.training_block as t
          (id, owner_id, session_id, position, kind, purpose, discipline_key, discipline_label,
           distance_m, scoring, arrows_per_end, planned_ends, origin_comp_id, client_updated_at)
        values (v_block, e.member_user_id, v_session, v_round, 'ends', 'work', c.discipline_key,
                c.discipline_label, c.distance_m, c.scoring, c.arrows, least(v_planned, 30),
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
          select d.* from public.training_comp_end d
           where d.entry_id = e.id and d.owner_id = c.owner_id and d.deleted_at is null
             and d.round_no = v_round
           order by d.end_no
        loop
          -- По id строки серии: удалённая и записанная заново серия получает
          -- новую копию (удалённые копии не воскресают, training_stamp).
          v_end := nysana_private.uuid_from_text(
            c.id || ':' || e.member_user_id || ':end:' || m.id);
          v_keep := v_keep || v_end;
          insert into public.training_end as t
            (id, owner_id, block_id, position, arrows, hits, scores, origin_comp_id,
             client_updated_at)
          values (v_end, e.member_user_id, v_block, m.end_no, m.arrows, m.hits, m.scores,
                  c.id, v_now)
          on conflict (id) do update set
            position = excluded.position, arrows = excluded.arrows, hits = excluded.hits,
            scores = excluded.scores,
            client_updated_at = greatest(excluded.client_updated_at,
                                         t.client_updated_at + interval '1 millisecond')
          where t.owner_id = excluded.owner_id;
        end loop;
      end loop;
    end loop;
  end if;

  -- Лишние копии (серия удалена, человека убрали с доски, доска удалена
  -- или снова открыта) — удалены.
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

create function public.training_board_disown(p_comp uuid) returns void
language plpgsql volatile security definer set search_path = '' as $$
declare
  v_me uuid := auth.uid();
begin
  -- Свою доску человек правит сам; чужая — та, где он вписан.
  if v_me is null or not exists (
       select 1 from public.training_comp c
         join public.training_comp_entry x on x.comp_id = c.id and x.owner_id = c.owner_id
        where c.id = p_comp and c.kind = 'board' and c.owner_id <> v_me
          and x.member_user_id = v_me) then
    raise exception 'board_not_found' using errcode = 'P0001';
  end if;
  insert into nysana_private.board_disown (comp_id, user_id) values (p_comp, v_me)
    on conflict do nothing;
  perform nysana_private.training_board_publish(p_comp);
end $$;
revoke execute on function public.training_board_disown(uuid) from public, anon;
grant execute on function public.training_board_disown(uuid) to authenticated;

-- 3. Когда серия впервые пришла на сервер. У прежних строк пусто: для них
-- порядок — по началу доски, как раньше.
alter table public.training_comp_end add column received_at timestamptz;
alter table public.training_comp_end alter column received_at set default now();

-- 4. Попытки открытого тура недель [p_from, p_to] (понедельники).
-- Попытка — член клуба (не гость), у которого на доске тура записана хоть
-- одна серия. Удаление попытку не отменяет:
--   * доску удалили — попытка есть у каждого, у кого было две серии и
--     больше (одна серия — могли ошибиться доской). Завершённая до удаления
--     доска остаётся в зачёте с теми сериями, что на ней были;
--   * человека убрали с доски — попытка есть, если у него были все 5 серий.
-- Порядок попыток — по приходу первой серии на сервер. Засчитана первая,
-- если доска завершена, у человека все 5 серий, на доске не меньше трёх
-- полных результатов членов клуба и оператор результат не снял. Отказ «Это
-- не я» — attempt = 0: не результат, не попытка и не свидетель.
create or replace function nysana_private.open_round_results(p_from date, p_to date)
returns table (week date, user_id uuid, person_id uuid, sex text, comp_id uuid,
               club_id uuid, hits int, attempt int, full_round boolean, witnesses int,
               finished boolean, excluded boolean, exclusion_reason text, counted boolean)
language sql stable security definer set search_path = '' as $$
  with d as (
    -- По серии — последняя её версия; удалённые вместе с доской тоже.
    select distinct on (x.id, d.end_no)
           c.id as comp_id, c.deleted_at is not null as board_gone,
           x.id as entry_id, x.member_user_id as user_id, x.deleted_at is not null as entry_gone,
           d.end_no, d.hits, d.deleted_at is not null as end_gone,
           min(coalesce(d.received_at, c.started_at)) over (partition by x.id) as at
      from public.training_comp c
      join public.training_comp_entry x on x.comp_id = c.id and x.owner_id = c.owner_id
      join public.training_comp_end d on d.entry_id = x.id and d.owner_id = c.owner_id
     where c.open_week between p_from and p_to and c.kind = 'board'
       and x.member_user_id is not null and d.round_no = 1 and d.end_no between 1 and 5
     order by x.id, d.end_no, d.deleted_at is not null, d.client_updated_at desc
  ), s as (
    select d.comp_id, d.entry_id, d.user_id, d.board_gone, d.entry_gone, min(d.at) as at,
           count(*) as n_all,
           count(*) filter (where d.board_gone or not (d.entry_gone or d.end_gone)) as n,
           coalesce(sum(d.hits)
             filter (where d.board_gone or not (d.entry_gone or d.end_gone)), 0) as hits,
           nysana_private.board_disowned(d.comp_id, d.user_id) as disowned
      from d group by d.comp_id, d.entry_id, d.user_id, d.board_gone, d.entry_gone
  ), e as (
    select s.* from s
     where case when s.board_gone then s.n_all >= 2
                when s.entry_gone then s.n_all = 5 and not exists (
                  select 1 from s o where o.comp_id = s.comp_id and o.user_id = s.user_id
                                      and not o.entry_gone)
                else s.n > 0 end
  ), b as (
    select c.id, c.open_week, c.club_id, c.started_at, c.status = 'finished' as finished,
           (select count(distinct w.user_id) from e w
             where w.comp_id = c.id and w.n = 5 and not w.disowned)::int as witnesses
      from public.training_comp c
     where c.id in (select e.comp_id from e)
  ), a as (
    select b.open_week as week, e.user_id, b.id as comp_id, b.club_id, e.hits::int as hits,
           e.n = 5 as full_round, b.witnesses, b.finished,
           case when e.disowned then 0 else
             row_number() over (partition by b.open_week, e.user_id, e.disowned
                                order by e.at, b.started_at, b.id, e.entry_id)::int
           end as attempt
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

-- Оператор видит и отказы: причина disowned.
create or replace function public.operator_open_round_week(p_week date default null) returns jsonb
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
             'reason', case when t.attempt = 0 then 'disowned'
                            when t.attempt > 1 then 'later_attempt'
                            else nysana_private.open_round_reason(
                                   t.finished, t.full_round, t.witnesses, t.excluded,
                                   t.sex) end,
             'exclusion_reason', t.exclusion_reason)
           || nysana_private.open_round_who(t.user_id, t.person_id, t.club_id, 'ru', true)
           order by t.sex, t.hits desc, t.attempt), '[]')
      from nysana_private.open_round_results(v_week, v_week) t));
end $$;

-- 5. Летопись рекордов клуба: тело прежнее (20270110000100, п. 1), в зачёт
-- идут доски и соревнования с тремя полными раундами разных членов клуба.
create or replace function nysana_private.club_record_log(p_club uuid)
returns table (
  holder text, category_key text, sex text, total int, at timestamptz, ref jsonb,
  kind text, until timestamptz, current boolean)
language sql stable security definer set search_path = '' as $$
  with att as (
    select x.member_user_id as user_id, rc.key as category_key, p.sex, c.finished_at,
           c.id as comp_id, c.kind as comp_kind, d.round_no,
           max(x.display_name) as display_name,
           sum(coalesce(d.hits::int,
                        (select sum(v)::int from unnest(d.scores) v)))::int as total
    from public.training_comp c
    join nysana_private.record_category rc
      on rc.key = c.discipline_key and rc.distance_m = c.distance_m
     and rc.arrows = c.arrows and rc.ends = c.ends
     and (rc.max_zone = 1) = (c.scoring = 'hits')
    join public.training_comp_entry x
      on x.comp_id = c.id and x.owner_id = c.owner_id and x.deleted_at is null
     and not x.guest and x.member_user_id is not null
     and not nysana_private.board_disowned(c.id, x.member_user_id)
    join public.training_comp_end d
      on d.entry_id = x.id and d.owner_id = c.owner_id and d.deleted_at is null
     and d.arrows = c.arrows
    join public.app_user u on u.id = x.member_user_id
    join public.person p on p.id = u.person_id
    where c.club_id = p_club and c.status = 'finished' and c.deleted_at is null
      and p.sex in ('m', 'f')
      and (c.scoring <> 'zones' or d.scores is not null)
      and (d.scores is null or (select max(v) from unnest(d.scores) v) <= rc.max_zone)
    group by x.member_user_id, rc.key, rc.ends, p.sex, c.finished_at, c.id, c.kind, d.round_no
    having count(distinct d.end_no) = rc.ends and count(*) = rc.ends
  )
  select l.*
  from nysana_private.record_log(array(
    select row(a.user_id::text, a.category_key, a.sex, a.total, a.finished_at,
               jsonb_build_object('comp', a.comp_id, 'comp_kind', a.comp_kind,
                                  'display_name', a.display_name))::nysana_private.record_attempt
    from att a
    where (select count(distinct w.user_id) from att w where w.comp_id = a.comp_id) >= 3)) l
$$;

-- 6. Отправка: та же функция (20270105000100_comp_ladder.sql, п. 2) с
-- проверкой доски, из которой сделано соревнование.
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
    -- Доски раньше соревнований из них: метка доски проверяется ниже.
    for v_row in select r from jsonb_array_elements(coalesce(p_changes -> v_key, '[]'))
                   with ordinality x (r, ord)
                  order by v_key = 'comps' and x.r ->> 'kind' is distinct from 'board', x.ord loop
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
          -- ставится при создании и не меняется. Метка годится, только если такая
          -- доска в клубе есть; иначе нужен ведущий.
          v_board := coalesce(
            (select c.origin_board_id from public.training_comp c
              where c.id = v_id::uuid and c.owner_id = v_owner),
            case when not exists (select 1 from public.training_comp c
                                   where c.id = v_id::uuid and c.owner_id = v_owner)
                 then (v_row ->> 'origin_board_id')::uuid end);
          perform nysana_private.training_comp_require_writer(v_club, v_owner,
            case when exists (select 1 from public.training_comp o
                               where o.id = v_board and o.club_id = v_club and o.kind = 'board')
                 then 'board' else v_kind end);
          if exists (select 1 from public.training_comp c
                      where c.id = v_id::uuid and c.owner_id = v_owner
                        and c.club_id is distinct from v_club) then
            raise exception 'training_invalid' using errcode = 'P0001';
          end if;
          insert into public.training_comp as t
            (id, owner_id, session_id, club_id, discipline_key, discipline_label, distance_m,
             ends, arrows, scoring, bracket_size, bronze, status, shootoffs, results,
             kind, rounds, origin_board_id, open_week, final_format, started_at, finished_at,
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
                 r.started_at,
                 r.finished_at, r.client_updated_at, r.deleted_at
            from jsonb_populate_record(null::public.training_comp, v_row) r
          on conflict (id) do update set
            session_id = excluded.session_id,
            discipline_key = excluded.discipline_key, discipline_label = excluded.discipline_label,
            distance_m = excluded.distance_m, ends = excluded.ends, arrows = excluded.arrows,
            scoring = excluded.scoring, bracket_size = excluded.bracket_size,
            bronze = excluded.bronze, status = excluded.status, shootoffs = excluded.shootoffs,
            results = excluded.results, rounds = excluded.rounds,
            final_format = excluded.final_format,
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

-- 7. Клуб: отклонённые и исключённые — видит и возвращает руководитель.
create function public.club_removed(p_club uuid)
returns table (user_id uuid, nysana_no text, display_name text, name_hidden boolean,
               removed_at timestamptz)
language plpgsql stable security definer set search_path = '' as $$
declare
  v_me uuid := nysana_private.club_require_head(p_club);
  v_locale text;
begin
  select u.locale into v_locale from public.app_user u where u.id = v_me;
  return query
    select m.user_id, public.nysana_no_text(p.nysana_no),
           case when nysana_private.name_hidden(p.id) then null
                else public.person_display_name(p.id, v_locale) end,
           nysana_private.name_hidden(p.id), m.decided_at
      from public.club_member m
      join public.app_user u on u.id = m.user_id
      join public.person p on p.id = u.person_id
     where m.club_id = p_club and m.status = 'removed'
     order by m.decided_at desc nulls last, m.user_id;
end $$;

create function public.club_restore(p_club uuid, p_user uuid) returns void
language plpgsql volatile security definer set search_path = '' as $$
begin
  perform nysana_private.club_require_head(p_club);
  update public.club_member set status = 'active', decided_at = now()
   where club_id = p_club and user_id = p_user and status = 'removed';
  if not found then
    raise exception 'club_not_found' using errcode = 'P0001';
  end if;
end $$;

do $$
declare
  f text;
begin
  foreach f in array array['club_removed(uuid)', 'club_restore(uuid, uuid)'] loop
    execute format('revoke execute on function public.%s from public, anon', f);
    execute format('grant execute on function public.%s to authenticated', f);
  end loop;
end $$;

-- 8. Клуб без руководителя: строка руководителя исчезла (человека
-- обезличили) — руководит ведущий, иначе тренер, иначе самый давний член.
create function nysana_private.club_ensure_head(p_club uuid) returns void
language sql volatile security definer set search_path = '' as $$
  update public.club_member m
     set roles = (select array_agg(distinct r order by r) from unnest(m.roles || '{head,leader}') r)
   where m.club_id = p_club
     and not exists (select 1 from public.club_member h
                      where h.club_id = p_club and 'head' = any (h.roles))
     and m.user_id = (
       select n.user_id from public.club_member n
        where n.club_id = p_club and n.status = 'active'
        order by 'leader' = any (n.roles) desc, 'coach' = any (n.roles) desc,
                 n.requested_at, n.user_id
        limit 1)
$$;
revoke execute on function nysana_private.club_ensure_head(uuid) from public;

create function nysana_private.club_head_gone() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  perform nysana_private.club_ensure_head(old.club_id);
  return null;
end $$;
revoke execute on function nysana_private.club_head_gone() from public;
create trigger club_head_gone after delete on public.club_member
  for each row when ('head' = any (old.roles))
  execute function nysana_private.club_head_gone();

select nysana_private.club_ensure_head(c.id) from public.club c;

-- 9. Код приглашения — через my_clubs (руководителю и ведущим).
revoke select on public.club from authenticated;
grant select (id, name, city, logo_url, region, created_at) on public.club to authenticated;

-- 10. Версия схемы: аддитивное изменение.
insert into public.platform_setting (key, value) values ('schema_version', '"4.50"')
  on conflict (key) do update set value = excluded.value;
