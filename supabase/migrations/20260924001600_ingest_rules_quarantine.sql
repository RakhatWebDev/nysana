-- nysana:migration expand
-- rules.approve (§3.3), переутверждение (§4.6), разбор карантина (§2.8;
-- решения плана 2, 12, 13). Событие, принятое из карантина
-- (quarantine_outcome accept), действует наравне с accepted: запросы
-- «только accepted» предыдущих задач переопределены через admitted.

-- принято при получении или принято из карантина
create function nysana_private.admitted(l public.event_log) returns boolean
language sql stable security definer set search_path = '' as $$
  select l.ingest_status = 'accepted'
    or (l.ingest_status = 'quarantined' and exists (
          select 1 from public.quarantine_outcome q
          where q.event_id = l.event_id and q.outcome = 'accept'))
$$;
revoke execute on function nysana_private.admitted(public.event_log) from public;

-- то же, что в задаче 13, через admitted
create or replace function nysana_private.in_force(l public.event_log) returns boolean
language sql stable security definer set search_path = '' as $$
  select nysana_private.admitted(l)
    and not exists (
      select 1 from public.event_log v
      where v.supersedes_event_id = l.event_id and v.type = 'score.voided'
        and nysana_private.admitted(v))
$$;
revoke execute on function nysana_private.in_force(public.event_log) from public;

