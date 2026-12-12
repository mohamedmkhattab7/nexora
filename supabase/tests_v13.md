# Tests for v13 (run on a test project, after 0012_company_members_featured.sql)

1. CV notice: a company opens an applicant's CV from Applicants. The engineer gets "<company> فتحت سيرتك الذاتية." once. Opening again adds no second notice.
2. Counter: My Company shows "Contact requests this month: used of limit . left" with a bar. Accept one request, refresh: used goes up by 1. Without an office plan the line is hidden.
3. Digest: as a verified engineer with skills, open the profile from a verified company account (profile view) and publish a job with a matching skill. Run `select public.weekly_engineer_digest();` in the SQL editor: one notification, with both numbers. An engineer with 0 views and 0 matches gets nothing.
4. Matches after posting: post a job with a skill. After the success message the "Matching engineers" screen lists verified engineers with that skill. "Request contact" sends it; "Skip" opens My Jobs. No match: the screen does not appear.
5. Paid featured: post a job with Featured = Yes while the company has credits: one wallet row with reason 'featured' appears (delta = minus credit cost, or 0 while the office plan still has featured jobs). featured_until = today + 7. The job is shown first in Jobs after approval and its push goes to matching engineers (ordinary matches are silent).
   - Not enough credits: the job is NOT created and no wallet row is written.
   - Run `select public.expire_featured();` after setting featured_until to yesterday: featured turns off. The next post still counts the earlier featured rows of the month (no free featured jobs).
   - Admin > Paid featured jobs > Remove featured: featured off, no wallet row added (no automatic refund).
6. Team member: a verified engineer opens Profile > Post a job for my team, writes the company name, sends the request. Admin > Team requests shows it. Approve: the engineer gets a notification, Post a job works, the job shows under My Jobs and the credits used are the company's.
7. Seats: with a plan that has users = 2 and 2 approved members, the third request shows "Seats are full" in Admin; calling approve_member shows "Your plan covers 2 users.". Two admins approving the last seat at the same moment: only one succeeds. A company with 3 of 3 seats can still post jobs (post_job does not count seats).
8. Featured count source: after the cron clears featured_until, `select count(*) from wallet_transactions where reason='featured' and company_id=...` still counts this month.
