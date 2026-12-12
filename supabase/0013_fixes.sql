-- NEXORA 0013_fixes.sql  (run after 0012_company_members_featured.sql; safe to run again)
-- Function and policy replacements for items 1-15, 21, 29-33, 36, 39, 40, 43-49 of NEXORA-fixes-short.txt live only here.

-- =====================================================================
-- A) Tables and columns (items 4, 29, 39, 40)
-- =====================================================================
create table if not exists public.membership_requests (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null unique references public.profiles(id) on delete cascade,
  company_name text not null check (char_length(btrim(company_name)) between 2 and 80),
  status text not null default 'pending' check (status in ('pending','approved','rejected')),
  created_at timestamptz not null default now()
);
alter table public.membership_requests enable row level security;
drop policy if exists "membership requests admin" on membership_requests;
create policy "membership requests admin" on membership_requests for all to authenticated
  using (public.is_admin()) with check (public.is_admin());
drop policy if exists "membership requests own" on membership_requests;
create policy "membership requests own" on membership_requests for select to authenticated
  using (user_id = auth.uid() and (select public.is_active()));
revoke all on public.membership_requests from anon;

alter table public.featured_requests add column if not exists fee int not null default 0;
alter table public.featured_requests add column if not exists charged_at timestamptz;
create index if not exists featured_pending_job on public.featured_requests(job_id) where status = 'pending';
-- featured jobs approved before this file: copy the fee that was charged, so a refund works and old pending requests are priced
update public.featured_requests f
   set fee = coalesce((select -w.delta from public.wallet_transactions w
                        where w.reason = 'featured' and w.ref = f.job_id::text
                        order by w.created_at desc limit 1), 0),
       charged_at = coalesce(f.charged_at, (select max(w.created_at) from public.wallet_transactions w
                        where w.reason = 'featured' and w.ref = f.job_id::text))
 where f.status = 'approved' and f.charged_at is null;

alter table public.profiles alter column cv_public set default false;
update public.profiles set cv_public = false where cv_public is distinct from false;
-- NOTE: this resets cv_public on every run. If a public-CV option is ever added back, remove this line (or limit it to a one-time run).

alter table public.portfolio_items alter column is_public set default false;

-- =====================================================================
-- B) Helper functions (items 1, 36)
-- =====================================================================
create or replace function public.drain_job_matches(p_batch int default 500) returns int
language plpgsql security definer set search_path = public as $$
declare n int;
begin
  if auth.uid() is not null and not public.is_active() then return 0; end if;
  with b as (
    delete from job_match_queue
     where ctid in (select ctid from job_match_queue limit least(greatest(coalesce(p_batch, 500), 1), 1000))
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

create or replace function public.is_engineer() returns boolean
language sql stable security definer set search_path = public as $$
  select exists(select 1 from profiles where id = auth.uid() and role = 'engineer') $$;
revoke all on function public.is_engineer() from public, anon;
grant execute on function public.is_engineer() to authenticated;

-- =====================================================================
-- C) Jobs and featured (items 2, 30, 31, 32, 33, 48)
-- =====================================================================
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
  if (old.title, old.city, old.exp, old.limit_count, old.description, old.requirements, old.required_skills) is distinct from
     (nw.title, nw.city, nw.exp, nw.limit_count, nw.description, nw.requirements, nw.required_skills) then
    insert into notifications(user_id, text)
      select a.user_id, nw.title || ' was updated.' from applications a
      where a.job_id = p_job and a.status <> 'Withdrawn';
  end if;
  if nw.published and nw.open then
    select coalesce(array(select unnest(nw.required_skills) except select unnest(old.required_skills)), '{}') into added;
    if cardinality(added) > 0 then
      insert into job_match_queue(job_id, user_id, kind)
        select p_job, p.id, 'job_updated' from profiles p
        where p.role = 'engineer' and not coalesce(p.suspended, false) and p.skills && added
          and not (p.skills && old.required_skills)
          and not exists(select 1 from applications a where a.job_id = p_job and a.user_id = p.id)
        on conflict do nothing;
      perform public.drain_job_matches(200);
    end if;
  end if;
  return json_build_object('ok', true, 'msg', 'Job updated.');
