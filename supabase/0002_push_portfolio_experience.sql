-- NEXORA schema v2: push notifications, portfolio, experience/education. Run after schema.sql.

-- ============ PUSH ============
alter table profiles add column if not exists push_enabled boolean not null default true;

create table if not exists public.push_tokens (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references public.profiles(id) on delete cascade,
  token text not null unique,
  platform text,
  updated_at timestamptz default now()
);
alter table push_tokens enable row level security;
drop policy if exists "tokens own" on push_tokens;
create policy "tokens own" on push_tokens for all to authenticated
  using (user_id = auth.uid()) with check (user_id = auth.uid());

-- ============ EXPERIENCE & EDUCATION ============
create table if not exists public.experiences (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references public.profiles(id) on delete cascade,
  kind text not null check (kind in ('work','education')),
  title text not null,
  organization text not null,
  start_date date not null,
  end_date date,
  is_current boolean not null default false,
  description text default '',
  created_at timestamptz default now()
);
alter table experiences enable row level security;
drop policy if exists "experiences read" on experiences;
create policy "experiences read" on experiences for select to authenticated using (true);
drop policy if exists "experiences write own" on experiences;
create policy "experiences write own" on experiences for all to authenticated
  using (user_id = auth.uid()) with check (user_id = auth.uid());

-- ============ PORTFOLIO ============
create table if not exists public.portfolio_items (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references public.profiles(id) on delete cascade,
  kind text not null check (kind in ('link','file')),
  title text not null,
  url text,
  file_path text,
  file_name text,
  is_public boolean not null default true,
  created_at timestamptz default now(),
  check ((kind = 'link' and url is not null) or (kind = 'file' and file_path is not null))
);
alter table portfolio_items enable row level security;
drop policy if exists "portfolio read" on portfolio_items;
create policy "portfolio read" on portfolio_items for select to authenticated
  using (is_public or user_id = auth.uid() or public.is_admin());
drop policy if exists "portfolio write own" on portfolio_items;
create policy "portfolio write own" on portfolio_items for all to authenticated
  using (user_id = auth.uid()) with check (user_id = auth.uid());

insert into storage.buckets (id, name, public) values ('portfolio', 'portfolio', false)
on conflict (id) do nothing;

drop policy if exists "portfolio upload own" on storage.objects;
create policy "portfolio upload own" on storage.objects for insert to authenticated with check (
  bucket_id = 'portfolio' and (storage.foldername(name))[1] = auth.uid()::text);
drop policy if exists "portfolio delete own" on storage.objects;
create policy "portfolio delete own" on storage.objects for delete to authenticated using (
  bucket_id = 'portfolio' and (storage.foldername(name))[1] = auth.uid()::text);
drop policy if exists "portfolio read" on storage.objects;
create policy "portfolio read" on storage.objects for select to authenticated using (
  bucket_id = 'portfolio' and (
    (storage.foldername(name))[1] = auth.uid()::text
    or public.is_admin()
    or exists(select 1 from portfolio_items p where p.file_path = name and p.is_public)));
