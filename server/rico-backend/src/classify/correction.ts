import { normalizeArabic } from '../learning/constants/normalize';

// "مو كذا قصدي" / "مش هيك قصدي": the only way to learn about a message MIVO was
// sure of and got wrong. The gap log otherwise holds only what it admitted it
// didn't understand. The app sends this text from a chip under the results;
// people also just type it.

const NOT = '(?:مش|مو|موب|مهوب)';
const THIS = '(?:هاد|هاي|هذا|هذي|ذا)';
const SO = '(?:هيك|كذا|كذه)';
const CORRECTION = new RegExp(
  '^(?:(?:لا|لاا+|يا زلمه|يا اخي|اسف|لا لا)\\s+)?(?:' +
    `${NOT}\\s+(?:${SO}\\s+|${THIS}\\s+(?:اللي\\s+)?)?(?:قصدي|قصدت|بقصد|اقصد|اقصده|اللي بقصده|اللي اقصده)|` +
    `${NOT}\\s+${THIS}\\s+(?:اللي\\s+)?(?:بدي|ابي|ابيه|ابغي|ابغاه|ابغيه|طلبته|قصدته)(?:\\s+(?:ياه|اياه|ياها))?|` +
    `ما\\s+(?:قصدت|كان قصدي|كان ${THIS} قصدي)(?:\\s+(?:${SO}|${THIS}))?|` +
    'فهمتني\\s+غلط|فهمت(?:ها)?\\s+غلط|غلط\\s+فهمت(?:ني)?' +
    `)(?:\\s+(?:يا زلمه|يا اخي|والله|${SO}))?(?=\\s|$)`,
  'u',
);

/** 'bare' when that is the whole message, 'with_more' when the customer went
 * on to say what they did mean, null when it is something else. */
export function correctionIn(message: string): 'bare' | 'with_more' | null {
  const text = normalizeArabic(message);
  const m = CORRECTION.exec(text);
  if (!m) return null;
  return text.length === m[0].length ? 'bare' : 'with_more';
}

export const ASK_AGAIN_REPLY: string = 'حقك علي 🙏 وش كان قصدك؟ قلها لي بكلمات ثانية، أو سمّ لي المكان أو الشي اللي تبيه.';

/** What the customer is made to say when their message is read again. Put in
 * their mouth, at the end: as a note in the system prompt the model agreed
 * with it and gave the same reading back. */
export function rereadRequest(misread: string, understoodAs: string): string {
  return `مو كذا قصدي${understoodAs ? `، ما أبي ${understoodAs}` : ''}. لما قلت «${misread}» كان قصدي شي ثاني.`;
}

export const REREAD_BLOCK: string = `\n\n# قراءة مرفوضة
العميل رفض جوابك على رسالته، فممنوع ترجّع نفس الفئة أو نفس نوع المحل. دوّر على معنى ثاني لنفس الكلمة: شخص يجي يشتغل بدل محل يبيع ("دهان" ممكن تكون دهّان)، أو تصليح وتركيب بدل شراء، أو غلطة إملائية. إذا طلع معنى ثاني واضح رجّعه كطلب. وإذا ما طلع، لا تخمّن: offTopic=true وnotUnderstood=false وreply فيه اعتذار قصير وسؤال واحد بخيارين أو ثلاثة محددين من كلامه.`;

type Reading = { kind: string; category?: string | null; customTag?: { value: string } | null; profession?: string | null };

/** The kind of thing an intent looks for, whatever its order or conditions. */
export const readingOf = (i: Reading): string => [i.kind, i.customTag?.value ?? i.category ?? '', i.profession ?? ''].join(':');
