# اختبارات الجزء الأول (تنفيذ يدوي بعد v10)

1. الوظيفة المجانية: أول وظيفة في الشهر لنفس الشركة => is_free = true وما بيتخصمش كريدت. التانية => wallet فيه -1 (job_post).
2. وظيفة من غير رصيد => post_job بيرجع 'No job credits.'.
3. طلب تواصل: HR موثّق بيبعت request_contact على مهندس موثّق (شركة فيها office plan) => رصيد -1 (contact_reserve). المهندس بيرد respond_contact(accept) => الرقم يظهر للشركة (contacts) ولشركة تانية لأ.
4. طلب مرفوض أو منتهي => wallet +1 (refund).
5. 4 طلبات في 7 أيام لنفس المهندس من شركات مختلفة => الرابع بيترفض (3 pending max).
6. وظيفة بعد 30 يوم: get_public_job بيرجع ok=false، وjobs read ما بترجعهاش للعامة، و company_archive بيرجعها مع عدد المتقدمين.
7. الشركة بتفتح سير متقدميها (view_cv / get_cv_access) بلا حد. سيرة مهندس من الدليل بدون طلب مقبول => get_cv_access بيرجع ok=false.
8. تعديل سعر باقة من لوحة الأدمن (Plans & company credits) => الشاشة بتقرا السعر من جدول plans بدون build جديد.

ملاحظة: أي اختبار بيفشل بسبب نص الرسالة مش بسبب الداتابيز، بص على الـwallet_transactions وcontact_requests الأول.
