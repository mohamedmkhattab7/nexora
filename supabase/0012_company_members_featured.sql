-- NEXORA schema v12. Run AFTER schema_v11.sql. Idempotent.
-- Eight changes: "a company opened your CV" notice, monthly contact counter, weekly digest, paid 7-day featured listing
-- (charged once, counted from the wallet log), company members who can post jobs for their team, and seat limits.
-- Older schema files are NOT edited: every function below replaces its old version with create or replace.

-- =====================================================================
-- 1) Columns and settings
-- =====================================================================
alter table public.jobs add column if not exists featured_until date;
create index if not exists jobs_featured_until on public.jobs(featured_until) where featured_until is not null;

-- numbers live in app_settings, never in the app: credits one featured listing costs, and seats for a company with no office plan
insert into app_settings(key, value) values ('featured_credit_cost', '1'::jsonb) on conflict (key) do nothing;
insert into app_settings(key, value) values ('default_company_users', '1'::jsonb) on conflict (key) do nothing;

-- =====================================================================
-- 2) Company members (an engineer can post jobs for the team after the owner approves)
-- =====================================================================
create table if not exists public.company_members (
  company_id uuid not null references public.companies(id) on delete cascade,
  user_id uuid not null references public.profiles(id) on delete cascade,
  role text not null default 'poster' check (role in ('owner','recruiter','poster')),
  approved boolean not null default false,
  created_at timestamptz not null default now(),
  primary key (company_id, user_id)
);
create index if not exists company_members_user on public.company_members(user_id);
alter table public.company_members enable row level security;

-- the company of the caller's approved membership (security definer: the policy below must not read the table it protects)
create or replace function public.member_company_id() returns uuid
language sql stable security definer set search_path = public as $$
  select company_id from company_members where user_id = auth.uid() and approved order by created_at limit 1 $$;

create or replace function public.is_company_member() returns boolean
language sql stable security definer set search_path = public as $$
  select exists(select 1 from company_members m join profiles p on p.id = m.user_id
                where m.user_id = auth.uid() and m.approved and p.verified = 'Verified' and not coalesce(p.suspended, false)) $$;

drop policy if exists "members read" on company_members;
create policy "members read" on company_members for select to authenticated using (
  public.is_admin() or ((select public.is_active()) and (user_id = auth.uid() or company_id = public.member_company_id())));
drop policy if exists "members admin write" on company_members;
create policy "members admin write" on company_members for all to authenticated
  using (public.is_admin()) with check (public.is_admin());

-- every verified HR is the owner (and a seat) of their company
insert into company_members(company_id, user_id, role, approved)
  select company_id, id, 'owner', true from profiles where role = 'hr' and verified = 'Verified' and company_id is not null
  on conflict (company_id, user_id) do update set approved = true;

create or replace function public.sync_owner_member() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if new.role = 'hr' and new.verified = 'Verified' and new.company_id is not null then
    insert into company_members(company_id, user_id, role, approved) values (new.company_id, new.id, 'owner', true)
    on conflict (company_id, user_id) do update set approved = true;
  end if;
  return null;
end $$;
drop trigger if exists sync_owner_member on profiles;
create trigger sync_owner_member after update of verified, company_id on profiles
  for each row execute function public.sync_owner_member();

create or replace function public.my_membership() returns json
language plpgsql stable security definer set search_path = public as $$
declare m company_members%rowtype; cname text;
begin
  select * into m from company_members where user_id = auth.uid() order by approved desc, created_at limit 1;
  if not found then return json_build_object('status', 'none'); end if;
  select name into cname from companies where id = m.company_id;
  return json_build_object('status', case when m.approved then 'approved' else 'pending' end,
                           'company_id', m.company_id, 'company_name', cname, 'role', m.role);
end $$;

-- an engineer asks to post jobs for their team. The owner approves (and the seat limit is checked there).
create or replace function public.request_membership(p_company text) returns json
language plpgsql security definer set search_path = public as $$
declare me profiles%rowtype; nm text := btrim(coalesce(p_company, '')); cid uuid;
begin
  if not public.is_active() then return json_build_object('ok', false, 'msg', 'Your account is suspended.'); end if;
  select * into me from profiles where id = auth.uid();
  if me.role <> 'engineer' or me.verified <> 'Verified' then
    return json_build_object('ok', false, 'msg', 'Verify your account first.');
  end if;
  if char_length(nm) < 2 or char_length(nm) > 80 then
    return json_build_object('ok', false, 'msg', 'Write your company name (2 to 80 characters).');
  end if;
  if exists(select 1 from company_members where user_id = me.id) then
    return json_build_object('ok', false, 'msg', 'You already have a team request.');
  end if;
  insert into companies(name) values (nm) on conflict do nothing;
  select id into cid from companies where name_norm = lower(nm);
  insert into company_members(company_id, user_id, role, approved) values (cid, me.id, 'poster', false) on conflict do nothing;
  insert into notifications(user_id, text)
    select id, me.name || ' asked to post jobs for ' || nm || '.' from profiles where role = 'admin';
  return json_build_object('ok', true, 'msg', 'Request sent. The NEXORA team will review it.');
