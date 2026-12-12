-- NEXORA schema. Run ONCE in Supabase > SQL Editor.
create extension if not exists pgcrypto;

-- ============ TABLES ============
create table public.profiles (
  id uuid primary key references auth.users(id) on delete cascade,
  role text not null check (role in ('engineer','hr','admin','other')),
  name text not null,
  company text, linkedin text,
  dept text, title text, city text, exp int default 0,
  skills text[] default '{}', summary text default '',
  cv_path text, cv_name text, cv_public boolean default true,
  verified text not null default 'Not Submitted'
    check (verified in ('Not Submitted','Pending Review','Verified','Rejected')),
  verify_path text, verify_name text,
  created_at timestamptz default now()
);
create table public.contacts (
  user_id uuid primary key references public.profiles(id) on delete cascade,
  email text, phone text, share boolean default true
);
create table public.jobs (
  id uuid primary key default gen_random_uuid(),
  hr_id uuid not null references public.profiles(id) on delete cascade,
  title text not null, company text, dept text, city text,
  exp int default 0, type text, limit_count int,
  open boolean default true, featured boolean default false,
  description text default '', requirements text default '',
  created_on date default current_date
);
create table public.applications (
  id uuid primary key default gen_random_uuid(),
  job_id uuid not null references public.jobs(id) on delete cascade,
  user_id uuid not null references public.profiles(id) on delete cascade,
  status text not null default 'Submitted'
    check (status in ('Submitted','Received','Viewed','Shortlisted','Interview','Accepted','Rejected','Withdrawn')),
  created_on date default current_date,
  created_at timestamptz default now()
);
-- one active application per engineer per job
create unique index one_active_app on public.applications(job_id, user_id) where status <> 'Withdrawn';
create table public.notifications (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references public.profiles(id) on delete cascade,
  text text not null,
  created_on date default current_date,
  created_at timestamptz default now()
);

-- ============ HELPERS ============
create or replace function public.is_admin() returns boolean
language sql stable security definer set search_path = public as $$
  select exists(select 1 from profiles where id = auth.uid() and role = 'admin') $$;

create or replace function public.is_verified_hr() returns boolean
language sql stable security definer set search_path = public as $$
  select exists(select 1 from profiles where id = auth.uid() and role = 'hr' and verified = 'Verified') $$;

-- ============ SIGN-UP: create profile + contacts from user metadata ============
create or replace function public.handle_new_user() returns trigger
language plpgsql security definer set search_path = public as $$
declare r text := coalesce(new.raw_user_meta_data->>'role', 'engineer');
begin
  if r not in ('engineer','hr','other') then r := 'other'; end if; -- nobody can self-register as admin
  insert into profiles(id, role, name, company, linkedin, dept, title, city, exp, verified)
  values (
    new.id, r,
    coalesce(new.raw_user_meta_data->>'name', new.email),
    new.raw_user_meta_data->>'company', new.raw_user_meta_data->>'linkedin',
    new.raw_user_meta_data->>'dept', new.raw_user_meta_data->>'title', new.raw_user_meta_data->>'city',
    coalesce(nullif(new.raw_user_meta_data->>'exp',''),'0')::int,
    case when r = 'hr' then 'Pending Review' else 'Not Submitted' end
  );
  insert into contacts(user_id, email, phone, share)
  values (new.id, new.email, new.raw_user_meta_data->>'phone', true);
  return new;
end $$;
create trigger on_auth_user_created after insert on auth.users
  for each row execute function public.handle_new_user();

-- ============ GUARD: users cannot change role or verify themselves ============
create or replace function public.protect_profile() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if auth.uid() is not null and not public.is_admin() then
    new.role := old.role;
    if new.verified is distinct from old.verified
       and not (old.verified in ('Not Submitted','Rejected') and new.verified = 'Pending Review') then
      new.verified := old.verified;
    end if;
  end if;
  return new;
end $$;
create trigger protect_profile before update on profiles
  for each row execute function public.protect_profile();

-- ============ NOTIFICATIONS (server-side only) ============
create or replace function public.notify_verified() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if new.verified is distinct from old.verified and new.verified in ('Verified','Rejected') then
    insert into notifications(user_id, text) values (new.id,
      case when new.verified = 'Verified' then 'Your account is now Verified.'
           else 'Verification rejected. Please resubmit.' end);
  end if;
  return new;
