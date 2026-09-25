### Task 19: Реестр — `person_claim` с HMAC, разбор, слияние, полные данные

**Files:**
- Create: `supabase/migrations/20260924001900_registry_functions.sql`
- Create: `supabase/tests/registry.test.sql`

**Interfaces:**
- Consumes: `person`, `person_identifier`, `person_claim`, `platform_staff`, `org_membership`, `entry_member`, `has_perm`, `is_platform_operator`, `is_org_admin`; `vault.decrypted_secrets`; `extensions.hmac(text, text, text)`.
- Produces:
  - `public.submit_person_claim(p_tournament uuid, p_delegation uuid, p_family_name text, p_given_name text, p_patronymic text, p_latin_name text, p_birth_date date, p_sex text, p_country text, p_doc_number text) returns uuid`:
    - кто может: `entry.submit` на область делегации или `entry.approve`, иначе `42501`;
    - `doc_hash` = hex `HMAC-SHA256(upper(только буквы и цифры номера), секрет Vault 'doc_hash_key')`;
    - `key_version` берётся из `platform_setting.doc_hash_key_version`, по умолчанию `1`;
    - нет ключа → `P0001 doc_hash_key_missing`;
    - номер документа не пишется ни в одну таблицу и ни в одно сообщение об ошибке (§3.9);
  - `public.resolve_person_claim(p_claim uuid, p_action text, p_person uuid default null) returns uuid`:
    - кто может: `entry.approve` в турнире заявки;
    - действия: `link` — связать с существующим `person`; `create` — создать `person` и `person_identifier(doc_hash)`; `reject` — отклонить;
    - после разбора личные поля очищаются, ставятся `purged_at` и `resolved_by`;
    - заявка не `pending` → `P0001 claim_not_pending`;
  - `public.merge_person(p_from uuid, p_into uuid)`, `public.unmerge_person(p_id uuid)` — только оператор платформы (`42501`); цепочек нет — это держат триггеры задачи 3;
  - `public.person_full(p_id uuid) returns public.person` — доступ:
    - оператору;
    - `entry.approve` в турнире, где человек заявлен (`entry_member`);
    - администратору федерации страны человека (`organization.kind = 'federation'` и `country = person.country`);
    - остальным — `42501`.

- [ ] **Step 1: Write the failing test**

`supabase/tests/registry.test.sql`:

