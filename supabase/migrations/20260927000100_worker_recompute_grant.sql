-- nysana:migration expand
-- Воркер ставит задания пересчёта сам (`core_version`, `self_check`,
-- продолжение задания по бюджету — §3, §9 доп. подпроекта 3), а
-- `recompute_job.id` по умолчанию — `nysana_private.uuid_v7()`, на которую у
-- `nysana_worker` не было `execute`: любая такая вставка падала с 42501.
-- Найдено при сборке `main` (задача 14).
grant execute on function nysana_private.uuid_v7() to nysana_worker;

insert into public.platform_setting (key, value) values ('schema_version', '"3.2"')
  on conflict (key) do update set value = excluded.value;
