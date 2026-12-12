-- NEXORA 0008 (was schema v8) — run on top of the v7 database, then run 0009_suspension_search.sql.
-- It is idempotent: safe to run more than once. Only 0001 must be run once (it creates tables without "if not exists").
-- Read supabase/RUN_ORDER.md for fresh installs.

-- ===== 0) Silent notifications: stored for the in-app list, but never pushed (send-push skips them) =====
alter table notifications add column if not exists silent boolean not null default false;

-- ===== 1) Legacy privacy data: the old defaults left CVs public and contact sharing on for existing accounts =====
-- Inserted as silent: 2000 old accounts must not become 2000 push messages in one minute.
insert into notifications(user_id, text, silent)
  select id, 'Your CV is now private by default. Turn it on again in Profile if you want companies to see it.', true
  from profiles where cv_public is true;
update profiles set cv_public = false where cv_public is true;

insert into notifications(user_id, text, silent)
  select user_id, 'Your contact details are no longer shared with companies by default. Turn sharing on in Settings if you want it.', true
  from contacts where share is true;
update contacts set share = false where share is true;

-- ===== 2) pg_trgm: never drop the extension (it is owned by supabase_admin and CASCADE would wipe other indexes) =====
-- The extension may live in "extensions" (Supabase default) or "public" (older projects): use whichever it is.
create extension if not exists pg_trgm with schema extensions;
do $$
declare s text;
begin
  select n.nspname into s from pg_extension e join pg_namespace n on n.oid = e.extnamespace where e.extname = 'pg_trgm';
  execute format('create index if not exists jobs_title_trgm on jobs using gin (title %I.gin_trgm_ops)', s);
  execute format('create index if not exists jobs_company_trgm on jobs using gin (company %I.gin_trgm_ops)', s);
  execute format('create index if not exists jobs_city_trgm on jobs using gin (city %I.gin_trgm_ops)', s);
  execute format('create index if not exists jobs_spec_trgm on jobs using gin (specialization %I.gin_trgm_ops)', s);
exception when others then
  raise notice 'trigram indexes skipped (search still works, just slower): %', sqlerrm;
end $$;

-- ===== 3) Authoritative function definitions (each one exists exactly once here) =====
create or replace function public.is_admin() returns boolean
language sql stable security definer set search_path = public as $$
  select exists(select 1 from profiles where id = auth.uid() and role = 'admin') $$;

create or replace function public.is_verified_hr() returns boolean
language sql stable security definer set search_path = public as $$
  select exists(select 1 from profiles where id = auth.uid() and role = 'hr' and verified = 'Verified') $$;

create or replace function public.setting(k text) returns text
language sql stable security definer set search_path = public as $$
  select value::text from app_settings where key = k $$;

create or replace function public.handle_new_user() returns trigger
language plpgsql security definer set search_path = public as $$
declare r text := coalesce(new.raw_user_meta_data->>'role', 'engineer');
begin
  if r not in ('engineer','hr','other') then r := 'other'; end if;
  insert into profiles(id, role, name, company, linkedin, dept, title, city, exp, verified, current_company)
  values (new.id, r,
    coalesce(new.raw_user_meta_data->>'name', new.email),
    new.raw_user_meta_data->>'company', new.raw_user_meta_data->>'linkedin',
    new.raw_user_meta_data->>'dept', new.raw_user_meta_data->>'title', new.raw_user_meta_data->>'city',
    coalesce(nullif(new.raw_user_meta_data->>'exp', ''), '0')::int,
    case when r = 'hr' then 'Pending Review' else 'Not Submitted' end,
    nullif(new.raw_user_meta_data->>'current_company', ''));
  insert into contacts(user_id, email, phone, share)
  values (new.id, new.email, new.raw_user_meta_data->>'phone', false);
  return new;
end $$;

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

create or replace function public.audit_changes() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if not public.is_admin() then return new; end if;
  if tg_table_name = 'profiles' then
    if new.verified is distinct from old.verified then
      insert into audit_log(actor, action, target, detail) values (auth.uid(), 'verification', new.id::text, old.verified || ' -> ' || new.verified);
    end if;
    if new.suspended is distinct from old.suspended then
      insert into audit_log(actor, action, target, detail) values (auth.uid(), 'suspension', new.id::text, old.suspended || ' -> ' || new.suspended);
    end if;
  elsif tg_table_name = 'jobs' then
    if new.published is distinct from old.published then
      insert into audit_log(actor, action, target, detail) values (auth.uid(), 'job_review', new.id::text, old.published || ' -> ' || new.published);
    end if;
  elsif tg_table_name = 'app_settings' then
    insert into audit_log(actor, action, target, detail) values (auth.uid(), 'setting', new.key, old.value::text || ' -> ' || new.value::text);
  elsif tg_table_name = 'subscriptions' then
    insert into audit_log(actor, action, target, detail) values (auth.uid(), 'assign_package', new.hr_id::text, new.package_name);
  end if;
  return new;
