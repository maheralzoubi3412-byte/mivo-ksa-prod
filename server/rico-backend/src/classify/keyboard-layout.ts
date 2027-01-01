import { keywordClassify } from './fallback/keyword-classifier';

// "f]d l'ul" is "بدي مطعم" typed with the keyboard still on English. People on a
// computer do it daily, and no model reads it.

const ARABIC: Record<string, string> = {
  q: 'ض', w: 'ص', e: 'ث', r: 'ق', t: 'ف', y: 'غ', u: 'ع', i: 'ه', o: 'خ', p: 'ح', '[': 'ج', ']': 'د',
  a: 'ش', s: 'س', d: 'ي', f: 'ب', g: 'ل', h: 'ا', j: 'ت', k: 'ن', l: 'م', ';': 'ك', "'": 'ط',
  z: 'ئ', x: 'ء', c: 'ؤ', v: 'ر', b: 'لا', n: 'ى', m: 'ة', ',': 'و', '.': 'ز', '/': 'ظ', '`': 'ذ',
};

const TALK = /(?:^|\s)(?:مرحبا|السلام عليكم|كيفك|شكرا|يسلمو|بدي|ابي|ابغى|وين|اقرب|شو|وش)(?=\s|$)/u;

/** The message as it was meant, or as it was sent. Only when the letters spell
 * a request in Arabic and none as they stand. */
export function fixKeyboardLayout(message: string): string {
  if (!/^[\x20-\x7e]+$/.test(message) || !/[a-z]/i.test(message)) return message;
  const meant = message.toLowerCase().replace(/./g, (c) => ARABIC[c] ?? c);
  if (keywordClassify(message).length) return message;
  return TALK.test(meant) || keywordClassify(meant).length ? meant : message;
}
