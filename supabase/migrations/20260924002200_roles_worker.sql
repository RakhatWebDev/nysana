-- nysana:migration expand
-- Роль воркера (§5.1) с fencing, роль импорта (§2.2), таймауты (§9).

-- GUC nysana.proj_tx воркер (владелец собственной сессии) мог бы выставить и
-- сам, минуя proj_begin — fencing защищает не от скомпрометированной сессии
-- воркера, а от зомби-воркера со старой эпохой (см. proj_guard ниже).
create function nysana_private.proj_begin(p_epoch bigint) returns void
language plpgsql security definer set search_path = '' as $$
declare v bigint;
begin
  select l.epoch into v from public.worker_lease l where l.singleton for share;
  if v is distinct from p_epoch then
    raise exception 'stale_epoch' using errcode = 'P0001';
  end if;
  perform set_config('nysana.proj_tx', pg_current_xact_id()::text, true);
end $$;
revoke execute on function nysana_private.proj_begin(bigint) from public;
grant execute on function nysana_private.proj_begin(bigint) to nysana_worker;

-- invoker: current_user — роль пишущего. Как и proj_begin выше, это не
-- защита от подделки GUC самим воркером (та же сессия может выставить
-- nysana.proj_tx и без вызова proj_begin) — только гарантия, что каждая
-- пишущая транзакция воркера явно прошла проверку эпохи один раз.
create function nysana_private.proj_guard() returns trigger
language plpgsql set search_path = '' as $$
begin
  if current_user = 'nysana_worker'
     and coalesce(current_setting('nysana.proj_tx', true), '') <> pg_current_xact_id()::text then
    raise exception 'proj_begin_required' using errcode = 'P0001';
  end if;
  return coalesce(new, old);
end $$;
revoke execute on function nysana_private.proj_guard() from public;

