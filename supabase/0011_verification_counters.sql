-- NEXORA schema v11 (part 2-a: verification gate, search fields, counters). Run AFTER schema_v10.sql. Idempotent.
-- Database only. The app code and screens that use these functions come in part 2-b.

-- =====================================================================
-- 1) Verification
-- =====================================================================

-- 1.1 submit_verification: the engineer sends one document (syndicate card, graduation certificate, or university ID).
create table if not exists public.verification_cleanup (
  path text primary key,
  created_at timestamptz not null default now()
);
alter table public.verification_cleanup enable row level security;   -- no policies: only functions and the service role touch it
revoke all on public.verification_cleanup from anon, authenticated;

create or replace function public.submit_verification(p_kind text, p_path text) returns json
language plpgsql security definer set search_path = public as $$
declare me profiles%rowtype;
begin
  select * into me from profiles where id = auth.uid();
  if not found then return json_build_object('ok', false, 'msg', 'Forbidden.'); end if;
  if coalesce(me.suspended, false) then return json_build_object('ok', false, 'msg', 'Your account is suspended.'); end if;
  if me.role <> 'engineer' then
    return json_build_object('ok', false, 'msg', 'Only engineers can send verification documents.');
  end if;
  if me.verified = 'Verified' then return json_build_object('ok', false, 'msg', 'Your account is already verified.'); end if;
  if me.verified = 'Pending Review' then
    return json_build_object('ok', false, 'msg', 'Your document is already under review.');
  end if;
  if p_kind is null or p_kind not in ('syndicate', 'graduation', 'university_id') then
    return json_build_object('ok', false, 'msg', 'Choose a valid document type.');
  end if;
  -- the file must sit in the caller's own folder and must really exist in storage
  if coalesce(p_path, '') = '' or length(p_path) > 300 or position('..' in p_path) > 0
     or split_part(p_path, '/', 1) <> me.id::text
     or not exists(select 1 from storage.objects where bucket_id = 'verification' and name = p_path) then
    return json_build_object('ok', false, 'msg', 'Upload the document again.');
  end if;
  -- an older rejected file is queued for deletion
  if me.verify_path is not null and me.verify_path <> p_path then
    insert into verification_cleanup(path) values (me.verify_path) on conflict do nothing;
  end if;
  update profiles set verify_path = p_path, verify_name = p_kind, verified = 'Pending Review' where id = me.id;
  return json_build_object('ok', true, 'msg', 'Sent. Your document is under review.');
end $$;

-- 1.2 apply_job: the verification gate comes before every other check; expiry closes the job too
create or replace function public.apply_job(p_job uuid) returns json
language plpgsql security definer set search_path = public as $$
declare j jobs%rowtype; me profiles%rowtype; c int; thr int;
begin
  select * into me from profiles where id = auth.uid();
  if me.suspended then return json_build_object('ok', false, 'msg', 'Your account is suspended.'); end if;
  if me.role <> 'engineer' then return json_build_object('ok', false, 'msg', 'Only engineers can apply.'); end if;
  if me.verified <> 'Verified' then
    -- one reminder every 3 days at most (same prefix as remind_unverified)
    if not exists(select 1 from notifications where user_id = me.id and text like 'Verify your account%'
                  and created_at > now() - interval '3 days') then
      insert into notifications(user_id, text) values (me.id, 'Verify your account to apply and appear to companies.');
    end if;
    return json_build_object('ok', false, 'msg', 'Verify your account to apply.');
  end if;
  select * into j from jobs where id = p_job for update;
  if not found or not j.published or not j.open then return json_build_object('ok', false, 'msg', 'This job is closed.'); end if;
  if j.expires_on is not null and j.expires_on < current_date then
    return json_build_object('ok', false, 'msg', 'This job is closed.');
  end if;
  if me.cv_path is null then return json_build_object('ok', false, 'msg', 'Upload your CV from Profile first.'); end if;
  if exists(select 1 from applications where job_id = p_job and user_id = me.id and status <> 'Withdrawn') then
    return json_build_object('ok', false, 'msg', 'You already applied to this job.');
  end if;
  select count(*) into c from applications where job_id = p_job and status <> 'Withdrawn';
  if j.limit_count is not null and c >= j.limit_count then
    update jobs set open = false where id = p_job;
    return json_build_object('ok', false, 'msg', 'Applicant limit reached.');
  end if;
  insert into applications(job_id, user_id, status, cv_path) values (p_job, me.id, 'Received', me.cv_path);
  if j.limit_count is not null then
    thr := ceil(j.limit_count * 0.8)::int;
    if c + 1 = thr and thr < j.limit_count then
      insert into notifications(user_id, text) values (j.hr_id,
        j.title || ' is nearly full (' || (c + 1) || '/' || j.limit_count || ' applicants).');
    end if;
    if c + 1 >= j.limit_count then
      update jobs set open = false where id = p_job;
      insert into notifications(user_id, text) values (j.hr_id, j.title || ' closed automatically (limit reached).');
    end if;
  end if;
  return json_build_object('ok', true, 'msg', 'Application submitted. Your CV has been received.');
