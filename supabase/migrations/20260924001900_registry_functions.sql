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
revoke execute on function nysana_private.doc_hash(text) from public;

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