end $$;

-- approving takes a seat. The company row is locked first, so two approvals at the same moment cannot both take the last seat.
create or replace function public.approve_member(p_company uuid, p_user uuid, p_role text default 'poster') returns json
language plpgsql security definer set search_path = public as $$
declare used int; lim int; cname text; sub company_subscriptions%rowtype; pl plans%rowtype; m company_members%rowtype;
begin
  if not public.is_admin() then return json_build_object('ok', false, 'msg', 'Forbidden.'); end if;
  if p_role not in ('owner','recruiter','poster') then return json_build_object('ok', false, 'msg', 'Unknown role.'); end if;
  perform 1 from companies where id = p_company for update;
  if not found then return json_build_object('ok', false, 'msg', 'Company not found.'); end if;
  select * into m from company_members where company_id = p_company and user_id = p_user;
  if not found then return json_build_object('ok', false, 'msg', 'No such request.'); end if;
  if m.approved then return json_build_object('ok', true, 'msg', 'Already approved.'); end if;
  select * into sub from company_subscriptions where company_id = p_company and status = 'active'
    and ends_on >= current_date order by starts_on desc limit 1;
  if found then select * into pl from plans where code = sub.plan_code; end if;
  lim := coalesce((pl.limits->>'users')::int, nullif(public.setting('default_company_users'), '')::int, 1);
  select count(*) into used from company_members where company_id = p_company and approved;
  if used >= lim then return json_build_object('ok', false, 'msg', 'Your plan covers ' || lim || ' users.'); end if;
  update company_members set approved = true, role = p_role where company_id = p_company and user_id = p_user;
  select name into cname from companies where id = p_company;
  insert into notifications(user_id, text) values (p_user,
    'You can now post jobs for ' || cname || '. Open Profile > Post a job for my team.');
  return json_build_object('ok', true, 'msg', 'Member approved.');
end $$;

create or replace function public.remove_member(p_company uuid, p_user uuid) returns json
language plpgsql security definer set search_path = public as $$
begin
  if not public.is_admin() then return json_build_object('ok', false, 'msg', 'Forbidden.'); end if;
  delete from company_members where company_id = p_company and user_id = p_user;
  return json_build_object('ok', true, 'msg', 'Removed.');
end $$;

-- admin list: pending first, with the company's seats so the Approve button can show "full"
create or replace function public.admin_members() returns json
language plpgsql stable security definer set search_path = public as $$
begin
  if not public.is_admin() then return '[]'::json; end if;
  return coalesce((select json_agg(x order by x.approved, x.created_at desc) from (
    select m.company_id, m.user_id, m.role, m.approved, m.created_at, c.name as company_name, p.name as user_name, p.title,
      (select count(*) from company_members z where z.company_id = m.company_id and z.approved) as used,
      coalesce((select (pl.limits->>'users')::int from company_subscriptions cs join plans pl on pl.code = cs.plan_code
                where cs.company_id = m.company_id and cs.status = 'active' and cs.ends_on >= current_date
                order by cs.starts_on desc limit 1),
               nullif(public.setting('default_company_users'), '')::int, 1) as lim
    from company_members m join companies c on c.id = m.company_id join profiles p on p.id = m.user_id) x), '[]'::json);
end $$;

-- =====================================================================
-- 3) post_job: membership instead of role, and the paid 7-day featured listing
--    Seats are NOT checked here (a company with 3 of 3 seats must still be able to post).
-- =====================================================================
create or replace function public.post_job(p_job jsonb) returns json
language plpgsql security definer set search_path = public as $$
declare me profiles%rowtype; sub subscriptions%rowtype; used int; jid uuid; free boolean;
        cid uuid; cname text; feat boolean := false; fee int := 0; allow int := 0; fused int; need int; credits int;
        osub company_subscriptions%rowtype; pl plans%rowtype;
        msg text := 'Job submitted. It will be published after review.';
