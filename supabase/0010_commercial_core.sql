-- NEXORA schema v10 (part 1 of the commercial core). Run AFTER schema_v9.sql. Idempotent.
-- Companies as entities, plans and credits, contact requests, job expiry/archive, and the policies that protect them.

-- =====================================================================
-- 1) Companies
-- =====================================================================
create table if not exists public.companies (
  id uuid primary key default gen_random_uuid(),
  name text not null,
  name_norm text generated always as (lower(btrim(name))) stored,
  linkedin text,
  logo_path text,
  verified boolean not null default false,
  created_at timestamptz not null default now()
);
create unique index if not exists companies_name_norm_uidx on public.companies(name_norm);
alter table public.companies enable row level security;

alter table public.profiles add column if not exists company_id uuid references public.companies(id) on delete set null;
alter table public.jobs     add column if not exists company_id uuid references public.companies(id) on delete set null;
create index if not exists profiles_company on public.profiles(company_id);
create index if not exists jobs_company_idx on public.jobs(company_id);

-- one-time backfill of existing HR accounts and their jobs
insert into public.companies(name)
  select distinct btrim(company) from public.profiles
  where role = 'hr' and coalesce(btrim(company), '') <> ''
  on conflict do nothing;
update public.profiles p set company_id = c.id
  from public.companies c
  where p.role = 'hr' and p.company_id is null and c.name_norm = lower(btrim(p.company));
update public.jobs j set company_id = p.company_id
  from public.profiles p
  where j.company_id is null and j.hr_id = p.id;
update public.companies c set verified = true
  where exists(select 1 from public.profiles p where p.company_id = c.id and p.verified = 'Verified');

-- when an HR account is verified, its company is created (or linked by name) and marked verified
create or replace function public.link_hr_company() returns trigger
language plpgsql security definer set search_path = public as $$
declare cid uuid;
begin
  if new.role = 'hr' and new.verified = 'Verified' then
    if new.company_id is null and coalesce(btrim(new.company), '') <> '' then
      insert into companies(name) values (btrim(new.company)) on conflict do nothing;
      select id into cid from companies where name_norm = lower(btrim(new.company));
      new.company_id := cid;
    end if;
    if new.company_id is not null then
      update companies set verified = true where id = new.company_id and not verified;
    end if;
  end if;
  return new;
end $$;
drop trigger if exists link_hr_company on profiles;
create trigger link_hr_company before update of verified, company on profiles
  for each row execute function public.link_hr_company();

-- only admins can change a company's verified flag (members can edit the rest)
create or replace function public.protect_company() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if not public.is_admin() then new.verified := old.verified; end if;
  return new;
end $$;
drop trigger if exists protect_company on companies;
create trigger protect_company before update on companies
  for each row execute function public.protect_company();

-- =====================================================================
-- 2) Plans (every price and limit lives here; the app reads them)
-- =====================================================================
create table if not exists public.plans (
  code text primary key,
  kind text not null check (kind in ('job_pack','office_monthly','office_annual')),
  name_ar text not null,
  price numeric(10,2) not null,
  currency text not null default 'EGP',
  jobs int,                 -- null = unlimited
  validity_days int,        -- for job packs
  limits jsonb not null default '{}'::jsonb,
  active boolean not null default true,
  sort int not null default 0
);
alter table public.plans enable row level security;

insert into public.plans(code,kind,name_ar,price,jobs,validity_days,limits,sort) values
 ('job_1' ,'job_pack','وظيفة واحدة',300 ,1 ,null,'{}'::jsonb,1),
 ('job_5' ,'job_pack','5 وظايف'    ,1200,5 ,90  ,'{}'::jsonb,2),
 ('job_15','job_pack','15 وظيفة'   ,3000,15,180 ,'{}'::jsonb,3),
 ('office_m','office_monthly','اشتراك المكتب شهري',3900 ,null,null,
   '{"contacts":50,"featured":5,"users":3,"stats":true,"export":true,"daily_requests":20}'::jsonb,4),
 ('office_y','office_annual' ,'اشتراك المكتب سنوي',39000,null,null,
   '{"contacts":50,"featured":5,"users":3,"stats":true,"export":true,"daily_requests":20}'::jsonb,5)
on conflict (code) do nothing;

