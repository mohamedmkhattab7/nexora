-- NEXORA schema v9. Run AFTER schema_v8.sql. Idempotent (safe to run again).
-- Closes the review findings: suspension enforced in the database, CV file names no longer public,
-- server-side engineer search (with skills), public job page, batched job-match notifications.

-- =====================================================================
-- 1) is_active(): one switch for "this account may use the database"
--    Suspended users can still read THEIR OWN profile row (the app needs it to show the suspended screen).
-- =====================================================================
create or replace function public.is_active() returns boolean
language sql stable security definer set search_path = public as $$
  select coalesce((select not coalesce(suspended, false) from profiles where id = auth.uid()), false) $$;
revoke all on function public.is_active() from public, anon;
grant execute on function public.is_active() to authenticated;

-- ---------- table policies ----------
drop policy if exists "profiles read" on profiles;
create policy "profiles read" on profiles for select to authenticated
  using (id = auth.uid() or (select public.is_active()));
drop policy if exists "profiles update" on profiles;
create policy "profiles update" on profiles for update to authenticated
  using (public.is_admin() or (id = auth.uid() and (select public.is_active())))
  with check (public.is_admin() or (id = auth.uid() and (select public.is_active())));

drop policy if exists "contacts read" on contacts;
create policy "contacts read" on contacts for select to authenticated
  using (public.is_admin() or ((select public.is_active()) and (user_id = auth.uid() or (public.is_verified_hr() and share))));
drop policy if exists "contacts update" on contacts;
create policy "contacts update" on contacts for update to authenticated
  using (user_id = auth.uid() and (select public.is_active())) with check (user_id = auth.uid() and (select public.is_active()));

drop policy if exists "jobs read" on jobs;
create policy "jobs read" on jobs for select to authenticated
  using (public.is_admin() or ((select public.is_active()) and (published or hr_id = auth.uid())));
drop policy if exists "jobs delete" on jobs;
create policy "jobs delete" on jobs for delete to authenticated
  using (public.is_admin() or (hr_id = auth.uid() and (select public.is_active())));

drop policy if exists "apps read" on applications;
create policy "apps read" on applications for select to authenticated using (
  public.is_admin() or ((select public.is_active()) and (user_id = auth.uid()
    or exists(select 1 from jobs j where j.id = job_id and j.hr_id = auth.uid()))));

drop policy if exists "notes read own" on notifications;
create policy "notes read own" on notifications for select to authenticated
  using (user_id = auth.uid() and (select public.is_active()));

drop policy if exists "tokens own" on push_tokens;
create policy "tokens own" on push_tokens for all to authenticated
  using (user_id = auth.uid() and (select public.is_active())) with check (user_id = auth.uid() and (select public.is_active()));

drop policy if exists "experiences read" on experiences;
create policy "experiences read" on experiences for select to authenticated using ((select public.is_active()) or public.is_admin());
drop policy if exists "experiences write own" on experiences;
create policy "experiences write own" on experiences for all to authenticated
  using (user_id = auth.uid() and (select public.is_active())) with check (user_id = auth.uid() and (select public.is_active()));

drop policy if exists "portfolio read" on portfolio_items;
create policy "portfolio read" on portfolio_items for select to authenticated
  using (public.is_admin() or ((select public.is_active()) and (is_public or user_id = auth.uid())));
drop policy if exists "portfolio write own" on portfolio_items;
create policy "portfolio write own" on portfolio_items for all to authenticated
  using (user_id = auth.uid() and (select public.is_active())) with check (user_id = auth.uid() and (select public.is_active()));

drop policy if exists "settings read" on app_settings;
create policy "settings read" on app_settings for select to authenticated using ((select public.is_active()) or public.is_admin());
drop policy if exists "ads read" on ads;
create policy "ads read" on ads for select to authenticated using (public.is_admin() or ((select public.is_active()) and active));
drop policy if exists "subs read" on subscriptions;
create policy "subs read" on subscriptions for select to authenticated
  using (public.is_admin() or (hr_id = auth.uid() and (select public.is_active())));
drop policy if exists "cv views read" on cv_views;
create policy "cv views read" on cv_views for select to authenticated
  using (public.is_admin() or (hr_id = auth.uid() and (select public.is_active())));
drop policy if exists "featured read" on featured_requests;
create policy "featured read" on featured_requests for select to authenticated
  using (public.is_admin() or (hr_id = auth.uid() and (select public.is_active())));
