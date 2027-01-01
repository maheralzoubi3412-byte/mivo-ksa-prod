// Service worker الخاص بنسخة الويب.
//
// لماذا واحد خاص بنا: منذ Flutter 3.41 صار flutter_service_worker.js مجرّد
// شيم يلغي تسجيل نفسه عند التفعيل (٧٨٤ بايت، بلا أي معالج fetch). وChrome
// يشترط service worker فيه معالج fetch ليعتبر الموقع قابلاً للتثبيت — فبلا
// هذا الملف لا يظهر زرّ «تثبيت التطبيق» أصلاً. وهو يعطينا الفتح بلا إنترنت
// في الوقت نفسه.
//
// flutter_bootstrap.js المخصّص (web/flutter_bootstrap.js) لا يمرّر
// serviceWorkerSettings، فلا يسجّل Flutter شيمه ولا يتعارك معنا على النطاق.

'use strict';

// ارفع الرقم عند أي تغيير في منطق هذا الملف — التفعيل يمسح ما قبله.
const CACHE = 'rico-v2';

/**
 * نطاق التطبيق. التطبيق مبني بـ --base-href /app/ ويُخدَم من هناك، والخادم
 * نفسه يخدم الـ API على نفس الأصل (/search و/classify و/transcribe …).
 *
 * وهنا المزلق: نطاق الـ service worker يحدّد أي **صفحات** يتحكّم بها، لا أي
 * طلبات تمرّ عليه. فصفحة تحت /app/ تمرّ كل طلباتها لنفس الأصل عبر هذا الملف،
 * بما فيها نداءات الـ API. لذا نتجاهل صراحةً كل ما هو خارج /app/ — وإلا
 * خاطرنا بخدمة ردّ API من الكاش، وهو أسوأ عطل ممكن هنا.
 */
const SCOPE = '/app/';

/** قشرة التطبيق: أقل ما يلزم ليفتح بلا شبكة. */
const SHELL = [
  '/app/',
  '/app/index.html',
  '/app/flutter_bootstrap.js',
  '/app/manifest.json',
];

self.addEventListener('install', (event) => {
  // addAll تفشل كلها إذا فشل أي عنصر، وقشرة ناقصة أفضل من تثبيت فاشل.
  event.waitUntil(
    caches
      .open(CACHE)
      .then((c) => Promise.allSettled(SHELL.map((u) => c.add(u))))
      .then(() => self.skipWaiting()),
  );
});

self.addEventListener('activate', (event) => {
  event.waitUntil(
    (async () => {
      const names = await caches.keys();
      await Promise.all(names.filter((n) => n !== CACHE).map((n) => caches.delete(n)));
      await self.clients.claim();
    })(),
  );
});

/**
 * الشبكة أولاً، والكاش لما ما في إنترنت بس.
 *
 * Flutter لا يبصم أسماء ملفاته: main.dart.js وملفات assets/ تبقى بنفس الاسم
 * في كل إصدار. فلو خدمناها من الكاش أولاً لعلق الزائر على أول نسخة فتحها.
 * و'no-cache' يسأل الخادم «تغيّر؟» ولا يعيد التنزيل: الجواب غالباً 304 فارغ.
 */
async function networkFirst(event, key, init) {
  const { request } = event;
  const cache = await caches.open(CACHE);
  try {
    const res = await fetch(request, init);
    // الردود المعطوبة أو الجزئية لا تُخزَّن، وما لم يتغيّر لا يُكتب ثانية.
    if (res.status === 200) {
      const etag = res.headers.get('etag');
      const old = await cache.match(key);
      if (!etag || old?.headers.get('etag') !== etag) {
        // امتلاء مساحة الجهاز لا يمنع فتح التطبيق.
        event.waitUntil(cache.put(key, res.clone()).catch(() => {}));
      }
    }
    return res;
  } catch {
    return (await cache.match(key)) ?? Response.error();
  }
}

self.addEventListener('fetch', (event) => {
  const { request } = event;

  // GET فقط: أي POST (رفع تسجيل صوتي، إنشاء طلب) يمرّ كما هو.
  if (request.method !== 'GET') return;

  const url = new URL(request.url);

  // أصل آخر (خرائط Google مثلاً) — لا شأن لنا به.
  if (url.origin !== self.location.origin) return;

  // خارج /app/ — الـ API ولوحات التحكم والصفحات القانونية. لا نلمسها.
  if (!url.pathname.startsWith(SCOPE)) return;

  if (request.mode === 'navigate') {
    event.respondWith(networkFirst(event, '/app/index.html'));
    return;
  }

  event.respondWith(networkFirst(event, request, { cache: 'no-cache' }));
});