-- =====================================================================
-- 3) Credits (wallet) and office subscriptions
-- =====================================================================
create table if not exists public.wallet_transactions (
  id bigserial primary key,
  company_id uuid not null references public.companies(id) on delete cascade,
  delta int not null,
  reason text not null,     -- job_post | pack_purchase | refund | monthly_reset | contact_reserve
  ref text,                 -- job id, subscription id, request id, or plan code
  created_at timestamptz not null default now()
);
create index if not exists wallet_company_time on public.wallet_transactions(company_id, created_at desc);
alter table public.wallet_transactions enable row level security;

create or replace function public.company_credits(p_company uuid) returns int
language sql stable security definer set search_path = public as $$
  select coalesce(sum(delta), 0)::int from wallet_transactions where company_id = p_company $$;

create table if not exists public.company_subscriptions (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  plan_code text not null references public.plans(code),
  starts_on date not null default current_date,
  ends_on date not null,
  status text not null default 'active' check (status in ('active','cancelled')),
  created_at timestamptz not null default now()
);
create index if not exists company_subs_company on public.company_subscriptions(company_id, status, ends_on);
alter table public.company_subscriptions enable row level security;

-- =====================================================================
-- 4) Contact requests: the product. Company asks, engineer answers, details appear only after "accepted".
-- =====================================================================
create table if not exists public.contact_requests (
  id uuid primary key default gen_random_uuid(),
  company_id uuid not null references public.companies(id) on delete cascade,
  hr_id uuid not null references public.profiles(id) on delete cascade,
  engineer_id uuid not null references public.profiles(id) on delete cascade,
  job_id uuid references public.jobs(id) on delete set null,
  message text check (char_length(coalesce(message, '')) <= 200),
  status text not null default 'pending'
    check (status in ('pending','accepted','declined','expired','withdrawn')),
  created_at timestamptz not null default now(),
  expires_at timestamptz not null default now() + interval '7 days',
  decided_at timestamptz
);
create unique index if not exists one_pending_request
  on public.contact_requests(company_id, engineer_id) where status = 'pending';
create index if not exists cr_engineer on public.contact_requests(engineer_id, created_at desc);
create index if not exists cr_company on public.contact_requests(company_id, created_at desc);
alter table public.contact_requests enable row level security;

-- =====================================================================
-- 5) Jobs: 30-day expiry, archive, and the free job per company per month
-- =====================================================================
alter table public.jobs add column if not exists expires_on date;
alter table public.jobs add column if not exists archived_at timestamptz;
alter table public.jobs add column if not exists is_free boolean not null default false;
update public.jobs set expires_on = created_on + 30 where expires_on is null;
create index if not exists jobs_expiry on public.jobs(expires_on);

-- =====================================================================
-- 6) Helpers used by the policies
-- =====================================================================
create or replace function public.my_company_id() returns uuid
language sql stable security definer set search_path = public as $$
  select company_id from profiles where id = auth.uid() $$;

-- =====================================================================
-- 7) Policies
-- =====================================================================
drop policy if exists "companies read" on companies;
create policy "companies read" on companies for select to authenticated using ((select public.is_active()));
drop policy if exists "companies update" on companies;
create policy "companies update" on companies for update to authenticated
  using (public.is_admin() or id = public.my_company_id())
  with check (public.is_admin() or id = public.my_company_id());
drop policy if exists "companies admin insert" on companies;
create policy "companies admin insert" on companies for insert to authenticated with check (public.is_admin());
drop policy if exists "companies admin delete" on companies;
create policy "companies admin delete" on companies for delete to authenticated using (public.is_admin());

drop policy if exists "plans read" on plans;
create policy "plans read" on plans for select to authenticated using (active or public.is_admin());
drop policy if exists "plans admin write" on plans;
create policy "plans admin write" on plans for all to authenticated
  using (public.is_admin()) with check (public.is_admin());

drop policy if exists "wallet read" on wallet_transactions;
create policy "wallet read" on wallet_transactions for select to authenticated
  using (public.is_admin() or (company_id = public.my_company_id() and (select public.is_active())));

drop policy if exists "company subs read" on company_subscriptions;
create policy "company subs read" on company_subscriptions for select to authenticated
  using (public.is_admin() or company_id = public.my_company_id());
drop policy if exists "company subs admin write" on company_subscriptions;
create policy "company subs admin write" on company_subscriptions for all to authenticated
  using (public.is_admin()) with check (public.is_admin());