end $$;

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

  perform 1 from companies where id = cid for update;
  free := not exists(select 1 from jobs where company_id = cid and is_free and created_on >= date_trunc('month', current_date)::date);
  credits := public.company_credits(cid);

  -- featured: الرسم بيتحدد هنا وبيتخصم وقت الموافقة (review_featured)، مش دلوقتي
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
  need := case when free then 0 else 1 end;
  if need > credits then
    return json_build_object('ok', false, 'msg', 'No job credits.');
  end if;

  insert into jobs(hr_id, company_id, title, company, dept, specialization, city, exp, type, limit_count,
                   description, requirements, required_skills, expires_on, is_free, featured, featured_until)
  values (me.id, cid, trim(p_job->>'title'), cname, p_job->>'dept',
          coalesce(p_job->>'specialization', ''), p_job->>'city',
          coalesce(nullif(p_job->>'exp', ''), '0')::int, p_job->>'type', nullif(p_job->>'limit', '')::int,
          trim(p_job->>'desc'), coalesce(p_job->>'reqs', ''),
          coalesce(array(select jsonb_array_elements_text(coalesce(p_job->'skills', '[]'::jsonb))), '{}'::text[]),
          current_date + 30, free, false, null)
  returning id into jid;
  if not free then
    insert into wallet_transactions(company_id, delta, reason, ref) values (cid, -1, 'job_post', jid::text);
  end if;
  if feat then
    insert into featured_requests(job_id, hr_id, fee) values (jid, me.id, fee);
    msg := 'Job submitted for review. The featured 7 days start when it is approved'
           || case when fee > 0 then ' and ' || fee || ' credit is charged then.' else ' (no credit: your plan still has featured jobs this month).' end;
  end if;
  return json_build_object('ok', true, 'msg', msg, 'id', jid, 'free', free, 'featured', feat, 'fee', fee);
end $$;

create or replace function public.review_featured(p_id uuid, p_ok boolean) returns json
language plpgsql security definer set search_path = public as $$
declare f featured_requests%rowtype; n int := 0; j jobs%rowtype; credits int; v_fee int; allow int := 0; fused int := 0;
begin
  if not public.is_admin() then return json_build_object('ok', false, 'msg', 'Forbidden.'); end if;
  select * into f from featured_requests where id = p_id;
  if not found then return json_build_object('ok', false, 'msg', 'Not found.'); end if;
  if f.status <> 'pending' then return json_build_object('ok', false, 'msg', 'This request was already answered.'); end if;
  select * into j from jobs where id = f.job_id;
  if not found then
    update featured_requests set status = 'rejected' where id = p_id;
    return json_build_object('ok', false, 'msg', 'The job no longer exists. Nothing was charged.');
  end if;
  -- طلب قديم: الوظيفة اتقفلت/انتهت أو بقت مميزة من طلب تاني
  if p_ok and (j.featured or not j.open or (j.expires_on is not null and j.expires_on < current_date)) then
    update featured_requests set status = 'rejected' where id = p_id;
    insert into notifications(user_id, text) values (f.hr_id,
      'The featured request for "' || j.title || '" was closed: the job is no longer open. Nothing was charged.');
    return json_build_object('ok', false, 'msg', 'The job is not open. Nothing was charged.');
  end if;
  select coalesce((pl.limits->>'featured')::int, 0) into allow
    from company_subscriptions cs join plans pl on pl.code = cs.plan_code
   where cs.company_id = j.company_id and cs.status = 'active' and cs.ends_on >= current_date
   order by cs.starts_on desc limit 1;
  select count(*) into fused from wallet_transactions
   where company_id = j.company_id and reason = 'featured' and created_at >= date_trunc('month', now());
  v_fee := case when j.company_id is null then 0
              when coalesce(allow, 0) > coalesce(fused, 0) then 0
              else coalesce(nullif(public.setting('featured_credit_cost'), '')::int, 1) end;
  if not p_ok then
    update featured_requests set status = 'rejected' where id = p_id;
    insert into notifications(user_id, text) values (f.hr_id,
      'Your featured request was rejected. Nothing was charged.');
    return json_build_object('ok', true, 'fee', 0, 'msg', 'Rejected. Nothing was charged.');
  end if;
  -- وظيفة قديمة من غير company_id: مفيش محفظة تتحاسب، فبتتاح مجاناً ومفيش صف محفظة
  if j.company_id is null then v_fee := 0; end if;
  credits := case when j.company_id is null then 0 else public.company_credits(j.company_id) end;
  if j.company_id is not null and v_fee > credits then
    update featured_requests set status = 'rejected' where id = p_id;
    insert into notifications(user_id, text) values (f.hr_id,
      'Your featured request was not applied: not enough credits. Nothing was charged.');
    return json_build_object('ok', false, 'msg', 'Not enough credits. Nothing was charged.');
  end if;
  update featured_requests set status = 'approved', charged_at = now(), fee = v_fee where id = p_id;
  update jobs set featured = true, featured_until = current_date + 7 where id = f.job_id;
  -- صف المحفظة بيتكتب دايمًا (حتى لو الرسم 0) عشان عدّاد الشهر يعرف إن الاستحقاق اتستهلك
  if j.company_id is not null then
    insert into wallet_transactions(company_id, delta, reason, ref) values (j.company_id, -v_fee, 'featured', f.job_id::text);
  end if;
  insert into job_match_queue(job_id, user_id, kind)
    select f.job_id, p.id, 'featured' from profiles p join jobs jj on jj.id = f.job_id
    where p.role = 'engineer' and p.dept = jj.dept and not coalesce(p.suspended, false)
    on conflict do nothing;
  n := public.drain_job_matches(200);
  insert into notifications(user_id, text) values (f.hr_id,
    'Your featured request was approved. 7 days start today'
    || case when v_fee > 0 then ' and ' || v_fee || ' credit was charged.' else ' (no credit: plan allowance).' end);
  return json_build_object('ok', true, 'queued', n, 'fee', v_fee);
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
    update featured_requests set status = 'rejected' where job_id = p_job and status = 'pending';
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
  n := public.drain_job_matches(200);
  return json_build_object('ok', true, 'queued', n, 'msg', 'Job published. Matched engineers are being notified.');