end $$;
create trigger notify_verified after update on profiles
  for each row execute function public.notify_verified();

create or replace function public.notify_application() returns trigger
language plpgsql security definer set search_path = public as $$
declare j jobs%rowtype; nm text;
begin
  select * into j from jobs where id = new.job_id;
  if tg_op = 'INSERT' then
    select name into nm from profiles where id = new.user_id;
    insert into notifications(user_id, text) values (j.hr_id, 'New applicant for ' || j.title || ': ' || nm);
  elsif new.status is distinct from old.status and new.status <> 'Withdrawn' then
    insert into notifications(user_id, text) values (new.user_id, j.title || ': status changed to ' || new.status);
  end if;
  return new;
end $$;
create trigger notify_application after insert or update of status on applications
  for each row execute function public.notify_application();

-- ============ BUSINESS RPCs (atomic) ============
create or replace function public.apply_job(p_job uuid) returns json
language plpgsql security definer set search_path = public as $$
declare j jobs%rowtype; me profiles%rowtype; c int;
begin
  select * into me from profiles where id = auth.uid();
  if me.role <> 'engineer' then return json_build_object('ok', false, 'msg', 'Only engineers can apply.'); end if;
  select * into j from jobs where id = p_job for update;           -- row lock: limit can't be exceeded
  if not found or not j.open then return json_build_object('ok', false, 'msg', 'This job is closed.'); end if;
  if me.cv_path is null then return json_build_object('ok', false, 'msg', 'Upload your CV from Profile first.'); end if;
  if exists(select 1 from applications where job_id = p_job and user_id = me.id and status <> 'Withdrawn')
    then return json_build_object('ok', false, 'msg', 'You already applied to this job.'); end if;
  select count(*) into c from applications where job_id = p_job and status <> 'Withdrawn';
  if j.limit_count is not null and c >= j.limit_count then
    update jobs set open = false where id = p_job;
    return json_build_object('ok', false, 'msg', 'Applicant limit reached.');
  end if;
  insert into applications(job_id, user_id) values (p_job, me.id);
  if j.limit_count is not null and c + 1 >= j.limit_count then
    update jobs set open = false where id = p_job;
    insert into notifications(user_id, text) values (j.hr_id, j.title || ' closed automatically (limit reached).');
  end if;
  return json_build_object('ok', true, 'msg', 'Application submitted. Your CV has been received.');
end $$;

create or replace function public.withdraw_application(p_app uuid) returns json
language plpgsql security definer set search_path = public as $$
begin
  update applications set status = 'Withdrawn' where id = p_app and user_id = auth.uid();
  if not found then return json_build_object('ok', false, 'msg', 'Not found.'); end if;
  return json_build_object('ok', true);
end $$;

create or replace function public.set_status(p_app uuid, p_status text) returns json
language plpgsql security definer set search_path = public as $$
begin
  if not (public.is_admin() or exists(select 1 from applications a join jobs j on j.id = a.job_id
          where a.id = p_app and j.hr_id = auth.uid())) then
    return json_build_object('ok', false, 'msg', 'Forbidden.');
  end if;
  update applications set status = p_status where id = p_app;
  return json_build_object('ok', true);
end $$;

create or replace function public.post_job(p_job jsonb) returns json
language plpgsql security definer set search_path = public as $$
declare me profiles%rowtype; jid uuid;
begin
  select * into me from profiles where id = auth.uid();
  if me.role <> 'hr' or me.verified <> 'Verified' then
    return json_build_object('ok', false, 'msg', 'Your HR account must be verified before posting jobs.');
  end if;
  insert into jobs(hr_id, title, company, dept, city, exp, type, limit_count, description, requirements)
  values (me.id, p_job->>'title', me.company, p_job->>'dept', p_job->>'city',
          coalesce(nullif(p_job->>'exp',''),'0')::int, p_job->>'type',
          nullif(p_job->>'limit','')::int, coalesce(p_job->>'desc',''), coalesce(p_job->>'reqs',''))
  returning id into jid;
  insert into notifications(user_id, text)
    select id, 'New ' || (p_job->>'dept') || ' job: ' || (p_job->>'title')
    from profiles where role = 'engineer' and dept = p_job->>'dept';
  return json_build_object('ok', true, 'msg', 'Job published.');