drop policy if exists "contact requests read" on contact_requests;
create policy "contact requests read" on contact_requests for select to authenticated using (
  public.is_admin() or ((select public.is_active()) and (engineer_id = auth.uid() or company_id = public.my_company_id())));

drop policy if exists "jobs read" on jobs;
create policy "jobs read" on jobs for select to authenticated using (
  public.is_admin() or ((select public.is_active()) and (
    (published and (expires_on is null or expires_on >= current_date))
    or hr_id = auth.uid()
    or company_id = public.my_company_id())));

drop policy if exists "apps read" on applications;
create policy "apps read" on applications for select to authenticated using (
  public.is_admin() or ((select public.is_active()) and (user_id = auth.uid()
    or exists(select 1 from jobs j where j.id = job_id and (j.hr_id = auth.uid() or j.company_id = public.my_company_id())))));

-- contact details: the owner, or a verified company whose request was accepted (no more "share" shortcut)
drop policy if exists "contacts read" on contacts;
create policy "contacts read" on contacts for select to authenticated using (
  public.is_admin() or ((select public.is_active()) and (user_id = auth.uid()
    or (public.is_verified_hr() and exists(select 1 from contact_requests r
          where r.engineer_id = contacts.user_id and r.company_id = public.my_company_id() and r.status = 'accepted')))));

-- CVs in storage: the applicant's own folder, a company that received the application, or an accepted contact request
drop policy if exists "cvs read" on storage.objects;
create policy "cvs read" on storage.objects for select to authenticated using (
  bucket_id = 'cvs' and (public.is_admin() or ((select public.is_active()) and (
    (storage.foldername(name))[1] = auth.uid()::text
    or exists(select 1 from applications a join jobs j on j.id = a.job_id
              where a.user_id::text = (storage.foldername(name))[1]
                and (j.hr_id = auth.uid() or j.company_id = public.my_company_id()))
    or (public.is_verified_hr() and exists(select 1 from contact_requests r
              where r.status = 'accepted' and r.engineer_id::text = (storage.foldername(name))[1]
                and r.company_id = public.my_company_id()))))));

-- profile columns: company_id added
revoke select on public.profiles from authenticated, anon;
grant select (id, role, name, company, company_id, linkedin, dept, title, city, exp, skills, skill_levels, summary,
  has_cv, cv_public, verified, specialization, suspended, current_company, avatar_path,
  push_enabled, university, grad_year, created_at) on public.profiles to authenticated;

-- =====================================================================
-- 8) Functions
-- =====================================================================

-- 8.1 post_job: company required; first job of the month is free; otherwise one credit is spent
create or replace function public.post_job(p_job jsonb) returns json
language plpgsql security definer set search_path = public as $$
declare me profiles%rowtype; sub subscriptions%rowtype; used int; jid uuid; free boolean;
        msg text := 'Job submitted. It will be published after review.';
begin
  select * into me from profiles where id = auth.uid();
  if me.suspended then return json_build_object('ok', false, 'msg', 'Your account is suspended.'); end if;
  if me.role <> 'hr' or me.verified <> 'Verified' then
    return json_build_object('ok', false, 'msg', 'Your HR account must be verified before posting jobs.');
  end if;
  if me.company_id is null then return json_build_object('ok', false, 'msg', 'Your company is not set up.'); end if;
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
  -- lock the company row so two posts at the same moment cannot both take the free job
  perform 1 from companies where id = me.company_id for update;
  if not exists(select 1 from jobs where company_id = me.company_id and is_free
                and created_on >= date_trunc('month', current_date)::date) then
    free := true;
  else
    free := false;
    if public.company_credits(me.company_id) <= 0 then
      return json_build_object('ok', false, 'msg', 'No job credits.');
    end if;
  end if;
  insert into jobs(hr_id, company_id, title, company, dept, specialization, city, exp, type, limit_count,
                   description, requirements, required_skills, expires_on, is_free)
  values (me.id, me.company_id, trim(p_job->>'title'), me.company, p_job->>'dept',
          coalesce(p_job->>'specialization', ''), p_job->>'city',
          coalesce(nullif(p_job->>'exp', ''), '0')::int, p_job->>'type', nullif(p_job->>'limit', '')::int,
          trim(p_job->>'desc'), coalesce(p_job->>'reqs', ''),
          coalesce(array(select jsonb_array_elements_text(coalesce(p_job->'skills', '[]'::jsonb))), '{}'::text[]),
          current_date + 30, free)
  returning id into jid;
  if not free then
    insert into wallet_transactions(company_id, delta, reason, ref) values (me.company_id, -1, 'job_post', jid::text);
  end if;
  if (p_job->>'featured') = 'true' and public.setting('featured_enabled') = 'true' then
    insert into featured_requests(job_id, hr_id) values (jid, me.id);
    msg := 'Job submitted for review. Featured request sent for admin approval.';
  end if;
  return json_build_object('ok', true, 'msg', msg, 'id', jid, 'free', free);
