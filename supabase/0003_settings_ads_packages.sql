-- NEXORA schema v3. Run after schema.sql and schema_v2.sql.

-- ===== profile / job additions =====
alter table profiles add column if not exists suspended boolean not null default false;
alter table profiles add column if not exists specialization text default '';
alter table profiles add column if not exists skill_levels jsonb not null default '{}'::jsonb;
alter table jobs add column if not exists specialization text default '';

-- non-admins cannot change role, suspension, or verification (except submitting for review)
create or replace function public.protect_profile() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if auth.uid() is not null and not public.is_admin() then
    new.role := old.role;
    new.suspended := old.suspended;
    if new.verified is distinct from old.verified
       and not (old.verified in ('Not Submitted','Rejected') and new.verified = 'Pending Review') then
      new.verified := old.verified;
    end if;
  end if;
  return new;
end $$;

-- ===== settings: every monetization switch and price is controlled from the app's admin screen =====
create table if not exists public.app_settings (key text primary key, value jsonb not null);
alter table app_settings enable row level security;
drop policy if exists "settings read" on app_settings;
create policy "settings read" on app_settings for select to authenticated using (true);
drop policy if exists "settings admin write" on app_settings;
create policy "settings admin write" on app_settings for all to authenticated
  using (public.is_admin()) with check (public.is_admin());
insert into app_settings(key, value) values
  ('featured_enabled', 'false'),
  ('featured_price', '300'),
  ('ads_enabled', 'false'),
  ('enforce_packages', 'false'),
  ('packages', '[{"name":"Starter","price":1000,"jobs":3,"cvs":20}]')
on conflict (key) do nothing;

create or replace function public.setting(k text) returns text
language sql stable security definer set search_path = public as $$
  select value::text from app_settings where key = k $$;

-- ===== ads (training centers etc.) =====
create table if not exists public.ads (
  id uuid primary key default gen_random_uuid(),
  title text not null,
  body text default '',
  link text,
  active boolean not null default true,
  created_at timestamptz default now()
);
alter table ads enable row level security;
drop policy if exists "ads read" on ads;
create policy "ads read" on ads for select to authenticated using (active or public.is_admin());
drop policy if exists "ads admin write" on ads;
create policy "ads admin write" on ads for all to authenticated
  using (public.is_admin()) with check (public.is_admin());

-- ===== packages: admin activates after the company pays (manual billing for now) =====
create table if not exists public.subscriptions (
  id uuid primary key default gen_random_uuid(),
  hr_id uuid not null references public.profiles(id) on delete cascade,
  package_name text not null,
  jobs_limit int not null,
  cvs_limit int not null,
  ends_on date,
  status text not null default 'active' check (status in ('active','cancelled')),
  created_at timestamptz default now()
);
alter table subscriptions enable row level security;
drop policy if exists "subs read" on subscriptions;
create policy "subs read" on subscriptions for select to authenticated
  using (hr_id = auth.uid() or public.is_admin());
drop policy if exists "subs admin write" on subscriptions;
create policy "subs admin write" on subscriptions for all to authenticated
  using (public.is_admin()) with check (public.is_admin());

create table if not exists public.cv_views (
  hr_id uuid not null references public.profiles(id) on delete cascade,
  application_id uuid not null references public.applications(id) on delete cascade,
  created_on date default current_date,
  primary key (hr_id, application_id)
);
alter table cv_views enable row level security;
drop policy if exists "cv views read" on cv_views;
create policy "cv views read" on cv_views for select to authenticated
  using (hr_id = auth.uid() or public.is_admin());

-- ===== featured jobs: HR requests, admin approves after payment =====
create table if not exists public.featured_requests (
  id uuid primary key default gen_random_uuid(),
  job_id uuid not null references public.jobs(id) on delete cascade,
  hr_id uuid not null references public.profiles(id) on delete cascade,
  status text not null default 'pending' check (status in ('pending','approved','rejected')),
  created_on date default current_date
);
alter table featured_requests enable row level security;
drop policy if exists "featured read" on featured_requests;
create policy "featured read" on featured_requests for select to authenticated
  using (hr_id = auth.uid() or public.is_admin());
drop policy if exists "featured admin update" on featured_requests;
create policy "featured admin update" on featured_requests for update to authenticated
  using (public.is_admin()) with check (public.is_admin());

