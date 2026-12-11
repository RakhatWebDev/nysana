-- nysana:migration expand
-- Тренировки v1 (T13): личный дневник спортсмена. Дизайн — Claude Docs
-- «Тренировки в Nysana: первая версия» (2026-12-11), спецификация платформы
-- §5.3. Журнал официальных событий турнира не затрагивается: тренировки —
-- своя область данных и свой лёгкий канал синхронизации (T14).
--
-- Модель:
--   training_template   свой план блоков («Жамбы 30 м 5×5, потом Қалқан 50 м 5×9»)
--   training_session    тренировка: время, место, «перед стартом», самочувствие, заметка
--   training_block      блок: дисциплина + дистанция; «только счёт» или «подходы»
--   training_end        подход: попадания из N или очки по зонам за каждую стрелу
--   training_month_goal цель месяца — объём (стрел в месяц)
--
-- Права: всё видит и пишет только владелец (owner_id = auth.uid()).
-- Оператор платформы тренировок тоже не видит. Тренер — позже (T21).
-- Владелец — аккаунт (app_user), а не person: дневник ведут и до того, как
-- человек получил или подтвердил Nysana ID.
--
-- Синхронизация (T14). Строки создаёт телефон: id — uuid клиента. Клиент
-- ничего не пишет в таблицы напрямую — только через training_push (одна
-- пачка, построчно, последний по времени клиента выигрывает), а читает
-- изменения через training_pull по курсору server_seq. Удаление — пометка
-- deleted_at (её должны увидеть другие устройства владельца), и она
-- необратима.

-- 1. Курсор синхронизации: одна последовательность на все таблицы
-- тренировок. Записи одного владельца сериализует блокировка в
-- training_push, поэтому номера его строк растут в порядке фиксации, и
-- курсор «всё после N» ничего не пропускает.
create sequence nysana_private.training_seq;
revoke all on sequence nysana_private.training_seq from public;

-- 2. Таблицы. Общие колонки синхронизации у каждой:
--   client_updated_at — когда строку изменили на телефоне (часы с поправкой
--                       к серверу); по ним решается, чья правка новее;
--   deleted_at        — пометка удаления;
--   server_seq        — курсор training_pull, ставит сервер;
--   server_updated_at — когда сервер принял последнюю правку.
-- Дочерние строки ссылаются на родителя парой (id, owner_id): строку нельзя
-- повесить на чужую тренировку, даже зная её id.

create table public.training_template (
  id uuid primary key,
  owner_id uuid not null references public.app_user (id) on delete cascade,
  name text not null check (char_length(name) between 1 and 100),
  -- Блоки шаблона в форме training_block без id и подходов:
  -- [{kind, purpose?, discipline_key?, distance_m?, scoring?, arrows_per_end?, planned_ends?}].
  -- Форму проверяет клиент; сервер держит только размер.
  blocks jsonb not null check (
    jsonb_typeof(blocks) = 'array'
    and jsonb_array_length(blocks) between 1 and 30
    and octet_length(blocks::text) <= 16384),
  client_updated_at timestamptz not null,
  deleted_at timestamptz,
  server_seq bigint not null,
  server_updated_at timestamptz not null default now(),
  unique (id, owner_id)
);

create table public.training_session (
  id uuid primary key,
  owner_id uuid not null references public.app_user (id) on delete cascade,
  started_at timestamptz not null,
  -- Пусто — тренировка идёт. «Закончить» ставит время; незаконченных
  -- тренировок в смысле дизайна нет: что отстреляно, то и сохранено.
  ended_at timestamptz,
  place text check (char_length(place) <= 200),
  -- «Перед стартом»: турнир платформы или, если его там нет, название.
  before_competition boolean not null default false,
  tournament_id uuid references public.tournament (id),
  competition_label text check (char_length(competition_label) <= 200),
  -- «Как прошло»: зелёный, жёлтый, красный; можно пропустить.
  mood text check (mood in ('good', 'ok', 'bad')),
  note text check (char_length(note) <= 2000),
  template_id uuid,
  client_updated_at timestamptz not null,
  deleted_at timestamptz,
  server_seq bigint not null,
  server_updated_at timestamptz not null default now(),
  unique (id, owner_id),
  foreign key (template_id, owner_id) references public.training_template (id, owner_id),
  check (ended_at is null or ended_at >= started_at),
  check (before_competition or (tournament_id is null and competition_label is null))
);
create index training_session_owner_started on public.training_session (owner_id, started_at desc);

