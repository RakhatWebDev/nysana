-- nysana:migration expand
-- Медиа-помощник турнира, шаг 3 (T54): розыгрыш призов среди участников,
-- забравших профиль Nysana. Спека docs/superpowers/specs/2026-12-17-media-kit-design.md §4.
--
-- Победителя выбирает сервер и записывает: приз, кто, кто разыгрывал, когда,
-- сколько было в барабане. Переиграть нельзя: оператор отмечает «не вручён»
-- и разыгрывает приз заново. Выигравший (и тот, кому не вручили) в этом
-- турнире больше не участвует. Таблица закрыта клиенту: только функции.

-- 1. Таблица.
create table nysana_private.prize_draw (
  id uuid primary key default nysana_private.uuid_v7(),
  tournament_id uuid not null references public.tournament (id) on delete cascade,
  -- Программа, которой ограничили розыгрыш; null — весь турнир.
  competition_id uuid references public.competition (id) on delete set null,
  prize text not null check (char_length(prize) between 1 and 100 and prize = btrim(prize)),
  person_id uuid not null references public.person (id),
  entry_id uuid not null references public.entry (id) on delete cascade,
  pool int not null check (pool > 0),
  status text not null default 'won' check (status in ('won', 'not_handed')),
  drawn_by uuid references auth.users (id) on delete set null,
  drawn_at timestamptz not null default now(),
  not_handed_by uuid references auth.users (id) on delete set null,
  not_handed_at timestamptz
);
create index prize_draw_tournament on nysana_private.prize_draw (tournament_id, drawn_at);
create index prize_draw_person on nysana_private.prize_draw (person_id);
alter table nysana_private.prize_draw enable row level security;
revoke all on nysana_private.prize_draw from public, anon, authenticated;

-- 2. Барабан: по одному участию на человека (активная заявка, лучник, профиль
-- забран), без тех, кто уже есть в розыгрышах этого турнира.
create function nysana_private.prize_pool(p_tournament uuid, p_competition uuid)
returns table (person_id uuid, entry_id uuid)
language sql stable security definer set search_path = '' as $$
  select distinct on (m.person_id) m.person_id, e.id
  from public.entry e
  join public.entry_member m on m.entry_id = e.id and m.role = 'athlete'
  join public.person p on p.id = m.person_id
  where e.tournament_id = p_tournament
    and e.status = 'active'
    and (p_competition is null or e.competition_id = p_competition)
    and p.anonymized_at is null
    and nysana_private.person_owned(p.id)
    and not exists (select 1 from nysana_private.prize_draw d
                    where d.tournament_id = p_tournament and d.person_id = m.person_id)
  order by m.person_id, e.id
$$;
revoke execute on function nysana_private.prize_pool(uuid, uuid) from public;

create function nysana_private.prize_check(p_tournament uuid, p_competition uuid)
returns void language plpgsql stable security definer set search_path = '' as $$
begin
  if not nysana_private.is_platform_operator() then
    raise exception 'not_authorized' using errcode = '42501';
  end if;
  if not exists (select 1 from public.tournament t where t.id = p_tournament) then
    raise exception 'unknown_tournament' using errcode = '22023';
  end if;
  if p_competition is not null and not exists (
       select 1 from public.competition c
       where c.id = p_competition and c.tournament_id = p_tournament) then
    raise exception 'unknown_competition' using errcode = '22023';
  end if;
end $$;
revoke execute on function nysana_private.prize_check(uuid, uuid) from public;

-- Запись розыгрыша для админки и экрана проектора.
create function nysana_private.prize_row(p_draw uuid, p_locale text) returns jsonb
language sql stable security definer set search_path = '' as $$
  select jsonb_build_object(
    'id', d.id,
    'prize', d.prize,
    'competition_id', d.competition_id,
    'entry_competition_id', e.competition_id,
    'person_id', d.person_id,
    'nysana_no', public.nysana_no_text(p.nysana_no),
    'name', public.person_display_name(p.id, p_locale),
    'region', dl.name,
    'country', dl.country,
    'pool', d.pool,
    'status', d.status,
    'drawn_at', d.drawn_at,
    'drawn_by', au.email,
    'not_handed_at', d.not_handed_at)
  from nysana_private.prize_draw d
  join public.person p on p.id = d.person_id
  join public.entry e on e.id = d.entry_id
  join public.delegation dl on dl.id = e.delegation_id
  left join auth.users au on au.id = d.drawn_by
  where d.id = p_draw
$$;
revoke execute on function nysana_private.prize_row(uuid, text) from public;