-- ===== reports (fake jobs, abusive profiles) =====
create table if not exists public.reports (
  id uuid primary key default gen_random_uuid(),
  reporter_id uuid not null references public.profiles(id) on delete cascade,
  target_user_id uuid references public.profiles(id) on delete cascade,
  job_id uuid references public.jobs(id) on delete cascade,
  reason text not null,
  status text not null default 'open' check (status in ('open','resolved')),
  created_on date default current_date
);
alter table reports enable row level security;
drop policy if exists "reports insert own" on reports;
create policy "reports insert own" on reports for insert to authenticated
  with check (reporter_id = auth.uid());
drop policy if exists "reports admin read" on reports;
create policy "reports admin read" on reports for select to authenticated using (public.is_admin());
drop policy if exists "reports admin update" on reports;
create policy "reports admin update" on reports for update to authenticated
  using (public.is_admin()) with check (public.is_admin());

-- ===== RPCs =====
create or replace function public.apply_job(p_job uuid) returns json
language plpgsql security definer set search_path = public as $$
declare j jobs%rowtype; me profiles%rowtype; c int; thr int;
begin
  select * into me from profiles where id = auth.uid();
  if me.suspended then return json_build_object('ok', false, 'msg', 'Your account is suspended.'); end if;
  if me.role <> 'engineer' then return json_build_object('ok', false, 'msg', 'Only engineers can apply.'); end if;
  select * into j from jobs where id = p_job for update;          -- row lock: limit can never be exceeded
  if not found or not j.open then return json_build_object('ok', false, 'msg', 'This job is closed.'); end if;
  if me.cv_path is null then return json_build_object('ok', false, 'msg', 'Upload your CV from Profile first.'); end if;
  if exists(select 1 from applications where job_id = p_job and user_id = me.id and status <> 'Withdrawn') then
    return json_build_object('ok', false, 'msg', 'You already applied to this job.');
  end if;
  select count(*) into c from applications where job_id = p_job and status <> 'Withdrawn';
  if j.limit_count is not null and c >= j.limit_count then
    update jobs set open = false where id = p_job;
    return json_build_object('ok', false, 'msg', 'Applicant limit reached.');
  end if;
  insert into applications(job_id, user_id, status) values (p_job, me.id, 'Received');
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

create or replace function public.post_job(p_job jsonb) returns json
language plpgsql security definer set search_path = public as $$
declare me profiles%rowtype; sub subscriptions%rowtype; used int; jid uuid; msg text := 'Job published.';
begin
  select * into me from profiles where id = auth.uid();
  if me.suspended then return json_build_object('ok', false, 'msg', 'Your account is suspended.'); end if;
  if me.role <> 'hr' or me.verified <> 'Verified' then
    return json_build_object('ok', false, 'msg', 'Your HR account must be verified before posting jobs.');
  end if;
  if public.setting('enforce_packages') = 'true' then
    select * into sub from subscriptions where hr_id = me.id and status = 'active'
      and (ends_on is null or ends_on >= current_date) order by created_at desc limit 1;
    if not found then return json_build_object('ok', false, 'msg', 'No active package. Please subscribe first.'); end if;
    select count(*) into used from jobs where hr_id = me.id and created_on >= date_trunc('month', current_date)::date;
    if used >= sub.jobs_limit then return json_build_object('ok', false, 'msg', 'Monthly job limit of your package reached.'); end if;
  end if;
  insert into jobs(hr_id, title, company, dept, specialization, city, exp, type, limit_count, description, requirements)
  values (me.id, p_job->>'title', me.company, p_job->>'dept', coalesce(p_job->>'specialization', ''), p_job->>'city',
          coalesce(nullif(p_job->>'exp', ''), '0')::int, p_job->>'type', nullif(p_job->>'limit', '')::int,
          coalesce(p_job->>'desc', ''), coalesce(p_job->>'reqs', ''))
  returning id into jid;
  if (p_job->>'featured') = 'true' and public.setting('featured_enabled') = 'true' then
    insert into featured_requests(job_id, hr_id) values (jid, me.id);
    msg := 'Job published. Featured request sent for admin approval.';
  end if;
  insert into notifications(user_id, text)
    select id, 'New ' || (p_job->>'dept') || ' job: ' || (p_job->>'title')
    from profiles where role = 'engineer' and dept = p_job->>'dept' and not suspended;
  return json_build_object('ok', true, 'msg', msg, 'id', jid);