end $$;

-- 8.2 view_cv: applications to the company's jobs are unlimited (path A). Directory CVs go through get_cv_access (path B).
create or replace function public.view_cv(p_app uuid) returns json
language plpgsql security definer set search_path = public as $$
declare a applications%rowtype; j jobs%rowtype;
begin
  if auth.uid() is not null and not public.is_admin() and not public.is_active() then
    return json_build_object('ok', false, 'msg', 'Your account is suspended.');
  end if;
  select * into a from applications where id = p_app;
  if not found then return json_build_object('ok', false, 'msg', 'Not found.'); end if;
  select * into j from jobs where id = a.job_id;
  if not public.is_admin() and not (j.hr_id = auth.uid() or j.company_id = public.my_company_id()) then
    return json_build_object('ok', false, 'msg', 'Forbidden.');
  end if;
  if not public.is_admin() and not public.is_verified_hr() then
    return json_build_object('ok', false, 'msg', 'Your company must be verified to view CVs.');
  end if;
  insert into cv_views(hr_id, application_id) values (auth.uid(), p_app) on conflict do nothing;
  if a.status in ('Submitted', 'Received') then
    update applications set status = 'Viewed' where id = p_app;
  end if;
  return json_build_object('ok', true);
end $$;

-- 8.3 get_cv_access: the only way to open a CV from the directory. Needs an accepted contact request (or the owner/admin).
create or replace function public.get_cv_access(p_user uuid) returns json
language plpgsql stable security definer set search_path = public as $$
declare p profiles%rowtype; cid uuid := public.my_company_id();
begin
  if not (public.is_admin() or public.is_active()) then return json_build_object('ok', false); end if;
  select * into p from profiles where id = p_user;
  if not found or p.cv_path is null then return json_build_object('ok', false); end if;
  if p.id = auth.uid() or public.is_admin() then
    return json_build_object('ok', true, 'path', p.cv_path, 'name', p.cv_name);
  end if;
  if public.is_verified_hr() and (
       exists(select 1 from applications a join jobs j on j.id = a.job_id
              where a.user_id = p.id and (j.hr_id = auth.uid() or j.company_id = cid))
    or exists(select 1 from contact_requests r
              where r.engineer_id = p.id and r.company_id = cid and r.status = 'accepted')) then
    return json_build_object('ok', true, 'path', p.cv_path, 'name', p.cv_name);
  end if;
  return json_build_object('ok', false);
end $$;

-- 8.4 request_contact: the company asks; one credit is reserved until the engineer answers
create or replace function public.request_contact(p_engineer uuid, p_job uuid default null, p_msg text default null) returns json
language plpgsql security definer set search_path = public as $$
declare me profiles%rowtype; eng profiles%rowtype; sub company_subscriptions%rowtype; plan plans%rowtype;
        daily int; rid uuid;