end $$;

create or replace function public.grant_office_credits() returns int
language plpgsql security definer set search_path = public as $$
declare n int := 0; r record; leftover int;
begin
  for r in
    select cs.id, cs.company_id, pl.limits->>'contacts' as lim
    from company_subscriptions cs join plans pl on pl.code = cs.plan_code
    where cs.status = 'active' and cs.ends_on >= current_date and pl.kind in ('office_monthly','office_annual')
  loop
    -- 1) إنهاء كريدت التواصل اللي فضل من الشهر اللي فات (مرة واحدة في الشهر لكل شركة)
    if not exists(select 1 from wallet_transactions w where w.company_id = r.company_id
                  and w.reason = 'monthly_expire' and w.created_at >= date_trunc('month', now())) then
      select coalesce(sum(delta), 0) into leftover from wallet_transactions
       where company_id = r.company_id
         and reason in ('monthly_reset','contact_reserve','refund')
         and created_at >= date_trunc('month', now()) - interval '1 month'
         and created_at <  date_trunc('month', now());
      if leftover > 0 then
        insert into wallet_transactions(company_id, delta, reason, ref)
        values (r.company_id, -leftover, 'monthly_expire', r.id::text);
      end if;
    end if;
    -- 2) كريدت الشهر الحالي (مرة واحدة في الشهر)
    if not exists(select 1 from wallet_transactions w where w.ref = r.id::text and w.reason = 'monthly_reset'
                  and w.created_at >= date_trunc('month', now())) then
      insert into wallet_transactions(company_id, delta, reason, ref)
      values (r.company_id, coalesce(r.lim::int, 0), 'monthly_reset', r.id::text);
      n := n + 1;
    end if;
  end loop;
  return n;
end $$;

