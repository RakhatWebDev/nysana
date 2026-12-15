-- nysana:migration expand
-- Трофеи и значки в профиле (задача T17 карты системы; одобрено Rakhat
-- 2026-12-14). Медали — места 1–3 итогов программ (proj_final_ranking)
-- публичных турниров платформы; клубные соревнования сюда не идут.
-- Значок «большой турнир» — у каждого, кто в нём стрелял; турнир большим
-- отмечает оператор в админке. Показываются в своём профиле, у подопечного
-- и на публичной странице /p/ (только если она открыта: person_public_source
-- уже отсекает скрытых, обезличенных и без согласия).

-- 1. Отметка «большой турнир» — в закрытой схеме, пишет только оператор.
create table nysana_private.major_tournament (
  tournament_id uuid primary key references public.tournament (id),
  marked_by uuid not null references public.app_user (id),
  marked_at timestamptz not null default now()
);
revoke all on nysana_private.major_tournament from public, anon, authenticated;
create trigger audit after insert or update or delete on nysana_private.major_tournament
  for each row execute function nysana_private.audit('values');

-- 2. Трофеи человека (с заявками слитых в него записей).
create function nysana_private.trophies_of(p_person uuid)
returns table (
  kind text,
  tournament_id uuid,
  tournament_slug text,
  tournament_name jsonb,
  starts_on date,
  competition_id uuid,
  discipline_name jsonb,
  category_name jsonb,
  place int
)
language sql stable security definer set search_path = '' as $$
  with recursive chain (id) as (
    select p_person
    union
    select p.id from public.person p join chain c on p.merged_into = c.id
  ),
  mine as (
    select distinct e.id as entry_id, e.tournament_id, e.competition_id
    from chain c
    join public.entry_member m on m.person_id = c.id
    join public.entry e on e.id = m.entry_id
    join public.tournament t on t.id = e.tournament_id
    where t.visibility = 'public' and t.status <> 'draft'
  )
  select 'medal', t.id, t.slug, t.name, t.starts_on, c.id, d.name, cat.name, r.place
  from mine x
  join public.proj_final_ranking r
    on r.competition_id = x.competition_id and r.entry_id = x.entry_id
  join public.tournament t on t.id = x.tournament_id
  join public.competition c on c.id = x.competition_id
  join public.tournament_discipline td on td.id = c.tournament_discipline_id
  join public.discipline d on d.id = td.discipline_id
  join public.category cat on cat.id = c.category_id
  where r.place between 1 and 3
  union all
  select distinct on (t.id) 'major', t.id, t.slug, t.name, t.starts_on,
         null::uuid, null::jsonb, null::jsonb, null::int
  from mine x
  join public.tournament t on t.id = x.tournament_id
  join nysana_private.major_tournament mt on mt.tournament_id = t.id
  order by 5 desc, 2, 1 desc, 9 nulls last
$$;
revoke execute on function nysana_private.trophies_of(uuid) from public;

-- Свои (p_person null) или подопечного — как person_competition_entries.
create function public.person_trophies(p_person uuid default null)
returns table (
  kind text, tournament_id uuid, tournament_slug text, tournament_name jsonb,
  starts_on date, competition_id uuid, discipline_name jsonb, category_name jsonb,
  place int)
language plpgsql stable security definer set search_path = '' as $$
declare
  v_person uuid;
begin
  if auth.uid() is null then
    raise exception 'not_authorized' using errcode = '42501';
  end if;
  if p_person is null then
    select u.person_id into v_person from public.app_user u where u.id = auth.uid();
    if v_person is null then
      return;
    end if;
  elsif nysana_private.can_manage_person(p_person) then
    v_person := p_person;
  else
    raise exception 'not_authorized' using errcode = '42501';
  end if;
  return query select * from nysana_private.trophies_of(v_person);
end $$;
revoke execute on function public.person_trophies(uuid) from public, anon;
grant execute on function public.person_trophies(uuid) to authenticated;

-- Публичная страница /p/KZ-…: только у тех, чья страница открыта.
create function public.public_person_trophies(p_nysana_no bigint)
returns table (
  kind text, tournament_id uuid, tournament_slug text, tournament_name jsonb,
  starts_on date, competition_id uuid, discipline_name jsonb, category_name jsonb,
  place int)
language sql stable security definer set search_path = '' as $$
  select t.*
  from nysana_private.person_public_source s
  cross join lateral nysana_private.trophies_of(s.person_id) t
  where s.nysana_no = p_nysana_no
$$;
revoke execute on function public.public_person_trophies(bigint) from public;
grant execute on function public.public_person_trophies(bigint) to anon, authenticated;

-- 3. Оператор: список турниров и отметка «большой».
create function public.operator_tournaments()
returns jsonb language plpgsql stable security definer set search_path = '' as $$
begin
  if not nysana_private.is_platform_operator() then
    raise exception 'not_authorized' using errcode = '42501';
  end if;
  return (select coalesce(jsonb_agg(jsonb_build_object(
            'id', t.id, 'slug', t.slug, 'name', t.name, 'starts_on', t.starts_on,
            'status', t.status, 'visibility', t.visibility,
            'major', mt.tournament_id is not null)
          order by t.starts_on desc, t.id), '[]'::jsonb)
          from public.tournament t
          left join nysana_private.major_tournament mt on mt.tournament_id = t.id);
end $$;
revoke execute on function public.operator_tournaments() from public, anon;
grant execute on function public.operator_tournaments() to authenticated;

create function public.operator_set_tournament_major(p_tournament uuid, p_major boolean)
returns void language plpgsql security definer set search_path = '' as $$
begin
  if not nysana_private.is_platform_operator() then
    raise exception 'not_authorized' using errcode = '42501';
  end if;
  if p_major is null or not exists (select 1 from public.tournament t where t.id = p_tournament) then
    raise exception 'unknown_tournament' using errcode = '22023';
  end if;
  if p_major then
    insert into nysana_private.major_tournament (tournament_id, marked_by)
    values (p_tournament, auth.uid())
    on conflict (tournament_id) do nothing;
  else
    delete from nysana_private.major_tournament where tournament_id = p_tournament;
  end if;
end $$;
revoke execute on function public.operator_set_tournament_major(uuid, boolean) from public, anon;
grant execute on function public.operator_set_tournament_major(uuid, boolean) to authenticated;

insert into public.platform_setting (key, value) values ('schema_version', '"4.19"')
  on conflict (key) do update set value = excluded.value;
