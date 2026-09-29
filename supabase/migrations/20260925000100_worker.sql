-- nysana:migration expand
-- Роль входа воркера, версия схемы, доступ на чтение (§2 доп. подпроекта 3, §5.1).

do $$
begin
  if not exists (select 1 from pg_roles where rolname = 'nysana_worker_login') then
    create role nysana_worker_login login noinherit;
  end if;
end $$;
grant nysana_worker to nysana_worker_login;

insert into public.platform_setting (key, value) values ('schema_version', '"3.1"')
  on conflict (key) do update set value = excluded.value;

-- Все текущие таблицы public уже читаются nysana_worker (задача 22
-- подпроекта 2, 20260924002300_final_review_fixes.sql); цикл ниже —
-- защита на будущее для таблиц, которые появятся без такого гранта.
do $$
declare t text;
begin
  for t in select c.relname from pg_class c join pg_namespace n on n.oid = c.relnamespace
           where n.nspname = 'public' and c.relkind = 'r'
             and not has_table_privilege('nysana_worker', n.nspname || '.' || c.relname, 'select')
  loop
    execute format('grant select on public.%I to nysana_worker', t);
    execute format('create policy worker_read on public.%I for select to nysana_worker using (true)', t);
  end loop;
end $$;

grant execute on function nysana_private.admitted(public.event_log) to nysana_worker;
