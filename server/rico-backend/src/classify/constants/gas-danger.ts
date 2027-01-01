// "ريحة غاز بالبيت" was answered with the nearest gas shop. A leak, or a heater
// making someone dizzy, gets what to do in the next minute — before any call
// to the model, like constants/distress.
import { normalizeArabic } from '../../learning/constants/normalize';

const CYLINDER = '(?:ال)?(?:جره|جره الغاز|اسطوانه|اسطوانه الغاز|دبه|دبه الغاز|انبوبه|انبوبه الغاز)';
const LEAK = new RegExp(
  '(?:ريحه|ريحت|رايحه|شامم|شامه|شام|اشم|نشم|بشم)\\s+(?:ريحه\\s+)?(?:ال)?غاز|' +
    '(?:تسريب|تسرب|بيسرب|بسرب|يسرب|تهريب)\\s+(?:ب?ال|من\\s+)?غاز|' +
    '(?:ال)?غاز\\s+(?:(?:عم|قاعد|جالس)\\s+)?(?:بيهرب|بهرب|يهرب|بيسرب|بسرب|يسرب|يتسرب|مسرب)|' +
    '(?:بتهرب|بيهرب|بهرب|تهرب|يهرب|بتسرب|بيسرب|بسرب|تسرب|يسرب)\\s+غاز|' +
    `${CYLINDER}\\s+(?:(?:عم|قاعده|جالسه)\\s+)?(?:بتهرب|بتسرب|تهرب|تسرب)`,
  'u',
);
/** A detector, a story, or a question about it is not a leak in the house. */
const NOT_NOW = /كاشف|جهاز|حساس|امبارح|مبارح|(?:^|\s)امس(?:\s|$)|البارح|زمان|انحلت|تصلحت|كيف اعرف/u;

const HEATER = /صوبه|الصوبه|صوبتي|مدفاه|المدفاه|دفايه|الدفايه|دفايتي|كانون|منقل|فحم|الكيزر|كيزر|سخان/u;
const POISONED = /دايخ|دايخه|دوخه|دوخت|دوختني|اختنق|مختنق|خنقتني|كتمه|مكتوم|غمي|اغمي|استفرغ|بستفرغ|غثيان|راسي\s+(?:عم\s+)?(?:بوجعني|يوجعني|يعورني|مصدع)|صداع/u;

// A wrong number costs the minute this reply is for: 998 is Civil Defence and
// 997 the ambulance, answered through the unified 911 in the regions that
// have it — so both are given.
export const GAS_LEAK_REPLY =
  '⚠️ هذا ممكن يكون تسريب غاز، تصرّف الحين:\n🚫 لا تولّع نار ولا سيجارة، ولا تضغط أي مفتاح كهربا\n🔒 سكّر الأسطوانة إذا كانت قريبة منك\n🪟 افتح الشبابيك واطلعوا كلكم برّا\n📞 ومن برّا البيت اتصل على الدفاع المدني 998، أو 911\nإذا تطمّنتوا، قل لي «أبي غاز» وأدلّك على أقرب موزّع يفحصها.';

export const FUMES_REPLY =
  '⚠️ الدوخة جنب الدفاية أو الفحم ممكن تكون من غاز يخنق وما له ريحة، لا تنتظرون:\n🚪 اطلعوا كلكم للهوا الحين\n🔥 طفّوا الدفاية وافتحوا الشبابيك\n📞 اتصل على الإسعاف 997، أو 911، خصوصاً إذا أحد نعسان أو يستفرغ\n🚫 ولا أحد ينام بالغرفة\nسلامتكم 🤍';

export function gasDangerReply(message: string): string | null {
  const text = normalizeArabic(message);
  if (NOT_NOW.test(text)) return null;
  if (LEAK.test(text)) return GAS_LEAK_REPLY;
  return HEATER.test(text) && POISONED.test(text) ? FUMES_REPLY : null;
}