do $$
declare t text;
begin
  foreach t in array array[
    'proj_stage_status', 'proj_unit_score', 'proj_standing', 'proj_match', 'proj_bracket_slot',
    'proj_final_ranking', 'proj_team_standing', 'proj_protest', 'worker_cursor'
  ] loop
    execute format('create trigger proj_guard before insert or update or delete on public.%I
                    for each row execute function nysana_private.proj_guard()', t);
  end loop;
  -- воркер читает всё (§5.1) — политика using(true) намеренно обходит RLS.
  for t in select c.relname from pg_class c join pg_namespace n on n.oid = c.relnamespace
           where n.nspname = 'public' and c.relkind = 'r' loop
    execute format('grant select on public.%I to nysana_worker', t);
    execute format('create policy worker_read on public.%I for select to nysana_worker using (true)', t);
  end loop;
  -- и пишет только своё. worker_lease без delete — воркер обновляет свою
  -- аренду (epoch/holder/heartbeat_at), но не удаляет единственную строку.
  foreach t in array array[
    'proj_stage_status', 'proj_unit_score', 'proj_standing', 'proj_match', 'proj_bracket_slot',
    'proj_final_ranking', 'proj_team_standing', 'proj_protest', 'worker_cursor',
    'recompute_job', 'claim_candidates'
  ] loop
    execute format('grant insert, update, delete on public.%I to nysana_worker', t);
    execute format('create policy worker_write on public.%I for all to nysana_worker
                    using (true) with check (true)', t);
  end loop;
  execute 'grant insert, update on public.worker_lease to nysana_worker';
  execute 'create policy worker_write on public.worker_lease for all to nysana_worker
           using (true) with check (true)';
end $$;
grant update (params_validated_hash, params_errors) on public.tournament_discipline to nysana_worker;
create policy worker_validate on public.tournament_discipline for update to nysana_worker
  using (true) with check (true);
grant usage on schema realtime to nysana_worker;
grant execute on function realtime.send(jsonb, text, text, boolean) to nysana_worker;

-- импорт (§2.2)
grant execute on function nysana_private.uuid_v7() to nysana_import;
grant select, insert on public.organization, public.discipline to nysana_import;
create policy import_org on public.organization for all to nysana_import using (true) with check (true);
create policy import_discipline on public.discipline for all to nysana_import using (true) with check (true);

-- tournament: колонки те же, что и у authenticated (20260924002000_rls.sql) —
-- id/org_id/import_owned не в гранте; import_owned ставит триггер tournament_bi.
grant select on public.tournament to nysana_import;
grant insert (id, org_id, slug, name, starts_on, ends_on, venue, timezone, visibility, status, settings)
  on public.tournament to nysana_import;
grant update (slug, name, starts_on, ends_on, venue, timezone, visibility, status, settings)
  on public.tournament to nysana_import;
create policy import_tournament_insert on public.tournament for insert to nysana_import
  with check (true);
create policy import_tournament_own on public.tournament for select to nysana_import
  using (import_owned);
create policy import_tournament_update on public.tournament for update to nysana_import
  using (import_owned) with check (import_owned);

-- §2.2: выход из режима импорта необратим — nysana_import не должен снова
-- включить import_mode на своём же турнире, чтобы вернуть себе доступ на
-- запись после того, как его выключили.
create function nysana_private.import_mode_one_way() returns trigger
language plpgsql set search_path = '' as $$
begin
  if current_user = 'nysana_import'
     and coalesce((old.settings ->> 'import_mode')::boolean, false) = false
     and coalesce((new.settings ->> 'import_mode')::boolean, false) = true then
    raise exception 'import_mode_one_way' using errcode = 'P0001';
  end if;
  return new;
end $$;
revoke execute on function nysana_private.import_mode_one_way() from public;
create trigger import_mode_one_way before update on public.tournament
  for each row execute function nysana_private.import_mode_one_way();

-- Конфигурация своих турниров — только пока import_mode = true (import_tournament,
-- задача 8). category/competition/delegation/entry/entry_member/target_assignment
-- без колоночных ограничений: у authenticated они тоже без ограничений (org_id
-- ведёт триггер aa_set_org, см. 20260924002000_rls.sql).
do $$
declare t text;
begin
  foreach t in array array[
    'category', 'competition', 'delegation', 'entry', 'entry_member', 'target_assignment'
  ] loop
    execute format('grant select, insert, update on public.%I to nysana_import', t);
    execute format('create policy import_config on public.%I for all to nysana_import
                    using (nysana_private.import_tournament(tournament_id))
                    with check (nysana_private.import_tournament(tournament_id))', t);
  end loop;
end $$;

-- stage/tournament_discipline: те же колоночные ограничения, что и у
-- authenticated (задача 20) — lifecycle/started_at/scoring_closed_at/
-- stage_event_no/bracket_size и rules_hash/params_validated_hash/params_errors/
-- approved_event_id ведёт конвейер приёма и rules.approve, не импорт.
grant select on public.tournament_discipline to nysana_import;
grant insert (id, tournament_id, org_id, discipline_id, params, format_version)
  on public.tournament_discipline to nysana_import;
grant update (params) on public.tournament_discipline to nysana_import;
create policy import_config on public.tournament_discipline for all to nysana_import
  using (nysana_private.import_tournament(tournament_id))
  with check (nysana_private.import_tournament(tournament_id));

grant select on public.stage to nysana_import;
grant insert (id, competition_id, tournament_id, org_id, kind, seq, params, protest_window)
  on public.stage to nysana_import;
grant update (params, protest_window, seq) on public.stage to nysana_import;
create policy import_config on public.stage for all to nysana_import
  using (nysana_private.import_tournament(tournament_id))
  with check (nysana_private.import_tournament(tournament_id));

-- заявки на людей (person_claim) импорт проводит через процедуру реестра —
-- подпроект 5; таблице отдельного гранта здесь нет.

-- таймауты (§9)
alter role authenticated set statement_timeout = '5s';
alter role authenticated set idle_in_transaction_session_timeout = '10s';
alter role authenticated set lock_timeout = '3s';
alter role anon set statement_timeout = '5s';
alter role nysana_worker set lock_timeout = '2s';
