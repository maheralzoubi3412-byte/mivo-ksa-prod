import { applyConditions } from './apply-conditions';
import { Intent, validateIntent } from './intent-validation';
import { keywordClassifyInContext } from './fallback/keyword-classifier';

const place = (over: Record<string, unknown> = {}) => validateIntent({ kind: 'place', category: 'restaurant', rank: 'nearest', ...over })!;
const one = (message: string, over = {}, history: { role: string; content: string }[] = []) => applyConditions([place(over)], message, history)[0];

describe('applyConditions', () => {
  it('keeps every wish, and leaves old app builds the one they read', () => {
    expect(one('مطعم مندي رخيص وفاتح هلأ وتقييمه منيح', { rank: 'cheapest' })).toMatchObject({ rank: 'open_now', sortBy: 'cheapest', openNow: true, minRating: 4 });
    expect(one('ارخص مطعم فاتح', { rank: 'open_now' })).toMatchObject({ rank: 'open_now', sortBy: 'cheapest' });
  });

  it('adds nothing to a plain search', () => {
    expect(one('اقرب مطعم')).toEqual(place());
  });

  it('does not take a distance for a price', () => {
    const intent = one('مطعم بأقل من ٢ كيلو', { rank: 'cheapest' });
    expect(intent).toMatchObject({ rank: 'nearest', maxDistance: 2000 });
    expect(intent.maxPrice).toBeUndefined();
  });

  it("corrects the model's number, and drops one nobody said", () => {
    expect(one('مطعم تحت ٥ ريالات', { rank: 'cheapest', maxPrice: 50 }).maxPrice).toBe(5);
    expect(one('مطعم رخيص', { rank: 'cheapest', maxPrice: 5 }).maxPrice).toBeUndefined();
    expect(one('بس الفاتح', { rank: 'open_now', maxPrice: 5 }, [{ role: 'user', content: 'مطعم تحت ٥ ريالات' }]).maxPrice).toBe(5);
  });

  it('reads budgets in the hundreds', () => {
    expect(one('مطعم تحت ٥٠ ريال')).toMatchObject({ rank: 'cheapest', maxPrice: 50 });
    expect(one('مطعم ميزانيتي ١٥٠٠ ريال', { maxPrice: 1500 }).maxPrice).toBe(1500);
  });

  it('leaves two searches to the model', () => {
    const intents = [place({ rank: 'cheapest' }), place({ category: 'pharmacy', rank: 'open_now' })] as Intent[];
    const [food, pharmacy] = applyConditions(intents, 'مطعم رخيص وصيدلية فاتحة');
    expect(food).toMatchObject({ rank: 'cheapest' });
    expect(food.openNow).toBeUndefined();
    expect(pharmacy).toMatchObject({ rank: 'open_now', openNow: true });
  });

  it('ignores out-of-range values', () => {
    expect(place({ minRating: 9, maxPrice: -1, maxDistance: '2', openNow: 'yes' })).toEqual(place());
  });

  it('works on what the keyword table understood alone', () => {
    const message = 'بدي مطعم فاتح هلأ تحت ٧ ريالات';
    expect(applyConditions(keywordClassifyInContext(message, { history: [], lastResults: null }) as Intent[], message)[0]).toMatchObject({ category: 'restaurant', openNow: true, maxPrice: 7 });
  });
});
