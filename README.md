# NEXORA v14

## اللي اتعمل
- **شاشات جديدة:** ContactRequests (للمهندس: وارد، قبول/رفض بتأكيد، وسجل)، CompanyRequests (للشركة: معلّق ومقبول ومرفوض + الرصيد)، MyCompany (الاسم، لينكد إن، الشعار، الحالة، الباقة، الرصيد)، Plans (بتقرا من جدول plans)، Archive (وظايف منتهية + متقدمينها + سيرهم)، Verify (اللي بتفتحه أزرار "Verify now").
- **HR:** MyJobs فيها تاب Archive وشارة "Free job" وتاريخ الانتهاء. PostJob بتعرض الرصيد، ولو مفيش كريدت بتعرض الباقات قبل ما تبعت. الـApplicants: التاريخ بصيغة 11 Dec 2026، واسم المتقدم سطر واحد، وزرار Email بيشتغل بالإيميل مش بالتليفون.
- **المالك:** شاشة AdminPlans (السعر، عدد الوظايف، الصلاحية، limits، إخفاء الباقة) مع بيع الباقة بتأكيد. قايمة الشركات وتوثيقها (companies.verified). طابور التوثيق بيعرض نوع المستند وبيفتحه من bucket التوثيق، وكل موافقة/رفض بتأكيد.
- **App.js:** شاشة أول تشغيل "بنجهز حسابك…" بعد 8 ثواني بتظهر رسالة وزرار Try again.
- **Auth وPostJob:** كل حقل ليه label وhelper.
- **قبل الإطلاق:**
  - لوحة الويب: اتصلّح الـtemplate literal في usersTable (كانت بتطلع SyntaxError واللوحة فاضية). اتأكدنا بـ`node --check` على السكريبت.
  - Share job: build-apk.yml بيكتب PUBLIC_SITE_URL في src/config.js تلقائياً من اسم الريبو لو كان فاضي. لـExpo Go حطه بإيدك.
  - pages.yml: بيفشل الـdeploy لو فضل __SITE_URL__ أو __APK_URL__ في job.html.
- **إصلاح عطل:** في store.js كان `searchPeople` و`ensureUser` مكتوبين اختصار جوه كائن الـapi قبل ما يتعرفوا (ReferenceError لحظة التشغيل). اتشالوا من الاختصار.
- **Edge function جديدة:** purge-verification بتمسح ملفات التوثيق من Storage بعد الموافقة (بتقرا جدول verification_cleanup من v11).

## مش متنفذ (متفق عليه إنه لاحقاً)
- جدول placements والكورسات وكود الخصم وصفحة "طوّر نفسك" (البند 4 في الخطة).
- شراء الباقة جوه التطبيق: الدفع بيتأكد بره والأدمن بيضيف الباقة.
- متقدمو وظيفة الشركة مش بيظهر رقمهم للـHR (contacts بتتفتح بالقبول بس). لو عايز الرقم يظهر للمتقدمين لازم قرار منتج وتعديل policy.

## تشغيل v12 / v13 / v14
1. 0011_verification_counters.sql لازم يكون اتشغّل، وبعده SQL الجديد (0012_company_members_featured.sql) فيه جداول وأعمدة ودوال جديدة (featured_until، company_members، العداد الشهري، digest أسبوعي، حد السيتات) — لازم يتشغّل قبل التطبيق الجديد، وبعده 0013_fixes.sql.
2. `npx supabase functions deploy purge-verification`
3. ابني APK جديد (أو شغّل Pages من Actions لو اتعدلت لوحة الويب).
4. اتبع supabase/tests_part2b.md.

---

# NEXORA v10 (الجزء الأول: النواة التجارية)