drop policy if exists "reports insert own" on reports;
create policy "reports insert own" on reports for insert to authenticated
  with check (reporter_id = auth.uid() and (select public.is_active()));
drop policy if exists "saved own" on saved_jobs;
create policy "saved own" on saved_jobs for all to authenticated
  using (user_id = auth.uid() and (select public.is_active())) with check (user_id = auth.uid() and (select public.is_active()));
drop policy if exists "searches own" on saved_searches;
create policy "searches own" on saved_searches for all to authenticated
  using (user_id = auth.uid() and (select public.is_active())) with check (user_id = auth.uid() and (select public.is_active()));
drop policy if exists "history read" on application_status_history;
create policy "history read" on application_status_history for select to authenticated using (
  public.is_admin() or ((select public.is_active()) and exists(select 1 from applications a join jobs j on j.id = a.job_id
    where a.id = application_id and (a.user_id = auth.uid() or j.hr_id = auth.uid()))));

-- ---------- storage policies ----------
drop policy if exists "cvs upload own" on storage.objects;
create policy "cvs upload own" on storage.objects for insert to authenticated with check (
  bucket_id = 'cvs' and (storage.foldername(name))[1] = auth.uid()::text and (select public.is_active()));
drop policy if exists "cvs read" on storage.objects;
create policy "cvs read" on storage.objects for select to authenticated using (
  bucket_id = 'cvs' and (
    public.is_admin()
    or ((select public.is_active()) and (
      (storage.foldername(name))[1] = auth.uid()::text
      or (public.is_verified_hr() and exists(select 1 from profiles p
            where p.id::text = (storage.foldername(name))[1] and p.cv_public))
      or exists(select 1 from applications a join jobs j on j.id = a.job_id
            where a.user_id::text = (storage.foldername(name))[1] and j.hr_id = auth.uid())))));
drop policy if exists "verification upload own" on storage.objects;
create policy "verification upload own" on storage.objects for insert to authenticated with check (
  bucket_id = 'verification' and (storage.foldername(name))[1] = auth.uid()::text and (select public.is_active()));
drop policy if exists "verification read" on storage.objects;
create policy "verification read" on storage.objects for select to authenticated using (
  bucket_id = 'verification' and (public.is_admin()
    or ((storage.foldername(name))[1] = auth.uid()::text and (select public.is_active()))));
drop policy if exists "portfolio upload own" on storage.objects;
create policy "portfolio upload own" on storage.objects for insert to authenticated with check (
  bucket_id = 'portfolio' and (storage.foldername(name))[1] = auth.uid()::text and (select public.is_active()));
drop policy if exists "portfolio read" on storage.objects;
create policy "portfolio read" on storage.objects for select to authenticated using (
  bucket_id = 'portfolio' and (public.is_admin() or ((select public.is_active()) and (
    (storage.foldername(name))[1] = auth.uid()::text
    or exists(select 1 from portfolio_items p where p.file_path = name and p.is_public)))));
drop policy if exists "avatars upload own" on storage.objects;
create policy "avatars upload own" on storage.objects for insert to authenticated with check (
  bucket_id = 'avatars' and (storage.foldername(name))[1] = auth.uid()::text and (select public.is_active()));

-- =====================================================================
-- 2) CV path and file name are no longer readable from profiles
--    Others see only has_cv; the real path comes from a function that checks the caller's right to it.
-- =====================================================================
alter table profiles add column if not exists has_cv boolean generated always as (cv_path is not null) stored;

revoke select on public.profiles from authenticated, anon;
grant select (id, role, name, company, linkedin, dept, title, city, exp, skills, skill_levels, summary,
  has_cv, cv_public, verified, specialization, suspended, current_company, avatar_path,
  push_enabled, university, grad_year, created_at) on public.profiles to authenticated;

create or replace function public.my_cv() returns json
language sql stable security definer set search_path = public as $$
  select json_build_object('path', cv_path, 'name', cv_name) from profiles where id = auth.uid() $$;

