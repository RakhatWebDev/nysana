-- nysana:migration expand
-- Право воркера слать сообщения в Realtime (§8, §4 доп. подпроекта 3, задача
-- 9): `grant execute on function realtime.send(...)  to nysana_worker`
-- (20260924002200_roles_worker.sql) само по себе недостаточно — EXECUTE на
-- этой функции и так есть у PUBLIC по умолчанию (обычное поведение Postgres
-- для функций), а тело `realtime.send` (security invoker) делает `insert
-- into realtime.messages`; никто не давал nysana_worker insert на саму
-- таблицу. Дать его прямым `grant` из миграции нельзя: миграции применяются
-- ролью `postgres`, а `realtime.messages` принадлежит `supabase_realtime_
-- admin` — `postgres` держит на неё привилегии без grant option (проверено:
-- `grant insert on realtime.messages to nysana_worker` от имени `postgres`
-- молча ничего не даёт, `has_table_privilege` после этого — false).
--
-- Обёртка ниже — тот же приём, которым уже пользуются `nysana_private.
-- after_broadcast`/`apply_timer` (20260924002100_public_realtime.sql) для
-- триггеров: security definer, выполняется от имени того, кем применена эта
-- миграция (`postgres`) — а у него самого insert на `realtime.messages` уже
-- есть (`postgres=arwdDxtm/supabase_realtime_admin`) и RLS он обходит
-- (`rolbypassrls`). Поведение (payload/канал/moment отправки) не меняется —
-- меняется только то, чьей привилегией фактически выполняется `insert`.
create function nysana_private.worker_broadcast(
  p_payload jsonb, p_event text, p_topic text, p_private boolean
) returns void
language sql security definer set search_path = '' as $$
  select realtime.send(p_payload, p_event, p_topic, p_private)
$$;
revoke execute on function nysana_private.worker_broadcast(jsonb, text, text, boolean)
  from public;
grant execute on function nysana_private.worker_broadcast(jsonb, text, text, boolean)
  to nysana_worker;