## اللي اتعمل
- **الشركات ككيان:** companies، وكل HR مربوط بشركة (يتربط تلقائياً عند التوثيق)، والوظايف مربوطة بالشركة.
- **الباقات من الداتابيز:** جدول plans. الأسعار والحدود بتتعدل من لوحة الأدمن (Plans & company credits) وبتنعكس في التطبيق.
- **الكريدت:** wallet_transactions. الوظيفة الأولى في الشهر مجانية، والباقي بخصم كريدت. الأدمن بيبيع كروت الوظايف.
- **طلبات التواصل:** الشركة بتطلب، المهندس يقبل أو يرفض. الرقم والإيميل والسيرة بيظهروا بس بعد القبول. الكريدت بيتحجز ويرجع لو اترفض أو انتهى.
- **حدود:** 3 طلبات معلّقة للمهندس في 7 أيام، وسقف يومي للشركة حسب الباقة.
- **الأرشيف:** الوظيفة بتعيش 30 يوم، وبعدها بتتشال من العامة ولسه ظاهرة للشركة.
- **الـPolicies:** الشركة بتشوف متقدميها وطلباتها، والمهندس بيشوف طلباته، والسير بتتفتح بس لمتقدم أو مقبول.
- **Cron:** انتهاء الطلبات كل ساعة، وكريدت الاشتراك الشهري يومياً.

## ملاحظات قرار (لازم تراجعها)
- الصفحة العامة للوظيفة بتعرض الوظايف المقفولة كـ"مقفولة"، زي ما في الحالات في الخطة. قواعد section 7 في الخطة كانت بتخفيها، فاخترت الحالات.
- تواصل الشركة مع المهندس بيحتاج اشتراك مكتب فعّال. بدونه الشركة مش تقدر تطلب. ده قرار منتج.
- كل طلب بيحجز كريدت، والاتصال بيتحسب لما المهندس يقبل، والرفض بيرجعه.
- شيل خاصية "شارك رقمي مع HR" من البروفايل، لأن الظهور بقى بالقبول بس.

## مش متنفذ في الجزء ده (الجزء التاني أو بعده)
- صلاحية الباقات بالتاريخ: validity_days متسجلة بس مش بتنتهي تلقائياً.
- عدّاد مشاهدات الوظيفة (job_stats بيرجع المتقدمين والحالات والأقسام بس).
- تحديد عدد المستخدمين وتصدير وإحصائيات المكتب: مسجلة في الباقة بس مش بتتفرض في الكلاينت.
- زميل في نفس الشركة بيغيّر حالة متقدم: set_status ما زالت على صاحب الوظيفة بس.
- تسعير الوظايف المميزة بيتعامل معاه الأدمن يدوياً.

## تشغيل v10
1. شغّل 0010_commercial_core.sql بعد v9 (بس).
2. npx expo install --fix (لو فيه تحديث في الحزم).
3. ابني APK جديد أو أعد تشغيل Expo Go.
4. اتبع supabase/tests_part1.md.

---

# NEXORA v8
Expo SDK 51 (React Native) + Supabase (Auth, Postgres, Storage, Edge Functions) + Expo Push. All free tiers.

## 1) Supabase (once, in this order)
1. SQL Editor: run `supabase/0001_init.sql`, `0002_push_portfolio_experience.sql`, `0003_settings_ads_packages.sql`, then **`0004_verification_avatars_saved.sql`**.
   (If you already ran v1-v3 before, run only `0004_verification_avatars_saved.sql`.)
2. Authentication > Providers > Email: turn OFF "Confirm email" while testing.
3. Edge Functions (only if not deployed yet): `cv-zip`, `send-push --no-verify-jwt`, `delete-account`.
   Secret: `WEBHOOK_SECRET`. Database Webhook on `notifications` INSERT -> `send-push` (header `x-webhook-secret`).
4. Make yourself owner: sign up in the app (Get Started > Other), then in SQL Editor:
   `update profiles set role='admin', verified='Verified' where id='<your uuid>';`
5. (Optional) Database > Extensions > enable `pg_cron`, then run `0004_verification_avatars_saved.sql` again for daily verification reminders.

## 2) Build the APK on GitHub (free, no Expo account needed)
1. Create a GitHub repo and upload ALL files of this folder (including the hidden `.github` folder).
2. Repo > Actions > "Build NEXORA APK" > Run workflow (it also runs on every push to `main`).
3. When it finishes (about 10-15 min): open the run > Artifacts > `nexora-apk` > unzip > install the `.apk`.
The APK is signed with a debug key: fine for direct install and testing, not for Google Play.