end $$;

create or replace function public.update_job(p_job uuid, p_data jsonb) returns json
language plpgsql security definer set search_path = public as $$
declare old jobs%rowtype; nw jobs%rowtype;
begin
  select * into old from jobs where id = p_job;
  if not found or (old.hr_id <> auth.uid() and not public.is_admin()) then
    return json_build_object('ok', false, 'msg', 'Forbidden.');
  end if;
  update jobs set
    title = coalesce(p_data->>'title', title),
    dept = coalesce(p_data->>'dept', dept),
    specialization = coalesce(p_data->>'specialization', specialization),
    city = coalesce(p_data->>'city', city),
    exp = coalesce(nullif(p_data->>'exp', ''), exp::text)::int,
    type = coalesce(p_data->>'type', type),
    limit_count = case when p_data ? 'limit' then nullif(p_data->>'limit', '')::int else limit_count end,
    description = coalesce(p_data->>'desc', description),
    requirements = coalesce(p_data->>'reqs', requirements)
  where id = p_job
  returning * into nw;
  -- material changes notify applicants (job updates)
  if (old.title, old.city, old.exp, old.limit_count, old.description, old.requirements) is distinct from
     (nw.title, nw.city, nw.exp, nw.limit_count, nw.description, nw.requirements) then
    insert into notifications(user_id, text)
      select a.user_id, nw.title || ' was updated.' from applications a
      where a.job_id = p_job and a.status <> 'Withdrawn';
  end if;
  return json_build_object('ok', true, 'msg', 'Job updated.');
end $$;

create or replace function public.view_cv(p_app uuid) returns json
language plpgsql security definer set search_path = public as $$
declare a applications%rowtype; j jobs%rowtype; sub subscriptions%rowtype; used int;
begin
  select * into a from applications where id = p_app;
  if not found then return json_build_object('ok', false, 'msg', 'Not found.'); end if;
  select * into j from jobs where id = a.job_id;
  if j.hr_id <> auth.uid() and not public.is_admin() then return json_build_object('ok', false, 'msg', 'Forbidden.'); end if;
  if not public.is_admin() and public.setting('enforce_packages') = 'true' then
    select * into sub from subscriptions where hr_id = auth.uid() and status = 'active'
      and (ends_on is null or ends_on >= current_date) order by created_at desc limit 1;
    if not found then return json_build_object('ok', false, 'msg', 'No active package. Please subscribe first.'); end if;
    select count(*) into used from cv_views where hr_id = auth.uid() and created_on >= date_trunc('month', current_date)::date;
    if not exists(select 1 from cv_views where hr_id = auth.uid() and application_id = p_app)
       and used >= sub.cvs_limit then
      return json_build_object('ok', false, 'msg', 'Monthly CV view limit of your package reached.');
    end if;
  end if;
  insert into cv_views(hr_id, application_id) values (auth.uid(), p_app) on conflict do nothing;
  if a.status in ('Submitted', 'Received') then
    update applications set status = 'Viewed' where id = p_app;   -- trigger notifies the engineer
  end if;
  return json_build_object('ok', true);
end $$;

create or replace function public.review_featured(p_id uuid, p_ok boolean) returns json
language plpgsql security definer set search_path = public as $$
declare f featured_requests%rowtype; jt text;
begin
  if not public.is_admin() then return json_build_object('ok', false, 'msg', 'Forbidden.'); end if;
  select * into f from featured_requests where id = p_id;
  if not found then return json_build_object('ok', false, 'msg', 'Not found.'); end if;
  update featured_requests set status = case when p_ok then 'approved' else 'rejected' end where id = p_id;
  if p_ok then
    update jobs set featured = true where id = f.job_id returning title into jt;
    insert into notifications(user_id, text)
      select p.id, 'Featured job: ' || jt from profiles p join jobs j on j.id = f.job_id
      where p.role = 'engineer' and p.dept = j.dept and not p.suspended;
  end if;
  insert into notifications(user_id, text) values (f.hr_id,
    'Your featured request was ' || case when p_ok then 'approved.' else 'rejected.' end);
  return json_build_object('ok', true);
end $$;

-- lock the API surface: only signed-in users can call functions
revoke all on all functions in schema public from public, anon;
grant execute on all functions in schema public to authenticated;
