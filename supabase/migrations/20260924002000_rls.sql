-- nysana:migration expand
-- RLS (§2.1, §3.2, §8.2): арендатор, персонал, делегация, область судьи.

revoke all on all tables in schema public from anon;
revoke truncate, trigger, references on all tables in schema public from authenticated;
alter default privileges in schema public revoke all on tables from anon;
alter default privileges in schema public revoke truncate, trigger, references on tables from authenticated;

-- Задача 7: CHECK-ограничение staff_assignment_scope_valid/scoring_lease_scope_valid
-- выполняется с правами вставляющей роли — сама вставка теперь идёт от
-- authenticated (политики ниже), поэтому нужен явный execute.
grant execute on function nysana_private.scope_valid(jsonb) to authenticated;

create function nysana_private.tournament_org(p_t uuid) returns uuid
language sql stable security definer set search_path = '' as $$
  select org_id from public.tournament where id = p_t
$$;
revoke execute on function nysana_private.tournament_org(uuid) from public;

create function nysana_private.can_read(p_t uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select nysana_private.is_staff(p_t)
      or nysana_private.is_org_admin(nysana_private.tournament_org(p_t))
      or nysana_private.is_platform_operator()
$$;
revoke execute on function nysana_private.can_read(uuid) from public;

create function nysana_private.can_configure(p_t uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select nysana_private.has_perm(p_t, 'tournament.configure')
      or nysana_private.is_org_admin(nysana_private.tournament_org(p_t))
      or nysana_private.is_platform_operator()
$$;
revoke execute on function nysana_private.can_configure(uuid) from public;

create function nysana_private.can_read_side(p_unit uuid, p_side smallint) returns boolean
language sql stable security definer set search_path = '' as $$
  select coalesce((
    select nysana_private.covers_area(u.tournament_id, nysana_private.area_of(u.stage_id, s.entry_id))
    from public.result_unit u
    join public.result_unit_side s on s.unit_id = u.id and s.side = p_side
    where u.id = p_unit), false)
$$;
revoke execute on function nysana_private.can_read_side(uuid, smallint) from public;

-- tournament_org отдаёт org_id турнира без учёта видимости (арендатора,
-- приватности); прямой вызов клиентом раскрывал бы это для любого турнира,
-- включая чужой. Наружу его не даём — can_read/can_configure ниже сами
-- security definer и продолжают вызывать его от имени владельца функции
-- (ревью раунда 2, #2).
grant execute on function nysana_private.can_read(uuid) to authenticated;
grant execute on function nysana_private.can_configure(uuid) to authenticated;
grant execute on function nysana_private.can_read_side(uuid, smallint) to authenticated;
grant execute on function nysana_private.covers_stage(uuid, uuid) to authenticated;

-- Колонки
revoke select, insert, update, delete on public.person from authenticated;
grant select (id, family_name, given_name, patronymic, latin_name, name_order, sex, country,
              merged_into, consent_status, consent_scope, anonymized_at)
  on public.person to authenticated;
revoke update on public.stage from authenticated;
grant update (params, protest_window, seq) on public.stage to authenticated;
revoke update on public.tournament_discipline from authenticated;
grant update (params) on public.tournament_discipline to authenticated;
revoke insert, update, delete on public.event_log from authenticated;
grant insert on public.event_log to authenticated;
revoke all on public.person_identifier, public.config_audit, public.ingest_rate,
  public.draw_ticket, public.worker_cursor, public.worker_lease, public.recompute_job
  from authenticated;
grant select on public.config_audit to authenticated;

-- Ревью раунда 2, #1: INSERT на stage/tournament_discipline держал полный
-- набор колонок — прямая вставка клиентом подделывала конвейерные/триггерные
-- поля (stage.lifecycle/started_at/scoring_closed_at/stage_event_no/
-- bracket_size — их ведёт триггер приёма и аудит их не пишет, см.
-- 20260924000300_structure.sql; tournament_discipline.rules_hash/
-- params_validated_hash/params_errors/approved_event_id — их ведёт
-- rules.approve/reapproval_signed), полностью обходя журнал событий.
-- Разрешаем INSERT только теми колонками, что и раньше разрешал сам UPDATE
-- (плюс идентификаторы и обязательные при создании поля).
revoke insert on public.stage from authenticated;
grant insert (id, competition_id, tournament_id, org_id, kind, seq, params, protest_window)
  on public.stage to authenticated;
revoke insert on public.tournament_discipline from authenticated;
grant insert (id, tournament_id, org_id, discipline_id, params, format_version)
  on public.tournament_discipline to authenticated;

-- Тот же аудит для остальных таблиц с открытым для authenticated INSERT.
-- tournament.import_owned: триггер tournament_bi безусловно перезаписывает
-- эту колонку на INSERT (current_user <> 'nysana_import' → false), так что
-- подделать её и сегодня нельзя, но колонку всё равно закрываем в гранте —
-- оборона в глубину, раз уж остальным пришлось.
-- entry/entry_member/target_assignment/staff_assignment/entry_request/
-- delegation/category/competition/broadcast_state: org_id везде ведёт
-- триггер aa_set_org (set_org_from_tournament, тот же приём, что и у
-- tournament.import_owned) и уже не подделать; остальные колонки этих
-- таблиц не имеют отдельного конвейерного/воркерного владельца — их пишет
-- ровно то право (entry.approve/draw.manage/staff.manage/entry.submit/
-- can_configure/broadcast.control), которому матрица и так отдаёт всю
-- строку целиком, так что дополнительных колоночных ограничений им не
-- нужно. event_log: BEFORE INSERT (event_log_bi → nysana_private.ingest)
-- безусловно пересчитывает все конвейерные поля (seq, tx_id, org_id,
-- author_person_id, payload_hash, uploaded_by, ingest_status, ingest_reason,
-- unit_event_no, stage_event_no, stage_event_no_seen) при любой вставке —
-- подделать их через сырой INSERT нельзя, поэтому его полный (кроме уже
-- убранных update/delete) грант не сужаем.
revoke insert on public.tournament from authenticated;
grant insert (id, org_id, slug, name, starts_on, ends_on, venue, timezone, visibility,
              status, settings)
  on public.tournament to authenticated;

-- Ревью раунда 2, #2: UPDATE на tournament тоже держал полный набор колонок —
-- tournament_bi на UPDATE защищает только неизменность org_id, ничего не
-- перезаписывает, так что import_owned (и id) оставались подделываемыми
-- через обычный UPDATE (can_configure). Сужаем так же, как INSERT выше:
-- id/org_id/import_owned из грантов исключены.
revoke update on public.tournament from authenticated;
grant update (slug, name, starts_on, ends_on, venue, timezone, visibility, status, settings)
  on public.tournament to authenticated;

-- Ревью раунда 3: app_user_self (ниже) разрешает own-row insert/update без
-- ограничения колонок — подписанный пользователь мог переставить свой
-- person_id на чужую (в т.ч. уже занятую назначением) персону и присвоить
-- её права (staff_assignment проверяет именно person_id). person_id
-- связывает только сервер (postgres) — регистрация/будущий инструмент
-- оператора, не сам пользователь.
revoke insert, update on public.app_user from authenticated;
grant insert (id, locale) on public.app_user to authenticated;
grant update (locale) on public.app_user to authenticated;

-- event_note: за пределами таблицы RLS-матрицы брифа (§8.2 её не называет);
-- следуя правилу "всё, что не разрешено — запрещено", клиентских грантов
-- не выдаём вовсе (RLS без единой политики и так не пускает ни строки, но
-- явный revoke убирает и голые insert/update/delete по умолчанию Supabase).
revoke all on public.event_note from authenticated;

-- Платформа
create policy org_read on public.organization for select to authenticated using (
  nysana_private.is_org_admin(id) or nysana_private.is_platform_operator()
  or exists (select 1 from public.tournament t where t.org_id = id and nysana_private.is_staff(t.id)));
create policy org_insert on public.organization for insert to authenticated
  with check (nysana_private.is_platform_operator());
create policy org_update on public.organization for update to authenticated
  using (nysana_private.is_org_admin(id));

create policy app_user_self on public.app_user for all to authenticated
  using (id = auth.uid()) with check (id = auth.uid());
create policy platform_staff_read on public.platform_staff for select to authenticated
  using (user_id = auth.uid() or nysana_private.is_platform_operator());
create policy membership_read on public.org_membership for select to authenticated
  using (user_id = auth.uid() or nysana_private.is_org_admin(org_id));
create policy membership_write on public.org_membership for all to authenticated
  using (nysana_private.is_org_admin(org_id)) with check (nysana_private.is_org_admin(org_id));
create policy device_own on public.device for select to authenticated using (user_id = auth.uid());
create policy role_read on public.role for select to authenticated
  using (org_id is null or nysana_private.is_org_admin(org_id)
         or exists (select 1 from public.tournament t
                    where t.org_id = role.org_id and nysana_private.is_staff(t.id)));
create policy role_write on public.role for all to authenticated
  using (org_id is not null and nysana_private.is_org_admin(org_id))
  with check (org_id is not null and nysana_private.is_org_admin(org_id));
create policy person_read on public.person for select to authenticated using (true);
create policy claim_read on public.person_claim for select to authenticated
  using (submitted_by = auth.uid() or nysana_private.has_perm(tournament_id, 'entry.approve'));
create policy candidates_read on public.claim_candidates for select to authenticated
  using (nysana_private.has_perm(tournament_id, 'entry.approve'));
create policy accreditation_read on public.judge_accreditation for select to authenticated using (true);
create policy accreditation_write on public.judge_accreditation for all to authenticated
  using (nysana_private.is_org_admin(issuer_org_id)) with check (nysana_private.is_org_admin(issuer_org_id));
create policy discipline_read on public.discipline for select to authenticated
  using (org_id is null or nysana_private.is_org_admin(org_id)
         or exists (select 1 from public.tournament_discipline td
                    where td.discipline_id = discipline.id and nysana_private.is_staff(td.tournament_id)));
create policy discipline_write on public.discipline for all to authenticated
  using (org_id is not null and nysana_private.is_org_admin(org_id))
  with check (org_id is not null and nysana_private.is_org_admin(org_id));
create policy config_audit_read on public.config_audit for select to authenticated
  using (nysana_private.is_platform_operator());
create policy catalog_read on public.event_payload_schema for select to authenticated using (true);
create policy rule_read on public.event_type_rule for select to authenticated using (true);
create policy setting_read on public.platform_setting for select to authenticated using (true);

-- Турнир
create policy tournament_read on public.tournament for select to authenticated
  using (nysana_private.can_read(id));
create policy tournament_insert on public.tournament for insert to authenticated
  with check (nysana_private.is_org_admin(org_id));
create policy tournament_update on public.tournament for update to authenticated
  using (nysana_private.can_configure(id)) with check (nysana_private.can_configure(id));

do $$
declare t text;
begin
  -- чтение персоналом
  foreach t in array array[
    'category', 'competition', 'delegation', 'tournament_discipline', 'stage', 'match',
    'stage_field', 'result_unit', 'protest_case', 'quarantine_outcome', 'live_timer',
    'entry', 'entry_member', 'target_assignment', 'broadcast_state',
    'proj_stage_status', 'proj_standing', 'proj_match', 'proj_bracket_slot',
    'proj_final_ranking', 'proj_team_standing', 'proj_protest'
  ] loop
    execute format('create policy staff_read on public.%I for select to authenticated
                    using (nysana_private.can_read(tournament_id))', t);
  end loop;
  -- конфигурация
  foreach t in array array['category', 'competition', 'delegation'] loop
    execute format('create policy configure on public.%I for all to authenticated
                    using (nysana_private.can_configure(tournament_id))
                    with check (nysana_private.can_configure(tournament_id))', t);
  end loop;
end $$;

create policy configure on public.tournament_discipline for update to authenticated
  using (nysana_private.can_configure(tournament_id))
  with check (nysana_private.can_configure(tournament_id));
create policy configure_insert on public.tournament_discipline for insert to authenticated
  with check (nysana_private.can_configure(tournament_id));
create policy configure on public.stage for update to authenticated
  using (nysana_private.can_configure(tournament_id) and started_at is null)
  with check (nysana_private.can_configure(tournament_id));
create policy configure_insert on public.stage for insert to authenticated
  with check (nysana_private.can_configure(tournament_id));

create policy entry_write on public.entry for all to authenticated
  using (nysana_private.has_perm(tournament_id, 'entry.approve'))
  with check (nysana_private.has_perm(tournament_id, 'entry.approve'));
create policy entry_member_write on public.entry_member for all to authenticated
  using (nysana_private.has_perm(tournament_id, 'entry.approve'))
  with check (nysana_private.has_perm(tournament_id, 'entry.approve'));
create policy target_write on public.target_assignment for all to authenticated
  using (nysana_private.has_perm(tournament_id, 'draw.manage'))
  with check (nysana_private.has_perm(tournament_id, 'draw.manage'));

create policy request_read on public.entry_request for select to authenticated
  using (submitted_by = auth.uid()
         or nysana_private.has_perm(tournament_id, 'entry.approve')
         or nysana_private.has_perm(tournament_id, 'delegation.read',
              jsonb_build_object('delegation_id', delegation_id)));
create policy request_insert on public.entry_request for insert to authenticated
  with check (submitted_by = auth.uid()
              and nysana_private.has_perm(tournament_id, 'entry.submit',
                    jsonb_build_object('delegation_id', delegation_id)));
create policy request_decide on public.entry_request for update to authenticated
  using (nysana_private.has_perm(tournament_id, 'entry.approve'))
  with check (nysana_private.has_perm(tournament_id, 'entry.approve'));

create policy side_read on public.result_unit_side for select to authenticated
  using (nysana_private.can_read_side(unit_id, side));
create policy unit_score_read on public.proj_unit_score for select to authenticated
  using (nysana_private.can_read_side(unit_id, side));

create policy assignment_read on public.staff_assignment for select to authenticated
  using (nysana_private.can_read(tournament_id)
         or person_id = (select u.person_id from public.app_user u where u.id = auth.uid()));
create policy assignment_write on public.staff_assignment for insert to authenticated
  with check (nysana_private.has_perm(tournament_id, 'staff.manage'));
create policy assignment_revoke on public.staff_assignment for update to authenticated
  using (nysana_private.has_perm(tournament_id, 'staff.manage'))
  with check (nysana_private.has_perm(tournament_id, 'staff.manage'));

create policy lease_read on public.scoring_lease for select to authenticated
  using (person_id = (select u.person_id from public.app_user u where u.id = auth.uid())
         or nysana_private.has_perm(tournament_id, 'quarantine.resolve'));

create policy event_read on public.event_log for select to authenticated
  using (author_user_id = auth.uid()
         or nysana_private.has_perm(tournament_id, 'quarantine.resolve')
         or nysana_private.has_perm(tournament_id, 'score.correct'));

create policy broadcast_write on public.broadcast_state for all to authenticated
  using (nysana_private.has_perm(tournament_id, 'broadcast.control'))
  with check (nysana_private.has_perm(tournament_id, 'broadcast.control'));