## 3) Owner web dashboard (free, GitHub Pages)
Repo > Settings > Pages > Source: GitHub Actions. Then run "Deploy admin dashboard". Login with the owner account.
It shows stats, growth chart, departments, user verification (approve / resubmit / reject), jobs, reports and ads.

## 4) Push notifications on the installed APK
In-app notifications work with no setup. System push on a standalone APK additionally needs a free Firebase project
(FCM) linked to Expo (`npx eas init` + FCM credentials). Until then push works in Expo Go only.

## Structure
- `src/store.js` data + logic. `src/screens/` Auth, Main, HR, Career, Settings, Admin, AdminTools.
- `assets/` logo, icons, splash, welcome background, department art.
- `admin-web/index.html` owner dashboard. `supabase/` SQL + functions. `.github/workflows/` APK + Pages.

## What is new in v5
- Security: HR can no longer edit featured/limit/open directly from the database API. Those actions go through server functions only.
- Job review: every HR job waits for owner approval (Owner > Business, reports & users > Jobs awaiting review).
- Skill matching: jobs list required skills (from a catalog). Engineers whose skills match get the notification and the job ranks higher for them.
- Saved searches: engineers can save a search and get notified when a matching job is approved.
- CV snapshot: each application keeps the CV that was sent. Updating your CV later does not change what HR saw.
- Featured jobs need a verified account to apply.
- Forgot password (email link) and change password in Edit profile.
- Share job button. WhatsApp to applicants opens a prefilled message.
- Profile completeness percentage.
- Reports: one report per person/job (no spam).

## Run v5 (after v4 is already set up)
1. SQL Editor: run `supabase/0005_job_review_skills.sql` only.
2. Authentication > URL Configuration: set the Site URL (used by the password reset email).
3. Redeploy nothing new: v5 uses the same functions as v4.
4. Existing jobs stay visible. New jobs wait for approval.

## What is new in v6
- Filters now run on the server with pages of 20 (Load more). The Jobs screen no longer filters the full list on the phone.
- Verification: a company must be verified to view CVs (enforced in the database).
- Saved searches: list and delete (Edit profile > Saved searches).
- University and graduation year on the profile and in the directory search.
- Company page: tap a company name on a job to see its verified profile and open jobs.
- Forgot password: enter the 6-digit code from the email, then a new password (no link needed).
- Export my data: a JSON file of everything NEXORA stores about you (Edit profile > Export my data).
- Terms of use and consent at sign-up. Terms are also in the Privacy policy screen.
- Admin activity log (who verified, suspended, approved, changed settings, assigned packages).
- Owner overview: totals and new users/jobs this week.
- HR: CVs reviewed count per job, Duplicate job, Edit job from the applicants screen, Export CSV of applicants.

- Onboarding: 3 screens shown once on first launch (skip / next / get started).

## Run v6 (after v5 is set up)
1. SQL Editor: run `supabase/0006_university_cv_gate.sql` only.
2. Deploy the new function: `npx supabase functions deploy export-data`.
3. Authentication > Email Templates > Reset password: make sure the email includes the code `{{ .Token }}`
   (the app asks for the 6-digit code, not a link).
4. Authentication > Providers > Email: you can turn "Confirm email" back ON now (the app handles the "check your email" step).
5. Authentication > URL Configuration: set the Site URL.

## Still not done (honest list)
- Arabic/English language switch and right-to-left layout (planned as its own step).
- Phone verification by SMS (costs money per SMS in most providers).
- Two-factor login for the owner account (free in Supabase, needs a setup screen).
- Crash reports and usage analytics (Sentry / PostHog have free plans; need your project keys).
- Store publishing: Google Play charges a one-time fee; Apple charges a yearly fee. Free options: APK install and the web version.
- Shareable public job pages (needs a public web page for job links).
- Portfolio image previews and a full gallery.
- Chat between HR and engineers, interview scheduling, bulk accept/reject.
- Payment gateway (Paymob / Fawry): needs a merchant account and keys.

