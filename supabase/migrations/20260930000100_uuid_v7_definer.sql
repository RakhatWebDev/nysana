-- nysana:migration expand
-- Финальное ревью подпроекта 5: `nysana_private.uuid_v7()` вызывает
-- `extensions.gen_random_bytes`, а у служебных ролей (`nysana_worker`,
-- `nysana_import`) нет USAGE на схему `extensions`. Функция была
-- `security invoker`, поэтому любая вставка без явного id (например,
-- `recompute_job` из `checkCoreVersion`/`selfCheck` воркера) падала с 42501 —
-- после смены coreVersion воркер уходил в цикл перезапусков.
-- `security definer` (владелец postgres) даёт ровно одну возможность —
-- случайный UUID v7: аргументов нет, таблиц функция не читает,
-- `search_path = ''` остаётся. Права на выполнение не меняются.
alter function nysana_private.uuid_v7() security definer;
alter function nysana_private.uuid_v7() set search_path = '';
revoke execute on function nysana_private.uuid_v7() from public;
