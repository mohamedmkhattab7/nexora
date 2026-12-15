# Database setup order

## Fresh install (a new Supabase project)
Run each file once, in this order, in the SQL Editor:
1. supabase/0001_init.sql
2. supabase/0002_push_portfolio_experience.sql
3. supabase/0003_settings_ads_packages.sql
4. supabase/0004_verification_avatars_saved.sql
5. supabase/0005_job_review_skills.sql
6. supabase/0006_university_cv_gate.sql
7. supabase/0007_privacy_defaults.sql
8. supabase/0008_grants_silent.sql
9. supabase/0009_suspension_search.sql
10. supabase/0010_commercial_core.sql
11. supabase/0011_verification_counters.sql
12. supabase/0012_company_members_featured.sql
13. supabase/0013_fixes.sql
14. supabase/0014_owner_account.sql  (creates the owner/admin account mmkhattab116@gmail.com; safe to run again)

(The old names were schema.sql, schema_v2.sql ... schema_v12.sql. The content of 0001 to 0012 is the same, except that every
create policy / create trigger now has a drop before it, and 0005 adds jobs.published before the policy that uses it.
0002 to 0013 can be run again safely (tested). Do NOT re-run 0001: it creates tables without "if not exists".)

## Existing database
- Already ran the old schema_v12.sql: run only 0013_fixes.sql.
- Ran up to v11: run 0012 and then 0013. Ran up to v10: run 0011, 0012, 0013.
- Ran v1 to v7: run 0008 and 0009 first, then 0010 to 0013. All are safe to run again.
- (If an earlier copy of 0008 stopped with "must be owner of extension pg_trgm", run the new 0008 again: it no longer touches the extension.)

## Dependencies (do not skip a version)
- 0013 needs 0012 (company_members, featured_until, member_company_id) and replaces many functions and policies from older files with create or replace; older files are not edited for those.
- The app reads looking, available_in and relocate from profiles: if 0011 was not run, the profile screen will not load.
- 0012 needs 0010 (companies, wallet_transactions, plans, company_subscriptions) and 0011 (profile_views).
- 0008 needs 0005 (jobs.required_skills, jobs.published, saved_searches) and 0007 (notifications.read_at).
- 0009 needs 0008 (is_verified_hr, review_job, view_cv ...) and creates job_match_queue itself.
- A database that stopped at 0004 cannot run 0008: run 0005, 0006 and 0007 first.

## Edge functions
- cv-zip (changed in 0013: it calls check_cv_access): `npx supabase functions deploy cv-zip`
- purge-verification (needs 0011): removes approved verification files. `npx supabase functions deploy purge-verification`
- send-push (skips silent notifications): `npx supabase functions deploy send-push --no-verify-jwt`

## Scheduled jobs
- Enable pg_cron (Database > Extensions), then open Owner tools > Scheduled jobs (cron) > Fix now. It schedules all seven jobs and shows what is missing.

## Rules for future changes
- Every policy must include `(select public.is_active())` (or be admin-only). That is what makes "suspended" real.
- A new function stays private until it is granted explicitly (revoke from public, anon; grant to authenticated). Edge functions use the service role: end every file with `grant execute on all functions in schema public to service_role;`.
- CV path/name are not readable from profiles. Use my_cv() (own) or get_cv_access(user) (others).
- Adding a column the app must read: add it to the profiles select grant list (the latest policy block in 0011 / 0013) and to PROFILE_COLS in src/store.js. Adding a column the user may edit: add it to the update grant in 0013 section G. In code, never use select('*') on profiles.
- Any change goes into a NEW numbered file (0014_..., ...). Policies and triggers get a drop before the create.

## Notes per version
- 0010: companies, plans, wallet, contact requests. Backfills companies from HR profiles once (safe to re-run).
- 0011: search filters, apply_job needs a verified engineer, view counters, cron nexora-rollup.
- 0012: company members, paid 7-day featured, monthly contact counter, weekly digest.
- 0013: the fixes file (see README "v14").
- 0014: creates the owner account (bcrypt hash only). If the email already exists it is just promoted to admin and its password is left alone.
- 0015: a verified company publishes a job immediately (trigger on jobs insert). Unverified accounts still cannot post.