begin
  if not public.is_active() then return json_build_object('ok', false, 'msg', 'Your account is suspended.'); end if;
  select * into me from profiles where id = auth.uid();
  if me.role <> 'hr' or me.verified <> 'Verified' or me.company_id is null then
    return json_build_object('ok', false, 'msg', 'Your company must be verified first.');
  end if;
  select * into eng from profiles where id = p_engineer;
  if not found or eng.role <> 'engineer' or eng.verified <> 'Verified' or coalesce(eng.suspended, false) then
    return json_build_object('ok', false, 'msg', 'This engineer is not available.');
  end if;
  if p_job is not null and not exists(select 1 from jobs where id = p_job and company_id = me.company_id) then
    return json_build_object('ok', false, 'msg', 'Job not found.');
  end if;
  if length(coalesce(p_msg, '')) > 200 then return json_build_object('ok', false, 'msg', 'Message is too long.'); end if;

  perform 1 from companies where id = me.company_id for update;
  select * into sub from company_subscriptions where company_id = me.company_id and status = 'active'
    and ends_on >= current_date order by starts_on desc limit 1;
  if not found then
    return json_build_object('ok', false, 'msg', 'Your company needs an office subscription to request contacts.');
  end if;
  select * into plan from plans where code = sub.plan_code;
  daily := coalesce((plan.limits->>'daily_requests')::int, 0);
  if (select count(*) from contact_requests where company_id = me.company_id and created_at >= date_trunc('day', now())) >= daily then
    return json_build_object('ok', false, 'msg', 'Daily request limit reached.');
  end if;
  if exists(select 1 from contact_requests where company_id = me.company_id and engineer_id = p_engineer and status = 'pending') then
    return json_build_object('ok', false, 'msg', 'You already have a pending request to this engineer.');
  end if;
  if (select count(*) from contact_requests where engineer_id = p_engineer and status = 'pending'
      and created_at >= now() - interval '7 days') >= 3 then
    return json_build_object('ok', false, 'msg', 'This engineer already has 3 pending requests this week.');
  end if;
  if public.company_credits(me.company_id) < 1 then
    return json_build_object('ok', false, 'msg', 'No contact credits left this month.');
  end if;

  insert into contact_requests(company_id, hr_id, engineer_id, job_id, message)
  values (me.company_id, me.id, p_engineer, p_job, nullif(trim(coalesce(p_msg, '')), ''))
  returning id into rid;
  insert into wallet_transactions(company_id, delta, reason, ref) values (me.company_id, -1, 'contact_reserve', rid::text);
  insert into notifications(user_id, text) values (p_engineer,
    (select name from companies where id = me.company_id) || ' wants to contact you. Open Requests to answer.');
  return json_build_object('ok', true, 'id', rid, 'msg', 'Request sent.');
end $$;

-- 8.5 respond_contact: accept = details shown; decline or expiry = the reserved credit comes back
create or replace function public.respond_contact(p_id uuid, p_accept boolean) returns json
language plpgsql security definer set search_path = public as $$
declare r contact_requests%rowtype;
begin
  if not public.is_active() then return json_build_object('ok', false, 'msg', 'Your account is suspended.'); end if;
  select * into r from contact_requests where id = p_id;
  if not found or r.engineer_id <> auth.uid() then return json_build_object('ok', false, 'msg', 'Forbidden.'); end if;
  if r.status <> 'pending' then return json_build_object('ok', false, 'msg', 'This request was already answered.'); end if;
  if r.expires_at < now() then
    update contact_requests set status = 'expired', decided_at = now() where id = p_id;
    insert into wallet_transactions(company_id, delta, reason, ref) values (r.company_id, 1, 'refund', r.id::text);
    return json_build_object('ok', false, 'msg', 'This request has expired.');
  end if;
  if p_accept then
    update contact_requests set status = 'accepted', decided_at = now() where id = p_id;
    insert into notifications(user_id, text) values (r.hr_id, 'Your contact request was accepted.');
    return json_build_object('ok', true, 'msg', 'Accepted. Your details are now visible to that company.');
  end if;
  update contact_requests set status = 'declined', decided_at = now() where id = p_id;
  insert into wallet_transactions(company_id, delta, reason, ref) values (r.company_id, 1, 'refund', r.id::text);
  insert into notifications(user_id, text) values (r.hr_id, 'Your contact request was declined.');
  return json_build_object('ok', true, 'msg', 'Declined.');
end $$;

-- 8.6 expiry: pending requests older than 7 days are closed and their credit comes back (cron, hourly)
create or replace function public.expire_contact_requests() returns int
language plpgsql security definer set search_path = public as $$
declare n int := 0;
begin
  with e as (
    update contact_requests set status = 'expired', decided_at = now()
    where status = 'pending' and expires_at < now()
    returning id, company_id),
  w as (
    insert into wallet_transactions(company_id, delta, reason, ref)
    select company_id, 1, 'refund', id::text from e returning 1)
  select (select count(*) from e) into n;
  return n;
end $$;

-- 8.7 monthly office credits (cron, daily): each active office plan gets its monthly contact credits once per month
create or replace function public.grant_office_credits() returns int
language plpgsql security definer set search_path = public as $$
declare n int := 0; r record;
begin
  for r in
    select cs.id, cs.company_id, pl.limits->>'contacts' as lim
    from company_subscriptions cs join plans pl on pl.code = cs.plan_code
    where cs.status = 'active' and cs.ends_on >= current_date and pl.kind in ('office_monthly','office_annual')
      and not exists(select 1 from wallet_transactions w where w.ref = cs.id::text and w.reason = 'monthly_reset'
                     and w.created_at >= date_trunc('month', now()))
  loop
    insert into wallet_transactions(company_id, delta, reason, ref)
    values (r.company_id, coalesce(r.lim::int, 0), 'monthly_reset', r.id::text);
    n := n + 1;
  end loop;
  return n;