## What is new in v7 (from the 5 review reports)
Usability and readability
- Status text darker on light backgrounds; forgot-password link readable in light mode.
- Bigger touch targets (chips, small buttons); labels and helper text on forms; multi-line fields are tall.
- Action buttons in My Jobs laid out in a 2x2 grid; applicants header wraps.
- Empty states with an icon, a reason and what to do next. Clear "not found" screens instead of blank ones.
- Theme follows the phone's light/dark setting until you pick one.
- Notifications: unread count on the bell, "Mark all as read".
- Dates read as "today / yesterday" in your local time.
- Apply asks for confirmation and shows which CV will be sent.
- Changing an applicant's status asks for confirmation. Deleting a job and suspending an account ask for confirmation.
- Friendly error text instead of raw database messages.
- If some data fails to load, the home screen shows "Try again" instead of empty lists.

Security and privacy
- Companies cannot mark an application as withdrawn (only the applicant can).
- CVs: only verified companies, the applicant's own folder, or the owner can open them. Public CVs are off by default.
- Contact sharing is off by default for new accounts.
- The verification document path is hidden from ordinary reads; the owner gets it through a function.
- ZIP download uses the same rules as viewing one CV (verified company, package limit, logged view), and sends the CV that was attached to each application.
- Previous CV files are deleted once no application points to them.
- Changing password requires the current password.
- Search text is escaped for % and _.
- Account deletion also removes profile photos.

Performance
- Realtime for notifications (replaces the 30-second full reload).
- Database indexes, including trigram search indexes for job search.
- Profile photos resized to 400px before upload.

## Run v7 (after v6 is set up)
1. SQL Editor: run `supabase/0007_privacy_defaults.sql` only.
2. Deploy again: `npx supabase functions deploy cv-zip` and `npx supabase functions deploy delete-account`.
3. Database > Replication: enable the `notifications` table for Realtime.
4. Install the new package: `npx expo install --fix` (adds expo-image-manipulator).
5. Note: CV ZIP export and existing profile data keep working; old CVs stay where applications point to them.

## Still open (not done in v7, and why)
- Session tokens in encrypted storage: the auth session can be larger than the secure-storage size limit, so it needs a tested adapter first.
- Loading only what each screen needs (the app still loads the job list globally): a larger refactor; it is the next performance step after v7.
- Streaming ZIP downloads (ZIP is still built in memory): fine for small batches; large batches need a signed download link.
- Push notifications on the installed APK need a Firebase project and your Expo project id (npx eas init).
- Suspended users can still call the database API directly; the app blocks them, but policies on read tables need an "active account" check (planned).
- Admin dashboard lists and stats query: still loads full lists; needs virtual lists and a single grouped stats query.
- Field labels were added to the settings form; other forms still rely on placeholders.

## What changed in v8 (from the review of v7)
Database
- 0008_grants_silent.sql is the one migration to run on v7. It is idempotent (safe to re-run).
- Each function is defined once there. Old files are not re-run (see supabase/RUN_ORDER.md).
- Explicit grants: only the functions the app calls are callable. remind_unverified and trigger functions are private again.
- Legacy accounts: CVs and contact sharing are set to private, and affected people get a notice.
- Profiles: column-level read grants (verification file paths are hidden from ordinary reads).
- pg_trgm moved to its own schema; search indexes use the schema-qualified operator class.
- set_status accepts only the 7 statuses and says "not found" for unknown applications.

Rule for the app: never use select('*') on profiles. Name the columns (PROFILE_COLS in src/store.js).

Security and privacy
- CV button shows for the owner or a verified company (public CV). Other engineers never see it.
- Admin web: columns named, 200 per page with Load more, verification document loaded through admin_verify_path.
- Session tokens are stored in the phone's secure storage (expo-secure-store), split into small chunks.
- Changing password asks for the current password first.

Performance
- The app loads only the people it needs (you, companies behind jobs, applicants to your jobs).
- Directory search runs on the server, 20 per page. Profile and company pages load the person when opened.
- Profile photos are cached (expo-image). The app no longer waits forever at startup (8 seconds, then the login screen).

