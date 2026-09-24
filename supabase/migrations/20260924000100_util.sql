-- nysana:migration expand
-- Утилиты: расширения, закрытая схема, UUID v7, настройки платформы.

create extension if not exists pg_jsonschema with schema extensions;
create extension if not exists pgcrypto with schema extensions;

create schema if not exists nysana_private;
revoke all on schema nysana_private from public;
grant usage on schema nysana_private to anon, authenticated;
alter default privileges in schema nysana_private
  revoke execute on functions from public;

-- UUID v7 (RFC 9562): 48 бит миллисекунд Unix, версия 7, вариант 10.
-- В Postgres 17 встроенной uuidv7() нет.
create function nysana_private.uuid_v7() returns uuid
language plpgsql volatile set search_path = '' as $$
declare
  v_ms bigint := floor(extract(epoch from clock_timestamp()) * 1000)::bigint;
  v_b bytea := extensions.gen_random_bytes(16);
begin
  v_b := set_byte(v_b, 0, ((v_ms >> 40) & 255)::int);
  v_b := set_byte(v_b, 1, ((v_ms >> 32) & 255)::int);
  v_b := set_byte(v_b, 2, ((v_ms >> 24) & 255)::int);
  v_b := set_byte(v_b, 3, ((v_ms >> 16) & 255)::int);
  v_b := set_byte(v_b, 4, ((v_ms >> 8) & 255)::int);
  v_b := set_byte(v_b, 5, (v_ms & 255)::int);
  v_b := set_byte(v_b, 6, (get_byte(v_b, 6) & 15) | 112);
  v_b := set_byte(v_b, 8, (get_byte(v_b, 8) & 63) | 128);
  return encode(v_b, 'hex')::uuid;
end $$;
revoke execute on function nysana_private.uuid_v7() from public;
grant execute on function nysana_private.uuid_v7() to authenticated;

-- Журналы и счётчики только дописываются.
create function nysana_private.deny_mutation() returns trigger
language plpgsql set search_path = '' as $$
begin
  raise exception '% is append-only (%)', tg_table_name, tg_op
    using errcode = 'P0001';
end $$;
revoke execute on function nysana_private.deny_mutation() from public;

create table public.platform_setting (
  key text primary key,
  value jsonb not null
);
alter table public.platform_setting enable row level security;

insert into public.platform_setting (key, value) values
  ('ingest_rate_per_device', '600'),
  ('ingest_rate_per_user', '1200');