end $$;

create or replace function public.apply_job(p_job uuid) returns json
language plpgsql security definer set search_path = public as $$
declare j jobs%rowtype; me profiles%rowtype; c int; thr int;
begin
  select * into me from profiles where id = auth.uid();
  if me.suspended then return json_build_object('ok', false, 'msg', 'Your account is suspended.'); end if;
  if me.role <> 'engineer' then return json_build_object('ok', false, 'msg', 'Only engineers can apply.'); end if;
  select * into j from jobs where id = p_job for update;
  if not found or not j.published or not j.open then return json_build_object('ok', false, 'msg', 'This job is closed.'); end if;
  if j.featured and me.verified <> 'Verified' then
    return json_build_object('ok', false, 'msg', 'Verify your account to apply to featured jobs.');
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

create or replace function public.post_job(p_job jsonb) returns json
language plpgsql security definer set search_path = public as $$
declare me profiles%rowtype; sub subscriptions%rowtype; used int; jid uuid; msg text := 'Job submitted. It will be published after review.';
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
  insert into jobs(hr_id, title, company, dept, specialization, city, exp, type, limit_count, description, requirements, required_skills)
  values (me.id, p_job->>'title', me.company, p_job->>'dept', coalesce(p_job->>'specialization', ''), p_job->>'city',
          coalesce(nullif(p_job->>'exp', ''), '0')::int, p_job->>'type', nullif(p_job->>'limit', '')::int,
          coalesce(p_job->>'desc', ''), coalesce(p_job->>'reqs', ''),
          coalesce(array(select jsonb_array_elements_text(coalesce(p_job->'skills', '[]'::jsonb))), '{}'::text[]))
  returning id into jid;
  if (p_job->>'featured') = 'true' and public.setting('featured_enabled') = 'true' then
    insert into featured_requests(job_id, hr_id) values (jid, me.id);
    msg := 'Job submitted for review. Featured request sent for admin approval.';
  end if;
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
    requirements = coalesce(p_data->>'reqs', requirements),
    required_skills = case when p_data ? 'skills'
      then coalesce(array(select jsonb_array_elements_text(p_data->'skills')), '{}'::text[]) else required_skills end
  where id = p_job
  returning * into nw;
  if (old.title, old.city, old.exp, old.limit_count, old.description, old.requirements) is distinct from
     (nw.title, nw.city, nw.exp, nw.limit_count, nw.description, nw.requirements) then
    insert into notifications(user_id, text)
      select a.user_id, nw.title || ' was updated.' from applications a
      where a.job_id = p_job and a.status <> 'Withdrawn';
  end if;
  return json_build_object('ok', true, 'msg', 'Job updated.');
end $$;

create or replace function public.set_job_open(p_job uuid, p_open boolean) returns json
language plpgsql security definer set search_path = public as $$
begin
  if not exists(select 1 from jobs where id = p_job and (hr_id = auth.uid() or public.is_admin())) then
    return json_build_object('ok', false, 'msg', 'Forbidden.');
  end if;
  update jobs set open = p_open where id = p_job;
  return json_build_object('ok', true);
end $$;

create or replace function public.review_job(p_job uuid, p_ok boolean, p_reason text default null) returns json
language plpgsql security definer set search_path = public as $$
declare j jobs%rowtype;
begin
  if not public.is_admin() then return json_build_object('ok', false, 'msg', 'Forbidden.'); end if;
  select * into j from jobs where id = p_job;
  if not found then return json_build_object('ok', false, 'msg', 'Not found.'); end if;
  if not p_ok then
    update jobs set open = false where id = p_job;
    insert into notifications(user_id, text) values (j.hr_id,
      j.title || ' was not approved' || coalesce(': ' || p_reason, '') || '.');
    return json_build_object('ok', true, 'msg', 'Job rejected.');
  end if;
  update jobs set published = true where id = p_job;
  insert into notifications(user_id, text) values (j.hr_id, j.title || ' is now published.');
  insert into notifications(user_id, text)
    select distinct p.id, 'New job: ' || j.title
    from profiles p
    where p.role = 'engineer' and not p.suspended and (
      (cardinality(j.required_skills) > 0 and p.skills && j.required_skills)
      or (cardinality(j.required_skills) = 0 and p.dept = j.dept)
      or exists(select 1 from saved_searches s where s.user_id = p.id
            and (s.dept is null or s.dept = j.dept)
            and (s.city is null or j.city ilike '%' || s.city || '%')
            and (s.keyword is null or j.title ilike '%' || s.keyword || '%')));
  return json_build_object('ok', true, 'msg', 'Job published. Matched engineers were notified.');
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

