-- nysana:migration expand
-- Fix wave по финальному ревью подпроекта 4 (I1, final-review-findings.md):
-- own_event_status был дан только authenticated, а submit_events (который
-- его вызывает при статусе duplicate) дан также nysana_import — повтор
-- уже импортированного события через роль импорта падал 42501 вместо
-- обычного duplicate, что ломает безопасный повтор частично успевшей
-- пачки легаси-импорта. submit_one тем же ролям уже дан отдельно
-- (20260924002200_roles_worker.sql): own_event_status просто отстал.
grant execute on function nysana_private.own_event_status(uuid) to nysana_import;