begin
  select * into me from profiles where id = auth.uid();
  if me.suspended then return json_build_object('ok', false, 'msg', 'Your account is suspended.'); end if;
  if me.role not in ('hr', 'engineer') then
    return json_build_object('ok', false, 'msg', 'Only company members can post jobs.');
  end if;
  if me.verified <> 'Verified' then
    return json_build_object('ok', false, 'msg', case when me.role = 'hr'
      then 'Your HR account must be verified before posting jobs.' else 'Verify your account before posting jobs.' end);
  end if;
  cid := public.member_company_id();
  if cid is null then
    return json_build_object('ok', false, 'msg', case when me.role = 'hr'
      then 'Your company is not set up.' else 'Ask to join your company team first. The NEXORA team must approve it.' end);
  end if;
  select name into cname from companies where id = cid;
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

  -- one writer at a time per company: the free job and the credits cannot be spent twice
  perform 1 from companies where id = cid for update;
  free := not exists(select 1 from jobs where company_id = cid and is_free and created_on >= date_trunc('month', current_date)::date);
  credits := public.company_credits(cid);

  -- featured: charged ONCE, now. The monthly count comes from the wallet log (reason 'featured'), not from featured_until
  -- (a cron clears that after 7 days, which would reset the count and give free featured jobs).
  feat := (p_job->>'featured') = 'true' and public.setting('featured_enabled') = 'true';
  if feat then
    select * into osub from company_subscriptions where company_id = cid and status = 'active'
      and ends_on >= current_date order by starts_on desc limit 1;
    if found then
      select * into pl from plans where code = osub.plan_code;
      allow := coalesce((pl.limits->>'featured')::int, 0);
    end if;
    select count(*) into fused from wallet_transactions
      where company_id = cid and reason = 'featured' and created_at >= date_trunc('month', now());
    fee := case when fused < allow then 0 else coalesce(nullif(public.setting('featured_credit_cost'), '')::int, 1) end;
  end if;
  need := (case when free then 0 else 1 end) + fee;
  if need > credits then
    return json_build_object('ok', false, 'msg', case when free or credits >= 1 and fee > 0
      then 'Not enough credits for a featured listing.' else 'No job credits.' end);
  end if;

  insert into jobs(hr_id, company_id, title, company, dept, specialization, city, exp, type, limit_count,
                   description, requirements, required_skills, expires_on, is_free, featured, featured_until)
  values (me.id, cid, trim(p_job->>'title'), cname, p_job->>'dept',
          coalesce(p_job->>'specialization', ''), p_job->>'city',
          coalesce(nullif(p_job->>'exp', ''), '0')::int, p_job->>'type', nullif(p_job->>'limit', '')::int,
          trim(p_job->>'desc'), coalesce(p_job->>'reqs', ''),
          coalesce(array(select jsonb_array_elements_text(coalesce(p_job->'skills', '[]'::jsonb))), '{}'::text[]),
          current_date + 30, free, feat, case when feat then current_date + 7 end)
  returning id into jid;
  if not free then
    insert into wallet_transactions(company_id, delta, reason, ref) values (cid, -1, 'job_post', jid::text);
  end if;
  if feat then
    insert into wallet_transactions(company_id, delta, reason, ref) values (cid, -fee, 'featured', jid::text);
    msg := 'Job submitted for review. It will be featured for 7 days.';
  end if;
  return json_build_object('ok', true, 'msg', msg, 'id', jid, 'free', free, 'featured', feat, 'fee', fee);
end $$;

-- =====================================================================
-- 4) Featured: admin approval keeps the 7 days, admin can remove it (no automatic refund), expiry cron
-- =====================================================================
create or replace function public.review_featured(p_id uuid, p_ok boolean) returns json
language plpgsql security definer set search_path = public as $$
declare f featured_requests%rowtype; n int := 0;
begin
  if not public.is_admin() then return json_build_object('ok', false, 'msg', 'Forbidden.'); end if;
  select * into f from featured_requests where id = p_id;
  if not found then return json_build_object('ok', false, 'msg', 'Not found.'); end if;
  update featured_requests set status = case when p_ok then 'approved' else 'rejected' end where id = p_id;
  if p_ok then
    update jobs set featured = true, featured_until = current_date + 7 where id = f.job_id;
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

