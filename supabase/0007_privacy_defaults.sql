-- NEXORA schema v7. Run AFTER schema.sql, v2 ... v6.

-- ===== Notifications: read state =====
alter table notifications add column if not exists read_at timestamptz;
create or replace function public.mark_notifications_read() returns void
language sql security definer set search_path = public as $$
  update notifications set read_at = now() where user_id = auth.uid() and read_at is null $$;

-- ===== Application status: only the applicant can withdraw; companies cannot fake it =====
create or replace function public.set_status(p_app uuid, p_status text) returns json
language plpgsql security definer set search_path = public as $$
begin
  if p_status = 'Withdrawn' then return json_build_object('ok', false, 'msg', 'Only the applicant can withdraw.'); end if;
  if not (public.is_admin() or exists(select 1 from applications a join jobs j on j.id = a.job_id
          where a.id = p_app and j.hr_id = auth.uid())) then
    return json_build_object('ok', false, 'msg', 'Forbidden.');
  end if;
  update applications set status = p_status where id = p_app;
  return json_build_object('ok', true);
end $$;

-- ===== Privacy defaults: CVs private and contact sharing OFF until the user chooses =====
alter table profiles alter column cv_public set default false;
alter table contacts alter column share set default false;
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

-- ===== CV storage: verified companies, the applicant's own folder, or the owner only =====
drop policy if exists "cvs read" on storage.objects;
create policy "cvs read" on storage.objects for select to authenticated using (
  bucket_id = 'cvs' and (
    (storage.foldername(name))[1] = auth.uid()::text
    or public.is_admin()
    or (public.is_verified_hr() and exists(select 1 from profiles p
          where p.id::text = (storage.foldername(name))[1] and p.cv_public))
    or exists(select 1 from applications a join jobs j on j.id = a.job_id
          where a.user_id::text = (storage.foldername(name))[1] and j.hr_id = auth.uid())));
drop policy if exists "cvs delete own" on storage.objects;
create policy "cvs delete own" on storage.objects for delete to authenticated using (
  bucket_id = 'cvs' and (storage.foldername(name))[1] = auth.uid()::text);
drop policy if exists "verification delete own" on storage.objects;
create policy "verification delete own" on storage.objects for delete to authenticated using (
  bucket_id = 'verification' and (storage.foldername(name))[1] = auth.uid()::text);

-- ===== Verification document path is hidden from ordinary reads; owner gets it through a function =====
revoke select on public.profiles from authenticated, anon;
grant select (id, role, name, company, linkedin, dept, title, city, exp, skills, skill_levels, summary,
  cv_path, cv_name, cv_public, verified, specialization, suspended, current_company, avatar_path,
  push_enabled, university, grad_year, created_at) on public.profiles to authenticated;

create or replace function public.admin_verify_path(p_user uuid) returns json
language plpgsql security definer set search_path = public as $$
begin
  if not public.is_admin() then return json_build_object('ok', false); end if;
  return (select json_build_object('ok', true, 'path', verify_path, 'name', verify_name)
          from profiles where id = p_user);
end $$;

-- ===== Performance: indexes for the queries the app runs =====
create extension if not exists pg_trgm;
create index if not exists jobs_title_trgm on jobs using gin (title gin_trgm_ops);
create index if not exists jobs_company_trgm on jobs using gin (company gin_trgm_ops);
create index if not exists jobs_city_trgm on jobs using gin (city gin_trgm_ops);
create index if not exists jobs_spec_trgm on jobs using gin (specialization gin_trgm_ops);
create index if not exists jobs_listing on jobs (published, created_on desc);
create index if not exists jobs_filter on jobs (dept, type, exp);
create index if not exists notif_user_time on notifications (user_id, created_at desc);
create index if not exists exp_user on experiences (user_id);
create index if not exists port_user on portfolio_items (user_id);
create index if not exists apps_user on applications (user_id);
create index if not exists apps_job on applications (job_id);
create index if not exists apps_cv on applications (cv_path);

revoke all on all functions in schema public from public, anon;
grant execute on all functions in schema public to authenticated;
