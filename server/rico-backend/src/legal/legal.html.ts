// تصيير الصفحتين القانونيتين إلى HTML مكتمل على الخادم.
//
// بلا React وبلا أي <script>: ما يصل المتصفح هو النص نفسه. هذا هو الشرط
// الذي سقط عليه الإصدار السابق — مراجع المتجر يقرأ المصدر الخام فقط.
//
// الأنماط مضمّنة في <style> لا في ملف خارجي، حتى لا تعتمد الصفحة على أي
// أصل آخر قد يفشل جلبه أو يُحجب عن المراجع.

import {
  APP_NAME,
  BANNED,
  COLLECTED,
  CONTACT_EMAIL,
  DELETED_KEPT,
  DELETED_NOW,
  DELETION_STEPS,
  ENFORCEMENT,
  LAST_UPDATED,
  PARTNERS,
  RETENTION,
  RIGHTS,
} from './legal-content';

/**
 * هروب محارف HTML. المحتوى عندنا ثابت لا مُدخَل من مستخدم، لكن الهروب يبقى
 * صحيحاً بحد ذاته: لو صار النص يوماً قابلاً للتحرير من لوحة التحكم، لا يتحوّل
 * ذلك إلى ثغرة حقن صامتة.
 */
function esc(s: string): string {
  return s
    .replace(/&/g, '&amp;')
    .replace(/</g, '&lt;')
    .replace(/>/g, '&gt;')
    .replace(/"/g, '&quot;');
}

const STYLE = `
  :root { color-scheme: light dark; }
  * { box-sizing: border-box; }
  body {
    margin: 0;
    padding: 24px 16px 64px;
    background: #f6f8f8;
    color: #16302f;
    font: 16px/1.9 -apple-system, BlinkMacSystemFont, "Segoe UI", Tahoma, Arial, sans-serif;
  }
  main {
    max-width: 760px;
    margin: 0 auto;
    background: #fff;
    border-radius: 16px;
    padding: 32px 28px;
    box-shadow: 0 1px 3px rgba(0,0,0,.08);
  }
  h1 { font-size: 26px; margin: 0 0 4px; color: #0f766e; }
  h2 { font-size: 18px; margin: 28px 0 10px; color: #0f766e; }
  .updated { color: #5b7271; margin: 0 0 24px; font-size: 14px; }
  ul { padding-inline-start: 22px; margin: 10px 0; }
  li { margin: 6px 0; }
  .item {
    background: #f1f6f5;
    border-radius: 10px;
    padding: 14px 16px;
    margin-top: 10px;
  }
  .item strong { color: #0f766e; }
  a { color: #0f766e; }
  footer { max-width: 760px; margin: 20px auto 0; font-size: 14px; color: #5b7271; text-align: center; }
  @media (prefers-color-scheme: dark) {
    body { background: #0f1716; color: #e3edec; }
    main { background: #16211f; box-shadow: none; }
    .item { background: #1d2c2a; }
    h1, h2, .item strong, a { color: #5eead4; }
    .updated, footer { color: #93a9a7; }
  }
`;

/** هيكل الصفحة. `lang` و`dir` مضبوطان — المراجع يتحقق من قابلية القراءة. */
function page(title: string, body: string): string {
  return `<!doctype html>
<html lang="ar" dir="rtl">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>${esc(title)} — ${esc(APP_NAME)}</title>
<meta name="description" content="${esc(title)} لتطبيق ${esc(APP_NAME)}">
<meta name="robots" content="index, follow">
<style>${STYLE}</style>
</head>
<body>
<main>
${body}
</main>
<footer>${esc(APP_NAME)}</footer>
</body>
</html>
`;
}

const li = (xs: string[]) => xs.map((x) => `<li>${esc(x)}</li>`).join('\n');

export function privacyHtml(): string {
  const collected = COLLECTED.map(
    (c) => `<div class="item"><strong>${esc(c.title)}</strong><div>${esc(c.body)}</div></div>`,
  ).join('\n');

  const partners = PARTNERS.map(
    (p) => `<li><strong>${esc(p.name)}</strong> — ${esc(p.why)}</li>`,
  ).join('\n');

  return page(
    'سياسة الخصوصية',
    `<h1>سياسة الخصوصية</h1>
<p class="updated">آخر تحديث: ${esc(LAST_UPDATED)}</p>

<p>${esc(APP_NAME)} تطبيق يدلّك على أقرب مكان وأفضل عرض حسب موقعك. هذي الصفحة تقول بالضبط أي بيانات نجمعها، ليش، ومين غيرنا يشوفها. ما نبيع بياناتك لأي جهة، وما في أي شبكة إعلانات ولا أداة تتبّع داخل التطبيق.</p>

<h2>أي بيانات نجمع</h2>
${collected}

<h2>مين غيرنا يشوفها</h2>
<p>ما نشارك بياناتك إلا مع مزوّدي الخدمات اللي يشغّلون التطبيق، وبالقدر اللازم لشغلهم فقط:</p>
<ul>
${partners}
</ul>
<p>وإذا طلبت من محل، يشوف المحل اسمك ورقمك وطلبك — هذا كل اللي يصله. ما في أي مشاركة مع وسطاء بيانات ولا معلنين.</p>

<h2>كم نحتفظ فيها</h2>
<ul>
${li(RETENTION)}
</ul>

<h2>حقوقك</h2>
<ul>
${li(RIGHTS)}
</ul>
<p>حذف الحساب يشيل: حسابك، بطاقتك المهنية وصورتك وسيرتك الذاتية، كل الطلبات المهنية اللي أرسلتها أو وصلتك، وكل جلساتك. ويُلغي أي طلب شراء للحين ما خلص عشان ما يبقى محل ينتظرك.</p>

<h2>أمان بياناتك</h2>
<p>كل الاتصال بين التطبيق وخادمنا مشفّر (HTTPS). كلمات المرور تُخزَّن مُجزَّأة لا نصاً، ورمز دخولك محفوظ بمخزن المفاتيح المشفّر في جهازك. مفاتيح الخدمات الخارجية كلها على الخادم — التطبيق نفسه لا يحمل أي مفتاح.</p>

<h2>الأطفال</h2>
<p>التطبيق ليس موجّهاً لمن هم دون ١٣ سنة، وما نجمع بيانات عنهم عن قصد.</p>

<h2>المحتوى الذي ينشره المستخدمون</h2>
<p>البطاقات المهنية والتقييمات يكتبها مستخدمون. نرفض النص المسيء قبل نشره، وأي محتوى مخالف تقدر تبلّغ عنه من داخل التطبيق ونراجعه خلال ٢٤ ساعة، وتقدر تحظر صاحبه نهائياً. القواعد كاملة في <a href="/terms">شروط الاستخدام</a>.</p>

<h2>تواصل معنا</h2>
<p>لأي سؤال عن خصوصيتك أو طلب يخص بياناتك: <a href="mailto:${CONTACT_EMAIL}">${CONTACT_EMAIL}</a><br>
للإبلاغ عن محتوى مخالف: <a href="mailto:${CONTACT_EMAIL}">${CONTACT_EMAIL}</a></p>`,
  );
}

export function termsHtml(): string {
  return page(
    'شروط الاستخدام',
    `<h1>شروط الاستخدام</h1>
<p class="updated">آخر تحديث: ${esc(LAST_UPDATED)}</p>

<p>باستخدامك ${esc(APP_NAME)} فإنك توافق على هذي الشروط. إذا ما توافق عليها، لا تستخدم التطبيق.</p>

<h2>الخدمة</h2>
<p>${esc(APP_NAME)} يدلّك على أماكن وعروض وأصحاب مهن قريبين منك، ويوصّل طلبك للمحل. نحن وسيط عرض وتوصيل طلب فقط: ما نبيع ولا نوصّل ولا نحصّل أي مبلغ، والاتفاق على السعر والتسليم والجودة بينك وبين المحل أو صاحب المهنة مباشرة. المعلومات المعروضة تصل من المحلات ومن مصادر خارجية، وقد تتغيّر أو تكون غير دقيقة.</p>

<h2>حسابك</h2>
<p>أنت مسؤول عن صحة بياناتك وعن المحافظة على كلمة مرورك. لا تنشئ حساباً باسم غيرك. تقدر تحذف حسابك في أي وقت من داخل التطبيق، ويُنفَّذ الحذف فوراً.</p>

<h2>المحتوى الممنوع — بلا تسامح</h2>
<p><strong>ما في أي تسامح مع المحتوى المسيء ولا مع المستخدم المسيء.</strong> كل ما تنشره — بطاقتك المهنية، وصف شغلك، تعليقك على طلب — لازم يخلو من:</p>
<ul>
${li(BANNED)}
</ul>

<h2>كيف نطبّق هذا</h2>
<ul>
${li(ENFORCEMENT)}
</ul>
<p>للإبلاغ عن محتوى خارج التطبيق: <a href="mailto:${CONTACT_EMAIL}">${CONTACT_EMAIL}</a></p>

<h2>ملكية ما تنشره</h2>
<p>ما تنشره يبقى ملكك. بنشره تعطينا إذناً بعرضه داخل التطبيق لمن يبحث عن مهنتك أو يقرأ تقييمات المحل، ويسقط هذا الإذن عن المحتوى الذي تحذفه أو الذي يُحذف بحذف حسابك.</p>

<h2>حدود المسؤولية</h2>
<p>الخدمة تُقدَّم كما هي. لا نضمن دقة أي معلومة عن محل أو صاحب مهنة، ولا نتحمّل مسؤولية أي اتفاق أو خلاف أو ضرر ينشأ بينك وبين طرف تعرّفت عليه عبر التطبيق. مسؤوليتنا تقتصر على تشغيل الخدمة بحسن نية ومعالجة البلاغات.</p>

<h2>تعديل الشروط</h2>
<p>قد نعدّل هذي الشروط، وتاريخ آخر تحديث مكتوب أعلى الصفحة. استمرارك باستخدام التطبيق بعد التعديل يعني موافقتك عليه.</p>

<h2>تواصل معنا</h2>
<p><a href="mailto:${CONTACT_EMAIL}">${CONTACT_EMAIL}</a><br>
<a href="/privacy">سياسة الخصوصية</a></p>`,
  );
}

/**
 * صفحة حذف الحساب — الرابط الذي يُدرَج في حقل «Account deletion» بـ Play
 * Console. يجب أن يصفها المراجع من غير تثبيت التطبيق ومن غير تسجيل دخول.
 */
export function deleteAccountHtml(): string {
  const steps = DELETION_STEPS.map((x) => `<li>${esc(x)}</li>`).join('\n');
  return page(
    'حذف الحساب',
    `<h1>حذف حسابك وبياناتك</h1>
<p class="updated">آخر تحديث: ${esc(LAST_UPDATED)}</p>

<p>تقدر تحذف حسابك وكل بياناتك في أي وقت من داخل التطبيق، بدون ما تراسل أحد وبلا انتظار موافقة.</p>

<h2>الخطوات</h2>
<ol>
${steps}
</ol>

<h2>وش ينحذف فوراً</h2>
<ul>
${li(DELETED_NOW)}
</ul>

<h2>وش يبقى ــ وليش</h2>
<ul>
${li(DELETED_KEPT)}
</ul>

<h2>إذا ما تقدر توصل للتطبيق</h2>
<p>إذا فقدت الوصول لحسابك أو ما عندك التطبيق، أرسل لنا من نفس البريد المسجّل على
<a href="mailto:${CONTACT_EMAIL}">${CONTACT_EMAIL}</a> واكتب «حذف حسابي».
ننفّذ الطلب خلال ٣٠ يوم كحد أقصى، ونأكّد لك بالبريد لما يخلص.</p>

<p><a href="/privacy">سياسة الخصوصية</a> · <a href="/terms">شروط الاستخدام</a></p>`,
  );
}