create function nysana_private.quarantine_selection(e public.event_log)
returns setof public.event_log language sql stable security definer set search_path = '' as $$
  select l.* from public.event_log l
  where l.tournament_id = e.tournament_id
    and l.ingest_status = 'quarantined'
    and not exists (select 1 from public.quarantine_outcome q where q.event_id = l.event_id)
    and (not (e.payload ? 'event_ids') or l.event_id in (
          select x::uuid from jsonb_array_elements_text(e.payload -> 'event_ids') x))
    and (e.payload #>> '{filter,device_id}' is null
         or l.device_id = (e.payload #>> '{filter,device_id}')::uuid)
    and (e.payload #>> '{filter,lease_id}' is null
         or l.lease_id = (e.payload #>> '{filter,lease_id}')::uuid)
    and (e.payload #>> '{filter,client_seq_from}' is null
         or l.client_seq >= (e.payload #>> '{filter,client_seq_from}')::bigint)
    and (e.payload #>> '{filter,client_seq_to}' is null
         or l.client_seq <= (e.payload #>> '{filter,client_seq_to}')::bigint)
    and (e.payload #>> '{filter,reason_code}' is null
         or l.ingest_reason = e.payload #>> '{filter,reason_code}')
  order by l.seq
$$;
revoke execute on function nysana_private.quarantine_selection(public.event_log) from public;

create function nysana_private.reapproval_stages(p_td uuid) returns setof public.stage
language sql stable security definer set search_path = '' as $$
  select s.* from public.stage s
  join public.competition c on c.id = s.competition_id
  where c.tournament_discipline_id = p_td
$$;
revoke execute on function nysana_private.reapproval_stages(uuid) from public;

-- Решение плана 12: этапы выбранных событий FOR UPDATE строго в порядке id,
-- затем их единицы в порядке id. Выпуск правил трогает дисциплину и все её
-- этапы (порядок как у discipline_stages: дисциплина, затем этапы); выпуск
-- события матча пересчитывает все единицы матча — они в том же наборе.
-- Возвращает выборку, зафиксированную под блокировками (ревью 1): события
-- предварительной выборки, у которых всё ещё нет исхода, в порядке seq.
-- Условия и применение разбора работают только с ней, фильтр больше не
-- пересчитывается.
drop function nysana_private.lock_quarantine(public.event_log);
create function nysana_private.lock_quarantine(e public.event_log) returns uuid[]
language plpgsql security definer set search_path = '' as $$
declare
  v_pre public.event_log[];
  v_tds uuid[];
begin
  select coalesce(array_agg(q order by q.seq), '{}') into v_pre
  from nysana_private.quarantine_selection(e) q;
  select coalesce(array_agg(distinct (q.payload ->> 'tournament_discipline_id')::uuid), '{}')
  into v_tds
  from unnest(v_pre) q
  where q.type in ('rules.approve', 'rules.reapproval_signed');
  perform 1 from public.tournament_discipline td
  where td.id = any (v_tds) and td.tournament_id = e.tournament_id
  order by td.id for update;
  perform 1 from public.stage s
  where s.id in (select q.stage_id from unnest(v_pre) q)
     or s.id in (select r.id from unnest(v_tds) t (id), nysana_private.reapproval_stages(t.id) r)
  order by s.id for update;
  perform 1 from public.result_unit u
  where u.id in (select q.unit_id from unnest(v_pre) q)
     or u.match_id in (select m.match_id from unnest(v_pre) q
                       join public.result_unit m on m.id = q.unit_id
                       where q.level = 'match')
  order by u.id for update;
  return array(
    select l.event_id from public.event_log l
    where l.event_id in (select q.event_id from unnest(v_pre) q)
      and not exists (select 1 from public.quarantine_outcome o where o.event_id = l.event_id)
    order by l.seq);
end $$;
revoke execute on function nysana_private.lock_quarantine(public.event_log) from public;

create or replace function nysana_private.ingest_lock(e public.event_log, ctx jsonb) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  v_class text;
  v_stage public.stage;
  v_unit uuid := (ctx ->> 'unit_id')::uuid;
  v_match uuid;
  v_td uuid := (e.payload ->> 'tournament_discipline_id')::uuid;
begin
  select r.lock_class into v_class from public.event_type_rule r where r.type = e.type;
  if v_class = 'by_target' then
    v_class := case ctx ->> 'level' when 'unit' then 'unit'
                                    when 'match' then 'match_units'
                                    else 'stage_exclusive' end;
  end if;
  if v_class = 'unit' then
    select * into v_stage from public.stage s where s.id = e.stage_id for share;
    if v_unit is null and ctx ? 'unit_kind' then
      v_unit := nysana_private.ensure_unit(e.stage_id, e.tournament_id, ctx);
    end if;
    if v_unit is null then
      raise exception 'unit_required' using errcode = 'P0001';
    end if;
    perform 1 from public.result_unit u where u.id = v_unit for update;
  elsif v_class = 'match_units' then
    select * into v_stage from public.stage s where s.id = e.stage_id for share;
    if v_unit is null and ctx ? 'unit_kind' then
      v_unit := nysana_private.ensure_unit(e.stage_id, e.tournament_id, ctx);
    end if;
    if v_unit is null then
      raise exception 'unit_required' using errcode = 'P0001';
    end if;
    v_match := coalesce((ctx ->> 'match_id')::uuid,
      (select u.match_id from public.result_unit u where u.id = v_unit));
    perform 1 from public.result_unit u where u.match_id = v_match order by u.id for update;
  elsif v_class = 'stage_exclusive' then
    select * into v_stage from public.stage s where s.id = e.stage_id for update;
  elsif v_class = 'timer' then
    -- этап FOR UPDATE сразу: счётчик этапа (ingest_counters) обновляет эту
    -- строку, повышение FOR SHARE → UPDATE дало бы взаимную блокировку
    select * into v_stage from public.stage s where s.id = e.stage_id for update;
    perform 1 from public.live_timer t where t.stage_id = e.stage_id for update;
  elsif v_class = 'discipline_row' then
    perform 1 from public.tournament_discipline td where td.id = v_td for update;
  elsif v_class = 'discipline_stages' then
    perform 1 from public.tournament_discipline td where td.id = v_td for update;
    perform 1 from public.stage s
      join public.competition c on c.id = s.competition_id
      where c.tournament_discipline_id = v_td
      order by s.id for update of s;
  elsif v_class = 'quarantine' then
    -- выборка разбора фиксируется один раз, под блокировками (ревью 1)
    return ctx || jsonb_build_object('unit_id', v_unit,
      'quarantine_ids', to_jsonb(nysana_private.lock_quarantine(e)));
  end if;
  return ctx || jsonb_build_object('unit_id', v_unit);
end $$;
revoke execute on function nysana_private.ingest_lock(public.event_log, jsonb) from public;

-- Решение плана 2: при accept условия события проверяются заново, под
-- блокировками разбора. Возвращает контекст события; отказ — в ключе reject.
-- Событие этапа, который уже не open, не принимается (stage_not_open): разбор
-- не открывает закрытый этап; события цикла этапа проверяют состояние сами,
-- stage.protest_window_changed — как живое (только начатый этап).
-- Карантинный вердикт повторной проверки не мешает — решение главного судьи
-- и есть основание (§2.6), кроме certification.revoked: закрытый этап
-- открывает только решение окончательной инстанции (authority_required).
create function nysana_private.quarantine_recheck(l public.event_log) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  v_ctx jsonb;
  v_verdict nysana_private.verdict;
begin
  -- вложенный разбор не выпускается (ревью 1): его выборка уже не та, что
  -- видел автор, и повторный разбор тех же событий зацикливался
  if l.type = 'quarantine.resolved' then
    return '{"reject": "resolution_not_releasable"}'::jsonb;
  end if;
  v_ctx := nysana_private.ingest_resolve(l) || jsonb_build_object('internal', false);
  if v_ctx ? 'reject' then
    return v_ctx;
  end if;
  if l.stage_id is not null
     and l.type not in ('stage.scoring_closed', 'stage.validated', 'stage.certified',
                        'stage.published', 'certification.revoked', 'stage.legacy_certified',
                        'stage.protest_window_changed')
     and exists (select 1 from public.stage s where s.id = l.stage_id and s.lifecycle <> 'open') then
    return v_ctx || '{"reject": "stage_not_open"}';
  end if;
  -- подпись прошлого цикла сертификации (до повторной валидации) не в счёт
  if l.type = 'stage.certified'
     and l.stage_event_no <= nysana_private.cert_cycle_start(l.stage_id) then
    return v_ctx || '{"reject": "stage_not_validated"}';
  end if;
  v_verdict := nysana_private.ingest_conditions(l, v_ctx);
  if v_verdict.reject is not null then
    return v_ctx || jsonb_build_object('reject', v_verdict.reject);
  end if;
  if v_verdict.quarantine is not null and l.type = 'certification.revoked' then
    return v_ctx || jsonb_build_object('reject', v_verdict.quarantine);
  end if;
  return v_ctx;
end $$;
revoke execute on function nysana_private.quarantine_recheck(public.event_log) from public;

create or replace function nysana_private.cond_rules_quarantine(e public.event_log, ctx jsonb)
returns nysana_private.verdict language plpgsql security definer set search_path = '' as $$
declare
  td public.tournament_discipline;
  v_signers text[];
begin
  if e.type = 'quarantine.resolved' then
    if coalesce(jsonb_array_length(ctx -> 'quarantine_ids'), 0) = 0 then
      return ('nothing_to_resolve', null)::nysana_private.verdict;
    end if;
    return (null, null)::nysana_private.verdict;
  end if;
  select * into td from public.tournament_discipline t
  where t.id = (e.payload ->> 'tournament_discipline_id')::uuid;
  if e.type = 'rules.approve' then
    if td.approved_event_id is not null then
      return ('rules_already_approved', null)::nysana_private.verdict;
    end if;
    if td.params_validated_hash is null or td.params_errors is not null
       or td.params_validated_hash <> e.payload ->> 'rules_hash' then
      return ('params_not_validated', null)::nysana_private.verdict;
    end if;
  elsif e.type = 'rules.reapproval_signed' then
    if td.approved_event_id is null then
      return ('rules_not_approved', null)::nysana_private.verdict;
    end if;
    if (e.payload ->> 'from_version')::int <> td.format_version then
      return ('reapproval_from_mismatch', null)::nysana_private.verdict;
    end if;
    select array(select jsonb_array_elements_text(t.settings #> '{reapproval,signer_roles}'))
    into v_signers from public.tournament t where t.id = e.tournament_id;
    if not (nysana_private.role_keys(e.tournament_id, e.author_person_id, e.server_received_at)
            && v_signers) then
      return ('not_signer', null)::nysana_private.verdict;
    end if;
    if exists (select 1 from public.event_log l
               where l.type = 'rules.reapproval_signed' and nysana_private.admitted(l)
                 and l.tournament_id = e.tournament_id
                 and l.payload ->> 'tournament_discipline_id' = e.payload ->> 'tournament_discipline_id'
                 and l.payload ->> 'from_version' = e.payload ->> 'from_version'
                 and l.payload ->> 'to_version' = e.payload ->> 'to_version'
                 and l.author_person_id = e.author_person_id) then
      return ('duplicate_signature', null)::nysana_private.verdict;
    end if;
    -- §4.6, решение плана 13: затронут certified/published этап — нужно
    -- решение окончательной инстанции; без него событие отклоняется
    if exists (select 1 from nysana_private.reapproval_stages(td.id) s
               where s.lifecycle in ('certified', 'published'))
       and not (nysana_private.final_instance_ok(e)
                -- решение — по этапу этой дисциплины (ревью 1)
                and exists (select 1 from public.event_log a
                            where a.event_id = e.authority_ref
                              and a.stage_id in (select s.id from nysana_private.reapproval_stages(td.id) s))) then
      return ('authority_required', null)::nysana_private.verdict;
    end if;
  end if;
  return (null, null)::nysana_private.verdict;
end $$;
revoke execute on function nysana_private.cond_rules_quarantine(public.event_log, jsonb) from public;

create or replace function nysana_private.apply_rules_quarantine(e public.event_log, ctx jsonb)
returns void language plpgsql security definer set search_path = '' as $$
declare
  v_td uuid := (e.payload ->> 'tournament_discipline_id')::uuid;
  v_signed int;
  l public.event_log;
  v_ctx jsonb;
  v_reason text;
  v_outcome text;
begin
  if e.type = 'rules.approve' then
    update public.tournament_discipline
    set rules_hash = e.payload ->> 'rules_hash', approved_event_id = e.event_id
    where id = v_td;
  elsif e.type = 'rules.reapproval_signed' then
    select count(distinct p) into v_signed from (
      select l2.author_person_id p from public.event_log l2
      where l2.type = 'rules.reapproval_signed' and nysana_private.admitted(l2)
        and l2.tournament_id = e.tournament_id
        and l2.payload ->> 'tournament_discipline_id' = e.payload ->> 'tournament_discipline_id'
        and l2.payload ->> 'from_version' = e.payload ->> 'from_version'
        and l2.payload ->> 'to_version' = e.payload ->> 'to_version'
      union all select e.author_person_id) sig;
    if v_signed >= 2 then
      -- задание воркеру: пересчёт и rules_change_report (§4.6, §5.3); в
      -- scope — затронутые этапы с их состоянием до отката
      insert into public.recompute_job (scope, reason, priority, requested_by)
      select jsonb_build_object(
               'tournament_discipline_id', v_td,
               'from_version', (e.payload ->> 'from_version')::int,
               'to_version', (e.payload ->> 'to_version')::int,
               'reapproval_event_id', e.event_id,
               'stages', coalesce(jsonb_agg(jsonb_build_object(
                 'stage_id', s.id, 'lifecycle_before', s.lifecycle) order by s.id), '[]'::jsonb)),
             'rules_reapproved', 100, e.author_user_id
      from nysana_private.reapproval_stages(v_td) s;
      update public.tournament_discipline
      set format_version = (e.payload ->> 'to_version')::int where id = v_td;
      update public.stage set lifecycle = 'open'
      where id in (select s.id from nysana_private.reapproval_stages(v_td) s)
        and lifecycle in ('validated', 'certified', 'published');
    end if;
  elsif e.type = 'quarantine.resolved' then
    for l in select q.* from public.event_log q
             where q.event_id in (select x::uuid from jsonb_array_elements_text(ctx -> 'quarantine_ids') x)
             order by q.seq loop
      -- исход мог появиться после открытия цикла
      continue when exists (select 1 from public.quarantine_outcome o where o.event_id = l.event_id);
      v_ctx := null;
      v_reason := null;
      v_outcome := 'reject';
      if e.payload ->> 'outcome' = 'accept' then
        v_ctx := nysana_private.quarantine_recheck(l);
        v_reason := v_ctx ->> 'reject';
        if v_reason is null then
          v_outcome := 'accept';
        end if;
      end if;
      -- исход пишется до применения: в запросах admitted событие уже в силе
      insert into public.quarantine_outcome (event_id, resolution_event_id, tournament_id, org_id, outcome, reason)
      values (l.event_id, e.event_id, e.tournament_id, e.org_id, v_outcome, v_reason);
      if v_outcome = 'accept' then
        perform nysana_private.ingest_apply(l, v_ctx);
        -- как ingest_after живого события: действующее match.completed
        perform nysana_private.after_protests(l);
        -- автопротест при disputed (§2.5); подаёт его разбирающий (аренда и
        -- устройство подтверждения к нему не относятся), authority_ref —
        -- выпущенное подтверждение
        if l.type = 'confirmation.recorded' and l.payload ->> 'outcome' = 'disputed'
           and l.source <> 'legacy_import' then
          insert into public.event_log (
            event_id, tournament_id, org_id, stage_id, author_user_id, author_person_id,
            source, type, payload, payload_hash, authority_ref, effective_at, ingest_status)
          values (
            nysana_private.uuid_v7(), l.tournament_id, l.org_id, l.stage_id,
            e.author_user_id, e.author_person_id, 'device', 'protest.filed',
            jsonb_build_object('protest_id', nysana_private.uuid_v7(), 'subject', l.payload -> 'subject'),
            '\x'::bytea, l.event_id, now(), 'rejected');
        end if;
      end if;
    end loop;
  end if;
end $$;
revoke execute on function nysana_private.apply_rules_quarantine(public.event_log, jsonb) from public;

-- Задачи 12–15, без изменений, кроме: «только accepted» → admitted / in_force
-- (события, принятые из карантина, действуют везде, где считают); у
-- protest_tally текущая подпись упорядочена своим unit_event_no (выпущенная
-- из карантина старая подпись не перекрывает более позднюю); у stage_fresh —
-- принятое из карантина разрешением выше курсора; у submit_one — повтор при
-- одновременном разборе одного события (quarantine_outcome_pkey).

create or replace function nysana_private.authority_ok(e public.event_log) returns boolean
language sql stable security definer set search_path = '' as $$
  select e.authority_ref is not null and exists (
    select 1 from public.event_log a
    where a.event_id = e.authority_ref
      and a.tournament_id = e.tournament_id
      and nysana_private.admitted(a)
      and a.type in ('protest.decision_signed', 'protest.legacy_decided',
                     'quarantine.resolved', 'appeal.decided', 'certification.revoked')
      and (a.type <> 'protest.decision_signed' or exists (
        select 1 from public.protest_case c
        where c.id = (a.payload ->> 'protest_id')::uuid and c.status = 'decided')))
$$;
revoke execute on function nysana_private.authority_ok(public.event_log) from public;

create or replace function nysana_private.apply_scores(e public.event_log, ctx jsonb) returns void
language plpgsql security definer set search_path = '' as $$
begin
  if e.type = 'score.submitted' then
    update public.result_unit_side set authority_state = 'submitted', submitted_at = e.effective_at
    where unit_id = e.unit_id and side = e.side;
    perform nysana_private.refresh_unit(e.unit_id, e.effective_at);
  elsif e.type = 'confirmation.recorded' then
    update public.result_unit_side
    set authority_state = case when e.payload ->> 'outcome' = 'accepted'
                               then 'confirmed' else 'disputed' end::public.authority_state
    where unit_id = e.unit_id and side = e.side;
    perform nysana_private.refresh_unit(e.unit_id, e.effective_at);
  elsif e.type = 'score.voided' and e.level = 'unit' and ctx ->> 'target_type' = 'score.submitted' then
    if not exists (
        select 1 from public.event_log l
        where l.unit_id = e.unit_id and l.side = e.side and l.type = 'score.submitted'
          and l.event_id <> (ctx ->> 'target_event_id')::uuid
          and nysana_private.in_force(l)) then
      update public.result_unit_side set authority_state = 'entered', submitted_at = null
      where unit_id = e.unit_id and side = e.side and authority_state = 'submitted';
      perform nysana_private.refresh_unit(e.unit_id, e.effective_at);
    end if;
  end if;
end $$;
revoke execute on function nysana_private.apply_scores(public.event_log, jsonb) from public;

create or replace function nysana_private.protest_tally(e public.event_log) returns void
language plpgsql security definer set search_path = '' as $$
declare
  c public.protest_case;
  v_board text[];
  v_quorum text;
  v_need int;
  v_outcomes text[];
  v_reached text[] := '{}';
  v_o text;
  v_people int;
  v_covered text[];
  v_p uuid[];
  v_os text[];
  v_at timestamptz[];
begin
  select * into c from public.protest_case where id = (e.payload ->> 'protest_id')::uuid;
  select array(select jsonb_array_elements_text(t.settings #> '{protest_board,roles}')),
         coalesce(t.settings #>> '{protest_board,quorum}', 'all')
  into v_board, v_quorum
  from public.tournament t where t.id = e.tournament_id;
  v_need := cardinality(v_board) / 2 + 1;
  select array_agg(x.p order by x.p), array_agg(x.o order by x.p), array_agg(x.at order by x.p)
  into v_p, v_os, v_at
  from (
    select distinct on (sig.p) sig.p, sig.o, sig.at
    from (
      select l.author_person_id as p, l.payload ->> 'outcome' as o,
             l.server_received_at as at, l.unit_event_no::bigint as n
      from public.event_log l
      where l.type = 'protest.decision_signed' and nysana_private.admitted(l)
        and l.payload ->> 'protest_id' = e.payload ->> 'protest_id'
      union all
      select e.author_person_id, e.payload ->> 'outcome', e.server_received_at,
             coalesce(e.unit_event_no::bigint, 9223372036854775807)
    ) sig
    order by sig.p, sig.n desc
  ) x;
  select array_agg(distinct o) into v_outcomes from unnest(v_os) o;
  foreach v_o in array v_outcomes loop
    select count(*)::int into v_people from unnest(v_os) o where o = v_o;
    select array(select distinct k from unnest(v_p, v_os, v_at) x(p, o, at),
                   unnest(nysana_private.role_keys(e.tournament_id, x.p, x.at)) k
                 where x.o = v_o and k = any (v_board))
    into v_covered;
    if (v_quorum = 'majority' and v_people >= v_need)
       or (v_quorum <> 'majority' and v_board <@ v_covered) then
      v_reached := v_reached || v_o;
    end if;
  end loop;
  if cardinality(v_reached) = 1 then
    update public.protest_case
    set status = 'decided', outcome = v_reached[1], decided_event_id = e.event_id
    where id = c.id;
    update public.result_unit_side set authority_state = 'confirmed'
    where unit_id = c.unit_id and side = c.side;
    perform nysana_private.refresh_unit(c.unit_id, e.effective_at);
  else
    update public.protest_case
    set status = case when cardinality(v_outcomes) > 1 then 'disagreement' else 'open' end,
        outcome = null
    where id = c.id;
  end if;
end $$;
revoke execute on function nysana_private.protest_tally(public.event_log) from public;

create or replace function nysana_private.cond_protests(e public.event_log, ctx jsonb)
returns nysana_private.verdict language plpgsql security definer set search_path = '' as $$
declare
  s public.stage;
  c public.protest_case;
  v_deadline timestamptz;
  v_board text[];
begin
  select * into s from public.stage where id = e.stage_id;
  if e.type = 'stage.protest_window_changed' then
    if s.started_at is null then
      return ('stage_not_started', null)::nysana_private.verdict;
    end if;
    return (null, null)::nysana_private.verdict;
  end if;
  if s.lifecycle <> 'open' then
    return ('stage_not_open', null)::nysana_private.verdict;
  end if;
  if e.type = 'protest.filed' then
    -- глобально: id — первичный ключ, чужой id иначе вечно давал бы retry
    if exists (select 1 from public.protest_case pc where pc.id = (e.payload ->> 'protest_id')::uuid) then
      return ('protest_exists', null)::nysana_private.verdict;
    end if;
    if not coalesce((ctx ->> 'internal')::boolean, false) and e.source <> 'legacy_import' then
      select sd.protest_deadline into v_deadline from public.result_unit_side sd
      where sd.unit_id = e.unit_id and sd.side = e.side;
      if v_deadline is null or e.server_received_at >= v_deadline then
        return ('protest_window_not_open', null)::nysana_private.verdict;
      end if;
    end if;
  elsif e.type in ('protest.decision_signed', 'protest.legacy_decided') then
    select * into c from public.protest_case where id = (ctx ->> 'protest_id')::uuid;
    -- disagreement не окончательно: подписи принимаются, пока нет решения
    if c.status not in ('open', 'disagreement') then
      return ('protest_not_open', null)::nysana_private.verdict;
    end if;
    if e.type = 'protest.decision_signed' then
      select array(select jsonb_array_elements_text(t.settings #> '{protest_board,roles}'))
      into v_board from public.tournament t where t.id = e.tournament_id;
      if not (nysana_private.role_keys(e.tournament_id, e.author_person_id, e.server_received_at)
              && v_board) then
        return ('not_board_member', null)::nysana_private.verdict;
      end if;
      -- переподписать можно, но не тем же исходом, что последняя подпись
      if (select l.payload ->> 'outcome' from public.event_log l
          where l.type = 'protest.decision_signed' and nysana_private.admitted(l)
            and l.payload ->> 'protest_id' = e.payload ->> 'protest_id'
            and l.author_person_id = e.author_person_id
          order by l.unit_event_no desc limit 1) = e.payload ->> 'outcome' then
        return ('duplicate_signature', null)::nysana_private.verdict;
      end if;
    end if;
  end if;
  return (null, null)::nysana_private.verdict;
end $$;
revoke execute on function nysana_private.cond_protests(public.event_log, jsonb) from public;

create or replace function nysana_private.submit_one(p jsonb) returns jsonb
language plpgsql security invoker set search_path = '' as $$
declare
  v_event_id text := p ->> 'event_id';
  v public.event_log;
  v_res text;
  v_constraint text;
begin
  perform set_config('nysana.ingest_result', '', true);

  -- Разбор конверта: только его ошибки — malformed_envelope (не пишется).
  begin
    if jsonb_typeof(p) is distinct from 'object'
       or p ->> 'event_id' is null or p ->> 'tournament_id' is null
       or p ->> 'type' is null then
      return jsonb_build_object('event_id', v_event_id, 'status', 'rejected',
        'reason', 'malformed_envelope');
    end if;
    v.event_id := (p ->> 'event_id')::uuid;
    v.tournament_id := (p ->> 'tournament_id')::uuid;
    v.stage_id := (p ->> 'stage_id')::uuid;
    v.device_id := (p ->> 'device_id')::uuid;
    v.lease_id := (p ->> 'lease_id')::uuid;
    v.author_user_id := coalesce((p ->> 'author_user_id')::uuid, nysana_private.current_uid());
    v.on_behalf_of_person_id := (p ->> 'on_behalf_of_person_id')::uuid;
    v.source := coalesce(p ->> 'source', 'device')::public.event_source;
    v.client_seq := (p ->> 'client_seq')::bigint;
    v.type := p ->> 'type';
    v.payload := coalesce(p -> 'payload', 'null'::jsonb);
    v.supersedes_event_id := (p ->> 'supersedes_event_id')::uuid;
    v.authority_ref := (p ->> 'authority_ref')::uuid;
    v.client_recorded_at := (p ->> 'client_recorded_at')::timestamptz;
  exception
    when data_exception then
      return jsonb_build_object('event_id', v_event_id, 'status', 'rejected',
        'reason', 'malformed_envelope');
  end;

  -- Вставка: всё, кроме перечисленного, — ошибка сервера, не ответ.
  begin
    insert into public.event_log (
      event_id, tournament_id, org_id, stage_id, device_id, lease_id,
      author_user_id, author_person_id, on_behalf_of_person_id, source,
      client_seq, type, payload, payload_hash, supersedes_event_id,
      authority_ref, client_recorded_at, effective_at, ingest_status)
    values (
      v.event_id, v.tournament_id, null, v.stage_id, v.device_id, v.lease_id,
      v.author_user_id, null, v.on_behalf_of_person_id, v.source,
      v.client_seq, v.type, v.payload, '\x'::bytea, v.supersedes_event_id,
      v.authority_ref, v.client_recorded_at, now(), 'rejected');
  exception
    when lock_not_available then
      return jsonb_build_object('event_id', v_event_id, 'status', 'retry',
        'reason', 'lock_timeout', 'retry_after_ms', 500);
    when deadlock_detected then
      return jsonb_build_object('event_id', v_event_id, 'status', 'retry',
        'reason', 'deadlock', 'retry_after_ms', 500);
    when unique_violation then
      get stacked diagnostics v_constraint = constraint_name;
      if v_constraint in ('event_log_event_id_key', 'event_log_device_id_client_seq_key',
                          'protest_case_pkey', 'quarantine_outcome_pkey') then
        return jsonb_build_object('event_id', v_event_id, 'status', 'retry',
          'reason', 'concurrent_duplicate', 'retry_after_ms', 100);
      end if;
      raise;
    when insufficient_privilege then
      return jsonb_build_object('event_id', v_event_id, 'status', 'rejected',
        'reason', 'not_authorized');
  end;
  v_res := nullif(current_setting('nysana.ingest_result', true), '');
  if v_res is null then
    raise exception 'ingest produced no result for %', v_event_id;
  end if;
  return v_res::jsonb || jsonb_build_object('event_id', v_event_id);
end $$;
revoke execute on function nysana_private.submit_one(jsonb) from public;
grant execute on function nysana_private.submit_one(jsonb) to authenticated, nysana_import;

create or replace function nysana_private.stage_fresh(p_stage uuid) returns boolean
language plpgsql stable security definer set search_path = '' as $$
declare p public.proj_stage_status;
begin
  select * into p from public.proj_stage_status where stage_id = p_stage;
  if not found or p.error is not null then
    return false;
  end if;
  if exists (
      select 1 from public.event_log l
      where l.stage_id = p_stage and l.ingest_status in ('accepted', 'quarantined')
        and (l.tx_id, l.seq) > (p.cursor_tx, p.cursor_seq)
        -- своя транзакция не мешает только своим событиям цикла (ревью):
        -- исправление очков в той же транзакции проекцией ещё не учтено
        and not (l.tx_id = pg_current_xact_id()
                 and l.type in ('stage.scoring_closed', 'stage.validated', 'stage.certified'))) then
    return false;
  end if;
  if exists (
      select 1 from public.event_log l
      where l.stage_id = p_stage and l.ingest_status = 'quarantined'
        and not exists (select 1 from public.quarantine_outcome q where q.event_id = l.event_id)) then
    return false;
  end if;
  -- принятое из карантина разрешением выше курсора: проекция его ещё не учла
  if exists (
      select 1 from public.quarantine_outcome q
      join public.event_log l on l.event_id = q.event_id
      join public.event_log r on r.event_id = q.resolution_event_id
      where l.stage_id = p_stage and q.outcome = 'accept'
        and (r.tx_id, r.seq) > (p.cursor_tx, p.cursor_seq)) then
    return false;
  end if;
  if exists (select 1 from unnest(p.flags) f
             where split_part(f, ':', 1) = any (nysana_private.blocking_flags())) then
    return false;
  end if;
  return true;
end $$;
revoke execute on function nysana_private.stage_fresh(uuid) from public;

create or replace function nysana_private.final_instance_ok(e public.event_log) returns boolean
language sql stable security definer set search_path = '' as $$
  select e.authority_ref is not null and exists (
    select 1 from public.event_log a
    join public.tournament t on t.id = a.tournament_id
    where a.event_id = e.authority_ref
      and a.tournament_id = e.tournament_id
      and nysana_private.admitted(a)
      -- без case … end: разделитель операторов Supabase CLI ломается на нём
      and ((coalesce((t.settings #>> '{appeals,enabled}')::boolean, false)
            and a.type = 'appeal.decided')
           or (not coalesce((t.settings #>> '{appeals,enabled}')::boolean, false)
               and (a.type = 'protest.legacy_decided'
                    or (a.type = 'protest.decision_signed' and exists (
                          select 1 from public.protest_case c
                          where c.id = (a.payload ->> 'protest_id')::uuid and c.status = 'decided'))))))
$$;
revoke execute on function nysana_private.final_instance_ok(public.event_log) from public;

create or replace function nysana_private.cert_cycle_start(p_stage uuid) returns int
language sql stable security definer set search_path = '' as $$
  select coalesce(max(l.stage_event_no), 0) from public.event_log l
  where l.stage_id = p_stage and l.type = 'stage.validated' and nysana_private.admitted(l)
$$;
revoke execute on function nysana_private.cert_cycle_start(uuid) from public;

create or replace function nysana_private.cond_lifecycle(e public.event_log, ctx jsonb)
returns nysana_private.verdict language plpgsql security definer set search_path = '' as $$
declare
  s public.stage;
  v_signers text[];
begin
  select * into s from public.stage where id = e.stage_id;
  if s.started_at is null then
    return ('stage_not_started', null)::nysana_private.verdict;
  end if;
  if e.type = 'stage.scoring_closed' then
    if s.lifecycle <> 'open' then
      return ('stage_not_open', null)::nysana_private.verdict;
    end if;
    if s.scoring_closed_at is not null then
      return ('scoring_closed', null)::nysana_private.verdict;
    end if;
    if exists (select 1 from public.result_unit_side sd
               join public.result_unit u on u.id = sd.unit_id
               where u.stage_id = s.id and sd.authority_state = 'entered') then
      return ('units_not_submitted', null)::nysana_private.verdict;
    end if;
  elsif e.type = 'stage.validated' then
    if s.lifecycle <> 'open' then
      return ('stage_not_open', null)::nysana_private.verdict;
    end if;
    if s.scoring_closed_at is null then
      return ('scoring_not_closed', null)::nysana_private.verdict;
    end if;
    if not nysana_private.stage_fresh(s.id) then
      return ('not_fresh', null)::nysana_private.verdict;
    end if;
    if exists (select 1 from public.protest_case c
               where c.stage_id = s.id and c.status in ('open', 'disagreement')) then
      return ('open_protests', null)::nysana_private.verdict;
    end if;
    if exists (select 1 from public.result_unit_side sd
               join public.result_unit u on u.id = sd.unit_id
               where u.stage_id = s.id
                 and (sd.protest_deadline > e.server_received_at
                      -- окно ещё не открылось (нет якоря) — тоже открыто
                      or (sd.protest_deadline is null and s.protest_window is not null))) then
      return ('protest_window_open', null)::nysana_private.verdict;
    end if;
  elsif e.type = 'stage.certified' then
    if s.lifecycle <> 'validated' then
      return ('stage_not_validated', null)::nysana_private.verdict;
    end if;
    if not nysana_private.stage_fresh(s.id) then
      return ('not_fresh', null)::nysana_private.verdict;
    end if;
    select array(select jsonb_array_elements_text(t.settings #> '{certification,signer_roles}'))
    into v_signers from public.tournament t where t.id = e.tournament_id;
    if not (nysana_private.role_keys(e.tournament_id, e.author_person_id, e.server_received_at)
            && v_signers) then
      return ('not_signer', null)::nysana_private.verdict;
    end if;
    if exists (select 1 from public.event_log l
               where l.stage_id = s.id and l.type = 'stage.certified' and nysana_private.admitted(l)
                 and l.stage_event_no > nysana_private.cert_cycle_start(s.id)
                 and l.author_person_id = e.author_person_id) then
      return ('duplicate_signature', null)::nysana_private.verdict;
    end if;
  elsif e.type = 'stage.published' then
    if s.lifecycle <> 'certified' then
      return ('stage_not_certified', null)::nysana_private.verdict;
    end if;
  elsif e.type = 'certification.revoked' then
    if s.lifecycle = 'open' then
      return ('stage_not_validated', null)::nysana_private.verdict;
    end if;
    -- решение окончательной инстанции — по этому этапу; из решений коллегии
    -- считается только решающая подпись дела
    if s.lifecycle in ('certified', 'published') and not (
        nysana_private.final_instance_ok(e)
        and exists (
          select 1 from public.event_log a
          where a.event_id = e.authority_ref and a.stage_id = e.stage_id
            and (a.type <> 'protest.decision_signed'
                 or exists (select 1 from public.protest_case c
                            where c.decided_event_id = a.event_id)))) then
      return (null, 'authority_required')::nysana_private.verdict;
    end if;
  elsif e.type = 'stage.legacy_certified' then
    if s.lifecycle <> 'open' then
      return ('stage_not_open', null)::nysana_private.verdict;
    end if;
  end if;
  return (null, null)::nysana_private.verdict;
end $$;
revoke execute on function nysana_private.cond_lifecycle(public.event_log, jsonb) from public;

create or replace function nysana_private.apply_lifecycle(e public.event_log, ctx jsonb)
returns void language plpgsql security definer set search_path = '' as $$
declare
  v_required int;
  v_signed int;
begin
  if e.type = 'stage.scoring_closed' then
    update public.stage set scoring_closed_at = e.effective_at where id = e.stage_id;
    perform nysana_private.recompute_stage_deadlines(e.stage_id);
  elsif e.type = 'stage.validated' then
    update public.stage set lifecycle = 'validated' where id = e.stage_id;
  elsif e.type = 'stage.certified' then
    select coalesce((t.settings #>> '{certification,required_signers}')::int, 1)
    into v_required from public.tournament t where t.id = e.tournament_id;
    select count(distinct p) into v_signed from (
      select l.author_person_id p from public.event_log l
      where l.stage_id = e.stage_id and l.type = 'stage.certified' and nysana_private.admitted(l)
        and l.stage_event_no > nysana_private.cert_cycle_start(e.stage_id)
      union all select e.author_person_id) sig;
    if v_signed >= v_required then
      update public.stage set lifecycle = 'certified' where id = e.stage_id;
    end if;
  elsif e.type = 'stage.published' then
    update public.stage set lifecycle = 'published' where id = e.stage_id;
  elsif e.type = 'certification.revoked' then
    update public.stage set lifecycle = 'open' where id = e.stage_id;
  elsif e.type = 'stage.legacy_certified' then
    update public.stage set lifecycle = 'certified' where id = e.stage_id;
  end if;
end $$;
revoke execute on function nysana_private.apply_lifecycle(public.event_log, jsonb) from public;

-- Задача 10 без изменений, кроме: цель с исходом карантина reject — как
-- отклонённая (supersedes_target_rejected).
create or replace function nysana_private.ingest_resolve(e public.event_log) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare
  v_level text;
  s public.stage;
  v_ctx jsonb;
  v_sub jsonb;
  v_entry uuid;
  v_match public.match;
  v_kind text;
  v_seq int;
  v_target public.event_log;
  v_case public.protest_case;
  v_id uuid;
begin
  select r.level into v_level from public.event_type_rule r where r.type = e.type;

  -- только персонал этого турнира (любое окно действия): иначе поле
  -- стало бы оракулом существования людей других турниров
  if e.on_behalf_of_person_id is not null
     and not exists (select 1 from public.staff_assignment a
                     where a.tournament_id = e.tournament_id
                       and a.person_id = e.on_behalf_of_person_id) then
    return jsonb_build_object('stage_id', null, 'reject', 'unknown_entity');
  end if;

  -- уровень турнира
  if v_level = 'tournament' then
    if e.stage_id is not null then
      return jsonb_build_object('stage_id', null, 'level', 'tournament', 'reject', 'unknown_entity');
    end if;
    if e.type in ('rules.approve', 'rules.reapproval_signed') and not exists (
        select 1 from public.tournament_discipline td
        where td.id = (e.payload ->> 'tournament_discipline_id')::uuid
          and td.tournament_id = e.tournament_id) then
      return jsonb_build_object('level', 'tournament', 'reject', 'unknown_entity');
    end if;
    return jsonb_build_object('level', 'tournament');
  end if;

  -- этап только этого турнира: чужой неотличим от несуществующего
  select * into s from public.stage st
  where st.id = e.stage_id and st.tournament_id = e.tournament_id;
  if not found then
    return jsonb_build_object('stage_id', null, 'reject', 'unknown_entity');
  end if;
  v_ctx := jsonb_build_object('stage_id', s.id, 'stage_kind', s.kind);

  -- исправления: уровень и единица — от цели
  if e.type in ('score.corrected', 'score.voided') then
    select * into v_target from public.event_log l
    where l.event_id = e.supersedes_event_id and l.tournament_id = e.tournament_id;
    if not found then
      return v_ctx || '{"level": "stage", "reject": "supersedes_target_unknown"}';
    end if;
    if v_target.ingest_status = 'rejected' or exists (
        select 1 from public.quarantine_outcome q
        where q.event_id = v_target.event_id and q.outcome = 'reject') then
      return v_ctx || '{"level": "stage", "reject": "supersedes_target_rejected"}';
    end if;
    if v_target.stage_id is distinct from s.id then
      return v_ctx || '{"level": "stage", "reject": "supersedes_target_other_stage"}';
    end if;
    v_ctx := v_ctx || jsonb_build_object(
      'target_event_id', v_target.event_id, 'target_type', v_target.type,
      'target_level', v_target.level, 'target_author_person_id', v_target.author_person_id,
      'target_unit_id', v_target.unit_id);
    if v_target.type in ('score.entered', 'score.submitted', 'score.corrected')
       or (v_target.type = 'score.voided' and v_target.level = 'unit') then
      return v_ctx || jsonb_build_object('level', 'unit', 'unit_id', v_target.unit_id,
        'side', v_target.side);
    end if;
    if v_target.type in ('match.completed', 'shootoff.measured', 'shootoff.judged')
       or (v_target.type = 'score.voided' and v_target.level = 'match') then
      if e.type = 'score.corrected' then
        return v_ctx || '{"level": "match", "reject": "supersedes_target_invalid"}';
      end if;
      return v_ctx || jsonb_build_object('level', 'match', 'unit_id', v_target.unit_id);
    end if;
    if v_target.type = any (nysana_private.stage_class_types()) then
      if e.type = 'score.corrected' then
        return v_ctx || '{"level": "stage", "reject": "supersedes_target_invalid"}';
      end if;
      return v_ctx || '{"level": "stage"}';
    end if;
    if v_target.type = 'score.voided' and v_target.level = 'stage' then
      if e.type = 'score.corrected' then
        return v_ctx || '{"level": "stage", "reject": "correct_of_stage_annulment"}';
      end if;
      return v_ctx || '{"level": "stage"}';
    end if;
    return v_ctx || '{"level": "stage", "reject": "supersedes_target_invalid"}';
  end if;

  -- события по subject (§5.1 дополнения)
  if e.payload ? 'subject' then
    v_sub := e.payload -> 'subject';
    v_entry := (v_sub ->> 'entry_id')::uuid;
    if s.started_at is null then
      return v_ctx || '{"level": "unit", "reject": "stage_not_started"}';
    end if;
    if not nysana_private.in_field(s.id, v_entry) then
      return v_ctx || '{"level": "unit", "reject": "not_in_stage_field"}';
    end if;
    if v_sub ->> 'subject' = 'end' then
      if s.kind <> 'qualification' then
        return v_ctx || '{"level": "unit", "reject": "unknown_entity"}';
      end if;
      v_seq := (v_sub ->> 'end')::int;
      select u.id into v_id from public.result_unit u
      where u.kind = 'end' and u.stage_id = s.id and u.entry_id = v_entry and u.seq = v_seq;
      v_ctx := v_ctx || jsonb_build_object('level', 'unit', 'unit_kind', 'end',
        'unit_seq', v_seq, 'unit_entry_id', v_entry, 'side', 1, 'entry_id', v_entry,
        'unit_id', v_id);
    else
      select * into v_match from public.match m
      where m.id = (v_sub ->> 'match_id')::uuid and m.stage_id = s.id;
      if not found then
        return v_ctx || '{"level": "unit", "reject": "unknown_entity"}';
      end if;
      v_kind := v_sub ->> 'subject';
      v_seq := coalesce((v_sub ->> 'round')::int, (v_sub ->> 'phase')::int);
      select u.id into v_id from public.result_unit u
      where u.match_id = v_match.id and u.kind = v_kind::public.unit_kind and u.seq = v_seq;
      v_ctx := v_ctx || jsonb_build_object('level', 'unit', 'unit_kind', v_kind,
        'unit_seq', v_seq, 'match_id', v_match.id, 'side', (v_sub ->> 'side')::int,
        'entry_id', v_entry, 'unit_id', v_id);
    end if;
    if e.type = 'protest.filed' then
      v_ctx := v_ctx || jsonb_build_object('protest_id', e.payload ->> 'protest_id');
    end if;
    return v_ctx;
  end if;

  -- события уровня матча
  if e.type in ('match.completed', 'shootoff.measured', 'shootoff.judged') then
    if s.started_at is null then
      return v_ctx || '{"level": "match", "reject": "stage_not_started"}';
    end if;
    select * into v_match from public.match m
    where m.id = (e.payload ->> 'match_id')::uuid and m.stage_id = s.id;
    if not found then
      return v_ctx || '{"level": "match", "reject": "unknown_entity"}';
    end if;
    if e.type = 'shootoff.measured'
       and not nysana_private.in_field(s.id, (e.payload ->> 'entry_id')::uuid) then
      return v_ctx || '{"level": "match", "reject": "not_in_stage_field"}';
    end if;
    select u.id into v_id from public.result_unit u
    where u.match_id = v_match.id and u.kind = 'match' and u.seq = 0;
    return v_ctx || jsonb_build_object('level', 'match', 'unit_kind', 'match',
      'unit_seq', 0, 'match_id', v_match.id, 'unit_id', v_id);
  end if;

  -- решения по протесту
  if e.type in ('protest.decision_signed', 'protest.legacy_decided') then
    select * into v_case from public.protest_case c
    where c.id = (e.payload ->> 'protest_id')::uuid and c.tournament_id = e.tournament_id;
    if not found or v_case.stage_id <> s.id then
      return v_ctx || '{"level": "unit", "reject": "unknown_entity"}';
    end if;
    return v_ctx || jsonb_build_object('level', 'unit', 'unit_id', v_case.unit_id,
      'side', v_case.side, 'protest_id', v_case.id);
  end if;

  -- уровень этапа
  v_ctx := v_ctx || '{"level": "stage"}';
  if e.type in ('entry.status_changed', 'target.reassigned') then
    if s.started_at is null then
      return v_ctx || '{"reject": "stage_not_started"}';
    end if;
    if not nysana_private.in_field(s.id, (e.payload ->> 'entry_id')::uuid) then
      return v_ctx || '{"reject": "not_in_stage_field"}';
    end if;
  elsif e.type in ('bracket.override', 'match.legacy_result') then
    if s.started_at is null then
      return v_ctx || '{"reject": "stage_not_started"}';
    end if;
    if not exists (select 1 from public.match m
                   where m.id = (e.payload ->> 'match_id')::uuid and m.stage_id = s.id) then
      return v_ctx || '{"reject": "unknown_entity"}';
    end if;
    v_entry := coalesce(e.payload ->> 'entry_id', e.payload ->> 'winner_entry_id')::uuid;
    if v_entry is not null and not nysana_private.in_field(s.id, v_entry) then
      return v_ctx || '{"reject": "not_in_stage_field"}';
    end if;
  elsif e.type = 'tie.resolved' then
    if exists (
        select 1
        from jsonb_array_elements(e.payload -> 'groups') g,
             lateral (select jsonb_array_elements_text(g -> 'members') x
                      union all select jsonb_array_elements_text(g -> 'order')
                      union all select jsonb_array_elements(coalesce(g -> 'shootoff_scores', '[]')) ->> 'entry_id') ids
        where not nysana_private.in_field(s.id, ids.x::uuid)) then
      return v_ctx || '{"reject": "not_in_stage_field"}';
    end if;
  end if;
  return v_ctx;
end $$;
revoke execute on function nysana_private.ingest_resolve(public.event_log) from public;
