-- NEXORA schema v6. Run AFTER schema.sql, v2, v3, v4, v5.

-- ===== 1) University & graduation year =====
alter table profiles add column if not exists university text default '';
alter table profiles add column if not exists grad_year int;

-- ===== 2) Verified companies only can view CVs (safety + verification gating) =====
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

-- ===== 3) Admin audit log: every owner action on verification, suspension, job review, settings, packages =====
create table if not exists public.audit_log (
  id bigserial primary key,
  actor uuid,
  action text not null,
  target text,
  detail text,
  created_at timestamptz default now()
);
alter table audit_log enable row level security;
drop policy if exists "audit admin read" on audit_log;
create policy "audit admin read" on audit_log for select to authenticated using (public.is_admin());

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

drop trigger if exists audit_profiles on profiles;
create trigger audit_profiles after update on profiles for each row execute function public.audit_changes();
drop trigger if exists audit_jobs on jobs;
create trigger audit_jobs after update on jobs for each row execute function public.audit_changes();
drop trigger if exists audit_settings on app_settings;
create trigger audit_settings after update on app_settings for each row execute function public.audit_changes();
drop trigger if exists audit_subs on subscriptions;
create trigger audit_subs after insert on subscriptions for each row execute function public.audit_changes();

revoke all on all functions in schema public from public, anon;
grant execute on all functions in schema public to authenticated;
