-- nysana:migration expand
-- Турнирный день, шаг 2 (T46): голосование «Кто победит» у матчей сетки.
-- Спека: docs/superpowers/specs/2026-12-17-tournament-day-design.md §3.
--
-- Голос — вошедшего пользователя (аккаунт), один на матч, меняется до
-- первой записи счёта. Таблица прогнозистов — по псевдониму. Клиенту
-- таблицы закрыты: только функции ниже. Денег и ставок нет.

-- 1. Таблицы.
create table nysana_private.match_vote (
  match_id uuid not null references public.match (id) on delete cascade,
  user_id uuid not null references auth.users (id) on delete cascade,
  tournament_id uuid not null references public.tournament (id) on delete cascade,
  entry_id uuid not null references public.entry (id) on delete cascade,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  primary key (match_id, user_id)
);
create index match_vote_tournament on nysana_private.match_vote (tournament_id);
create index match_vote_user on nysana_private.match_vote (user_id);
alter table nysana_private.match_vote enable row level security;
revoke all on nysana_private.match_vote from public, anon, authenticated;

create table nysana_private.predictor_alias (
  user_id uuid primary key references auth.users (id) on delete cascade,
  alias text not null check (char_length(alias) between 2 and 24 and alias = btrim(alias)),
  updated_at timestamptz not null default now()
);
create unique index predictor_alias_lower on nysana_private.predictor_alias (lower(alias));
alter table nysana_private.predictor_alias enable row level security;
revoke all on nysana_private.predictor_alias from public, anon, authenticated;

-- С какого круга открыто голосование: круг от финала (1 — финал, 2 — 1/2,
-- 3 — 1/4 …); null — со всех кругов (по умолчанию).
create table nysana_private.vote_setting (
  tournament_id uuid primary key references public.tournament (id) on delete cascade,
  from_round_from_end int check (from_round_from_end between 1 and 10)
);
revoke all on nysana_private.vote_setting from public, anon, authenticated;

-- 2. Круг матча от финала: финал 1, полуфинал 2, …; матч за 3-е место — 2.
create function nysana_private.round_from_end(p_match uuid) returns int
language sql stable security definer set search_path = '' as $$
  select case when m.kind = 'third' then 2
              else (select max(x.round) from public.match x
                    where x.stage_id = m.stage_id and x.kind = 'main') - m.round + 1
         end
  from public.match m where m.id = p_match
$$;
revoke execute on function nysana_private.round_from_end(uuid) from public;

-- Очки за угаданный матч: финал 3, полуфинал и бронза 2, раньше 1.
create function nysana_private.vote_points(p_match uuid) returns int
language sql stable security definer set search_path = '' as $$
  select case nysana_private.round_from_end(p_match) when 1 then 3 when 2 then 2 else 1 end
$$;
revoke execute on function nysana_private.vote_points(uuid) from public;