create table public.training_block (
  id uuid primary key,
  owner_id uuid not null,
  session_id uuid not null,
  -- Порядок блоков в тренировке; не уникален: два устройства могут
  -- временно дать одинаковый номер, порядок тогда — по (position, id).
  position int not null check (position between 1 and 200),
  -- count — «без счёта»: только число стрел (разминка, пристрелка, техника);
  -- ends — подходы с результатом.
  kind text not null check (kind in ('count', 'ends')),
  purpose text check (purpose in ('warmup', 'sighting', 'technique', 'work')),
  -- Ключ дисциплины каталога (jamby, qalqan, puta …); пусто — своя.
  discipline_key text check (discipline_key ~ '^[a-z][a-z0-9_]{0,63}$'),
  discipline_label text check (char_length(discipline_label) <= 100),
  distance_m numeric(5, 1) check (distance_m > 0 and distance_m <= 150),
  -- hits — «попал или нет» (Жамбы, Қалқан); zones — очки 0–10 за стрелу.
  scoring text check (scoring in ('hits', 'zones')),
  arrows_per_end smallint check (arrows_per_end between 1 and 36),
  -- План; «+ подход» его превышает, «Закончить» оставляет недострелянным.
  planned_ends smallint check (planned_ends between 1 and 100),
  -- Только у count: стрелы, накопленные кнопкой «+ стрелы».
  arrow_count int check (arrow_count between 0 and 2000),
  client_updated_at timestamptz not null,
  deleted_at timestamptz,
  server_seq bigint not null,
  server_updated_at timestamptz not null default now(),
  unique (id, owner_id),
  foreign key (session_id, owner_id) references public.training_session (id, owner_id) on delete cascade,
  check (case kind
    when 'count' then arrow_count is not null and scoring is null
                      and arrows_per_end is null and planned_ends is null
    else arrow_count is null and scoring is not null and arrows_per_end is not null
  end)
);
create index training_block_session on public.training_block (session_id);

create table public.training_end (
  id uuid primary key,
  owner_id uuid not null,
  block_id uuid not null,
  position int not null check (position between 1 and 500),
  -- Стрел в этом подходе (может отличаться от arrows_per_end блока).
  arrows smallint not null check (arrows between 1 and 36),
  -- Ровно одно из двух, по scoring блока: hits — число попаданий;
  -- scores — очки каждой стрелы по порядку, 0 — промах.
  hits smallint check (hits between 0 and arrows),
  scores smallint[] check (
    array_ndims(scores) = 1
    and cardinality(scores) = arrows
    and scores operator(pg_catalog.<@) '{0,1,2,3,4,5,6,7,8,9,10}'::smallint[]),
  client_updated_at timestamptz not null,
  deleted_at timestamptz,
  server_seq bigint not null,
  server_updated_at timestamptz not null default now(),
  foreign key (block_id, owner_id) references public.training_block (id, owner_id) on delete cascade,
  check ((hits is null) <> (scores is null))
);
create index training_end_block on public.training_end (block_id);

-- Цель месяца: одна на владельца и месяц, поэтому ключ — (owner_id, month),
-- а не uuid клиента: два устройства, поставившие цель на один месяц,
-- правят одну строку.
create table public.training_month_goal (
  owner_id uuid not null references public.app_user (id) on delete cascade,
  month date not null check (extract(day from month) = 1),
  arrows int not null check (arrows between 1 and 100000),
  client_updated_at timestamptz not null,
  deleted_at timestamptz,
  server_seq bigint not null,
  server_updated_at timestamptz not null default now(),
  primary key (owner_id, month)
);

-- Курсор: изменения владельца по порядку.
create index training_template_seq on public.training_template (owner_id, server_seq);
create index training_session_seq on public.training_session (owner_id, server_seq);
create index training_block_seq on public.training_block (owner_id, server_seq);
create index training_end_seq on public.training_end (owner_id, server_seq);
create index training_month_goal_seq on public.training_month_goal (owner_id, server_seq);

-- 3. Штамп синхронизации и «последний выигрывает». Более старая (по часам
-- клиента) правка тихо пропускается; равная применяется (повтор той же
-- пачки безвреден). Владельца не меняет никто. Пометка удаления
-- необратима (кроме цели месяца): устаревшее устройство не «воскресит»
-- удалённое.
create function nysana_private.training_stamp() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if tg_op = 'UPDATE' then
    if new.owner_id is distinct from old.owner_id then
      raise exception 'training_owner_immutable' using errcode = 'P0001';
    end if;
    if new.client_updated_at < old.client_updated_at then
      return null;
    end if;
    -- Цель месяца — исключение: её снимают и ставят снова (строка одна на месяц).
    if tg_table_name <> 'training_month_goal' then
      new.deleted_at := coalesce(old.deleted_at, new.deleted_at);
    end if;
  end if;
  new.server_seq := nextval('nysana_private.training_seq');
  new.server_updated_at := now();
  return new;
