-- NEXORA schema v5. Run AFTER schema.sql, v2, v3, v4.

-- ===== 1) SECURITY: HR can no longer change jobs directly =====
-- Before: the "jobs update" policy let an HR set featured=true or change the applicant limit
-- from the browser console, bypassing payment and packages. All job changes now go through RPCs.
-- the column must exist before the policy below uses it (a fresh database stopped here before)
alter table jobs add column if not exists published boolean not null default true;
drop policy if exists "jobs update" on jobs;
drop policy if exists "jobs read" on jobs;
create policy "jobs read" on jobs for select to authenticated
  using (published or hr_id = auth.uid() or public.is_admin());
drop policy if exists "jobs admin update" on jobs;
create policy "jobs admin update" on jobs for update to authenticated
  using (public.is_admin()) with check (public.is_admin());

-- reports: one report per reporter per target (stops spam)
create unique index if not exists reports_once on reports (
  reporter_id,
  coalesce(target_user_id, '00000000-0000-0000-0000-000000000000'),
  coalesce(job_id, '00000000-0000-0000-0000-000000000000'));

-- ===== 2) job review queue + skills + CV snapshot =====
alter table jobs add column if not exists required_skills text[] not null default '{}';
alter table jobs add column if not exists published boolean not null default true;   -- existing jobs stay visible
alter table jobs alter column published set default false;                            -- new jobs wait for review
alter table applications add column if not exists cv_path text;                      -- CV snapshot at apply time

-- ===== 3) saved searches (alerts when a matching job is approved) =====
create table if not exists public.saved_searches (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references public.profiles(id) on delete cascade,
  dept text, city text, keyword text,
  created_at timestamptz default now()
);
alter table saved_searches enable row level security;
drop policy if exists "searches own" on saved_searches;
create policy "searches own" on saved_searches for all to authenticated
  using (user_id = auth.uid()) with check (user_id = auth.uid());

-- ===== RPCs =====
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

-- admin approves or rejects a submitted job. On approval: publish, notify HR,
-- and notify engineers whose SKILLS match (or, if the job lists no skills, same department),
-- plus anyone with a saved search that matches.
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

-- lock the API surface again (new functions were created above)
revoke all on all functions in schema public from public, anon;
grant execute on all functions in schema public to authenticated;