end $$;

-- 1.4 the daily reminder for engineers who are not verified (same prefix, new text)
create or replace function public.remind_unverified() returns void
language sql security definer set search_path = public as $$
  insert into notifications(user_id, text)
  select p.id, 'Verify your account to apply and appear to companies.'
  from profiles p
  where p.role = 'engineer' and p.verified in ('Not Submitted','Rejected','Resubmission Required')
    and p.created_at < now() - interval '1 day'
    and not exists (select 1 from notifications n where n.user_id = p.id
      and n.text like 'Verify your account%' and n.created_at > now() - interval '3 days');
$$;
revoke all on function public.remind_unverified() from public, anon, authenticated;

-- 1.5 hr_resubmit: a rejected HR fixes the LinkedIn link and goes back to review
create or replace function public.hr_resubmit(p_linkedin text) returns json
language plpgsql security definer set search_path = public as $$
declare me profiles%rowtype; l text := btrim(coalesce(p_linkedin, ''));
begin
  select * into me from profiles where id = auth.uid();
  if not found then return json_build_object('ok', false, 'msg', 'Forbidden.'); end if;
  if coalesce(me.suspended, false) then return json_build_object('ok', false, 'msg', 'Your account is suspended.'); end if;
  if me.role <> 'hr' then return json_build_object('ok', false, 'msg', 'Only HR accounts can do this.'); end if;
  if me.verified not in ('Rejected', 'Resubmission Required') then
    return json_build_object('ok', false, 'msg', 'Your account is not waiting for changes.');
  end if;
  if l = '' or length(l) > 300 or l !~* '(linkedin\.com|lnkd\.in)' then
    return json_build_object('ok', false, 'msg', 'Enter a valid LinkedIn link.');
  end if;
  update profiles set linkedin = l, verified = 'Pending Review' where id = me.id;
  return json_build_object('ok', true, 'msg', 'Sent again. Your account is under review.');
end $$;

-- 1.6 protect_profile: no one but an admin changes role, suspension, company, or jumps to Verified
create or replace function public.protect_profile() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if auth.uid() is not null and not public.is_admin() then
    new.role := old.role;
    new.suspended := old.suspended;
    new.company_id := old.company_id;
    if new.verified is distinct from old.verified
       and not (old.verified in ('Not Submitted','Rejected','Resubmission Required') and new.verified = 'Pending Review') then
      new.verified := old.verified;
    end if;
  end if;
  return new;
end $$;

-- verification documents are deleted after approval: the path is cleared here, the file is removed by the Storage API
-- (direct SQL deletes on storage.objects are not allowed). Part 2-b drains verification_cleanup.
create or replace function public.purge_verify_docs() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if new.verified = 'Verified' and old.verified is distinct from 'Verified' and old.verify_path is not null then
    insert into verification_cleanup(path) values (old.verify_path) on conflict do nothing;
    new.verify_path := null;
    new.verify_name := null;
  end if;
  return new;
end $$;
drop trigger if exists purge_verify_docs on profiles;
create trigger purge_verify_docs before update of verified on profiles
  for each row execute function public.purge_verify_docs();

-- =====================================================================
-- 2) Profile fields that make the search worth paying for
-- =====================================================================
alter table public.profiles add column if not exists looking boolean not null default false;
alter table public.profiles add column if not exists available_in text
  check (available_in in ('now','1_month','2_months_plus'));
alter table public.profiles add column if not exists relocate boolean not null default false;

-- the app must be able to read the new columns (never select * on profiles)
revoke select on public.profiles from authenticated, anon;
grant select (id, role, name, company, company_id, linkedin, dept, title, city, exp, skills, skill_levels, summary,
  has_cv, cv_public, verified, specialization, suspended, current_company, avatar_path,
  push_enabled, university, grad_year, created_at, looking, available_in, relocate) on public.profiles to authenticated;