end $$;
revoke execute on function nysana_private.training_stamp() from public;

create trigger training_stamp before insert or update on public.training_template
  for each row execute function nysana_private.training_stamp();
create trigger training_stamp before insert or update on public.training_session
  for each row execute function nysana_private.training_stamp();
create trigger training_stamp before insert or update on public.training_block
  for each row execute function nysana_private.training_stamp();
create trigger training_stamp before insert or update on public.training_end
  for each row execute function nysana_private.training_stamp();
create trigger training_stamp before insert or update on public.training_month_goal
  for each row execute function nysana_private.training_stamp();

-- 4. Вид блока и способ счёта не меняются: подходы уже записаны в его форме.
-- Триггер идёт после training_stamp (по имени), то есть видит только
-- правки, которые будут применены.
create function nysana_private.training_block_guard() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if new.kind is distinct from old.kind or new.scoring is distinct from old.scoring then
    raise exception 'training_block_kind_immutable' using errcode = 'P0001';
  end if;
  return new;
end $$;
revoke execute on function nysana_private.training_block_guard() from public;
create trigger training_zz_guard before update on public.training_block
  for each row execute function nysana_private.training_block_guard();

-- Подход — только у блока с подходами и в форме его счёта.
create function nysana_private.training_end_guard() returns trigger
language plpgsql security definer set search_path = '' as $$
declare
  v_kind text;
  v_scoring text;
begin
  select b.kind, b.scoring into v_kind, v_scoring
    from public.training_block b
   where b.id = new.block_id and b.owner_id = new.owner_id;
  if not found then
    return new; -- нет родителя — ответит внешний ключ
  end if;
  if v_kind <> 'ends' then
    raise exception 'training_end_on_count_block' using errcode = 'P0001';
  end if;
  if (v_scoring = 'hits') <> (new.hits is not null) then
    raise exception 'training_end_scoring_mismatch' using errcode = 'P0001';
  end if;
  return new;
end $$;
revoke execute on function nysana_private.training_end_guard() from public;
create trigger training_zz_guard before insert or update on public.training_end
  for each row execute function nysana_private.training_end_guard();

-- 5. Права. Клиент читает только своё; пишет только через training_push.
alter table public.training_template enable row level security;
alter table public.training_session enable row level security;
alter table public.training_block enable row level security;
alter table public.training_end enable row level security;
alter table public.training_month_goal enable row level security;

revoke all on public.training_template, public.training_session, public.training_block,
  public.training_end, public.training_month_goal from anon, authenticated;
grant select on public.training_template, public.training_session, public.training_block,
  public.training_end, public.training_month_goal to authenticated;

create policy training_owner_read on public.training_template
  for select to authenticated using (owner_id = (select auth.uid()));
create policy training_owner_read on public.training_session
  for select to authenticated using (owner_id = (select auth.uid()));
create policy training_owner_read on public.training_block
  for select to authenticated using (owner_id = (select auth.uid()));
create policy training_owner_read on public.training_end
  for select to authenticated using (owner_id = (select auth.uid()));
create policy training_owner_read on public.training_month_goal
  for select to authenticated using (owner_id = (select auth.uid()));

-- 6. Отправка (T14). p_changes:
--   {"templates":[…], "sessions":[…], "blocks":[…], "ends":[…], "goals":[…]}
-- строки — в форме колонок таблиц; owner_id и серверные колонки
-- игнорируются (владелец — вошедший). Порядок применения — родители раньше
-- детей. Каждая строка — отдельно: отказ одной (ограничение, чужой id,
-- нет родителя) не роняет остальные и возвращается в rejected с причиной.
-- Ответ: {"server_now": …, "rejected": [{"table","id","reason"}]}.
create function public.training_push(p_changes jsonb) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare
  v_owner uuid := auth.uid();
  v_total int := 0;
  v_rejected jsonb := '[]';
  v_key text;
  v_row jsonb;
  v_id text;
  v_reason text;
  v_n int;