create or replace function public.admin_unfeature(p_job uuid) returns json
language plpgsql security definer set search_path = public as $$
declare j jobs%rowtype; f featured_requests%rowtype; days_left int; refund int := 0;
begin
  if not public.is_admin() then return json_build_object('ok', false, 'msg', 'Forbidden.'); end if;
  select * into j from jobs where id = p_job;
  if not found then return json_build_object('ok', false, 'msg', 'Not found.'); end if;
  if not j.featured then return json_build_object('ok', false, 'msg', 'This job is not featured.'); end if;
  select * into f from featured_requests where job_id = p_job and status = 'approved'
   order by charged_at desc nulls last limit 1;
  days_left := greatest(least(coalesce(j.featured_until - current_date, 0), 7), 0);
  if f.id is not null and j.company_id is not null and coalesce(f.fee, 0) > 0 and days_left > 0 then
    refund := round(f.fee::numeric * days_left / 7.0)::int;
    if refund > 0 then
      insert into wallet_transactions(company_id, delta, reason, ref)
      values (j.company_id, refund, 'featured_refund', p_job::text);
    end if;
  end if;
  update jobs set featured = false, featured_until = null where id = p_job;
  insert into notifications(user_id, text) values (j.hr_id,
    j.title || ' is no longer featured. '
    || case when refund > 0 then refund || ' credit refunded (' || days_left || ' of 7 days left).'
            else 'No refund: nothing was charged or no days were left.' end);
  return json_build_object('ok', true, 'refund', refund, 'days_left', days_left);
end $$;

-- =====================================================================
-- D) Company members (items 5, 6, 7, 8, 43, 44)
-- =====================================================================
create or replace function public.approve_member(p_company uuid, p_user uuid, p_role text default 'poster') returns json
language plpgsql security definer set search_path = public as $$
declare used int; lim int; cname text; sub company_subscriptions%rowtype; pl plans%rowtype; m company_members%rowtype;
        cid uuid := p_company; req membership_requests%rowtype;
begin
  if not public.is_admin() then return json_build_object('ok', false, 'msg', 'Forbidden.'); end if;
  if p_role not in ('owner','recruiter','poster') then return json_build_object('ok', false, 'msg', 'Unknown role.'); end if;
  select * into req from membership_requests where user_id = p_user and status = 'pending';
  if cid is null and not found then return json_build_object('ok', false, 'msg', 'No such request.'); end if;
  if cid is null then
    insert into companies(name) values (btrim(req.company_name)) on conflict do nothing;
    select id into cid from companies where name_norm = lower(btrim(req.company_name));
  end if;
  perform 1 from companies where id = cid for update;
  if not found then return json_build_object('ok', false, 'msg', 'Company not found.'); end if;
  select * into m from company_members where company_id = cid and user_id = p_user;
  if found and m.approved then return json_build_object('ok', true, 'msg', 'Already approved.'); end if;
  select * into sub from company_subscriptions where company_id = cid and status = 'active'
    and ends_on >= current_date order by starts_on desc limit 1;
  if found then select * into pl from plans where code = sub.plan_code; end if;
  lim := coalesce((pl.limits->>'users')::int, nullif(public.setting('default_company_users'), '')::int, 1);
  -- السيت للستاف بس: صاحب الشركة (owner) مش بيتحسب
  select count(*) into used from company_members where company_id = cid and approved and role <> 'owner';
  if used >= lim then return json_build_object('ok', false, 'msg', 'Your plan covers ' || lim || ' staff seats.'); end if;
  insert into company_members(company_id, user_id, role, approved) values (cid, p_user, p_role, true)
    on conflict (company_id, user_id) do update set approved = true, role = p_role;
  update membership_requests set status = 'approved' where user_id = p_user and status = 'pending';
  select name into cname from companies where id = cid;
  insert into notifications(user_id, text) values (p_user,
    'You can now post jobs for ' || cname || '. Open Profile > Post a job for my team.');
  return json_build_object('ok', true, 'msg', 'Member approved.');
end $$;

create or replace function public.admin_members() returns json
language plpgsql stable security definer set search_path = public as $$
begin
  if not public.is_admin() then return '[]'::json; end if;
  return coalesce((select json_agg(x order by x.approved, x.created_at desc) from (
    select m.company_id, m.user_id, m.role, m.approved, m.created_at,
           c.name as company_name, p.name as user_name, p.title,
           (select count(*) from company_members z
             where z.company_id = m.company_id and z.approved and z.role <> 'owner') as used,
           coalesce((select (pl.limits->>'users')::int from company_subscriptions cs join plans pl on pl.code = cs.plan_code
                     where cs.company_id = m.company_id and cs.status = 'active' and cs.ends_on >= current_date
                     order by cs.starts_on desc limit 1),
                    nullif(public.setting('default_company_users'), '')::int, 1) as lim
    from company_members m join companies c on c.id = m.company_id join profiles p on p.id = m.user_id
    union all
    select null::uuid, r.user_id, 'poster'::text, false, r.created_at,
           r.company_name, p.name, p.title, 0,
           coalesce(nullif(public.setting('default_company_users'), '')::int, 1)
    from membership_requests r join profiles p on p.id = r.user_id
    where r.status = 'pending'
      and not exists(select 1 from company_members m2 where m2.user_id = r.user_id)
  ) x), '[]'::json);
