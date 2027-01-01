import { normalizeArabic } from '../../learning/constants/normalize';
import { NUMBERS } from './order-parser';

// "مطعم مندي رخيص وفاتح هلأ وتقييمه منيح وتحت ٥ دنانير": one order to sort by,
// and conditions on top of it. Numbers and "فاتح" are read here rather than by
// the model — a budget misread by a digit is a wrong answer that looks right —
// and the model fills in only what these patterns don't cover.

export interface SearchConditions {
  openNow?: boolean;
  /** 1–5. */
  minRating?: number;
  /** In riyals. */
  maxPrice?: number;
  /** Metres. */
  maxDistance?: number;
}

/** What people mean by "تقييمه منيح" when they give no number. */
const GOOD_RATING = 4;

/** Budgets run higher in riyals than baskets do in pieces. */
const AMOUNTS = new Map([...NUMBERS, ...Object.entries({
  خمسطعش: 15, ستين: 60, سبعين: 70, ثمانين: 80, تمانين: 80, تسعين: 90, ميه: 100, مئه: 100, ميتين: 200, مئتين: 200,
  ثلاثميه: 300, تلاتميه: 300, اربعميه: 400, خمسميه: 500, الف: 1000,
}).map(([word, n]): [string, number] => [normalizeArabic(word), n])]);
const words = [...AMOUNTS.keys()].sort((a, b) => b.length - a.length).join('|');
const NUM = String.raw`(\d+(?:pt\d+)?|${words}|نص|نصف|ربع)`;
/** An amount is read only in riyals: "تحت ٥ دنانير" is not five riyals.
 * PAIR and ONE are the amounts said without a number ("ريالين"). */
const RIYAL = '(?:ريال|ريالات|ريالا|ر ?س|sar|sr|riyals?)';
const PAIR = 'ريالين';
const ONE = 'ريال';
const OTHER_MONEY = '(?:دينار|دنانير|دينارات|دينارين|ليره|ليرات|ليرتين|درهم|دراهم|دولار|جنيه|jd|jds|jod|usd|aed)';
// With the و that strings conditions together ("رخيص وفاتح وتقييمه منيح").
const START = String.raw`(?<=^|\s)و?`;
const END = String.raw`(?=\s|$)`;
const LIMIT = '(?:تحت|دون|ب?اقل من|ما (?:ي|ت)زيد عن|ما (?:ي|ت)تعدي|ما (?:ي|ت)تجاوز|ب?حدود|لحد|ميزانيتي|ميزانيه|بسعر|سعره|سعرها|حدي)';
const re = (source: string) => new RegExp(START + source + END, 'u');

const numberOf = (raw: string): number | null => {
  if (raw === 'نص' || raw === 'نصف') return 0.5;
  if (raw === 'ربع') return 0.25;
  const value = AMOUNTS.get(raw) ?? Number(raw.replace('pt', '.'));
  return Number.isFinite(value) && value > 0 ? value : null;
};

const KM = '(?:كيلو|كيلومتر|كيلومترات|كم|km)';
const METRE = '(?:متر|امتار|م)';
// "ما بدي ابعد من ٢ كيلو" sets a limit; "بدي ابعد من ٢ كيلو" does not.
const NO_FURTHER = String.raw`(?:ما|مش|مو|لا|بلا|بدون)\s(?:\S+\s){0,3}?(?:ابعد|اكثر|اكتر) من`;
const DISTANCE = re(String.raw`(?:${NO_FURTHER}|ضمن|خلال|ب?حدود|ب?اقل من|علي بعد|ب?مسافه)\s(?:${NUM}\s?)?(${KM}|${METRE})(\sونص)?`);

const RATING_NUMBER = re(String.raw`(?:تقييم\p{L}*\s(?:(?:يكون|بيكون)\s)?(?:(?:فوق|اعلي من|اكثر من|اكتر من|(?:مش|مو) اقل من|ما يقل عن|من)\s)?|(?:فوق|اعلي من|اكثر من|اكتر من)\s(?=\S+\sنجوم))([1-5](?:pt\d)?|${words})(?:\sنجوم)?`);
const RATING_WORD = re(String.raw`تقييم\p{L}*\s(?:(?:يكون|بيكون)\s)?(?:منيح|زين|عالي|حلو|ممتاز|كويس|قوي|مرتفع|جيد)\p{L}*`);

const MONEY_LIMIT = re(String.raw`${LIMIT}\s(?:ال)?${NUM}(?:\s?${RIYAL})?(?!\s?(?:${KM}|${METRE}|دقيقه|دقايق|دقائق|نجوم|${OTHER_MONEY}|سنه|سنين|شخص|اشخاص)${END})`);
const MONEY_HELD = re(String.raw`(?:معي|معاي|معنا|معيش غير|ب)\s?(?:(?:بس|غير)\s)?${NUM}\s?${RIYAL}`);
const MONEY_WORD = re(String.raw`(?:${LIMIT}|معي|معاي|معنا)\s(?:(?:بس|غير)\s)?(${PAIR}|${ONE})`);

// Not "فاتح جديد" (newly opened), "مفتوح بكرا", or "مش فاتح".
const OPEN = re(String.raw`(?<!(?:مش|مو|ما|كان|كانت)\s)(?:ال)?(?:فاتح|فاتحه|فاتحين|مفتوح|مفتوحه|مفتوحين|مناوب|مناوبه|open)(?!\s(?:جديد|جديده|بكرا|بكره|يوم|الجمعه|الصبح|لبعد|للساعه))`);

export interface ConditionsRead {
  conditions: SearchConditions;
  /** The message without the phrases the numbers came from, so "اقل من ٢ كيلو"
   * is not taken for "the cheapest". */
  rest: string;
}

export function readConditions(message: string): ConditionsRead {
  // normalizeArabic drops the point of "4.5" with the rest of the punctuation.
  let text = normalizeArabic(message.replace(/([0-9٠-٩])[.٫]([0-9٠-٩])/g, '$1pt$2'));
  const conditions: SearchConditions = {};
  const take = (pattern: RegExp): RegExpExecArray | null => {
    const m = pattern.exec(text);
    if (m) text = `${text.slice(0, m.index)} ${text.slice(m.index + m[0].length)}`.replace(/\s+/g, ' ').trim();
    return m;
  };

  const distance = take(DISTANCE);
  if (distance) {
    const amount = (distance[1] ? numberOf(distance[1]) : 1) ?? 0;
    const metres = (amount + (distance[3] ? 0.5 : 0)) * (new RegExp(`^${KM}$`).test(distance[2]) ? 1000 : 1);
    if (metres >= 100 && metres <= 50000) conditions.maxDistance = metres;
  }

  const stars = take(RATING_NUMBER);
  const rating = stars ? numberOf(stars[1]) : null;
  if (rating !== null && rating <= 5) conditions.minRating = rating;
  else if (take(RATING_WORD)) conditions.minRating = GOOD_RATING;

  const money = take(MONEY_LIMIT) ?? take(MONEY_HELD);
  const amount = money ? numberOf(money[1]) : null;
  if (amount !== null) conditions.maxPrice = amount;
  else {
    const word = take(MONEY_WORD);
    if (word) conditions.maxPrice = word[1].endsWith('ين') ? 2 : 1;
  }

  if (OPEN.test(text)) conditions.openNow = true;
  return { conditions, rest: text };
}
