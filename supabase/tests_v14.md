# Tests for v14 (run on a test project after 0013_fixes.sql)
SQL checks below were run on a local Postgres with a Supabase stub (fresh chain 0001 to 0013, then 0002 to 0013 again). Re-run them on your real project.

1. Engineer (any) calls `select drain_job_matches(10);` -> number. `select process_job_matches(10);` as a non-admin -> forbidden.
2. Engineer sends request_membership('X Co') -> no row in companies; one row in membership_requests (pending). Admin Team requests shows it. Approve -> company created, engineer gets "You can now post jobs".
3. Reject / Remove -> the membership_requests row is deleted too.
4. Seats: the owner is not counted; only recruiter/poster rows count against the plan's `users` limit.
5. Featured: post a job with Featured -> no wallet row yet, featured_requests.fee = cost (0 if the plan allowance is left). Admin approves the job, then the request -> one wallet row, featured_until = today + 7, charged_at set.
   Reject the job -> its pending featured request becomes rejected. Admin "Remove featured" 3 days before the end -> refund = round(fee * days_left / 7).
6. Contact credits left from last month are expired once on the first grant_office_credits() of the new month.
7. Profiles: an unverified engineer sees all engineers; an unverified company sees none and search_engineers returns []; a verified company sees only Verified engineers.
8. `update profiles set cv_public = true` and `set role = 'admin'` as a user -> permission denied. cv_path with another user's folder -> "Invalid CV path".
9. check_cv_access(app) as the company: returns the path, adds a cv_views row, does NOT change the application status. cv-zip uses it (redeploy the function).
10. New portfolio items start private (is_public false). Other engineers see them; companies only when the switch is on.
11. Owner tools: Scheduled jobs (cron) shows "pg_cron مش مفعّل" before the extension, then "Fix now" schedules the 7 jobs.