Usability
- Status is changed from a picker sheet (7 statuses), with confirmation.
- Skill levels are chosen from chips (no tap-cycling). Package and ad removal ask for confirmation.
- Publish message reads "Submitted for review". Dates read "today / yesterday" in every list.
- Light theme has darker text and status colors. Text uses a comfortable line height.
- Forms show a label above each field (job form, sign-up).

## Run v8
1. SQL Editor: run supabase/0008_grants_silent.sql (only this file).
2. npx expo install --fix (adds expo-secure-store and expo-image).
3. Build a new APK or restart Expo Go.
4. Admin web: upload the new admin-web/index.html.

## Still open
- Skills search in the directory: the server search matches name, title, city, company, university and specialization. Skill names are not searched yet (needs a skills table).
- Jobs are still loaded globally for some screens (Home, My Jobs). Moving them to server queries is the next step.
- Admin app screens still show full lists (capped at 1000 people). Virtual lists come next.
- Public job pages for sharing links, and ZIP streaming for very large batches, are not built.
- Push on an installed APK needs your Expo project id (npx eas init) and a Firebase project for Android builds.
- Suspended users can still reach the database API directly. The app blocks them, but read policies need an "active account" check.
- Very long applicant lists (more than about 200 people for one company) can exceed the URL length of the server query; batching is needed.


## v9: public job page and growth link
1. Run the SQL as described in supabase/RUN_ORDER.md (v8 then v9) and redeploy `send-push`.
2. Run the "Deploy admin dashboard and public job page" workflow once. The page is at
   `https://<your-user>.github.io/<repo>/jobs/job.html?id=<job id>`.
3. Open `src/config.js` and set `PUBLIC_SITE_URL` to `https://<your-user>.github.io/<repo>`.
   After the next APK build, "Share job" sends that link. People without the app see title, company,
   description and a download button; people with the app can open it in the app (`nexora://job/<id>`).
4. The download button points to the newest APK, published automatically as the `latest` release by the build workflow.
   (The repository must be public for the link to work for everyone.)
Note: WhatsApp shows the same NEXORA preview card for every job link (static page). A per-job preview needs a custom domain.

## v9: search and suspension
- Engineers directory searches on the server (name, title, city, company, university, department and skills) with paging, plus a skill filter.
- A suspended account is blocked by the database itself (every policy checks `is_active()`), not only by the app screens.

## v13: what changed
- `supabase/0012_company_members_featured.sql` (بيتشغّل بعد 0011، وفيه SQL فعلاً): CV-opened notice، عداد التواصل الشهري، digest أسبوعي،
  featured مدفوع 7 أيام، أعضاء فريق بيوظفوا لشركتهم، وحد السيتات. الاختبارات: `supabase/tests_v13.md`.
- ملف الإصلاحات (`supabase/0013_fixes.sql`) بيتشغّل بعد 0012.
- New screens: Matching engineers (after posting a job) and Post a job for my team (Profile). Admin: Team requests, Remove featured.
- Credits per featured job and seats without a plan are settings (Business and users), not code.

## v14: what changed (NEXORA-fixes-short.txt)
- `supabase/0013_fixes.sql` (بعد 0012، آمن لو اتشغّل مرتين): كل دوال وسياسات الإصلاحات: drain_job_matches، membership_requests،
  حساب السيتات للستاف بس، check_cv_access (cv-zip بقى بيستخدمها — أعد رفعها: `npx supabase functions deploy cv-zip`)،
  رسم الـfeatured بيتخصم وقت الموافقة وبيتسجل في featured_requests وبيترجّع بنسبة الأيام (admin_unfeature)،
  انتهاء كريدت التواصل الفاضل أول الشهر، profiles read على قدر الحاجة، cv_public مقفول، البورتفوليو خاص افتراضي،
  صلاحية تحديث profiles بأعمدة محددة، protect_paths، cron_status وschedule_cron_jobs.