```sql
begin;
\ir _support/helpers.psql
select plan(15);

do $$
declare v_op uuid;
begin
  perform tests.world();
  perform tests.world('b');
  update public.person set birth_date = '2001-02-03' where id = tests.wid('p1');
  v_op := tests.new_user('operator');
  insert into public.platform_staff (user_id, role) values (v_op, 'operator');
  perform tests.put('op', v_op::text);
end $$;

create function pg_temp.claim(p_delegation text, p_doc text default 'ZQ 98-7654X') returns text
language sql as $$
  select public.submit_person_claim(tests.wid('t'), tests.wid(p_delegation), 'F-code', 'G-code',
    null, 'LATIN', '2000-01-01', 'm', 'KZ', p_doc)::text
$$;

do $$ begin perform tests.login(tests.wid('u_tm1')); end $$;
set local role authenticated;
select throws_ok($$ select pg_temp.claim('d1') $$, 'P0001', 'doc_hash_key_missing',
  'without the key the number is not accepted');
reset role;
do $$ begin perform vault.create_secret('test-key', 'doc_hash_key'); end $$;
set local role authenticated;
do $$ begin perform tests.put('c1', pg_temp.claim('d1')); end $$;
select throws_ok($$ select pg_temp.claim('d2') $$, '42501', null,
  'a team manager files claims only for own delegation');
reset role;
select is((select doc_hash from public.person_claim where id = tests.val('c1')::uuid),
  encode(extensions.hmac('ZQ987654X', 'test-key', 'sha256'), 'hex'),
  'doc_hash is HMAC of the normalized number');
select ok(not exists (select 1 from public.person_claim c where c::text like '%ZQ%')
      and not exists (select 1 from public.config_audit a where a::text like '%ZQ%'),
  'the document number is stored nowhere in plain text');

-- разбор секретарём
do $$ begin perform tests.login(tests.wid('u_sec')); end $$;
set local role authenticated;
do $$ begin perform tests.put('p_new', public.resolve_person_claim(tests.val('c1')::uuid, 'create')::text); end $$;
select throws_ok(format('select public.resolve_person_claim(%L, %L)', tests.val('c1'), 'reject'),
  'P0001', 'claim_not_pending', 'a claim is resolved once');
reset role;
select is((select family_name || ':' || (select value from public.person_identifier
           where person_id = tests.val('p_new')::uuid and kind = 'doc_hash')
           from public.person where id = tests.val('p_new')::uuid),
  'F-code:' || encode(extensions.hmac('ZQ987654X', 'test-key', 'sha256'), 'hex'),
  'create makes a person with the doc_hash identifier');
select is((select jsonb_build_array(family_name, given_name, birth_date, status, purged_at is not null)
           from public.person_claim where id = tests.val('c1')::uuid),
  '[null, null, null, "created", true]'::jsonb, 'resolved claim keeps no personal fields');

do $$ begin perform tests.login(tests.wid('u_tm1')); end $$;
set local role authenticated;
do $$ begin perform tests.put('c2', pg_temp.claim('d1', null)); end $$;
reset role;
do $$ begin perform tests.login(tests.wid('u_sec')); end $$;
set local role authenticated;
do $$ begin perform public.resolve_person_claim(tests.val('c2')::uuid, 'link', tests.wid('p1')); end $$;
reset role;
select is((select status::text || ':' || resolved_person_id from public.person_claim where id = tests.val('c2')::uuid),
  'linked:' || tests.wid('p1'), 'link binds the claim to an existing person');

-- слияние — только оператор
do $$ begin perform tests.login(tests.wid('u_sec')); end $$;
set local role authenticated;
select throws_ok(format('select public.merge_person(%L, %L)', tests.val('p_new'), tests.wid('p1')),
  '42501', null, 'only the platform operator merges people');
reset role;
do $$ begin perform tests.login(tests.val('op')::uuid); end $$;
set local role authenticated;
do $$ begin perform public.merge_person(tests.val('p_new')::uuid, tests.wid('p1')); end $$;
reset role;
select is((select merged_into from public.person where id = tests.val('p_new')::uuid), tests.wid('p1'),
  'operator merges a duplicate');
set local role authenticated;
do $$ begin perform public.unmerge_person(tests.val('p_new')::uuid); end $$;
reset role;
select is((select merged_into from public.person where id = tests.val('p_new')::uuid), null,
  'operator unmerges');

-- полные данные
do $$ begin perform tests.login(tests.wid('u_sec')); end $$;
set local role authenticated;
select is((public.person_full(tests.wid('p1'))).birth_date, '2001-02-03'::date,
  'secretary of a tournament where the person is entered reads the birth date');
reset role;
do $$ begin perform tests.login(tests.wid('u_sec', 'b')); end $$;
set local role authenticated;
select throws_ok(format('select public.person_full(%L)', tests.wid('p1')), '42501', null,
  'secretary of another tournament does not read full data');
reset role;
do $$ begin perform tests.login(tests.wid('u_j1')); end $$;
set local role authenticated;
select throws_ok(format('select public.person_full(%L)', tests.wid('p1')), '42501', null,
  'a judge does not read full personal data');
reset role;
do $$
declare v_fed uuid; v_adm uuid;
begin
  v_fed := tests.new_org('federation');
  v_adm := tests.new_user('fed-admin');
  insert into public.org_membership (org_id, user_id, role) values (v_fed, v_adm, 'admin');
  update public.person set country = 'KZ' where id = tests.val('p_new')::uuid;
  perform tests.login(v_adm);
end $$;
set local role authenticated;
select is((public.person_full(tests.val('p_new')::uuid)).id, tests.val('p_new')::uuid,
  'admin of the person''s national federation reads full data');
reset role;

select * from finish();
rollback;
```

- [ ] **Step 2: Run test to verify it fails**

Run: `npx supabase db reset && npx supabase test db supabase/tests/registry.test.sql`
Expected: FAIL — `function public.submit_person_claim(...) does not exist`.

- [ ] **Step 3: Миграция**

`supabase/migrations/20260924001900_registry_functions.sql`:

