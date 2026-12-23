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

-- ── the platform's own tables the migrations point at ──────────────────────
-- `0001_schema.sql` hangs the app's `users` row off `auth.users`, and
-- `0005_storage.sql` writes bucket rows. On Supabase those tables are the
-- platform's; here they have to exist with the columns the migrations name, or
-- the first file fails and every file after it fails on the wreckage. They are
-- deliberately skeletal: this is a target for a foreign key, not an auth system.
create table if not exists auth.users (
  id uuid primary key default gen_random_uuid(),
  email text,
  phone text,
  raw_user_meta_data jsonb default '{}'::jsonb,
  created_at timestamptz not null default now()
);

create table if not exists storage.buckets (
  id text primary key,
  name text not null,
  public boolean not null default false,
  file_size_limit bigint,
  allowed_mime_types text[],
  created_at timestamptz not null default now()
);

create table if not exists storage.objects (
  id uuid primary key default gen_random_uuid(),
  bucket_id text references storage.buckets (id),
  name text,
  owner uuid,
  metadata jsonb,
  created_at timestamptz not null default now()
);

-- The storage helpers every bucket policy in this repository calls. On the
-- platform they live in the storage schema; a bare Postgres has no such thing,
-- and five migrations fail on their absence rather than on anything they do.
create or replace function storage.foldername(name text)
returns text[]
language plpgsql
immutable
as $$
declare
  parts text[];
begin
  parts := string_to_array(name, '/');
  return parts[1:array_length(parts, 1) - 1];
end;
$$;

create or replace function storage.filename(name text)
returns text
language sql
immutable
as $$
  select (string_to_array(name, '/'))[array_length(string_to_array(name, '/'), 1)];
$$;

create or replace function storage.extension(name text)
returns text
language sql
immutable
as $$
  select (string_to_array((string_to_array(name, '/'))[array_length(string_to_array(name, '/'), 1)], '.'))[2];
$$;

-- 0051 adds tables to this publication by name; it exists on the platform.
do $$
begin
  if not exists (select 1 from pg_publication where pubname = 'supabase_realtime') then
    create publication supabase_realtime;
  end if;
end $$;

create table if not exists supabase_migrations.schema_migrations (
  version text primary key,
  statements text[],
  name text
);

grant usage on schema auth, storage, supabase_migrations to anon, authenticated, service_role;

-- ── the platform's default privileges ──────────────────────────────────────
-- On Supabase every table created in `public` comes out of the migration with
-- `arwdDxtm` for anon, authenticated and service_role, and every function with
-- EXECUTE for the same three. RLS is what actually protects the rows; the grants
-- are the platform's blanket default. Without them the replay produced a
-- database whose grant posture was far narrower than production's, and the
-- 2,340-line grant difference buried everything else in the comparison.
--
-- These are `alter default privileges`, so they apply to the objects the
-- migrations create below, not to anything already here.
alter default privileges in schema public
  grant all on tables to anon, authenticated, service_role;
alter default privileges in schema public
  grant all on sequences to anon, authenticated, service_role;
alter default privileges in schema public
  grant all on functions to anon, authenticated, service_role;

