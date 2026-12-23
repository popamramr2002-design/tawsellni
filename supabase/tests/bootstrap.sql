-- ═══════════════════════════════════════════════════════════════════════════
-- supabase/tests/bootstrap.sql — the little Supabase a plain Postgres needs
-- ═══════════════════════════════════════════════════════════════════════════
-- The migrations in this repository are written for Supabase, not for a bare
-- Postgres: they grant to `anon` and `authenticated`, call `auth.uid()`, and
-- lean on extensions the platform installs for us. A fresh Postgres has none of
-- that, so a replay has to build the parts the migrations actually touch before
-- the first file runs.
--
-- This file is deliberately small. It is not an emulation of Supabase; it is the
-- minimum that lets nine months of migrations be replayed and compared, and
-- anything the migrations need that is missing here shows up as a failed file
-- with its error, which is the point of the exercise.
-- ═══════════════════════════════════════════════════════════════════════════

create extension if not exists pgcrypto;
create extension if not exists "uuid-ossp";

-- The three roles every grant in this repository names.
do $$
begin
  if not exists (select 1 from pg_roles where rolname = 'anon') then
    create role anon nologin noinherit;
  end if;
  if not exists (select 1 from pg_roles where rolname = 'authenticated') then
    create role authenticated nologin noinherit;
  end if;
  if not exists (select 1 from pg_roles where rolname = 'service_role') then
    create role service_role nologin noinherit bypassrls;
  end if;
  if not exists (select 1 from pg_roles where rolname = 'supabase_admin') then
    create role supabase_admin nologin noinherit;
  end if;
end $$;

-- `auth` is a schema in the platform, not a table the migrations create.
create schema if not exists auth;
create schema if not exists storage;
create schema if not exists supabase_migrations;

-- The identity helpers the policies call. On the platform these read the JWT;
-- here they read settings the replay can set, which is enough for a migration
-- that only needs them to exist and be callable.
create or replace function auth.uid()
returns uuid
language sql
stable
as $$
  select nullif(current_setting('request.jwt.claim.sub', true), '')::uuid;
$$;

create or replace function auth.role()
returns text
language sql
stable
as $$
  select coalesce(nullif(current_setting('request.jwt.claim.role', true), ''), 'anon');
$$;

create or replace function auth.jwt()
returns jsonb
language sql
stable
as $$
  select coalesce(nullif(current_setting('request.jwt.claims', true), ''), '{}')::jsonb;
$$;

create table if not exists supabase_migrations.schema_migrations (
  version text primary key,
  statements text[],
  name text
);

grant usage on schema auth, storage, supabase_migrations to anon, authenticated, service_role;