-- =====================================================================
-- 3) Counters (tables first: search_engineers logs into search_logs)
-- =====================================================================
create table if not exists public.job_views (
  id bigserial primary key, job_id uuid not null references public.jobs(id) on delete cascade,
  viewer uuid, created_at timestamptz not null default now());
create table if not exists public.profile_views (
  id bigserial primary key, profile_id uuid not null references public.profiles(id) on delete cascade,
  viewer uuid, created_at timestamptz not null default now());
create table if not exists public.search_logs (
  id bigserial primary key, user_id uuid, role text, q text, dept text, skill text, city text,
  created_at timestamptz not null default now());
create index if not exists job_views_job on public.job_views(job_id, created_at desc);
create index if not exists profile_views_p on public.profile_views(profile_id, created_at desc);
create index if not exists search_logs_time on public.search_logs(created_at desc);
alter table public.job_views      enable row level security;
alter table public.profile_views  enable row level security;
alter table public.search_logs    enable row level security;
-- no policies: reads and writes go through the functions only
revoke all on public.job_views, public.profile_views, public.search_logs from anon, authenticated;

create table if not exists public.stats_daily (
  day date not null, metric text not null,
  ref uuid not null default '00000000-0000-0000-0000-000000000000',   -- all-zero = a metric with no subject (searches)
  n int not null default 0,
  primary key (day, metric, ref)
);
alter table public.stats_daily enable row level security;
revoke all on public.stats_daily from anon, authenticated;

-- =====================================================================
-- 4) search_engineers: verified only, three new filters, sorted by who is looking, every search logged
-- =====================================================================
drop function if exists public.search_engineers(text, text, text, text, int, int, int);
create or replace function public.search_engineers(
  p_q text default null, p_dept text default null, p_skill text default null, p_city text default null,
  p_min_exp int default null, p_limit int default 20, p_offset int default 0,
  p_looking boolean default null, p_available text default null, p_relocate boolean default null) returns json
language plpgsql security definer set search_path = public as $$
declare lim int := least(greatest(coalesce(p_limit, 20), 1), 50);
        ofs int := greatest(coalesce(p_offset, 0), 0);
        q text := nullif(trim(coalesce(p_q, '')), '');
        sk text := nullif(trim(coalesce(p_skill, '')), '');
        ct text := nullif(trim(coalesce(p_city, '')), '');
        av text := case when p_available in ('now', '1_month', '2_months_plus') then p_available else null end;