- التطبيق: كارت Scheduled jobs (cron) في AdminTools، شيل الباقات القديمة، تحذير الشركة غير الموثقة في الدليل، نصوص الخصوصية.
- الملفات اتسمّت 0001..0013 بالترتيب (المحتوى القديم ما اتغيرش، وزوّدنا drop قبل كل create policy/trigger عشان إعادة التشغيل تبقى آمنة).

## v17: بناء الـAPK على GitHub (من غير Android Studio) وتوقيع ثابت
التطبيق Expo / React Native، فالبناء بيتم بـ`expo prebuild` + Gradle جوه GitHub Actions (Capacitor مخصوص لتطبيقات الويب وما ينفعش هنا).

### أول مرة
1. اعمل repo جديد على GitHub (Private كويس)، وبعدين من فولدر `nexora`:
   `git init && git add . && git commit -m "NEXORA" && git branch -M main && git remote add origin https://github.com/<user>/<repo>.git && git push -u origin main`
2. Settings > Pages > Source: GitHub Actions (للوحة الأدمن وصفحة الوظيفة).
3. Settings > Actions > General > Workflow permissions: Read and write.
4. تبويب Actions > Build NEXORA APK (بيشتغل لوحده مع كل push على main). بعد حوالي 10-15 دقيقة تلاقي الـAPK في Releases > latest (لينك تحميل ثابت)، وملف الـAAB في Artifacts.
5. أي تعديل: `git add . && git commit -m "..." && git push` وهو بيبني نسخة جديدة. الـversionCode بيزيد لوحده.

### التوقيع
- الافتراضي: `keystore/debug.keystore` (موجود في الـrepo، مفتاح ثابت). كل APK بيتبني به بيتثبّت فوق القديم بدون حذف.
- لجوجل بلاي لازم مفتاح رسمي (بلاي بيرفض توقيع debug). اعمله مرة واحدة على جهازك:
  `keytool -genkeypair -v -keystore nexora-release.keystore -alias nexora -keyalg RSA -keysize 2048 -validity 10000`
  بعدين `base64 -w0 nexora-release.keystore` وحط النتيجة في GitHub > Settings > Secrets and variables > Actions:
  `KEYSTORE_BASE64` و`KEYSTORE_PASSWORD` و`KEY_ALIAS` و`KEY_PASSWORD`. الـworkflow بيستخدمهم تلقائياً.
- احتفظ بنسخة من `nexora-release.keystore` وكلمات السر في مكان آمن (مش في الـrepo). لو ضاع مش هتقدر تحدّث التطبيق.
- مهم: اختار المفتاح قبل ما تنشر لمستخدمين. تغيير المفتاح بعد كده معناه إن اللي منزّل النسخة القديمة لازم يحذفها ويثبّت من جديد.
  وكمان نسخة بلاي (Play App Signing) بتتوقع بمفتاح جوجل، فمين نزّل APK من GitHub مش هيقدر يحدّث من بلاي فوقها.
- ارفع الـAAB من Artifacts على Play Console (Internal testing الأول). لازم حساب Play Console (25$ مرة واحدة).

## v18: حساب الأدمن جاهز
- شغّل `supabase/0014_owner_account.sql` مرة واحدة في SQL Editor. بيعمل حساب `mmkhattab116@gmail.com` أدمن ومؤكّد الإيميل (الباسورد اللي إنت اخترته، محفوظ كـhash بس في الملف). لو الإيميل موجود قبل كده بيتحوّل لأدمن من غير ما الباسورد يتغيّر.
- لوحة الويب على جذر الموقع: `https://<اسمك>.github.io/<اسم-الـrepo>/` (مش `/admin-web/`).
- نفس الحساب بيدخل بيه التطبيق، وبتظهرلك Owner tools.
- GitHub Pages على حساب مجاني بيشتغل مع repo **Public** بس (الـPrivate محتاج خطة مدفوعة). الـrepo العام مفيهوش أسرار: مفتاح Supabase المنشور هو الـanon (عام أصلاً) والأمان في الـRLS، ومفتاح التوقيع الرسمي في Secrets.
- تغيير الإيميل أو الباسورد: Supabase > Authentication > Users. ولو غيّرت الإيميل خلّي الـprofile بنفس الـid وهيفضل أدمن.
