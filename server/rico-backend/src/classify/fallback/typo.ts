import { normalizeArabic } from '../../learning/constants/normalize';

// Misspelled names of the everyday kinds of place and trade: "مطغم", "سبلك",
// "صديلية". The general fuzzy pass (keyword-classifier.ts) leaves these out
// on purpose — with thousands of keywords, a one-letter slip in a four-letter
// word lands on some other real word. Against this short list it doesn't.

const KINDS_BY_CATEGORY: Record<string, string[]> = {
  restaurant: ['مطعم', 'مطاعم'],
  cafe: ['كافيه', 'كوفي', 'مقهى'],
  pharmacy: ['صيدليه', 'صيدليات'],
  supermarket: ['سوبرماركت', 'بقاله'],
  hospital: ['مستشفى'],
  clinic: ['عياده'],
  bakery: ['مخبز'],
  hotel: ['فندق'],
};
const TRADES = ['سباك', 'نجار', 'حلاق', 'كهربائي', 'كهربجي', 'ميكانيكي', 'سمكري', 'خصوصي', 'خصوصيه'];

const fold = (s: string) => normalizeArabic(s).replace(/(\p{L})\1{2,}/gu, '$1');

const KINDS = Object.fromEntries(Object.entries(KINDS_BY_CATEGORY).map(([k, words]) => [k, words.map(fold)]));
const ALL_WORDS = [...Object.values(KINDS).flat(), ...TRADES.map(fold)];

/** Real words one slip away from a word above — never "corrected". */
const REAL_WORDS = new Set(
  ['سباق', 'سباح', 'سماك', 'شباك', 'نجاح', 'نجاه', 'تجار', 'حلال', 'حلاو', 'حلاه', 'مخبر', 'مطلع', 'مطعمه', 'كوفيد', 'كوفيه', 'عباده', 'عاده', 'عيادي', 'سكري', 'خصوصا'].map(fold),
);

/** One slip: a letter changed, added, dropped, or swapped with its neighbour. */
export function isOneSlip(a: string, b: string): boolean {
  if (a === b || Math.abs(a.length - b.length) > 1) return false;
  let i = 0;
  while (i < a.length && i < b.length && a[i] === b[i]) i++;
  if (a.length === b.length) {
    if (a.slice(i + 1) === b.slice(i + 1)) return true;
    return a[i] === b[i + 1] && a[i + 1] === b[i] && a.slice(i + 2) === b.slice(i + 2);
  }
  const [short, long] = a.length < b.length ? [a, b] : [b, a];
  return short.slice(i) === long.slice(i + 1);
}

/** The folded message with those slips fixed; unchanged when there are none.
 * A word that could be two different ones is left alone. */
export function correctTypos(text: string): string {
  return text
    .split(' ')
    .map((token) => {
      const [, prefix, bare] = /^(وال|بال|ال|و)?(.*)$/u.exec(token)!;
      if (bare.length < 4 || REAL_WORDS.has(bare) || ALL_WORDS.includes(bare)) return token;
      // Same first letter: a typo slips inside a word far more often than at
      // its start.
      const close = ALL_WORDS.filter((w) => w[0] === bare[0] && isOneSlip(w, bare));
      return close.length === 1 ? `${prefix ?? ''}${close[0]}` : token;
    })
    .join(' ');
}

/** "بدي مطغم رخيص" came back from the model as a restaurant with
 * keyword="مطغم", and the search then looked for shops *called* مطغم. A
 * keyword that is only the category's own name, misspelled or not, narrows
 * nothing. */
export function isJustTheCategory(keyword: string, category: string): boolean {
  const word = fold(keyword).replace(/^ال/u, '');
  if (word.length < 4 || REAL_WORDS.has(word)) return false;
  return (KINDS[category] ?? []).some((k) => k === word || (k[0] === word[0] && isOneSlip(k, word)));
}