end $$;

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
    'members_used', (select count(*) from company_members where company_id = cid and approved and role <> 'owner'),
    'members_limit', coalesce((pl.limits->>'users')::int, nullif(public.setting('default_company_users'), '')::int, 1),
    'members', coalesce((select json_agg(json_build_object('user_id', m.user_id, 'name', p.name, 'role', m.role, 'approved', m.approved)
                                         order by m.created_at)
                         from company_members m join profiles p on p.id = m.user_id where m.company_id = cid), '[]'::json));
end $$;

create or replace function public.my_membership() returns json
language plpgsql stable security definer set search_path = public as $$
declare m company_members%rowtype; cname text; req membership_requests%rowtype;
begin
  select * into m from company_members where user_id = auth.uid() order by approved desc, created_at limit 1;
  if found then
    select name into cname from companies where id = m.company_id;
    return json_build_object('status', case when m.approved then 'approved' else 'pending' end,
                             'company_id', m.company_id, 'company_name', cname, 'role', m.role);
  end if;
  select * into req from membership_requests where user_id = auth.uid() and status = 'pending';
  if found then
    return json_build_object('status', 'pending', 'company_id', null,
                             'company_name', req.company_name, 'role', 'poster');
  end if;
  return json_build_object('status', 'none');
end $$;

create or replace function public.request_membership(p_company text) returns json
language plpgsql security definer set search_path = public as $$
declare me profiles%rowtype; nm text := btrim(coalesce(p_company, ''));
begin
  if not public.is_active() then return json_build_object('ok', false, 'msg', 'Your account is suspended.'); end if;
  select * into me from profiles where id = auth.uid();
  if me.role <> 'engineer' or me.verified <> 'Verified' then
    return json_build_object('ok', false, 'msg', 'Verify your account first.');
  end if;
  if char_length(nm) < 2 or char_length(nm) > 80 then
    return json_build_object('ok', false, 'msg', 'Write your company name (2 to 80 characters).');
  end if;
  if exists(select 1 from company_members where user_id = me.id and approved) then
    return json_build_object('ok', false, 'msg', 'You are already on a company team.');
  end if;
  -- مفيش صف شركة بيتعمل هنا: الاسم بيتسجل في الطلب بس
  insert into membership_requests(user_id, company_name, status) values (me.id, nm, 'pending')
    on conflict (user_id) do update set company_name = excluded.company_name, status = 'pending', created_at = now();
  insert into notifications(user_id, text)
    select id, me.name || ' asked to post jobs for ' || nm || '.' from profiles where role = 'admin';
  return json_build_object('ok', true, 'msg', 'Request sent. The NEXORA team will review it.');
end $$;

create or replace function public.remove_member(p_company uuid, p_user uuid) returns json
language plpgsql security definer set search_path = public as $$
begin
  if not public.is_admin() then return json_build_object('ok', false, 'msg', 'Forbidden.'); end if;
  delete from company_members where company_id = p_company and user_id = p_user;
  delete from membership_requests where user_id = p_user;
  return json_build_object('ok', true, 'msg', 'Removed.');
end $$;

-- =====================================================================
-- E) CV and contact access (items 9, 11, 12, 13, 14, 15)
-- =====================================================================
create or replace function public.check_cv_access(p_app uuid) returns json
language plpgsql security definer set search_path = public as $$
declare a applications%rowtype; j jobs%rowtype;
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
  return json_build_object('ok', true, 'path', a.cv_path);
end $$;

revoke all on function public.check_cv_access(uuid) from public, anon;
grant execute on function public.check_cv_access(uuid) to authenticated;

create or replace function public.request_contact(p_engineer uuid, p_job uuid default null, p_msg text default null) returns json
language plpgsql security definer set search_path = public as $$
declare me profiles%rowtype; eng profiles%rowtype; sub company_subscriptions%rowtype; plan plans%rowtype;
        daily int; rid uuid; cid uuid := coalesce(public.my_company_id(), public.member_company_id());
