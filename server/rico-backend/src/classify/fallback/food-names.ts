import { normalizeArabic } from '../../learning/constants/normalize';
import { Intent } from '../intent-validation';
import { shopRegistry } from './shop-registry';
import { isOneSlip } from './typo';

// "٢ شورما وكولل": the model is told to fix these and mostly does; the shop's
// menu is searched for the word exactly as it arrives.

const FOOD = ['كولا', 'بيبسي', 'شاورما', 'فلافل', 'برجر', 'بيتزا', 'كنافة', 'بطاطا', 'سلطة', 'زنجر', 'مسخن', 'منسف', 'فتوش', 'تبولة', 'كابتشينو', 'لاتيه', 'نسكافيه', 'عصير', 'ساندويش', 'ساندويشات', 'مناقيش', 'بروستد', 'كبسة', 'مندي', 'مظبي', 'معصوب', 'مطبق', 'برياني', 'شكشوكة', 'لقيمات'];
const FOLDED = FOOD.map((word) => ({ word, folded: normalizeArabic(word) }));
/** Real things to order, one letter from a word above. */
const REAL = new Set(['كولر', 'بطاطس', 'سلطه', 'سلطات', 'برغر', 'بيتزات', 'فلفل', 'فلافله', 'ساندويتش', 'ساندويشه', 'سندويش', 'سندويشات', 'منقوشه', 'مناقش', 'لاتي', 'عصاير', 'كنافه', 'بروست', 'بطاطه', 'كبده', 'مضبي', 'منديل', 'مطبخ'].map(normalizeArabic));

function fixWord(token: string): string {
  const [, joined, bare] = /^(و(?=\p{L}{4}))?(.*)$/u.exec(token)!;
  const folded = normalizeArabic(bare);
  if (folded.length < 4 || REAL.has(folded) || FOLDED.some((f) => f.folded === folded) || shopRegistry.isProductWord(folded)) return token;
  const close = FOLDED.filter((f) => f.folded[0] === folded[0] && isOneSlip(f.folded, folded));
  return close.length === 1 ? `${joined ?? ''}${close[0].word}` : token;
}

export function fixFoodNames(intents: Intent[]): Intent[] {
  return intents.map((i) =>
    i.orderItems?.length ? { ...i, orderItems: i.orderItems.map((o) => ({ ...o, name: o.name.split(' ').map(fixWord).join(' ') })) } : i,
  );
}