begin
  if not public.is_active() then return '[]'::json; end if;
  -- log the first page of each search only (next pages are the same search)
  if ofs = 0 then
    insert into search_logs(user_id, role, q, dept, skill, city)
    values (auth.uid(), (select role from profiles where id = auth.uid()),
            left(q, 100), left(nullif(p_dept, 'All'), 60), left(sk, 100), left(ct, 100));
  end if;
  if q is not null then q := '%' || replace(replace(replace(q, '\', '\\'), '%', '\%'), '_', '\_') || '%'; end if;
  if sk is not null then sk := '%' || replace(replace(replace(sk, '\', '\\'), '%', '\%'), '_', '\_') || '%'; end if;
  if ct is not null then ct := '%' || replace(replace(replace(ct, '\', '\\'), '%', '\%'), '_', '\_') || '%'; end if;
  return coalesce((select json_agg(r) from (
    select id, role, name, company, linkedin, dept, title, city, exp, skills, skill_levels, summary,
           has_cv, cv_public, verified, specialization, suspended, current_company, avatar_path, university, grad_year,
           looking, available_in, relocate
    from profiles
    where role = 'engineer' and verified = 'Verified' and not coalesce(suspended, false)
      and (p_dept is null or p_dept = 'All' or dept = p_dept)
      and (p_min_exp is null or exp >= p_min_exp)
      and (ct is null or city ilike ct)
      and (sk is null or exists(select 1 from unnest(skills) s where s ilike sk))
      and (q is null or name ilike q or title ilike q or city ilike q or current_company ilike q
           or university ilike q or specialization ilike q or dept ilike q
           or exists(select 1 from unnest(skills) s where s ilike q))
      and (not coalesce(p_looking, false) or looking)
      and (av is null or available_in = av)
      and (not coalesce(p_relocate, false) or relocate)
    order by looking desc, verified desc, name, id
    limit lim offset ofs) r), '[]'::json);
end $$;

-- =====================================================================
-- 5) Counter functions
-- =====================================================================

-- a job was opened by someone who is not its owner (one count per viewer per hour)
create or replace function public.log_job_view(p_job uuid) returns void
language plpgsql security definer set search_path = public as $$
declare uid uuid := auth.uid(); j jobs%rowtype;
begin
  if uid is null or not public.is_active() then return; end if;
  select * into j from jobs where id = p_job and published and (expires_on is null or expires_on >= current_date);
  if not found then return; end if;
  if j.hr_id = uid or (j.company_id is not null and j.company_id = public.my_company_id()) or public.is_admin() then return; end if;
  if exists(select 1 from job_views where job_id = p_job and viewer = uid and created_at > now() - interval '1 hour') then return; end if;
  insert into job_views(job_id, viewer) values (p_job, uid);
end $$;

-- an engineer's profile was opened by a verified company (one count per viewer per hour)
create or replace function public.log_profile_view(p_user uuid) returns void
language plpgsql security definer set search_path = public as $$
declare uid uuid := auth.uid();
begin
  if uid is null or p_user = uid or not public.is_active() or not public.is_verified_hr() then return; end if;
  if not exists(select 1 from profiles where id = p_user and role = 'engineer' and verified = 'Verified'
                and not coalesce(suspended, false)) then return; end if;
  if exists(select 1 from profile_views where profile_id = p_user and viewer = uid and created_at > now() - interval '1 hour') then return; end if;
  insert into profile_views(profile_id, viewer) values (p_user, uid);
end $$;

-- 30 days of detail, then one row per day per subject (cron, daily)
create or replace function public.rollup_stats() returns void
language plpgsql security definer set search_path = public as $$
declare cut timestamptz := (current_date - 30)::timestamptz;
        zero uuid := '00000000-0000-0000-0000-000000000000';
begin
  insert into stats_daily(day, metric, ref, n)
    select created_at::date, 'job_view', job_id, count(*)::int from job_views
    where created_at < cut group by created_at::date, job_id
  on conflict (day, metric, ref) do update set n = stats_daily.n + excluded.n;
  delete from job_views where created_at < cut;

  insert into stats_daily(day, metric, ref, n)
    select created_at::date, 'profile_view', profile_id, count(*)::int from profile_views
    where created_at < cut group by created_at::date, profile_id
  on conflict (day, metric, ref) do update set n = stats_daily.n + excluded.n;
  delete from profile_views where created_at < cut;

  insert into stats_daily(day, metric, ref, n)
    select created_at::date, 'search', zero, count(*)::int from search_logs
    where created_at < cut group by created_at::date
  on conflict (day, metric, ref) do update set n = stats_daily.n + excluded.n;
  delete from search_logs where created_at < cut;

  -- summaries of deleted jobs and profiles have nothing left to point to
  delete from stats_daily s where s.metric = 'job_view' and not exists(select 1 from jobs j where j.id = s.ref);
  delete from stats_daily s where s.metric = 'profile_view' and not exists(select 1 from profiles p where p.id = s.ref);
end $$;

-- =====================================================================
-- 6) Grants: new functions stay private until listed here
-- =====================================================================
revoke all on function public.submit_verification(text, text) from public, anon;
revoke all on function public.hr_resubmit(text) from public, anon;
revoke all on function public.log_job_view(uuid) from public, anon;
revoke all on function public.log_profile_view(uuid) from public, anon;
revoke all on function public.rollup_stats() from public, anon, authenticated;
revoke all on function public.purge_verify_docs() from public, anon, authenticated;
revoke all on function public.search_engineers(text, text, text, text, int, int, int, boolean, text, boolean) from public, anon;
revoke all on function public.apply_job(uuid) from public, anon;

grant execute on function public.submit_verification(text, text) to authenticated;
grant execute on function public.hr_resubmit(text) to authenticated;
grant execute on function public.log_job_view(uuid) to authenticated;
grant execute on function public.log_profile_view(uuid) to authenticated;
grant execute on function public.search_engineers(text, text, text, text, int, int, int, boolean, text, boolean) to authenticated;
grant execute on function public.apply_job(uuid) to authenticated;
-- rollup_stats is cron-only (the postgres role runs cron). Edge functions use the service role:
grant execute on all functions in schema public to service_role;

-- =====================================================================
-- 7) Cron (when pg_cron exists)
-- =====================================================================
do $$ begin
  perform cron.schedule('nexora-rollup', '15 2 * * *', 'select public.rollup_stats()');
exception when others then raise notice 'pg_cron not available: %', sqlerrm;
end $$;
