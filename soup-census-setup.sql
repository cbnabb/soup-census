-- The Soup Census: Supabase setup
-- Run this once in your Supabase project: SQL Editor > New query > paste > Run.
--
-- BEFORE RUNNING: change the organizer passcode on the line marked "CHANGE THIS" below.
-- The passcode unlocks the organizer tools on the site (reset, approve or hide soups,
-- CSV export, seeing results before finishing). Use something long. It is stored only
-- as a bcrypt hash, inside a schema the public API can't read.

create extension if not exists pgcrypto with schema extensions;

-- ---------- tables ----------
-- One row per respondent. Respondents are Supabase anonymous users, so each browser
-- gets its own id without signing up.
create table if not exists public.responses (
  user_id    uuid primary key default auth.uid() references auth.users(id) on delete cascade,
  epoch      int  not null default 0,
  data       jsonb not null,
  updated_at timestamptz not null default now(),
  constraint responses_size check (pg_column_size(data) < 200000)
);

-- Soups that respondents suggest, one row per respondent.
create table if not exists public.suggestions (
  user_id    uuid primary key default auth.uid() references auth.users(id) on delete cascade,
  epoch      int  not null default 0,
  data       jsonb not null,
  updated_at timestamptz not null default now(),
  constraint suggestions_size check (pg_column_size(data) < 50000)
);

-- Settings everyone can read and only the organizer functions can change.
create table if not exists public.config (
  key   text primary key,
  value jsonb not null
);
insert into public.config (key, value) values
  ('meta', '{"epoch": 0}'),
  ('moderation', '{"approved": [], "hidden": []}')
on conflict (key) do nothing;

-- ---------- row-level security ----------
alter table public.responses   enable row level security;
alter table public.suggestions enable row level security;
alter table public.config      enable row level security;

-- Everyone can read all rows: the results page combines everyone's answers in the
-- browser. Rows hold an anonymous id and answers, never a name or email.
drop policy if exists "read responses" on public.responses;
create policy "read responses" on public.responses for select to anon, authenticated using (true);
drop policy if exists "read suggestions" on public.suggestions;
create policy "read suggestions" on public.suggestions for select to anon, authenticated using (true);
drop policy if exists "read config" on public.config;
create policy "read config" on public.config for select to anon, authenticated using (true);

-- Each respondent can add and update only their own row. Nobody can delete through
-- the API; the organizer's reset function does that.
drop policy if exists "insert own response" on public.responses;
create policy "insert own response" on public.responses for insert to authenticated with check (user_id = auth.uid());
drop policy if exists "update own response" on public.responses;
create policy "update own response" on public.responses for update to authenticated using (user_id = auth.uid()) with check (user_id = auth.uid());
drop policy if exists "insert own suggestions" on public.suggestions;
create policy "insert own suggestions" on public.suggestions for insert to authenticated with check (user_id = auth.uid());
drop policy if exists "update own suggestions" on public.suggestions;
create policy "update own suggestions" on public.suggestions for update to authenticated using (user_id = auth.uid()) with check (user_id = auth.uid());
-- (no insert, update or delete policies on config: only the functions below change it)

-- ---------- organizer passcode ----------
create schema if not exists private;
revoke all on schema private from anon, authenticated;
create table if not exists private.admin (
  id int primary key default 1 check (id = 1),
  pass_hash text not null
);
insert into private.admin (id, pass_hash)
values (1, extensions.crypt('CHANGE THIS to a long passcode of your own', extensions.gen_salt('bf')))
on conflict (id) do update set pass_hash = excluded.pass_hash;

create or replace function public.admin_check(pass text)
returns boolean
language sql
security definer
set search_path = ''
as $$
  select exists (
    select 1 from private.admin
    where pass_hash = extensions.crypt(pass, pass_hash)
  );
$$;

-- Approve or hide soups.
create or replace function public.admin_set_moderation(pass text, new_value jsonb)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  if not public.admin_check(pass) then
    raise exception 'wrong passcode' using errcode = '42501';
  end if;
  update public.config
     set value = jsonb_build_object(
       'approved', coalesce(new_value->'approved', '[]'::jsonb),
       'hidden',   coalesce(new_value->'hidden',   '[]'::jsonb))
   where key = 'moderation';
end;
$$;

-- Delete every response and suggestion, clear moderation, and start a new round.
-- Pages already open notice the new round and start over.
create or replace function public.admin_reset(pass text)
returns int
language plpgsql
security definer
set search_path = ''
as $$
declare new_epoch int;
begin
  if not public.admin_check(pass) then
    raise exception 'wrong passcode' using errcode = '42501';
  end if;
  delete from public.responses where true;
  delete from public.suggestions where true;
  update public.config set value = '{"approved": [], "hidden": []}'::jsonb where key = 'moderation';
  update public.config
     set value = jsonb_build_object('epoch', coalesce((value->>'epoch')::int, 0) + 1)
   where key = 'meta'
  returning (value->>'epoch')::int into new_epoch;
  return new_epoch;
end;
$$;

revoke all on function public.admin_check(text) from public;
revoke all on function public.admin_set_moderation(text, jsonb) from public;
revoke all on function public.admin_reset(text) from public;
grant execute on function public.admin_check(text) to anon, authenticated;
grant execute on function public.admin_set_moderation(text, jsonb) to anon, authenticated;
grant execute on function public.admin_reset(text) to anon, authenticated;

-- To change the passcode later, run (with your new passcode):
-- update private.admin set pass_hash = extensions.crypt('your new passcode', extensions.gen_salt('bf')) where id = 1;
