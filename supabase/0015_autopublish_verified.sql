-- 0015: a verified company publishes a job immediately, with no admin review.
-- Unverified accounts still cannot post (the app shows the red card, and the job is not published).
-- Run this once in Supabase > SQL editor, after 0014. Nothing else depends on it, and running it
-- twice is safe (the trigger is dropped and recreated, the update is idempotent).
create or replace function public.jobs_autopublish() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if new.company_id is not null
     and exists (select 1 from companies c where c.id = new.company_id and c.verified) then
    new.published := true;
  end if;
  return new;
end $$;

drop trigger if exists jobs_autopublish on public.jobs;
create trigger jobs_autopublish before insert on public.jobs
for each row execute function public.jobs_autopublish();

-- jobs that are already waiting from verified companies: publish them now
update public.jobs j set published = true
where j.published = false
  and j.company_id is not null
  and exists (select 1 from companies c where c.id = j.company_id and c.verified);
