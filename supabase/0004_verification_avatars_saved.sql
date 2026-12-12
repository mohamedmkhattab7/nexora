-- NEXORA schema v4. Run AFTER schema.sql, schema_v2.sql, schema_v3.sql.

-- ===== profile additions =====
alter table profiles add column if not exists avatar_path text;
alter table profiles add column if not exists current_company text;

-- new verification state: Resubmission Required
alter table profiles drop constraint if exists profiles_verified_check;
alter table profiles add constraint profiles_verified_check
  check (verified in ('Not Submitted','Pending Review','Verified','Rejected','Resubmission Required'));

create or replace function public.protect_profile() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if auth.uid() is not null and not public.is_admin() then
    new.role := old.role;
    new.suspended := old.suspended;
    if new.verified is distinct from old.verified
       and not (old.verified in ('Not Submitted','Rejected','Resubmission Required') and new.verified = 'Pending Review') then
      new.verified := old.verified;
    end if;
  end if;
  return new;
end $$;

create or replace function public.notify_verified() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if new.verified is distinct from old.verified and new.verified in ('Verified','Rejected','Resubmission Required') then
    insert into notifications(user_id, text) values (new.id,
      case new.verified when 'Verified' then 'Your account is now Verified.'
                        when 'Rejected' then 'Verification rejected. Please resubmit.'
                        else 'Please resubmit a clearer verification document.' end);
  end if;
  return new;
end $$;

-- sign-up also stores the engineer's current company
create or replace function public.handle_new_user() returns trigger
language plpgsql security definer set search_path = public as $$
declare r text := coalesce(new.raw_user_meta_data->>'role', 'engineer');
begin
  if r not in ('engineer','hr','other') then r := 'other'; end if;
  insert into profiles(id, role, name, company, linkedin, dept, title, city, exp, verified, current_company)
  values (
    new.id, r,
    coalesce(new.raw_user_meta_data->>'name', new.email),
    new.raw_user_meta_data->>'company', new.raw_user_meta_data->>'linkedin',
    new.raw_user_meta_data->>'dept', new.raw_user_meta_data->>'title', new.raw_user_meta_data->>'city',
    coalesce(nullif(new.raw_user_meta_data->>'exp',''),'0')::int,
    case when r = 'hr' then 'Pending Review' else 'Not Submitted' end,
    nullif(new.raw_user_meta_data->>'current_company','')
  );
  insert into contacts(user_id, email, phone, share)
  values (new.id, new.email, new.raw_user_meta_data->>'phone', true);
  return new;
end $$;

-- ===== profile photos (public bucket: photos are shown in the directory) =====
insert into storage.buckets (id, name, public) values ('avatars', 'avatars', true) on conflict (id) do nothing;
drop policy if exists "avatars upload own" on storage.objects;
create policy "avatars upload own" on storage.objects for insert to authenticated with check (
  bucket_id = 'avatars' and (storage.foldername(name))[1] = auth.uid()::text);
drop policy if exists "avatars delete own" on storage.objects;
create policy "avatars delete own" on storage.objects for delete to authenticated using (
  bucket_id = 'avatars' and (storage.foldername(name))[1] = auth.uid()::text);

-- ===== Public CV: any signed-in, non-suspended user can open it (per the spec) =====
drop policy if exists "cvs read" on storage.objects;
create policy "cvs read" on storage.objects for select to authenticated using (
  bucket_id = 'cvs' and (
    (storage.foldername(name))[1] = auth.uid()::text
    or public.is_admin()
    or exists(select 1 from profiles p where p.id::text = (storage.foldername(name))[1] and p.cv_public)
    or exists(select 1 from applications a join jobs j on j.id = a.job_id
              where a.user_id::text = (storage.foldername(name))[1] and j.hr_id = auth.uid())
  ));

-- ===== saved jobs =====
create table if not exists public.saved_jobs (
  user_id uuid not null references public.profiles(id) on delete cascade,
  job_id uuid not null references public.jobs(id) on delete cascade,
  created_at timestamptz default now(),
  primary key (user_id, job_id)
);
alter table saved_jobs enable row level security;
drop policy if exists "saved own" on saved_jobs;
create policy "saved own" on saved_jobs for all to authenticated
  using (user_id = auth.uid()) with check (user_id = auth.uid());

-- ===== application status history =====
create table if not exists public.application_status_history (
  id uuid primary key default gen_random_uuid(),
  application_id uuid not null references public.applications(id) on delete cascade,
  status text not null,
  created_at timestamptz default now()
);
alter table application_status_history enable row level security;
drop policy if exists "history read" on application_status_history;
create policy "history read" on application_status_history for select to authenticated using (
  public.is_admin() or exists(select 1 from applications a join jobs j on j.id = a.job_id
    where a.id = application_id and (a.user_id = auth.uid() or j.hr_id = auth.uid())));

create or replace function public.log_status() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if tg_op = 'INSERT' then
    insert into application_status_history(application_id, status) values (new.id, 'Submitted');
    if new.status <> 'Submitted' then insert into application_status_history(application_id, status) values (new.id, new.status); end if;
  elsif new.status is distinct from old.status then
    insert into application_status_history(application_id, status) values (new.id, new.status);
  end if;
  return new;
end $$;
drop trigger if exists log_status on applications;
create trigger log_status after insert or update of status on applications
  for each row execute function public.log_status();

-- ===== owner statistics for the web dashboard =====
create or replace function public.admin_stats() returns json
language plpgsql security definer set search_path = public as $$
begin
  if not public.is_admin() then return json_build_object('ok', false); end if;
  return json_build_object('ok', true,
    'users', (select count(*) from profiles where role <> 'admin'),
    'jobs', (select count(*) from jobs),
    'companies', (select count(distinct lower(coalesce(company, id::text))) from profiles where role = 'hr'),
    'applications', (select count(*) from applications),
    'series', (select coalesce(json_agg(r order by r.d), '[]'::json) from (
        select g::date d,
          (select count(*) from profiles p where p.role <> 'admin' and p.created_at::date <= g::date) users,
          (select count(*) from jobs j where j.created_on <= g::date) jobs
        from generate_series(current_date - 29, current_date, '1 day') g) r),
    'depts', (select coalesce(json_agg(x), '[]'::json) from (
        select dept, count(*) c from profiles where role = 'engineer' and dept is not null group by dept order by c desc) x));
end $$;
revoke all on function public.admin_stats() from public, anon;
grant execute on function public.admin_stats() to authenticated;
revoke all on function public.log_status() from public, anon;

-- ===== reminder for unverified engineers (optional; needs pg_cron) =====
create or replace function public.remind_unverified() returns void
language sql security definer set search_path = public as $$
  insert into notifications(user_id, text)
  select p.id, 'Verify your account with your syndicate card to unlock all features.'
  from profiles p
  where p.role = 'engineer' and p.verified in ('Not Submitted','Rejected','Resubmission Required')
    and p.created_at < now() - interval '1 day'
    and not exists (select 1 from notifications n where n.user_id = p.id
      and n.text like 'Verify your account%' and n.created_at > now() - interval '3 days');
$$;
revoke all on function public.remind_unverified() from public, anon, authenticated;
do $$ begin
  create extension if not exists pg_cron;
  perform cron.schedule('nexora-verify-reminder', '0 9 * * *', 'select public.remind_unverified()');
exception when others then raise notice 'pg_cron not available; enable it in Database > Extensions to get daily reminders.';
end $$;