begin
  if not public.is_active() then return json_build_object('ok', false, 'msg', 'Your account is suspended.'); end if;
  select * into me from profiles where id = auth.uid();
  if cid is null or me.verified <> 'Verified' then
    return json_build_object('ok', false, 'msg', 'Your company must be verified first.');
  end if;
  if not (public.is_verified_hr() or public.is_company_member()) then
    return json_build_object('ok', false, 'msg', 'Your company must be verified first.');
  end if;
  select * into eng from profiles where id = p_engineer;
  if not found or eng.role <> 'engineer' or eng.verified <> 'Verified' or coalesce(eng.suspended, false) then
    return json_build_object('ok', false, 'msg', 'This engineer is not available.');
  end if;
  if p_job is not null and not exists(select 1 from jobs where id = p_job and company_id = cid) then
    return json_build_object('ok', false, 'msg', 'Job not found.');
  end if;
  if length(coalesce(p_msg, '')) > 200 then return json_build_object('ok', false, 'msg', 'Message is too long.'); end if;

  perform 1 from companies where id = cid for update;
  select * into sub from company_subscriptions where company_id = cid and status = 'active'
    and ends_on >= current_date order by starts_on desc limit 1;
  if not found then
    return json_build_object('ok', false, 'msg', 'Your company needs an office subscription to request contacts.');
  end if;
  select * into plan from plans where code = sub.plan_code;
  daily := coalesce((plan.limits->>'daily_requests')::int, 0);
  if (select count(*) from contact_requests where company_id = cid and created_at >= date_trunc('day', now())) >= daily then
    return json_build_object('ok', false, 'msg', 'Daily request limit reached.');
  end if;
  if exists(select 1 from contact_requests where company_id = cid and engineer_id = p_engineer and status = 'pending') then
    return json_build_object('ok', false, 'msg', 'You already have a pending request to this engineer.');
  end if;
  if (select count(*) from contact_requests where engineer_id = p_engineer and status = 'pending'
      and created_at >= now() - interval '7 days') >= 3 then
    return json_build_object('ok', false, 'msg', 'This engineer already has 3 pending requests this week.');
  end if;
  if public.company_credits(cid) < 1 then
    return json_build_object('ok', false, 'msg', 'No contact credits left this month.');
  end if;

  insert into contact_requests(company_id, hr_id, engineer_id, job_id, message)
  values (cid, me.id, p_engineer, p_job, nullif(trim(coalesce(p_msg, '')), ''))
  returning id into rid;
  insert into wallet_transactions(company_id, delta, reason, ref) values (cid, -1, 'contact_reserve', rid::text);
  insert into notifications(user_id, text) values (p_engineer,
    (select name from companies where id = cid) || ' wants to contact you. Open Requests to answer.');
  return json_build_object('ok', true, 'id', rid, 'msg', 'Request sent.');
end $$;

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
    where r.company_id = coalesce(public.my_company_id(), public.member_company_id())
      and (public.is_verified_hr() or public.is_company_member()) and public.is_active()
  ) x $$;

drop policy if exists "contact requests read" on contact_requests;
create policy "contact requests read" on contact_requests for select to authenticated using (
  public.is_admin() or ((select public.is_active()) and (engineer_id = auth.uid()
    or company_id = coalesce(public.my_company_id(), public.member_company_id()))));

drop policy if exists "apps read" on applications;
create policy "apps read" on applications for select to authenticated using (
  public.is_admin() or ((select public.is_active()) and (user_id = auth.uid()
    or exists(select 1 from jobs j where j.id = job_id
              and (j.hr_id = auth.uid()
                   or j.company_id = coalesce(public.my_company_id(), public.member_company_id()))))));

drop policy if exists "cvs read" on storage.objects;
create policy "cvs read" on storage.objects for select to authenticated using (
  bucket_id = 'cvs' and (public.is_admin() or ((select public.is_active()) and (
    (storage.foldername(name))[1] = auth.uid()::text
    or exists(select 1 from applications a join jobs j on j.id = a.job_id
              where a.user_id::text = (storage.foldername(name))[1]
                and (j.hr_id = auth.uid()
                     or j.company_id = coalesce(public.my_company_id(), public.member_company_id())))
    or ((public.is_verified_hr() or public.is_company_member()) and exists(select 1 from contact_requests r
              where r.status = 'accepted' and r.engineer_id::text = (storage.foldername(name))[1]
                and r.company_id = coalesce(public.my_company_id(), public.member_company_id())))))));