end $$;

create or replace function public.raise_limit(p_job uuid, p_by int default 5) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not (public.is_admin() or exists(select 1 from jobs where id = p_job and hr_id = auth.uid())) then
    raise exception 'forbidden';
  end if;
  update jobs set open = true,
    limit_count = coalesce(limit_count, (select count(*) from applications where job_id = p_job and status <> 'Withdrawn')) + p_by
  where id = p_job;
  insert into notifications(user_id, text)
    select a.user_id, (select title from jobs where id = p_job) || ' was updated.'
    from applications a where a.job_id = p_job and a.status <> 'Withdrawn';
end $$;

-- ============ ROW LEVEL SECURITY ============
alter table profiles enable row level security;
alter table contacts enable row level security;
alter table jobs enable row level security;
alter table applications enable row level security;
alter table notifications enable row level security;

drop policy if exists "profiles read" on profiles;
create policy "profiles read" on profiles for select to authenticated using (true);
drop policy if exists "profiles update" on profiles;
create policy "profiles update" on profiles for update to authenticated
  using (id = auth.uid() or public.is_admin()) with check (id = auth.uid() or public.is_admin());

drop policy if exists "contacts read" on contacts;
create policy "contacts read" on contacts for select to authenticated
  using (user_id = auth.uid() or public.is_admin() or (public.is_verified_hr() and share));
drop policy if exists "contacts update" on contacts;
create policy "contacts update" on contacts for update to authenticated
  using (user_id = auth.uid()) with check (user_id = auth.uid());

drop policy if exists "jobs read" on jobs;
create policy "jobs read" on jobs for select to authenticated using (true);
drop policy if exists "jobs update" on jobs;
create policy "jobs update" on jobs for update to authenticated
  using (hr_id = auth.uid() or public.is_admin()) with check (hr_id = auth.uid() or public.is_admin());
drop policy if exists "jobs delete" on jobs;
create policy "jobs delete" on jobs for delete to authenticated
  using (hr_id = auth.uid() or public.is_admin());

drop policy if exists "apps read" on applications;
create policy "apps read" on applications for select to authenticated using (
  user_id = auth.uid() or public.is_admin()
  or exists(select 1 from jobs j where j.id = job_id and j.hr_id = auth.uid()));

drop policy if exists "notes read own" on notifications;
create policy "notes read own" on notifications for select to authenticated using (user_id = auth.uid());
-- applications / notifications are written only by the RPCs and triggers above.

-- Lock the API surface: only signed-in users can call functions.
revoke all on all functions in schema public from public, anon;
grant execute on all functions in schema public to authenticated;

-- ============ STORAGE (private buckets) ============
insert into storage.buckets (id, name, public) values
  ('cvs', 'cvs', false), ('verification', 'verification', false)
on conflict (id) do nothing;

-- files live under <user_id>/<filename>
drop policy if exists "cvs upload own" on storage.objects;
create policy "cvs upload own" on storage.objects for insert to authenticated with check (
  bucket_id = 'cvs' and (storage.foldername(name))[1] = auth.uid()::text);

drop policy if exists "cvs read" on storage.objects;
create policy "cvs read" on storage.objects for select to authenticated using (
  bucket_id = 'cvs' and (
    (storage.foldername(name))[1] = auth.uid()::text
    or public.is_admin()
    or (public.is_verified_hr() and exists(select 1 from profiles p
          where p.id::text = (storage.foldername(name))[1] and p.cv_public))
    or exists(select 1 from applications a join jobs j on j.id = a.job_id
          where a.user_id::text = (storage.foldername(name))[1] and j.hr_id = auth.uid())
  ));

drop policy if exists "verification upload own" on storage.objects;
create policy "verification upload own" on storage.objects for insert to authenticated with check (
  bucket_id = 'verification' and (storage.foldername(name))[1] = auth.uid()::text);

drop policy if exists "verification read" on storage.objects;
create policy "verification read" on storage.objects for select to authenticated using (
  bucket_id = 'verification' and ((storage.foldername(name))[1] = auth.uid()::text or public.is_admin()));

-- ============ FIRST ADMIN (run after you sign up the owner account in the app) ============
-- update profiles set role = 'admin', verified = 'Verified' where id = '<owner-user-uuid>';
