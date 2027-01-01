import { Intent } from './intent-validation';
import { readConditions } from './fallback/conditions';
import { sortIn } from './fallback/keyword-classifier';

const DIGITS = /[0-9٠-٩]/;
const NUMBER_WORDS = /(?:خمس|عشر|ثلاث|تلات|[اأ]ربع|ست|سبع|ثمان|تمن|تسع|دينارين|ليرتين|نيرتين|دينار|ريال|ليره|ليرة|نيرة|مي[ةه]|مئ[ةه]|نص|كيلو)/u;

/**
 * Puts the conditions in the message on the search it asks for.
 *
 * What the patterns read wins over the model. A number only the model saw is
 * kept when somebody actually said one, here or earlier in the conversation:
 * "رخيص" is not five dinars.
 *
 * [dialect] decides whose money an amount is: see readConditions.
 */
export function applyConditions(intents: Intent[], message: string, history: { role: string; content: string }[] = []): Intent[] {
  const searches = intents.filter((i) => i.kind === 'place');
  if (!searches.length) return intents;

  const { conditions, rest } = readConditions(message);
  const said = [message, ...history.filter((h) => h.role === 'user').map((h) => h.content)].join(' ');
  const saidNumber = DIGITS.test(said) || NUMBER_WORDS.test(said);

  return intents.map((intent) => {
    if (intent.kind !== 'place' || intent.referencedPosition !== null) return intent;
    const next: Intent = { ...intent };
    if (!saidNumber) {
      delete next.maxPrice;
      delete next.maxDistance;
    }
    // With two searches in one message ("مطعم رخيص وصيدلية فاتحة") only the
    // model can say which one a condition belongs to.
    if (searches.length === 1) {
      Object.assign(next, conditions);
      // "اقل من ٢ كيلو" is a distance, not a wish for something cheap.
      if (next.rank === 'cheapest' && conditions.maxDistance && !conditions.maxPrice && !sortIn(rest)) next.rank = 'nearest';
      if (next.rank === 'nearest' && conditions.maxPrice) next.rank = 'cheapest';
      if (next.rank === 'open_now') next.sortBy = sortIn(rest) ?? next.sortBy;
      if (!next.sortBy) delete next.sortBy;
    }

    // App builds in customers' hands read `rank` and nothing else. Of the two
    // wishes, a shut shop is the worse one to get wrong.
    if (next.openNow && next.rank !== 'open_now') {
      if (next.rank === 'cheapest' || next.rank === 'best_rated') next.sortBy = next.rank;
      next.rank = 'open_now';
    }
    if (next.rank === 'open_now') next.openNow = true;
    return next;
  });
}
