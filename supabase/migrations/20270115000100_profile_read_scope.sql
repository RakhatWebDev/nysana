-- nysana:migration expand
-- Область чтения профилей: одно правило для взрослых и детей.
--
-- Полную строку профиля и формы имени читают сам человек, его управляющие,
-- оператор и персонал турнира, где человек заявлен. Остальные экраны
-- получают имена через свои функции и public.person_public, где уже
-- учтены согласие и «Скрыть имя».

drop policy person_read on public.person;
create policy person_read on public.person for select to authenticated using (
  nysana_private.can_manage_person(id)
  or nysana_private.sees_entered_person(id));

insert into public.platform_setting (key, value) values ('schema_version', '"4.49"')
  on conflict (key) do update set value = excluded.value;
