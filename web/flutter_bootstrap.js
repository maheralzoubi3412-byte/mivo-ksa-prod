// قالب إقلاع مخصّص. وجوده هنا يجعل Flutter يستعمله بدل القالب المولّد.
//
// الفرق الأول عن الافتراضي: لا نمرّر serviceWorkerSettings إلى load().
// الافتراضي يمرّرها فيسجّل Flutter شيمه flutter_service_worker.js — وهو منذ
// 3.41 ملف يلغي تسجيل نفسه عند التفعيل ولا يحمل معالج fetch. تسجيله يعني
// بقاء الصفحة بلا service worker فعّال، فلا يعتبرها Chrome قابلة للتثبيت،
// وقد يصطدم بتسجيلنا نحن على نفس النطاق.
//
// بدلاً عنه يسجّل index.html ملف sw.js الخاص بنا بعد أول إقلاع.

{{flutter_js}}
{{flutter_build_config}}

_flutter.loader.load();