create or replace function public.admin_unfeature(p_job uuid) returns json
language plpgsql security definer set search_path = public as $$
declare j jobs%rowtype;
begin
  if not public.is_admin() then return json_build_object('ok', false, 'msg', 'Forbidden.'); end if;
  select * into j from jobs where id = p_job;
  if not found then return json_build_object('ok', false, 'msg', 'Not found.'); end if;
  update jobs set featured = false, featured_until = null where id = p_job;
  insert into notifications(user_id, text) values (j.hr_id, 'The featured listing of "' || j.title || '" was removed by the NEXORA team.');
  return json_build_object('ok', true, 'msg', 'Featured removed. Any refund is a manual decision.');
end $$;

create or replace function public.expire_featured() returns int
language plpgsql security definer set search_path = public as $$
declare n int;
begin
  update jobs set featured = false, featured_until = null where featured_until is not null and featured_until < current_date;
  get diagnostics n = row_count;
  return n;
end $$;

-- =====================================================================
-- 5) Match queue: featured jobs push, ordinary matches stay in the app list (silent)
-- =====================================================================
create or replace function public.process_job_matches(p_batch int default 500) returns int
language plpgsql security definer set search_path = public as $$
declare n int;
begin
  if auth.uid() is not null and not public.is_admin() then raise exception 'forbidden'; end if;
  with b as (
    delete from job_match_queue where ctid in (select ctid from job_match_queue limit least(greatest(coalesce(p_batch, 500), 1), 1000))
    returning job_id, user_id, kind)
  insert into notifications(user_id, text, silent)
    select b.user_id,
      case b.kind when 'featured' then 'Featured job: ' || j.title
                  when 'job_updated' then 'A job now matches your skills: ' || j.title
                  else 'New job: ' || j.title end,
      b.kind <> 'featured'
    from b join jobs j on j.id = b.job_id
    where exists(select 1 from profiles p where p.id = b.user_id and not coalesce(p.suspended, false));
  select count(*) into n from job_match_queue;
  return n;
end $$;

create or replace function public.review_job(p_job uuid, p_ok boolean, p_reason text default null) returns json
language plpgsql security definer set search_path = public as $$
declare j jobs%rowtype; n int; qk text;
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
  -- paid featured jobs are announced with a push; ordinary matches stay in the app list
  qk := case when j.featured and coalesce(j.featured_until, current_date) >= current_date then 'featured' else 'job' end;
  update jobs set published = true where id = p_job;
  insert into notifications(user_id, text) values (j.hr_id, j.title || ' is now published.');
  insert into job_match_queue(job_id, user_id, kind)
    select distinct j.id, p.id, qk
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

-- =====================================================================
-- 6) view_cv: members can open applicants, and the engineer hears about it (once per company and application)
-- =====================================================================
create or replace function public.view_cv(p_app uuid) returns json
language plpgsql security definer set search_path = public as $$
declare a applications%rowtype; j jobs%rowtype; n int;
begin
  if auth.uid() is not null and not public.is_admin() and not public.is_active() then
    return json_build_object('ok', false, 'msg', 'Your account is suspended.');
  end if;
  select * into a from applications where id = p_app;
  if not found then return json_build_object('ok', false, 'msg', 'Not found.'); end if;
  select * into j from jobs where id = a.job_id;
  if not public.is_admin() and not (j.hr_id = auth.uid() or j.company_id = public.my_company_id()
                                    or j.company_id = public.member_company_id()) then
    return json_build_object('ok', false, 'msg', 'Forbidden.');
  end if;
  if not public.is_admin() and not public.is_verified_hr() and not public.is_company_member() then
    return json_build_object('ok', false, 'msg', 'Your company must be verified to view CVs.');
  end if;
  insert into cv_views(hr_id, application_id) values (auth.uid(), p_app) on conflict do nothing;
  get diagnostics n = row_count;
  if n > 0 and not public.is_admin() then
    insert into notifications(user_id, text) values (a.user_id, coalesce(nullif(j.company, ''), 'شركة') || ' فتحت سيرتك الذاتية.');
  end if;
  if a.status in ('Submitted', 'Received') then
    update applications set status = 'Viewed' where id = p_app;
  end if;
  return json_build_object('ok', true);
end $$;

-- =====================================================================
-- 7) my_company: monthly contact counter, seats, featured usage, team list. Works for HR and approved members.
-- =====================================================================
create or replace function public.my_company() returns json
language plpgsql stable security definer set search_path = public as $$
declare cid uuid := coalesce(public.my_company_id(), public.member_company_id());
        c companies%rowtype; sub company_subscriptions%rowtype; pl plans%rowtype;