create or replace function public.get_cv_access(p_user uuid) returns json
language plpgsql stable security definer set search_path = public as $$
declare p profiles%rowtype; cid uuid := coalesce(public.my_company_id(), public.member_company_id());
begin
  if not (public.is_admin() or public.is_active()) then return json_build_object('ok', false); end if;
  select * into p from profiles where id = p_user;
  if not found or p.cv_path is null then return json_build_object('ok', false); end if;
  if p.id = auth.uid() or public.is_admin() then
    return json_build_object('ok', true, 'path', p.cv_path, 'name', p.cv_name);
  end if;
  if cid is not null and (public.is_verified_hr() or public.is_company_member()) and (
       exists(select 1 from applications a join jobs j on j.id = a.job_id
              where a.user_id = p.id and (j.hr_id = auth.uid() or j.company_id = cid))
    or exists(select 1 from contact_requests r
              where r.engineer_id = p.id and r.company_id = cid and r.status = 'accepted')) then
    return json_build_object('ok', true, 'path', p.cv_path, 'name', p.cv_name);
  end if;
  return json_build_object('ok', false);
end $$;

-- =====================================================================
-- F) Cron status and scheduling (item 21)
-- =====================================================================
create or replace function public.cron_status() returns json
language plpgsql stable security definer set search_path = public as $$
declare expected text[] := array['nexora-verify-reminder','nexora-rollup','nexora-match-queue',
  'nexora-expire-requests','nexora-office-credits','nexora-expire-featured','nexora-weekly-digest'];
        missing text[]; jobs json;
begin
  if not public.is_admin() then return json_build_object('ok', false, 'msg', 'Forbidden.'); end if;
  if not exists(select 1 from pg_extension where extname = 'pg_cron') then
    return json_build_object('ok', false, 'pg_cron', false, 'expected', array_length(expected, 1),
      'missing', expected, 'jobs', '[]'::json,
      'msg', 'pg_cron مش مفعّل: Database > Extensions > pg_cron، وبعدها select public.schedule_cron_jobs();');
  end if;
  select coalesce(array_agg(e), '{}') into missing from unnest(expected) e
   where not exists(select 1 from cron.job j where j.jobname = e);
  select coalesce(json_agg(json_build_object('name', jobname, 'schedule', schedule, 'active', active)
                           order by jobname), '[]'::json) into jobs
    from cron.job where jobname like 'nexora-%';
  return json_build_object('ok', true, 'pg_cron', true, 'expected', array_length(expected, 1),
    'missing', missing, 'jobs', jobs);
end $$;

create or replace function public.schedule_cron_jobs() returns json
language plpgsql security definer set search_path = public as $$
begin
  if not public.is_admin() then raise exception 'forbidden'; end if;
  if not exists(select 1 from pg_extension where extname = 'pg_cron') then
    raise exception 'pg_cron is not enabled. Dashboard > Database > Extensions > pg_cron, then run this again.';
  end if;
  perform cron.schedule('nexora-verify-reminder', '0 9 * * *',    'select public.remind_unverified()');
  perform cron.schedule('nexora-rollup',          '15 2 * * *',   'select public.rollup_stats()');
  perform cron.schedule('nexora-match-queue',     '* * * * *',    'select public.drain_job_matches(500)');
  perform cron.schedule('nexora-expire-requests', '0 * * * *',    'select public.expire_contact_requests()');
  perform cron.schedule('nexora-office-credits',  '10 0 * * *',   'select public.grant_office_credits()');
  perform cron.schedule('nexora-expire-featured', '5 * * * *',    'select public.expire_featured()');
  perform cron.schedule('nexora-weekly-digest',   '0 9 * * 0',    'select public.weekly_engineer_digest()');
  return public.cron_status();
end $$;

revoke all on function public.cron_status(), public.schedule_cron_jobs() from public, anon;
grant execute on function public.cron_status(), public.schedule_cron_jobs() to authenticated;