create or replace function public.get_cv_access(p_user uuid) returns json
language plpgsql stable security definer set search_path = public as $$
declare p profiles%rowtype;
begin
  if not (public.is_admin() or public.is_active()) then return json_build_object('ok', false); end if;
  select * into p from profiles where id = p_user;
  if not found or p.cv_path is null then return json_build_object('ok', false); end if;
  if p.id = auth.uid() or public.is_admin()
     or (public.is_verified_hr() and p.cv_public)
     or exists(select 1 from applications a join jobs j on j.id = a.job_id
               where a.user_id = p.id and j.hr_id = auth.uid()) then
    return json_build_object('ok', true, 'path', p.cv_path, 'name', p.cv_name);
  end if;
  return json_build_object('ok', false);
end $$;

-- =====================================================================
-- 3) Engineer directory search on the server (name, title, city, company, university, dept, SKILLS)
-- =====================================================================
create index if not exists profiles_skills_gin on profiles using gin (skills);
create index if not exists profiles_role_name on profiles (role, name);
do $$
declare s text;
begin
  select n.nspname into s from pg_extension e join pg_namespace n on n.oid = e.extnamespace where e.extname = 'pg_trgm';
  if s is not null then
    execute format('create index if not exists profiles_name_trgm on profiles using gin (name %I.gin_trgm_ops)', s);
    execute format('create index if not exists profiles_title_trgm on profiles using gin (title %I.gin_trgm_ops)', s);
  end if;
exception when others then raise notice 'profile trigram indexes skipped: %', sqlerrm;
end $$;

create or replace function public.search_engineers(
  p_q text default null, p_dept text default null, p_skill text default null, p_city text default null,
  p_min_exp int default null, p_limit int default 20, p_offset int default 0) returns json
language plpgsql stable security definer set search_path = public as $$
declare lim int := least(greatest(coalesce(p_limit, 20), 1), 50);
        ofs int := greatest(coalesce(p_offset, 0), 0);
        q text := nullif(trim(coalesce(p_q, '')), '');
        sk text := nullif(trim(coalesce(p_skill, '')), '');
        ct text := nullif(trim(coalesce(p_city, '')), '');