end $$;

-- 8.8 admin: sell a job pack (after the payment is confirmed outside the app)
create or replace function public.admin_grant_pack(p_company uuid, p_plan text, p_ref text default null) returns json
language plpgsql security definer set search_path = public as $$
declare pl plans%rowtype;
begin
  if not public.is_admin() then return json_build_object('ok', false, 'msg', 'Forbidden.'); end if;
  select * into pl from plans where code = p_plan and kind = 'job_pack' and active;
  if not found or pl.jobs is null then return json_build_object('ok', false, 'msg', 'Unknown job pack.'); end if;
  insert into wallet_transactions(company_id, delta, reason, ref)
  values (p_company, pl.jobs, 'pack_purchase', coalesce(p_ref, pl.code));
  return json_build_object('ok', true, 'msg', 'Credits added: ' || pl.jobs);
end $$;

-- 8.9 admin: start an office subscription (monthly credits are granted right away)
create or replace function public.admin_assign_office(p_company uuid, p_plan text, p_months int default 1) returns json
language plpgsql security definer set search_path = public as $$
declare pl plans%rowtype;
begin
  if not public.is_admin() then return json_build_object('ok', false, 'msg', 'Forbidden.'); end if;
  select * into pl from plans where code = p_plan and kind in ('office_monthly','office_annual') and active;
  if not found then return json_build_object('ok', false, 'msg', 'Unknown office plan.'); end if;
  insert into company_subscriptions(company_id, plan_code, ends_on)
  values (p_company, pl.code, current_date + (greatest(coalesce(p_months, 1), 1) * 30));
  perform public.grant_office_credits();
  return json_build_object('ok', true, 'msg', 'Office subscription started.');
end $$;

-- 8.10 company dashboard: company, plan, credits, request usage
create or replace function public.my_company() returns json
language plpgsql stable security definer set search_path = public as $$
declare cid uuid := public.my_company_id(); c companies%rowtype; sub company_subscriptions%rowtype; pl plans%rowtype;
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
                                       and created_on >= date_trunc('month', current_date)::date));
end $$;

-- 8.11 company's requests. Phone and email appear only for accepted ones.
create or replace function public.company_requests() returns json
language sql stable security definer set search_path = public as $$
  select coalesce(json_agg(x order by x.created_at desc), '[]'::json) from (
    select r.id, r.status, r.message, r.created_at, r.expires_at, r.decided_at, r.job_id,
           p.id as engineer_id, p.name as engineer_name, p.title, p.specialization,
           case when r.status = 'accepted' then c.phone end as phone,
           case when r.status = 'accepted' then c.email end as email
    from contact_requests r
    join profiles p on p.id = r.engineer_id
    left join contacts c on c.user_id = r.engineer_id
    where r.company_id = public.my_company_id() and public.is_verified_hr() and public.is_active()
  ) x $$;

-- 8.12 engineer's incoming requests
create or replace function public.engineer_requests() returns json
language sql stable security definer set search_path = public as $$
  select coalesce(json_agg(x order by x.created_at desc), '[]'::json) from (
    select r.id, r.status, r.message, r.created_at, r.expires_at, r.decided_at,
           co.name as company_name, j.title as job_title
    from contact_requests r
    join companies co on co.id = r.company_id
    left join jobs j on j.id = r.job_id
    where r.engineer_id = auth.uid() and public.is_active()
  ) x $$;

-- 8.13 archive: the company's jobs past their 30 days, with applicant counts (the company keeps them)
create or replace function public.company_archive() returns json
language sql stable security definer set search_path = public as $$
  select coalesce(json_agg(x order by x.expires_on desc), '[]'::json) from (
    select j.id, j.title, j.dept, j.created_on, j.expires_on, j.open,
           (select count(*) from applications a where a.job_id = j.id and a.status <> 'Withdrawn') as applicants
    from jobs j
    where j.company_id = public.my_company_id() and j.expires_on < current_date and public.is_active()
  ) x $$;

