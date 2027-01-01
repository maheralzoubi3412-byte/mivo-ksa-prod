import { MarketTime } from '../common/utils/market-time.util';
import { normalizeArabic } from '../learning/constants/normalize';
import { Intent } from './intent-validation';

/** Goes last in the prompt: it changes every minute, and everything before it
 * is cached by Groq. */
export function buildTimeBlock(time: MarketTime): string {
  const now = `${time.text}${time.ramadan ? '، ورمضان' : ''}`;
  return `\n\n# الوقت الحين عند العميل
${now}. إذا سأل عن الساعة أو اليوم جاوبه من هنا. وخلّ كلامك بالـreply يناسب الوقت: فطور وفول الصبح، غدا الظهر، قهوة أو حلا العصر، عشا المسا، وآخر الليل ما تعرض شي يكون مسكّر.${
    time.ramadan ? ' وبرمضان: الفطور هو وجبة المغرب، والسحور آخر الليل، وما تعرض أكل ولا قهوة للحين قبل المغرب.' : ''
  }
الوقت ما يغيّر الفئة ولا rank ولا openNow.`;
}

const HUNGRY = /^(?:(?:انا|والله|كتير|مره|صرت)\s+)*(?:جوعان|جعان|جيعان|جوعانه|جعانه|جيعانه|ميت جوع|ميت من الجوع|ميته من الجوع|بدي اكل|بدي اتغدي|ابي اكل|ابغي اكل|ودي اكل|ابي اتغدي|نفسي اكل)(?:\s+(?:كتير|مره|حيل|والله|الحين|هلا|هلق|جدا|موت))*$/u;
const RAMADAN_MEALS = new Set(['فطور', 'افطار', 'سحور']);

/** "جوعان" at eight in the morning means breakfast. In Ramadan "فطور" is a full
 * dinner at sunset, and searching for breakfast places would miss it. */
export function applyMealTime(intents: Intent[], message: string, time: MarketTime): Intent[] {
  return intents.map((intent) => {
    if (intent.kind !== 'place' || intent.category !== 'restaurant') return intent;
    if (time.ramadan) return intent.keyword && RAMADAN_MEALS.has(normalizeArabic(intent.keyword)) ? { ...intent, keyword: null } : intent;
    const bare = !intent.keyword && !intent.brandHint && HUNGRY.test(normalizeArabic(message));
    return bare && time.part === 'الصبح' ? { ...intent, keyword: 'فطور' } : intent;
  });
}