-- В матче уже есть счёт: записан хоть один подход, матч идёт или решён.
create function nysana_private.match_scored(p_match uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (
           select 1 from public.proj_match pm
           where pm.match_id = p_match
             and (pm.winner_entry is not null
                  or coalesce(pm.status, 'pending') <> 'pending'))
      or exists (
           select 1 from public.result_unit u
           join public.proj_unit_score ps on ps.unit_id = u.id and ps.total is not null
           where u.match_id = p_match)
$$;
revoke execute on function nysana_private.match_scored(uuid) from public;

-- Голосование по матчу открыто: публичный турнир не в черновике, оба
-- соперника известны, счёта нет, круг разрешён настройкой.
create function nysana_private.vote_open(p_match uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select coalesce((
    select t.visibility = 'public' and t.status <> 'draft'
           and pm.entry1 is not null and pm.entry2 is not null
           and not nysana_private.match_scored(m.id)
           and (vs.from_round_from_end is null
                or nysana_private.round_from_end(m.id) <= vs.from_round_from_end)
    from public.match m
    join public.tournament t on t.id = m.tournament_id
    join public.proj_match pm on pm.match_id = m.id
    left join nysana_private.vote_setting vs on vs.tournament_id = m.tournament_id
    where m.id = p_match), false)
$$;
revoke execute on function nysana_private.vote_open(uuid) from public;

-- 3. Псевдоним прогнозиста: 2–24 знака, уникальный без учёта регистра.
create function public.set_predictor_alias(p_alias text) returns text
language plpgsql volatile security definer set search_path = '' as $$
declare
  v_alias text := btrim(coalesce(p_alias, ''));
begin
  if auth.uid() is null then
    raise exception 'not_signed_in' using errcode = '42501';
  end if;
  if char_length(v_alias) not between 2 and 24 then
    raise exception 'alias_invalid' using errcode = '22023';
  end if;
  if exists (select 1 from nysana_private.predictor_alias a
             where lower(a.alias) = lower(v_alias) and a.user_id <> auth.uid()) then
    raise exception 'alias_taken' using errcode = '23505';
  end if;
  insert into nysana_private.predictor_alias (user_id, alias) values (auth.uid(), v_alias)
  on conflict (user_id) do update set alias = excluded.alias, updated_at = now();
  return v_alias;
exception
  when unique_violation then
    raise exception 'alias_taken' using errcode = '23505';
end $$;
revoke execute on function public.set_predictor_alias(text) from public;
grant execute on function public.set_predictor_alias(text) to authenticated;

create function public.my_predictor_alias() returns text
language sql stable security definer set search_path = '' as $$
  select a.alias from nysana_private.predictor_alias a where a.user_id = auth.uid()
$$;
revoke execute on function public.my_predictor_alias() from public;
grant execute on function public.my_predictor_alias() to authenticated;

-- 4. Голос: за одного из соперников; null — снять голос. Только пока
-- голосование открыто и после выбора псевдонима.
create function public.vote_match(p_match uuid, p_entry uuid) returns void
language plpgsql volatile security definer set search_path = '' as $$
declare
  v_t uuid;
begin
  if auth.uid() is null then
    raise exception 'not_signed_in' using errcode = '42501';
  end if;
  if not exists (select 1 from nysana_private.predictor_alias a where a.user_id = auth.uid()) then
    raise exception 'alias_required' using errcode = '22023';
  end if;
  -- Матч заблокирован на время голоса: счёт не придёт между проверкой и
  -- записью незамеченным.
  select m.tournament_id into v_t from public.match m where m.id = p_match for share;
  if v_t is null or not nysana_private.vote_open(p_match) then
    raise exception 'vote_closed' using errcode = '22023';
  end if;
  if p_entry is null then
    delete from nysana_private.match_vote where match_id = p_match and user_id = auth.uid();
    return;
  end if;
  if not exists (select 1 from public.proj_match pm
                 where pm.match_id = p_match and p_entry in (pm.entry1, pm.entry2)) then
    raise exception 'vote_invalid' using errcode = '22023';
  end if;
  insert into nysana_private.match_vote (match_id, user_id, tournament_id, entry_id)
  values (p_match, auth.uid(), v_t, p_entry)
  on conflict (match_id, user_id)
  do update set entry_id = excluded.entry_id, updated_at = now();
end $$;
revoke execute on function public.vote_match(uuid, uuid) from public;
grant execute on function public.vote_match(uuid, uuid) to authenticated;

-- 5. Голоса турнира по матчам: за первого и второго, свой голос, открыто ли
-- и сколько очков даёт матч. Матчи без голосов — тоже, если голосование
-- открыто. Проценты всем (веб показывает их без кнопок); приложение
-- скрывает их до своего голоса.
create function public.match_vote_tally(p_tournament uuid)
returns table (match_id uuid, votes1 int, votes2 int, my_entry uuid, open boolean, points int)
language sql stable security definer set search_path = '' as $$
  select m.id,
         count(v.user_id) filter (where v.entry_id = pm.entry1)::int,
         count(v.user_id) filter (where v.entry_id = pm.entry2)::int,
         max(v.entry_id::text) filter (where v.user_id = auth.uid())::uuid,
         nysana_private.vote_open(m.id),
         nysana_private.vote_points(m.id)
  from public.match m
  join public.proj_match pm on pm.match_id = m.id
  left join nysana_private.match_vote v on v.match_id = m.id
  where m.tournament_id = p_tournament
    and nysana_private.is_public_tournament(p_tournament)
  group by m.id, pm.entry1, pm.entry2
  having count(v.user_id) > 0 or nysana_private.vote_open(m.id)
  order by m.id
$$;
revoke execute on function public.match_vote_tally(uuid) from public;
grant execute on function public.match_vote_tally(uuid) to anon, authenticated;

-- 6. Таблица прогнозистов турнира: очки за угаданные решённые матчи.
-- Только псевдонимы; свою строку человек узнаёт по is_me.
create function public.predictor_table(p_tournament uuid)
returns table (rank int, alias text, points int, correct int, decided int, votes int,
               is_me boolean)
language sql stable security definer set search_path = '' as $$
  with s as (
    select v.user_id,
           coalesce(sum(nysana_private.vote_points(v.match_id))
                      filter (where pm.winner_entry = v.entry_id), 0)::int as points,
           count(*) filter (where pm.winner_entry = v.entry_id)::int as correct,
           count(*) filter (where pm.winner_entry is not null)::int as decided,
           count(*)::int as votes
    from nysana_private.match_vote v
    left join public.proj_match pm on pm.match_id = v.match_id
    where v.tournament_id = p_tournament
      and nysana_private.is_public_tournament(p_tournament)
    group by v.user_id
  )
  select (rank() over (order by s.points desc, s.correct desc))::int,
         a.alias, s.points, s.correct, s.decided, s.votes,
         s.user_id = auth.uid()
  from s join nysana_private.predictor_alias a on a.user_id = s.user_id
  order by s.points desc, s.correct desc, lower(a.alias)
$$;
revoke execute on function public.predictor_table(uuid) from public;
grant execute on function public.predictor_table(uuid) to anon, authenticated;

-- 7. Оператор: с какого круга голосование (null — со всех).
create function public.operator_vote_settings()
returns table (tournament_id uuid, from_round_from_end int)
language plpgsql stable security definer set search_path = '' as $$
begin
  perform nysana_private.setup_require_operator();
  return query select vs.tournament_id, vs.from_round_from_end
               from nysana_private.vote_setting vs order by vs.tournament_id;
end $$;
revoke execute on function public.operator_vote_settings() from public;
grant execute on function public.operator_vote_settings() to authenticated;

create function public.operator_set_vote_from_round(p_tournament uuid, p_from int)
returns void language plpgsql volatile security definer set search_path = '' as $$
begin
  perform nysana_private.setup_require_operator();
  if p_from is not null and p_from not between 1 and 10 then
    raise exception 'vote_round_invalid' using errcode = '22023';
  end if;
  insert into nysana_private.vote_setting (tournament_id, from_round_from_end)
  values (p_tournament, p_from)
  on conflict (tournament_id) do update set from_round_from_end = excluded.from_round_from_end;
end $$;
revoke execute on function public.operator_set_vote_from_round(uuid, int) from public;
grant execute on function public.operator_set_vote_from_round(uuid, int) to authenticated;

insert into public.platform_setting (key, value) values ('schema_version', '"4.41"')
  on conflict (key) do update set value = excluded.value;
