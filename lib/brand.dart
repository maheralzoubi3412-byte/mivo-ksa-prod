/// هوية التطبيق، وعنوان الخادم الذي يخدمه.
///
/// تُحدَّد وقت البناء لا بتعديل الملف.
///
/// ```sh
/// # على الخادم المنشور (الافتراضي)
/// flutter build apk
///
/// # تجربة محلية: localhost لـ iOS Simulator وسطح المكتب،
/// # و10.0.2.2 لمحاكي أندرويد (localhost داخل المحاكي يشير لنفسه لا لجهازك)
/// flutter run --dart-define=RICO_API=http://localhost:3000
/// flutter run --dart-define=RICO_API=http://10.0.2.2:3000
/// ```
///
/// الاسم المعروض ما يجي من هنا: الخادم يملك خرائط slug ← اسم (انظر
/// brands.ts) عشان إضافة نسخة جديدة ما تحتاج إصدار تطبيق جديد للنسخ القديمة.
class Brand {
  const Brand._();

  /// المعرّف المرسل مع كل نداء تصنيف/صياغة/تحويل صوتي.
  ///
  /// الخادم يقرأه ليعرف باسم مين يردّ، وبأي لهجة، وفي أي بلد يبحث.
  static const String slug = String.fromEnvironment(
    'RICO_BRAND',
    defaultValue: 'rico',
  );

  /// جذر الخادم الذي تنادي عليه كل خدمات التطبيق.
  ///
  /// كان مكتوباً حرفياً في أربعة عشر ملف خدمة، فالتبديل لخادم آخر — أو
  /// للتجربة المحلية — كان أربعة عشر تعديلاً يدوياً ونسيان واحد منها يعني
  /// تطبيقاً ينادي خادمين في وقت واحد. بلا خط مائل في النهاية.
  static const String apiBaseUrl = String.fromEnvironment(
    'RICO_API',
    defaultValue: 'https://app.mivoksa.tech',
  );

  /// رمز العملة كما يُلحق بكل سعر يقرأه العميل.
  static const String currency = 'ر.س';
}