begin
  if v_owner is null then
    raise exception 'not_authenticated' using errcode = 'P0001';
  end if;
  if not exists (select 1 from public.app_user u where u.id = v_owner) then
    raise exception 'no_app_user' using errcode = 'P0001';
  end if;
  if jsonb_typeof(p_changes) is distinct from 'object' then
    raise exception 'training_bad_changes' using errcode = 'P0001';
  end if;
  foreach v_key in array array['templates', 'sessions', 'blocks', 'ends', 'goals'] loop
    if p_changes ? v_key and jsonb_typeof(p_changes -> v_key) <> 'array' then
      raise exception 'training_bad_changes' using errcode = 'P0001';
    end if;
    v_total := v_total + coalesce(jsonb_array_length(p_changes -> v_key), 0);
  end loop;
  if v_total > 500 then
    raise exception 'training_batch_too_large' using errcode = 'P0001';
  end if;

  -- Одна отправка владельца за раз: номера server_seq его строк растут в
  -- порядке фиксации (см. п. 1).
  perform pg_advisory_xact_lock(hashtextextended('nysana.training:' || v_owner::text, 0));

  foreach v_key in array array['templates', 'sessions', 'blocks', 'ends', 'goals'] loop
    for v_row in select r from jsonb_array_elements(coalesce(p_changes -> v_key, '[]')) r loop
      v_id := case when v_key = 'goals' then v_row ->> 'month' else v_row ->> 'id' end;
      begin
        if jsonb_typeof(v_row) <> 'object' or v_id is null then
          raise exception 'training_bad_row' using errcode = 'P0001';
        end if;
        case v_key
        when 'templates' then
          insert into public.training_template as t
            (id, owner_id, name, blocks, client_updated_at, deleted_at)
          select r.id, v_owner, r.name, r.blocks, r.client_updated_at, r.deleted_at
            from jsonb_populate_record(null::public.training_template, v_row) r
          on conflict (id) do update set
            name = excluded.name, blocks = excluded.blocks,
            client_updated_at = excluded.client_updated_at, deleted_at = excluded.deleted_at
          where t.owner_id = v_owner;
        when 'sessions' then
          insert into public.training_session as t
            (id, owner_id, started_at, ended_at, place, before_competition, tournament_id,
             competition_label, mood, note, template_id, client_updated_at, deleted_at)
          select r.id, v_owner, r.started_at, r.ended_at, r.place,
                 coalesce(r.before_competition, false), r.tournament_id, r.competition_label,
                 r.mood, r.note, r.template_id, r.client_updated_at, r.deleted_at
            from jsonb_populate_record(null::public.training_session, v_row) r
          on conflict (id) do update set
            started_at = excluded.started_at, ended_at = excluded.ended_at,
            place = excluded.place, before_competition = excluded.before_competition,
            tournament_id = excluded.tournament_id, competition_label = excluded.competition_label,
            mood = excluded.mood, note = excluded.note, template_id = excluded.template_id,
            client_updated_at = excluded.client_updated_at, deleted_at = excluded.deleted_at
          where t.owner_id = v_owner;
        when 'blocks' then
          insert into public.training_block as t
            (id, owner_id, session_id, position, kind, purpose, discipline_key, discipline_label,
             distance_m, scoring, arrows_per_end, planned_ends, arrow_count,
             client_updated_at, deleted_at)
          select r.id, v_owner, r.session_id, r.position, r.kind, r.purpose, r.discipline_key,
                 r.discipline_label, r.distance_m, r.scoring, r.arrows_per_end, r.planned_ends,
                 r.arrow_count, r.client_updated_at, r.deleted_at
            from jsonb_populate_record(null::public.training_block, v_row) r
          on conflict (id) do update set
            session_id = excluded.session_id, position = excluded.position,
            kind = excluded.kind, purpose = excluded.purpose,
            discipline_key = excluded.discipline_key, discipline_label = excluded.discipline_label,
            distance_m = excluded.distance_m, scoring = excluded.scoring,
            arrows_per_end = excluded.arrows_per_end, planned_ends = excluded.planned_ends,
            arrow_count = excluded.arrow_count,
            client_updated_at = excluded.client_updated_at, deleted_at = excluded.deleted_at
          where t.owner_id = v_owner;
        when 'ends' then
          insert into public.training_end as t
            (id, owner_id, block_id, position, arrows, hits, scores, client_updated_at, deleted_at)
          select r.id, v_owner, r.block_id, r.position, r.arrows, r.hits, r.scores,
                 r.client_updated_at, r.deleted_at
            from jsonb_populate_record(null::public.training_end, v_row) r
          on conflict (id) do update set
            block_id = excluded.block_id, position = excluded.position, arrows = excluded.arrows,
            hits = excluded.hits, scores = excluded.scores,
            client_updated_at = excluded.client_updated_at, deleted_at = excluded.deleted_at
          where t.owner_id = v_owner;
        else
          insert into public.training_month_goal as t
            (owner_id, month, arrows, client_updated_at, deleted_at)
          select v_owner, r.month, r.arrows, r.client_updated_at, r.deleted_at
            from jsonb_populate_record(null::public.training_month_goal, v_row) r
          on conflict (owner_id, month) do update set
            arrows = excluded.arrows,
            client_updated_at = excluded.client_updated_at,
            deleted_at = excluded.deleted_at;
        end case;
        -- Строка с этим id есть, но чужая: on conflict … where её не тронул.
        if v_key <> 'goals' then
          execute format('select count(*) from public.%I where id = $1 and owner_id <> $2',
                         case v_key when 'templates' then 'training_template'
                                    when 'sessions' then 'training_session'
                                    when 'blocks' then 'training_block'
                                    else 'training_end' end)
            into v_n using v_id::uuid, v_owner;
          if v_n > 0 then
            raise exception 'training_foreign_id' using errcode = 'P0001';
          end if;
        end if;
      exception when others then
        v_reason := case
          when sqlstate = 'P0001' then sqlerrm
          when sqlstate = '23503' then 'training_parent_missing'
          when sqlstate in ('23514', '23502', '22P02', '22003', '22007', '22008', '2202E', '22023')
            then 'training_invalid'
          else 'training_error_' || sqlstate
        end;
        v_rejected := v_rejected || jsonb_build_object(
          'table', v_key, 'id', v_id, 'reason', v_reason);
      end;
    end loop;
  end loop;

  return jsonb_build_object('server_now', now(), 'rejected', v_rejected);
