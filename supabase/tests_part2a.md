# اختبارات الجزء 2 (أ) (تنفيذ يدوي بعد v11)

1. مهندس غير موثق: search_engineers ما بترجعوش، apply_job بترجع 'Verify your account to apply.'، وبيجيله إشعار 'Verify your account to apply and appear to companies.' (مرة واحدة كل 3 أيام).
2. مهندس موثق: بيظهر في search_engineers، apply_job بتنجح، وسيرته بتفتح للشركة اللي قدّم عندها (view_cv / get_cv_access).
3. HR مرفوض (Rejected أو Resubmission Required): hr_resubmit('https://linkedin.com/...') بترجع verified='Pending Review' وبتحفظ اللينك. لينك مش لينكد إن بيترفض. HR موثّق أو مهندس بيستدعيها بيترفض.
4. الفلاتر: p_looking=true / p_available='now' / p_relocate=true كل واحد لوحده وبالتركيب، والنتايج بترتّب بـ looking الأول.
5. الحساب المعلّق: search_engineers بترجع []، وapply_job وsubmit_verification وhr_resubmit بيرجعوا 'Your account is suspended.'، وlog_job_view وlog_profile_view ما بيسجلوش حاجة.
6. get_public_job بـanon: بترجع الوظيفة المنشورة غير المنتهية، وselect مباشر من جدول jobs بـanon لسه مقفول.
7. submit_verification: نوع غلط، أو path في فولدر مستخدم تاني، أو ملف مش موجود في bucket verification، أو الحالة Pending Review/Verified، أو الحساب HR => كلهم بيترفضوا. النجاح بيحط verify_path وverify_name (= نوع المستند) وverified='Pending Review'.
8. وظيفة منتهية (expires_on قبل النهارده): apply_job بترجع 'This job is closed.' حتى لو open و published.
9. protect_profile: مهندس بيحاول يغيّر company_id أو role أو suspended أو verified='Verified' من حسابه => القيم ما بتتغيرش. الأدمن بيقدر.
10. بعد ما الأدمن يوثّق مهندس: verify_path وverify_name بيتفضوا والمسار بيظهر في verification_cleanup (الملف نفسه بيتمسح من Storage في الجزء ب).
11. العدّادات: log_job_view من صاحب الوظيفة أو شركتها ما بيسجلش. من مهندس تاني بيسجل مرة كل ساعة. log_profile_view بيسجل من HR موثّق على مهندس موثّق بس.
12. rollup_stats: سجلات أقدم من 30 يوم بتتحول لصفوف في stats_daily وبتتمسح من الجداول التفصيلية، وتشغيلها مرتين ما بيضاعفش الأرقام.

ملاحظة: نفّذنا الاختبارات 1 و2 و4 و5 و7 و8 و10 و11 و12 على داتابيز Postgres تجريبية (بدل auth/storage بنسخ بسيطة)، لكن لازم تعيدها على Supabase الحقيقي بعد تشغيل v11.