begin
  if cid is null or not public.is_active() then return json_build_object('ok', false); end if;
  select * into c from companies where id = cid;
  select * into sub from company_subscriptions where company_id = cid and status = 'active'
    and ends_on >= current_date order by starts_on desc limit 1;
  if found then select * into pl from plans where code = sub.plan_code; end if;
  return json_build_object('ok', true, 'id', c.id, 'name', c.name, 'verified', c.verified,
    'plan', case when sub.id is null then null
                 else json_build_object('code', pl.code, 'name', pl.name_ar, 'ends_on', sub.ends_on, 'limits', pl.limits) end,
    'credits', public.company_credits(cid),
    'requests_today', (select count(*) from contact_requests where company_id = cid and created_at >= date_trunc('day', now())),
    'requests_pending', (select count(*) from contact_requests where company_id = cid and status = 'pending'),
    'free_job_used_this_month', exists(select 1 from jobs where company_id = cid and is_free
                                       and created_on >= date_trunc('month', current_date)::date),
    'contacts_used', (select count(*) from contact_requests where company_id = cid and status = 'accepted'
                      and created_at >= date_trunc('month', now())),
    'contacts_limit', (pl.limits->>'contacts')::int,
    'featured_used', (select count(*) from wallet_transactions where company_id = cid and reason = 'featured'
                      and created_at >= date_trunc('month', now())),
    'featured_limit', (pl.limits->>'featured')::int,
    'members_used', (select count(*) from company_members where company_id = cid and approved),
    'members_limit', coalesce((pl.limits->>'users')::int, nullif(public.setting('default_company_users'), '')::int, 1),
    'members', coalesce((select json_agg(json_build_object('user_id', m.user_id, 'name', p.name, 'role', m.role, 'approved', m.approved)
                                         order by m.created_at)
                         from company_members m join profiles p on p.id = m.user_id where m.company_id = cid), '[]'::json));
end $$;

-- =====================================================================
-- 8) Weekly digest for verified engineers (cron: Sunday 09:00)
-- =====================================================================
create or replace function public.weekly_engineer_digest() returns int
language plpgsql security definer set search_path = public as $$
declare n int;
begin
  insert into notifications(user_id, text)
    select p.id,
      'Your week on NEXORA: ' ||
      concat_ws(' · ',
        case when pv.v > 0 then pv.v || ' profile view' || case when pv.v = 1 then '' else 's' end end,
        case when jm.m > 0 then jm.m || ' new job' || case when jm.m = 1 then '' else 's' end || ' matching your skills' end)
    from profiles p
    cross join lateral (select count(*) v from profile_views x
                        where x.profile_id = p.id and x.created_at >= now() - interval '7 days') pv
    cross join lateral (select count(*) m from jobs j
                        where j.published and j.open and (j.expires_on is null or j.expires_on >= current_date)
                          and j.created_on >= current_date - 7 and p.skills && j.required_skills) jm
    where p.role = 'engineer' and p.verified = 'Verified' and not coalesce(p.suspended, false)
      and (pv.v > 0 or jm.m > 0);
  get diagnostics n = row_count;
  return n;
end $$;

-- =====================================================================
-- 9) Grants (a new function stays private until it is listed here)
-- =====================================================================
revoke all on function public.member_company_id(), public.is_company_member(), public.my_membership(),
  public.request_membership(text), public.approve_member(uuid, uuid, text), public.remove_member(uuid, uuid),
  public.admin_members(), public.admin_unfeature(uuid), public.expire_featured(), public.weekly_engineer_digest()
  from public, anon;
grant execute on function public.member_company_id(), public.is_company_member(), public.my_membership(),
  public.request_membership(text), public.approve_member(uuid, uuid, text), public.remove_member(uuid, uuid),
  public.admin_members(), public.admin_unfeature(uuid) to authenticated;
-- cron only: expire_featured() and weekly_engineer_digest() are not granted to app users
revoke execute on function public.expire_featured(), public.weekly_engineer_digest() from authenticated;
grant execute on all functions in schema public to service_role;

do $$ begin
  create extension if not exists pg_cron;
  perform cron.schedule('nexora-expire-featured', '5 * * * *', 'select public.expire_featured()');
  perform cron.schedule('nexora-weekly-digest', '0 9 * * 0', 'select public.weekly_engineer_digest()');
exception when others then raise notice 'pg_cron not available: schedule expire_featured() hourly and weekly_engineer_digest() on Sundays yourself.';
end $$;
