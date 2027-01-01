import { validateIntentForTest } from '../classify.service';
import { keywordClassify } from './keyword-classifier';
import { correctTypos, isJustTheCategory, isOneSlip } from './typo';

describe('isOneSlip', () => {
  it.each([
    ['مطعم', 'مطغم', true],
    ['مطعم', 'مطعن', true],
    ['صيدليه', 'صديليه', true],
    ['سباك', 'سبااك', true],
    ['مطعم', 'مطعم', false],
    ['مطعم', 'مطبخ', false],
    ['سباك', 'شباكي', false],
  ])('%s / %s → %s', (a, b, expected) => expect(isOneSlip(a, b)).toBe(expected));
});

describe('misspelled requests', () => {
  const read = (m: string) => keywordClassify(m).map((i) => i.profession ?? i.category);

  it.each([
    ['اقرب مطعن', 'restaurant'],
    ['بدي مطغم رخيص', 'restaurant'],
    ['صديلية قريبة', 'pharmacy'],
    ['وين اقرب صديلية', 'pharmacy'],
    ['بدي سبلك', 'plumber'],
    ['wen a2rab saydaleye', 'pharmacy'],
  ])('%s → %s', (message, expected) => expect(read(message)).toEqual([expected]));

  it.each(['وين السباق اليوم', 'بدي نجاح', 'بدي شباك', 'وين المطلع', 'بدي حلال'])('leaves a real word alone: %s', (message) => {
    expect(correctTypos(message)).toBe(message);
  });
});

describe('a keyword that is only the category', () => {
  it.each([['مطغم', 'restaurant'], ['مطعم', 'restaurant'], ['صديلية', 'pharmacy']])('%s says nothing in %s', (k, c) => {
    expect(isJustTheCategory(k, c)).toBe(true);
    expect(validateIntentForTest({ kind: 'place', category: c, rank: 'cheapest', keyword: k })?.keyword).toBeNull();
  });

  it.each([['منسف', 'restaurant'], ['مطبق', 'restaurant'], ['عائلي', 'restaurant'], ['خبز', 'bakery'], ['مطعم', 'cafe']])('%s stays in %s', (k, c) => {
    expect(isJustTheCategory(k, c)).toBe(false);
  });
});
