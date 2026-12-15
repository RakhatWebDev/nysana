-- nysana:migration expand
-- T11: приёмка импорта ALTYN ORDA Атырау 2026 пройдена 2026-12-15
-- (tools/atyrau run: код 0, acceptance/atyrau/known_corrections.yaml —
-- 794 расхождения описаны, одобрено владельцем). Владелец решил выключить
-- режим импорта у этого турнира (карточка решения 2026-12-15).
--
-- Выключение одностороннее для роли импорта (import_mode_one_way): после
-- него nysana_import больше не пишет в турнир. На базах без этого турнира
-- (локальные, CI) команда ничего не меняет.
update public.tournament
   set settings = jsonb_set(coalesce(settings, '{}'::jsonb), '{import_mode}', 'false')
 where slug = 'altyn-orda-atyrau-2026'
   and coalesce((settings ->> 'import_mode')::boolean, false);