-- 3. Админка. Сколько в барабане и сколько всего участников (с профилем и без).
create function public.operator_prize_pool(p_tournament uuid, p_competition uuid default null)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
begin
  perform nysana_private.prize_check(p_tournament, p_competition);
  return jsonb_build_object(
    'eligible', (select count(*) from nysana_private.prize_pool(p_tournament, p_competition)),
    'participants', (
      select count(distinct m.person_id)
      from public.entry e
      join public.entry_member m on m.entry_id = e.id and m.role = 'athlete'
      where e.tournament_id = p_tournament and e.status = 'active'
        and (p_competition is null or e.competition_id = p_competition)),
    'owned', (
      select count(distinct m.person_id)
      from public.entry e
      join public.entry_member m on m.entry_id = e.id and m.role = 'athlete'
      where e.tournament_id = p_tournament and e.status = 'active'
        and (p_competition is null or e.competition_id = p_competition)
        and nysana_private.person_owned(m.person_id)));
end $$;
revoke execute on function public.operator_prize_pool(uuid, uuid) from public, anon;
grant execute on function public.operator_prize_pool(uuid, uuid) to authenticated;

-- Разыграть приз: случайный человек из барабана. Два оператора одновременно
-- не разыграют одного и того же: розыгрыши турнира идут по очереди.
create function public.operator_prize_draw(
  p_tournament uuid, p_prize text, p_competition uuid default null, p_locale text default 'ru')
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  v_prize text := btrim(coalesce(p_prize, ''));
  v_pool int;
  v_pick record;
  v_id uuid;
begin
  perform nysana_private.prize_check(p_tournament, p_competition);
  if char_length(v_prize) not between 1 and 100 then
    raise exception 'invalid_prize' using errcode = '22023';
  end if;
  perform pg_advisory_xact_lock(hashtextextended('prize_draw:' || p_tournament::text, 0));

  select count(*) into v_pool from nysana_private.prize_pool(p_tournament, p_competition);
  if v_pool = 0 then
    raise exception 'prize_pool_empty' using errcode = '22023';
  end if;
  select * into v_pick from nysana_private.prize_pool(p_tournament, p_competition)
  order by random() limit 1;

  insert into nysana_private.prize_draw
    (tournament_id, competition_id, prize, person_id, entry_id, pool, drawn_by)
  values (p_tournament, p_competition, v_prize, v_pick.person_id, v_pick.entry_id,
          v_pool, auth.uid())
  returning id into v_id;
  return nysana_private.prize_row(v_id, nysana_private.operator_locale(p_locale));
end $$;
revoke execute on function public.operator_prize_draw(uuid, text, uuid, text) from public, anon;
grant execute on function public.operator_prize_draw(uuid, text, uuid, text) to authenticated;

-- Все розыгрыши турнира, новые сверху.
create function public.operator_prize_draws(p_tournament uuid, p_locale text default 'ru')
returns jsonb language plpgsql stable security definer set search_path = '' as $$
begin
  perform nysana_private.prize_check(p_tournament, null);
  return coalesce((
    select jsonb_agg(nysana_private.prize_row(d.id, nysana_private.operator_locale(p_locale))
                     order by d.drawn_at desc, d.id desc)
    from nysana_private.prize_draw d where d.tournament_id = p_tournament), '[]'::jsonb);
end $$;
revoke execute on function public.operator_prize_draws(uuid, text) from public, anon;
grant execute on function public.operator_prize_draws(uuid, text) to authenticated;

-- «Не вручён»: победителя не было. Он остаётся вне барабана этого турнира.
create function public.operator_prize_not_handed(p_draw uuid) returns void
language plpgsql security definer set search_path = '' as $$
begin
  if not nysana_private.is_platform_operator() then
    raise exception 'not_authorized' using errcode = '42501';
  end if;
  update nysana_private.prize_draw
     set status = 'not_handed', not_handed_by = auth.uid(), not_handed_at = now()
   where id = p_draw and status = 'won';
  if not found then
    raise exception 'unknown_draw' using errcode = '22023';
  end if;
end $$;
revoke execute on function public.operator_prize_not_handed(uuid) from public, anon;
grant execute on function public.operator_prize_not_handed(uuid) to authenticated;

-- 4. Приложение, «Я в турнире»: «Вы выиграли: <приз>». Свои (по цепочке
-- слияний) или подопечного; только публичные турниры, только вручённые.
create function public.person_prizes(p_person uuid default null)
returns table (tournament_id uuid, prize text, drawn_at timestamptz)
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
  return query
    with recursive chain (id) as (
      select v_person
      union
      select p.id from public.person p join chain c on p.merged_into = c.id
    )
    select d.tournament_id, d.prize, d.drawn_at
    from chain c
    join nysana_private.prize_draw d on d.person_id = c.id
    where d.status = 'won'
      and nysana_private.is_public_tournament(d.tournament_id)
    order by d.drawn_at;
end $$;
revoke execute on function public.person_prizes(uuid) from public, anon;
grant execute on function public.person_prizes(uuid) to authenticated;

-- Версия схемы: аддитивное изменение.
insert into public.platform_setting (key, value) values ('schema_version', '"4.44"')
  on conflict (key) do update set value = excluded.value;