-- 8.14 job stats for the company (views are not tracked yet)
create or replace function public.job_stats(p_job uuid) returns json
language plpgsql stable security definer set search_path = public as $$
declare j jobs%rowtype;
begin
  select * into j from jobs where id = p_job;
  if not found or (j.company_id is distinct from public.my_company_id() and j.hr_id <> auth.uid() and not public.is_admin()) then
    return json_build_object('ok', false, 'msg', 'Forbidden.');
  end if;
  return json_build_object('ok', true,
    'applicants', (select count(*) from applications where job_id = p_job and status <> 'Withdrawn'),
    'by_status', coalesce((select json_object_agg(s.status, s.n) from
                  (select status, count(*) n from applications where job_id = p_job group by status) s), '{}'::json),
    'by_dept', coalesce((select json_object_agg(d.dept, d.n) from
                  (select coalesce(pr.dept, 'Other') as dept, count(*) n from applications a
                     join profiles pr on pr.id = a.user_id
                    where a.job_id = p_job and a.status <> 'Withdrawn' group by 1) d), '{}'::json));
end $$;

-- 8.15 public job page: 30-day expiry applies here too
create or replace function public.get_public_job(p_id uuid) returns json
language plpgsql stable security definer set search_path = public as $$
declare j jobs%rowtype;
begin
  select * into j from jobs where id = p_id and published and (expires_on is null or expires_on >= current_date);
  if not found then return json_build_object('ok', false); end if;
  return json_build_object('ok', true, 'title', j.title, 'company', j.company, 'dept', j.dept, 'city', j.city,
    'type', j.type, 'exp', j.exp, 'description', left(coalesce(j.description, ''), 2000),
    'skills', j.required_skills, 'open', j.open, 'posted', j.created_on);
end $$;

-- =====================================================================
-- 9) Grants: new functions stay private until listed here
-- =====================================================================
revoke all on function public.link_hr_company() from public, anon, authenticated;
revoke all on function public.protect_company() from public, anon, authenticated;
revoke all on function public.my_company_id() from public, anon;
revoke all on function public.company_credits(uuid) from public, anon;
revoke all on function public.request_contact(uuid, uuid, text) from public, anon;
revoke all on function public.respond_contact(uuid, boolean) from public, anon;
revoke all on function public.expire_contact_requests() from public, anon, authenticated;
revoke all on function public.grant_office_credits() from public, anon, authenticated;
revoke all on function public.admin_grant_pack(uuid, text, text) from public, anon;
revoke all on function public.admin_assign_office(uuid, text, int) from public, anon;
revoke all on function public.my_company() from public, anon;
revoke all on function public.company_requests() from public, anon;
revoke all on function public.engineer_requests() from public, anon;
revoke all on function public.company_archive() from public, anon;
revoke all on function public.job_stats(uuid) from public, anon;
revoke all on function public.get_cv_access(uuid) from public, anon;
revoke all on function public.post_job(jsonb) from public, anon;
revoke all on function public.view_cv(uuid) from public, anon;

grant execute on function public.my_company_id() to authenticated;
grant execute on function public.company_credits(uuid) to authenticated;
grant execute on function public.request_contact(uuid, uuid, text) to authenticated;
grant execute on function public.respond_contact(uuid, boolean) to authenticated;
grant execute on function public.admin_grant_pack(uuid, text, text) to authenticated;
grant execute on function public.admin_assign_office(uuid, text, int) to authenticated;
grant execute on function public.my_company() to authenticated;
grant execute on function public.company_requests() to authenticated;
grant execute on function public.engineer_requests() to authenticated;
grant execute on function public.company_archive() to authenticated;
grant execute on function public.job_stats(uuid) to authenticated;
grant execute on function public.get_cv_access(uuid) to authenticated;
grant execute on function public.post_job(jsonb) to authenticated;
grant execute on function public.view_cv(uuid) to authenticated;
-- cron-only functions (expire_contact_requests, grant_office_credits) stay private; the postgres role runs cron.
grant execute on all functions in schema public to service_role;

-- =====================================================================
-- 10) Cron (when pg_cron exists)
-- =====================================================================
do $$ begin
  perform cron.schedule('nexora-expire-requests', '0 * * * *', 'select public.expire_contact_requests()');
  perform cron.schedule('nexora-office-credits', '10 0 * * *', 'select public.grant_office_credits()');
exception when others then raise notice 'pg_cron not available: %', sqlerrm;
end $$;