begin
  if not public.is_active() then return '[]'::json; end if;
  if q is not null then q := '%' || replace(replace(replace(q, '\', '\\'), '%', '\%'), '_', '\_') || '%'; end if;
  if sk is not null then sk := '%' || replace(replace(replace(sk, '\', '\\'), '%', '\%'), '_', '\_') || '%'; end if;
  if ct is not null then ct := '%' || replace(replace(replace(ct, '\', '\\'), '%', '\%'), '_', '\_') || '%'; end if;
  return coalesce((select json_agg(r) from (
    select id, role, name, company, linkedin, dept, title, city, exp, skills, skill_levels, summary,
           has_cv, cv_public, verified, specialization, suspended, current_company, avatar_path, university, grad_year
    from profiles
    where role = 'engineer' and not coalesce(suspended, false)
      and (p_dept is null or p_dept = 'All' or dept = p_dept)
      and (p_min_exp is null or exp >= p_min_exp)
      and (ct is null or city ilike ct)
      and (sk is null or exists(select 1 from unnest(skills) s where s ilike sk))
      and (q is null or name ilike q or title ilike q or city ilike q or current_company ilike q
           or university ilike q or specialization ilike q or dept ilike q
           or exists(select 1 from unnest(skills) s where s ilike q))
    order by name, id
    limit lim offset ofs) r), '[]'::json);
end $$;

-- =====================================================================
-- 4) Job match notifications go through a queue (no giant insert while the admin waits)
-- =====================================================================
create table if not exists public.job_match_queue (
  job_id uuid not null references public.jobs(id) on delete cascade,
  user_id uuid not null references public.profiles(id) on delete cascade,
  kind text not null default 'job' check (kind in ('job','featured','job_updated')),
  primary key (job_id, user_id, kind)
);
alter table job_match_queue enable row level security;   -- no policies: only the functions below touch it

create or replace function public.process_job_matches(p_batch int default 500) returns int
language plpgsql security definer set search_path = public as $$
declare n int;
begin
  if auth.uid() is not null and not public.is_admin() then raise exception 'forbidden'; end if;
  with b as (
    delete from job_match_queue where ctid in (select ctid from job_match_queue limit least(greatest(coalesce(p_batch, 500), 1), 1000))
    returning job_id, user_id, kind)
  insert into notifications(user_id, text)
    select b.user_id,
      case b.kind when 'featured' then 'Featured job: ' || j.title
                  when 'job_updated' then 'A job now matches your skills: ' || j.title
                  else 'New job: ' || j.title end
    from b join jobs j on j.id = b.job_id
    where exists(select 1 from profiles p where p.id = b.user_id and not coalesce(p.suspended, false));
  select count(*) into n from job_match_queue;
  return n;
end $$;

create or replace function public.review_job(p_job uuid, p_ok boolean, p_reason text default null) returns json
language plpgsql security definer set search_path = public as $$
declare j jobs%rowtype; n int;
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
  insert into job_match_queue(job_id, user_id, kind)
    select distinct j.id, p.id, 'job'
    from profiles p
    where p.role = 'engineer' and not coalesce(p.suspended, false) and (
      (cardinality(j.required_skills) > 0 and p.skills && j.required_skills)
      or (cardinality(j.required_skills) = 0 and p.dept = j.dept)
      or exists(select 1 from saved_searches s where s.user_id = p.id
            and (s.dept is null or s.dept = j.dept)
            and (s.city is null or j.city ilike '%' || s.city || '%')
            and (s.keyword is null or j.title ilike '%' || s.keyword || '%')))
    on conflict do nothing;
  n := public.process_job_matches(200);
  return json_build_object('ok', true, 'queued', n, 'msg', 'Job published. Matched engineers are being notified.');
end $$;

create or replace function public.review_featured(p_id uuid, p_ok boolean) returns json
language plpgsql security definer set search_path = public as $$
declare f featured_requests%rowtype; n int := 0;
begin
  if not public.is_admin() then return json_build_object('ok', false, 'msg', 'Forbidden.'); end if;
  select * into f from featured_requests where id = p_id;
  if not found then return json_build_object('ok', false, 'msg', 'Not found.'); end if;
  update featured_requests set status = case when p_ok then 'approved' else 'rejected' end where id = p_id;
  if p_ok then
    update jobs set featured = true where id = f.job_id;
    insert into job_match_queue(job_id, user_id, kind)
      select f.job_id, p.id, 'featured' from profiles p join jobs j on j.id = f.job_id
      where p.role = 'engineer' and p.dept = j.dept and not coalesce(p.suspended, false)
      on conflict do nothing;
    n := public.process_job_matches(200);
  end if;
  insert into notifications(user_id, text) values (f.hr_id,
    'Your featured request was ' || case when p_ok then 'approved.' else 'rejected.' end);
  return json_build_object('ok', true, 'queued', n);
end $$;

-- =====================================================================
-- 5) post_job / update_job: server-side validation, and adding a required skill notifies newly matching engineers
-- =====================================================================
create or replace function public.post_job(p_job jsonb) returns json
language plpgsql security definer set search_path = public as $$
declare me profiles%rowtype; sub subscriptions%rowtype; used int; jid uuid; msg text := 'Job submitted. It will be published after review.';
begin
  select * into me from profiles where id = auth.uid();
  if me.suspended then return json_build_object('ok', false, 'msg', 'Your account is suspended.'); end if;
  if me.role <> 'hr' or me.verified <> 'Verified' then
    return json_build_object('ok', false, 'msg', 'Your HR account must be verified before posting jobs.');
  end if;
  if coalesce(trim(p_job->>'title'), '') = '' or coalesce(trim(p_job->>'desc'), '') = '' then
    return json_build_object('ok', false, 'msg', 'Title and description are required.');
  end if;
  if length(p_job->>'title') > 150 or length(coalesce(p_job->>'desc', '')) > 6000 or length(coalesce(p_job->>'reqs', '')) > 6000 then
    return json_build_object('ok', false, 'msg', 'Title or description is too long.');
  end if;
  if public.setting('enforce_packages') = 'true' then
    select * into sub from subscriptions where hr_id = me.id and status = 'active'
      and (ends_on is null or ends_on >= current_date) order by created_at desc limit 1;
    if not found then return json_build_object('ok', false, 'msg', 'No active package. Please subscribe first.'); end if;
    select count(*) into used from jobs where hr_id = me.id and created_on >= date_trunc('month', current_date)::date;
    if used >= sub.jobs_limit then return json_build_object('ok', false, 'msg', 'Monthly job limit of your package reached.'); end if;
  end if;
  insert into jobs(hr_id, title, company, dept, specialization, city, exp, type, limit_count, description, requirements, required_skills)
  values (me.id, trim(p_job->>'title'), me.company, p_job->>'dept', coalesce(p_job->>'specialization', ''), p_job->>'city',
          coalesce(nullif(p_job->>'exp', ''), '0')::int, p_job->>'type', nullif(p_job->>'limit', '')::int,
          trim(p_job->>'desc'), coalesce(p_job->>'reqs', ''),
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
declare old jobs%rowtype; nw jobs%rowtype; added text[];
begin
  if not public.is_admin() and not public.is_active() then
    return json_build_object('ok', false, 'msg', 'Your account is suspended.');
  end if;
  select * into old from jobs where id = p_job;
  if not found or (old.hr_id <> auth.uid() and not public.is_admin()) then
    return json_build_object('ok', false, 'msg', 'Forbidden.');
  end if;
  if (p_data ? 'title' and coalesce(trim(p_data->>'title'), '') = '') or (p_data ? 'desc' and coalesce(trim(p_data->>'desc'), '') = '') then
    return json_build_object('ok', false, 'msg', 'Title and description are required.');
  end if;
  update jobs set
    title = coalesce(trim(p_data->>'title'), title),
    dept = coalesce(p_data->>'dept', dept),
    specialization = coalesce(p_data->>'specialization', specialization),
    city = coalesce(p_data->>'city', city),
    exp = coalesce(nullif(p_data->>'exp', ''), exp::text)::int,
    type = coalesce(p_data->>'type', type),
    limit_count = case when p_data ? 'limit' then nullif(p_data->>'limit', '')::int else limit_count end,
    description = coalesce(trim(p_data->>'desc'), description),
    requirements = coalesce(p_data->>'reqs', requirements),
    required_skills = case when p_data ? 'skills'
      then coalesce(array(select jsonb_array_elements_text(p_data->'skills')), '{}'::text[]) else required_skills end
  where id = p_job
  returning * into nw;
  -- applicants hear about any meaningful change, including the required skills
  if (old.title, old.city, old.exp, old.limit_count, old.description, old.requirements, old.required_skills) is distinct from
     (nw.title, nw.city, nw.exp, nw.limit_count, nw.description, nw.requirements, nw.required_skills) then
    insert into notifications(user_id, text)
      select a.user_id, nw.title || ' was updated.' from applications a
      where a.job_id = p_job and a.status <> 'Withdrawn';
  end if;
  -- engineers who match only because of a newly added skill are told too
  if nw.published and nw.open then
    select coalesce(array(select unnest(nw.required_skills) except select unnest(old.required_skills)), '{}') into added;
    if cardinality(added) > 0 then
      insert into job_match_queue(job_id, user_id, kind)
        select p_job, p.id, 'job_updated' from profiles p
        where p.role = 'engineer' and not coalesce(p.suspended, false) and p.skills && added
          and not (p.skills && old.required_skills)
          and not exists(select 1 from applications a where a.job_id = p_job and a.user_id = p.id)
        on conflict do nothing;
      perform public.process_job_matches(200);
    end if;
  end if;
  return json_build_object('ok', true, 'msg', 'Job updated.');
end $$;

create or replace function public.set_job_open(p_job uuid, p_open boolean) returns json
language plpgsql security definer set search_path = public as $$
declare sub subscriptions%rowtype;
begin
  if not public.is_admin() and not public.is_active() then
    return json_build_object('ok', false, 'msg', 'Your account is suspended.');
  end if;
  if not exists(select 1 from jobs where id = p_job and (hr_id = auth.uid() or public.is_admin())) then
    return json_build_object('ok', false, 'msg', 'Forbidden.');
  end if;
  if p_open and not public.is_admin() and public.setting('enforce_packages') = 'true' then
    select * into sub from subscriptions where hr_id = auth.uid() and status = 'active'
      and (ends_on is null or ends_on >= current_date) limit 1;
    if not found then return json_build_object('ok', false, 'msg', 'No active package. Please subscribe first.'); end if;
  end if;
  update jobs set open = p_open where id = p_job;
  return json_build_object('ok', true);
end $$;

-- Product decision: with packages enforced, reopening / raising a limit needs an active package, and one raise is capped at 100.
create or replace function public.raise_limit(p_job uuid, p_by int default 5) returns void
language plpgsql security definer set search_path = public as $$
declare sub subscriptions%rowtype;
begin
  if not public.is_admin() and not public.is_active() then raise exception 'Your account is suspended.'; end if;
  if not (public.is_admin() or exists(select 1 from jobs where id = p_job and hr_id = auth.uid())) then
    raise exception 'forbidden';
  end if;
  if p_by is null or p_by < 1 or p_by > 100 then raise exception 'Choose a number between 1 and 100.'; end if;
  if not public.is_admin() and public.setting('enforce_packages') = 'true' then
    select * into sub from subscriptions where hr_id = auth.uid() and status = 'active'
      and (ends_on is null or ends_on >= current_date) limit 1;
    if not found then raise exception 'No active package. Please subscribe first.'; end if;
  end if;
  update jobs set open = true,
    limit_count = coalesce(limit_count, (select count(*) from applications where job_id = p_job and status <> 'Withdrawn')) + p_by
  where id = p_job;
  insert into notifications(user_id, text)
    select a.user_id, (select title from jobs where id = p_job) || ' was updated.'
    from applications a where a.job_id = p_job and a.status <> 'Withdrawn';
end $$;

-- the rest of the RPCs: same bodies as v8 plus the suspension guard
create or replace function public.view_cv(p_app uuid) returns json
language plpgsql security definer set search_path = public as $$
declare a applications%rowtype; j jobs%rowtype; sub subscriptions%rowtype; used int;
begin
  if auth.uid() is not null and not public.is_admin() and not public.is_active() then
    return json_build_object('ok', false, 'msg', 'Your account is suspended.');
  end if;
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
  if auth.uid() is not null and not public.is_admin() and not public.is_active() then
    return json_build_object('ok', false, 'msg', 'Your account is suspended.');
  end if;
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
  if auth.uid() is not null and not public.is_admin() and not public.is_active() then
    return json_build_object('ok', false, 'msg', 'Your account is suspended.');
  end if;
  update applications set status = 'Withdrawn' where id = p_app and user_id = auth.uid();
  if not found then return json_build_object('ok', false, 'msg', 'Not found.'); end if;
  return json_build_object('ok', true);
end $$;

create or replace function public.mark_notifications_read() returns void
language sql security definer set search_path = public as $$
  update notifications set read_at = now()
  where user_id = auth.uid() and read_at is null and public.is_active() $$;

-- =====================================================================
-- 6) Public job page: ONE function, ONE job, only public fields. The jobs table stays closed to anon.
-- =====================================================================
create or replace function public.get_public_job(p_id uuid) returns json
language plpgsql stable security definer set search_path = public as $$
declare j jobs%rowtype;
begin
  select * into j from jobs where id = p_id and published;
  if not found then return json_build_object('ok', false); end if;
  return json_build_object('ok', true, 'title', j.title, 'company', j.company, 'dept', j.dept, 'city', j.city,
    'type', j.type, 'exp', j.exp, 'description', left(coalesce(j.description, ''), 2000),
    'skills', j.required_skills, 'open', j.open, 'posted', j.created_on);
end $$;

-- =====================================================================
-- 7) Grants for everything new (a new function stays private until it is listed here)
-- =====================================================================
revoke all on function public.my_cv() from public, anon;
revoke all on function public.get_cv_access(uuid) from public, anon;
revoke all on function public.search_engineers(text, text, text, text, int, int, int) from public, anon;
revoke all on function public.process_job_matches(int) from public, anon;
revoke all on function public.get_public_job(uuid) from public;
grant execute on function public.my_cv() to authenticated;
grant execute on function public.get_cv_access(uuid) to authenticated;
grant execute on function public.search_engineers(text, text, text, text, int, int, int) to authenticated;
grant execute on function public.process_job_matches(int) to authenticated;       -- admin only inside; cron runs as postgres
grant execute on function public.get_public_job(uuid) to anon, authenticated;
-- create or replace keeps the grants v8 gave to: review_job, review_featured, post_job, update_job, set_job_open,
-- raise_limit, view_cv, set_status, withdraw_application, mark_notifications_read.
-- Edge functions use the service role: give it explicit access so it never depends on PUBLIC.
grant execute on all functions in schema public to service_role;

-- drain the match queue every minute when pg_cron exists (the admin app also drains it right after approving a job)
do $$ begin
  create extension if not exists pg_cron;
  perform cron.schedule('nexora-match-queue', '* * * * *', 'select public.process_job_matches(500)');
exception when others then raise notice 'pg_cron not available; the app drains the queue itself.';
end $$;
