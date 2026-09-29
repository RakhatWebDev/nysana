begin;
\ir _support/helpers.psql
select plan(5);

-- I1 (final-review-findings.md, fix wave for PR #6): own_event_status was
-- granted only to authenticated, while submit_events (which calls it on a
-- duplicate outcome) is also granted to nysana_import for legacy import
-- retries. Resubmitting an already-imported event through the import role
-- raised 42501 (permission denied for function own_event_status) instead of
-- the usual duplicate status, breaking a safe retry of a batch that already
-- partially succeeded.
do $$
begin
  perform tests.world();
  perform tests.force_start(tests.wid('s1'));
  perform tests.put('ev', tests.ev('timer.stopped', '{}',
    jsonb_build_object('stage_id', tests.wid('s1')))::text);
  -- nysana_import ниже отправляет как legacy_import: включаем разрешение
  -- на импорт этому турниру (не влияет на первую отправку, она обычная).
  update public.tournament set import_owned = true,
    settings = settings || '{"import_mode": true}'::jsonb
    where id = tests.wid('t');
end $$;

create function pg_temp.submit(p jsonb) returns jsonb
language sql as $$ select public.submit_events(jsonb_build_array(p)) -> 0 $$;

do $$ begin perform tests.login(tests.wid('u_time')); end $$;
set local role authenticated;
select is(pg_temp.submit(tests.val('ev')::jsonb) ->> 'status', 'accepted',
  'first send by the device is accepted');
reset role;

-- Импорт (роль nysana_import) повторяет ту же пачку, того же автора (сессия
-- не менялась в транзакции) — как при безопасном повторе частично успевшей
-- легаси-выгрузки. `source` не входит в хеш совпадения (event_hash), так что
-- тот же конверт с source: legacy_import совпадает с уже принятым.
set local role nysana_import;
select is(
  pg_temp.submit(tests.val('ev')::jsonb || jsonb_build_object('source', 'legacy_import')) ->> 'status',
  'duplicate',
  'resubmitting an already-imported event as nysana_import is a normal '
  'duplicate, not a permission error');
reset role;

-- Исходное событие — из предыдущего прогона импорта (сама роль
-- nysana_import, тот же импортёр): повтор в следующем прогоне получает
-- duplicate с исходным статусом, как и устройство (§7 п. 2).
do $$
begin
  perform tests.put('ev2', (tests.ev('stage.legacy_certified', '{}',
    jsonb_build_object('stage_id', tests.wid('s1'), 'source', 'legacy_import',
      'client_recorded_at', '2026-09-11T10:00:00Z')))::text);
end $$;
set local role nysana_import;
select is(pg_temp.submit(tests.val('ev2')::jsonb) ->> 'status', 'accepted',
  'the previous import run writes the event');
create temp table again on commit drop as
  select pg_temp.submit(tests.val('ev2')::jsonb) as r;
select is((select r ->> 'status' from again), 'duplicate',
  'the next import run gets duplicate');
select is((select r ->> 'original_status' from again), 'accepted',
  'with the original status of the import run');
reset role;

select * from finish();
rollback;