create or replace function public.view_cv(p_app uuid) returns json
language plpgsql security definer set search_path = public as $$
declare a applications%rowtype; j jobs%rowtype; sub subscriptions%rowtype; used int;
begin
  select * into a from applications where id = p_app;
  if not found then return json_build_object('ok', false, 'msg', 'Not found.'); end if;
  select * into j from jobs where id = a.job_id;
  if j.hr_id <> auth.uid() and not public.is_admin() then return json_build_object('ok', false, 'msg', 'Forbidden.'); end if;
  if not public.is_admin() and not exists(select 1 from profiles where id = auth.uid() and role = 'hr' and verified = 'Verified') then
    return json_build_object('ok', false, 'msg', 'Your company must be verified to view CVs.');
  end if;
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
    update applications set status = 'Viewed' where id = p_app;
  end if;
  return json_build_object('ok', true);
end $$;

create or replace function public.set_status(p_app uuid, p_status text) returns json
language plpgsql security definer set search_path = public as $$
begin
  -- explicit allow-list: the applicant's own 'Withdrawn' goes through withdraw_application
  if p_status not in ('Submitted','Received','Viewed','Shortlisted','Interview','Accepted','Rejected') then
    return json_build_object('ok', false, 'msg', 'Unknown status.');
  end if;
  if not exists(select 1 from applications where id = p_app) then
    return json_build_object('ok', false, 'msg', 'Application not found.');
  end if;
  if not (public.is_admin() or exists(select 1 from applications a join jobs j on j.id = a.job_id
          where a.id = p_app and j.hr_id = auth.uid())) then
    return json_build_object('ok', false, 'msg', 'Forbidden.');
  end if;
  update applications set status = p_status where id = p_app;
  return json_build_object('ok', true);
end $$;

create or replace function public.withdraw_application(p_app uuid) returns json
language plpgsql security definer set search_path = public as $$
begin
  update applications set status = 'Withdrawn' where id = p_app and user_id = auth.uid();
  if not found then return json_build_object('ok', false, 'msg', 'Not found.'); end if;
  return json_build_object('ok', true);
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

create or replace function public.mark_notifications_read() returns void
language sql security definer set search_path = public as $$
  update notifications set read_at = now() where user_id = auth.uid() and read_at is null $$;

create or replace function public.admin_verify_path(p_user uuid) returns json
language plpgsql security definer set search_path = public as $$
begin
  if not public.is_admin() then return json_build_object('ok', false); end if;
  return (select json_build_object('ok', true, 'path', verify_path, 'name', verify_name)
          from profiles where id = p_user);
end $$;

-- ===== 4) Grants: deny everything first, then allow exactly what the app and RLS need =====
-- Rule for future functions: add them to the list below, or they stay private.
revoke all on all functions in schema public from public, anon, authenticated;
grant execute on function public.is_admin() to authenticated;            -- used by RLS policies
grant execute on function public.is_verified_hr() to authenticated;      -- used by RLS policies
grant execute on function public.apply_job(uuid) to authenticated;
grant execute on function public.post_job(jsonb) to authenticated;
grant execute on function public.update_job(uuid, jsonb) to authenticated;
grant execute on function public.set_job_open(uuid, boolean) to authenticated;
grant execute on function public.review_job(uuid, boolean, text) to authenticated;
grant execute on function public.review_featured(uuid, boolean) to authenticated;
grant execute on function public.view_cv(uuid) to authenticated;
grant execute on function public.set_status(uuid, text) to authenticated;
grant execute on function public.withdraw_application(uuid) to authenticated;
grant execute on function public.raise_limit(uuid, integer) to authenticated;
grant execute on function public.mark_notifications_read() to authenticated;
grant execute on function public.admin_stats() to authenticated;
grant execute on function public.admin_verify_path(uuid) to authenticated;
-- NOT granted (internal): remind_unverified (cron only), log_status / handle_new_user /
-- protect_profile / audit_changes / notify_* (triggers), setting (called inside functions only).

-- ===== 5) Column list for profiles. Any NEW column the app must read goes here too. =====
revoke select on public.profiles from authenticated, anon;
grant select (id, role, name, company, linkedin, dept, title, city, exp, skills, skill_levels, summary,
  cv_path, cv_name, cv_public, verified, specialization, suspended, current_company, avatar_path,
  push_enabled, university, grad_year, created_at) on public.profiles to authenticated;