```sql
-- nysana:migration expand
-- Реестр: person_claim с HMAC номера документа (§3.2, §3.9), разбор (§2.4),
-- слияние только оператором, полные данные по праву.

insert into public.platform_setting (key, value) values ('doc_hash_key_version', '1')
on conflict (key) do nothing;

create function nysana_private.doc_hash(p_doc text) returns text
language plpgsql stable security definer set search_path = '' as $$
declare v_key text;
begin
  select s.decrypted_secret into v_key from vault.decrypted_secrets s where s.name = 'doc_hash_key';
  if v_key is null then
    raise exception 'doc_hash_key_missing' using errcode = 'P0001';
  end if;
  return encode(extensions.hmac(upper(regexp_replace(p_doc, '[^0-9A-Za-z]', '', 'g')),
                                v_key, 'sha256'), 'hex');
end $$;

create function public.submit_person_claim(
  p_tournament uuid, p_delegation uuid, p_family_name text, p_given_name text,
  p_patronymic text, p_latin_name text, p_birth_date date, p_sex text, p_country text,
  p_doc_number text)
returns uuid language plpgsql security definer set search_path = '' as $$
declare
  v uuid;
  v_hash text;
begin
  if not (nysana_private.has_perm(p_tournament, 'entry.submit',
            jsonb_build_object('delegation_id', p_delegation))
          or nysana_private.has_perm(p_tournament, 'entry.approve')) then
    raise exception 'not_authorized' using errcode = '42501';
  end if;
  if p_doc_number is not null then
    v_hash := nysana_private.doc_hash(p_doc_number);
  end if;
  insert into public.person_claim (tournament_id, delegation_id, submitted_by, family_name,
    given_name, patronymic, latin_name, birth_date, sex, country, doc_hash, key_version)
  values (p_tournament, p_delegation, auth.uid(), p_family_name, p_given_name, p_patronymic,
    p_latin_name, p_birth_date, p_sex, p_country, v_hash,
    case when v_hash is not null then (select (s.value #>> '{}')::int from public.platform_setting s
                                       where s.key = 'doc_hash_key_version') end)
  returning id into v;
  return v;
end $$;

create function public.resolve_person_claim(p_claim uuid, p_action text, p_person uuid default null)
returns uuid language plpgsql security definer set search_path = '' as $$
declare
  c public.person_claim;
  v_person uuid;
begin
  select * into c from public.person_claim where id = p_claim for update;
  if c.id is null or not nysana_private.has_perm(c.tournament_id, 'entry.approve') then
    raise exception 'not_authorized' using errcode = '42501';
  end if;
  if c.status <> 'pending' then
    raise exception 'claim_not_pending' using errcode = 'P0001';
  end if;
  if p_action = 'link' then
    if not exists (select 1 from public.person p where p.id = p_person) then
      raise exception 'unknown person' using errcode = '22023';
    end if;
    v_person := p_person;
  elsif p_action = 'create' then
    insert into public.person (family_name, given_name, patronymic, latin_name, birth_date, sex, country)
    values (c.family_name, c.given_name, c.patronymic, c.latin_name, c.birth_date, c.sex, c.country)
    returning id into v_person;
    if c.doc_hash is not null then
      insert into public.person_identifier (person_id, kind, value, key_version)
      values (v_person, 'doc_hash', c.doc_hash, c.key_version);
    end if;
  elsif p_action <> 'reject' then
    raise exception 'unknown action %', p_action using errcode = '22023';
  end if;
  update public.person_claim
  set status = case p_action when 'link' then 'linked' when 'create' then 'created'
                             else 'rejected' end::public.claim_status,
      resolved_person_id = v_person, resolved_by = auth.uid(), purged_at = now(),
      family_name = null, given_name = null, patronymic = null, latin_name = null,
      birth_date = null, sex = null, country = null
  where id = c.id;
  return v_person;
end $$;

create function public.merge_person(p_from uuid, p_into uuid) returns void
language plpgsql security definer set search_path = '' as $$
begin
  if not nysana_private.is_platform_operator() then
    raise exception 'not_authorized' using errcode = '42501';
  end if;
  update public.person set merged_into = p_into where id = p_from;
end $$;

create function public.unmerge_person(p_id uuid) returns void
language plpgsql security definer set search_path = '' as $$
begin
  if not nysana_private.is_platform_operator() then
    raise exception 'not_authorized' using errcode = '42501';
  end if;
  update public.person set merged_into = null where id = p_id;
end $$;

create function public.person_full(p_id uuid) returns public.person
language plpgsql stable security definer set search_path = '' as $$
declare p public.person;
begin
  select * into p from public.person where id = p_id;
  if p.id is null or not (
      nysana_private.is_platform_operator()
      or exists (select 1 from public.entry_member m
                 where m.person_id = p_id
                   and nysana_private.has_perm(m.tournament_id, 'entry.approve'))
      or exists (select 1 from public.organization o
                 where o.kind = 'federation' and o.country = p.country
                   and nysana_private.is_org_admin(o.id))) then
    raise exception 'not_authorized' using errcode = '42501';
  end if;
  return p;
end $$;

revoke execute on function public.submit_person_claim(uuid, uuid, text, text, text, text, date, text, text, text) from public, anon;
revoke execute on function public.resolve_person_claim(uuid, text, uuid) from public, anon;
revoke execute on function public.merge_person(uuid, uuid) from public, anon;
revoke execute on function public.unmerge_person(uuid) from public, anon;
revoke execute on function public.person_full(uuid) from public, anon;
grant execute on function public.submit_person_claim(uuid, uuid, text, text, text, text, date, text, text, text) to authenticated;
grant execute on function public.resolve_person_claim(uuid, text, uuid) to authenticated;
grant execute on function public.merge_person(uuid, uuid) to authenticated;
grant execute on function public.unmerge_person(uuid) to authenticated;
grant execute on function public.person_full(uuid) to authenticated;
```

- [ ] **Step 4: Run all tests**

Run: `npx supabase db reset && npx supabase test db`
Expected: `Result: PASS`.

- [ ] **Step 5: Commit**

```bash
git add supabase
git commit -m "feat(db): person claims with HMAC document hash, claim resolution with purge, operator merge

Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"
```

---