-- =====================================================================
-- G) Policies, grants and triggers (items 36, 40, 45, 46, 47, 49)
-- =====================================================================
drop policy if exists "profiles read" on profiles;
create policy "profiles read" on profiles for select to authenticated using (
  id = auth.uid()
  or public.is_admin()
  or (public.is_active() and (
       -- مهندس بيشوف كل المهندسين (موثق أو لأ)
       (public.is_engineer() and role = 'engineer')
       -- شركة موثقة أو عضو فريقها بيشوف المهندسين الموثقين
       or ((public.is_verified_hr() or public.is_company_member()) and role = 'engineer' and verified = 'Verified')
       -- شركة/مهندس بيشوف الشركات اللي عندها وظايف منشورة (صفحة الشركة)
       or (role = 'hr' and exists(select 1 from jobs j where j.hr_id = profiles.id and j.published))
       -- زمايل في نفس الشركة
       or (company_id is not null and company_id = coalesce(public.my_company_id(), public.member_company_id()))
       -- متقدم على وظيفة الشركة
       or exists(select 1 from applications a join jobs j on j.id = a.job_id
                 where a.user_id = profiles.id
                   and (j.hr_id = auth.uid()
                        or j.company_id = coalesce(public.my_company_id(), public.member_company_id())))
       -- طلب تواصل مقبول
       or exists(select 1 from contact_requests r
                 where r.engineer_id = profiles.id and r.status = 'accepted'
                   and r.company_id = coalesce(public.my_company_id(), public.member_company_id()))
     )));

drop policy if exists "portfolio read" on portfolio_items;
create policy "portfolio read" on portfolio_items for select to authenticated using (
  public.is_admin()
  or user_id = auth.uid()
  or ((select public.is_active()) and (
       is_public
       or (public.is_engineer() and exists(select 1 from profiles p where p.id = portfolio_items.user_id and p.role = 'engineer'))
     ))
);

drop policy if exists "portfolio read" on storage.objects;
create policy "portfolio read" on storage.objects for select to authenticated using (
  bucket_id = 'portfolio' and (public.is_admin() or ((select public.is_active()) and (
    (storage.foldername(name))[1] = auth.uid()::text
    or exists(select 1 from portfolio_items p where p.file_path = name
              and (p.is_public or (public.is_engineer()
                   and exists(select 1 from profiles pr where pr.id = p.user_id and pr.role = 'engineer')))))))
);

revoke update on public.profiles from authenticated, anon;
grant update (name, title, city, exp, summary, dept, specialization, skills, skill_levels, company, linkedin,
  current_company, university, grad_year, looking, available_in, relocate, avatar_path, push_enabled,
  cv_path, cv_name,
  verified, suspended)          -- للأدمن بس: trigger protect_profile بيرجّع القيمة القديمة لأي حد تاني
  on public.profiles to authenticated;

create or replace function public.link_hr_company() returns trigger
language plpgsql security definer set search_path = public as $$
declare cid uuid;
begin
  -- شركة بتتعمل من التوثيق بس، والأدمن هو اللي بيوثق
  if auth.uid() is not null and not public.is_admin() then return new; end if;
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

create or replace function public.protect_paths() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if auth.uid() is not null and not public.is_admin()
     and new.cv_path is distinct from old.cv_path and new.cv_path is not null
     and split_part(new.cv_path, '/', 1) <> new.id::text then
    raise exception 'Invalid CV path';
  end if;
  return new;
end $$;
drop trigger if exists protect_paths on public.profiles;
create trigger protect_paths before update of cv_path on public.profiles
  for each row execute function public.protect_paths();
revoke all on function public.protect_paths() from public, anon, authenticated;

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
        v_eng boolean := public.is_engineer();
begin
  if not public.is_active() then return '[]'::json; end if;
  -- الدليل: مهندس بيشوف المهندسين كلهم؛ شركة لازم تكون موثقة (أو عضو فريقها) وبتشوف الموثقين بس
  if not (v_eng or public.is_verified_hr() or public.is_company_member()) then return '[]'::json; end if;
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
    where role = 'engineer' and not coalesce(suspended, false)
      and (v_eng or verified = 'Verified')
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
-- Grants for the new functions (a new function stays private until listed)
-- =====================================================================
revoke all on function public.drain_job_matches(int) from public, anon;
grant execute on function public.drain_job_matches(int) to authenticated;
-- check_cv_access, cron_status, schedule_cron_jobs and is_engineer are granted right after their definitions above
grant execute on all functions in schema public to service_role;
