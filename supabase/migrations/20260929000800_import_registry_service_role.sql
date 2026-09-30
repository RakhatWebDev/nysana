-- nysana:migration expand
-- Ревью задач 7–8 подпроекта 5 (минор 4): import_person_claim
-- (20260929000600_import_registry.sql) должен вызываться только ролью
-- nysana_import, но service_role получает EXECUTE на функции схемы public
-- правами по умолчанию Supabase — как и authenticated, у которой право уже
-- отозвано. Ни воркер, ни сервисные операции эту функцию не вызывают:
-- отзываем и у service_role.
revoke execute on function
  public.import_person_claim(uuid, uuid, uuid, text, text, text, text, text, uuid)
  from service_role;