end $$;
revoke execute on function public.training_push(jsonb) from public, anon;
grant execute on function public.training_push(jsonb) to authenticated;

-- 7. Получение (T14): изменения владельца после курсора, по порядку
-- server_seq, не больше p_limit (1–1000). Ответ:
--   {"server_now", "cursor": последний отданный server_seq (или p_after),
--    "more": есть ли ещё, "rows": [{"table","row"}]}.
-- Строки — со всеми колонками, включая пометку удаления.
create function public.training_pull(p_after bigint default 0, p_limit int default 500)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare
  v_owner uuid := auth.uid();
  v_rows jsonb;
  v_count int;
  v_cursor bigint;
begin
  if v_owner is null then
    raise exception 'not_authenticated' using errcode = 'P0001';
  end if;
  if p_limit is null or p_limit < 1 or p_limit > 1000 then
    raise exception 'training_bad_limit' using errcode = 'P0001';
  end if;
  with changes as (
    select 'templates' as tbl, t.server_seq as seq, to_jsonb(t) - 'owner_id' as row
      from public.training_template t
     where t.owner_id = v_owner and t.server_seq > coalesce(p_after, 0)
    union all
    select 'sessions', t.server_seq, to_jsonb(t) - 'owner_id'
      from public.training_session t
     where t.owner_id = v_owner and t.server_seq > coalesce(p_after, 0)
    union all
    select 'blocks', t.server_seq, to_jsonb(t) - 'owner_id'
      from public.training_block t
     where t.owner_id = v_owner and t.server_seq > coalesce(p_after, 0)
    union all
    select 'ends', t.server_seq, to_jsonb(t) - 'owner_id'
      from public.training_end t
     where t.owner_id = v_owner and t.server_seq > coalesce(p_after, 0)
    union all
    select 'goals', t.server_seq, to_jsonb(t) - 'owner_id'
      from public.training_month_goal t
     where t.owner_id = v_owner and t.server_seq > coalesce(p_after, 0)
  ), page as (
    select * from changes order by seq limit p_limit + 1
  ), numbered as (
    select page.*, row_number() over (order by seq) as n from page
  )
  select coalesce(jsonb_agg(jsonb_build_object('table', tbl, 'row', row) order by seq)
                    filter (where n <= p_limit), '[]'),
         count(*)::int,
         max(seq) filter (where n <= p_limit)
    into v_rows, v_count, v_cursor
    from numbered;
  return jsonb_build_object(
    'server_now', now(),
    'cursor', coalesce(v_cursor, coalesce(p_after, 0)),
    'more', v_count > p_limit,
    'rows', v_rows);
end $$;
revoke execute on function public.training_pull(bigint, int) from public, anon;
grant execute on function public.training_pull(bigint, int) to authenticated;

insert into public.platform_setting (key, value) values ('schema_version', '"4.7"')
  on conflict (key) do update set value = excluded.value;
