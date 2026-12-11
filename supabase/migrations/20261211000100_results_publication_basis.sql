-- nysana:migration expand
-- Имена в результатах по основанию организатора (решение владельца
-- 2026-12-11, турнир ALTYN ORDA Атырау 2026). Международный турнир:
-- иностранцы в Nysana не войдут и согласие сами не дадут, а результаты
-- соревнований публичны (протоколы, положение). Поэтому у турнира может
-- быть признак settings.results_publication = 'organizer': в таблицах и
-- сетках ЭТОГО турнира (public_entry.display) виден человек с любым
-- согласием, кроме отозванного (consent_status = withdrawn — «скрыть по
-- просьбе»: set_publication_consent(…, false) у человека без других
-- пунктов согласия ставит именно его; оператор делает то же за человека).
-- Личная страница /p/ (person_public) по-прежнему только по согласию
-- самого человека (name_published) — здесь не меняется.
--
-- Признак ставит владелец турнира или оператор (settings уже в грантах
-- обновления турнира); для Атырау:
--   update public.tournament
--      set settings = jsonb_set(settings, '{results_publication}', '"organizer"')
--    where slug = 'altyn-orda-atyrau-2026';

create function nysana_private.results_by_organizer(p_tournament uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select coalesce((select t.settings ->> 'results_publication' = 'organizer'
                   from public.tournament t where t.id = p_tournament), false)
$$;
revoke execute on function nysana_private.results_by_organizer(uuid) from public;

create or replace function nysana_private.entry_display(p_entry uuid) returns jsonb
language sql stable security definer set search_path = '' as $$
  select case
    when e.kind = 'team' then e.name
    when nysana_private.name_published(p.consent_status, p.consent_scope)
      or (p.id is not null
          and p.anonymized_at is null
          and p.consent_status <> 'withdrawn'
          and nysana_private.results_by_organizer(e.tournament_id))
      then jsonb_build_object('family_name', p.family_name, 'given_name', p.given_name,
                              'latin_name', p.latin_name)
    else jsonb_build_object('placeholder', true, 'bib', e.bib)
  end
  from public.entry e
  left join lateral (
    select m.person_id from public.entry_member m
    where m.entry_id = e.id and e.kind = 'individual' and m.role = 'athlete'
    order by m.seq limit 1
  ) am on true
  left join public.person p on p.id = am.person_id
  where e.id = p_entry
$$;

insert into public.platform_setting (key, value) values ('schema_version', '"4.6"')
  on conflict (key) do update set value = excluded.value;
