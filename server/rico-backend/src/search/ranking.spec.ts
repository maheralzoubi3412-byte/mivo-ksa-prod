import { budgetFit, Conditions, Rankable, rankPlaces, storedOpenNow } from './ranking';

const place = (name: string, over: Partial<Rankable> = {}) => ({
  name,
  distanceMeters: 500,
  rating: null,
  ratingCount: null,
  priceLevel: null,
  openNow: null,
  fitsBudget: null,
  ...over,
});
const none: Conditions = { openNow: false };
const order = (places: ReturnType<typeof place>[], rank: string, c = none) => rankPlaces(places, rank, c).map((p) => p.name);

describe('rankPlaces', () => {
  it('trusts 4.7 from thousands over 5.0 from two', () => {
    const places = [place('تقييمين', { rating: 5, ratingCount: 2 }), place('معروف', { rating: 4.7, ratingCount: 3000 })];
    expect(order(places, 'best_rated')).toEqual(['معروف', 'تقييمين']);
  });

  it('takes the closer of two equally rated places, not a mediocre neighbour', () => {
    const places = [
      place('بعيد', { rating: 4.6, ratingCount: 500, distanceMeters: 2800 }),
      place('قريب', { rating: 4.6, ratingCount: 500, distanceMeters: 300 }),
      place('عادي وجنبك', { rating: 3.9, ratingCount: 500, distanceMeters: 50 }),
      place('بلا تقييم', { distanceMeters: 10 }),
    ];
    expect(order(places, 'best_rated')).toEqual(['قريب', 'بعيد', 'عادي وجنبك', 'بلا تقييم']);
  });

  it('applies every condition at once and puts unknowns after what is known to fit', () => {
    const c: Conditions = { openNow: true, minRating: 4, maxPrice: 5 };
    const fits = { openNow: true, rating: 4.3, ratingCount: 90, fitsBudget: true };
    const places = [
      place('ما بنعرف دوامه', { ...fits, openNow: null, distanceMeters: 100 }),
      place('مسكّر', { ...fits, openNow: false }),
      place('تقييمه قليل', { ...fits, rating: 3.5 }),
      place('غالي', { ...fits, fitsBudget: false }),
      place('تمام', { ...fits, distanceMeters: 900 }),
    ];
    expect(order(places, 'cheapest', c)).toEqual(['تمام', 'ما بنعرف دوامه']);
  });

  it('breaks price ties by distance', () => {
    const places = [place('أبعد', { priceLevel: 1, distanceMeters: 900 }), place('أقرب', { priceLevel: 1 }), place('أغلى', { priceLevel: 3, distanceMeters: 5 })];
    expect(order(places, 'cheapest')).toEqual(['أقرب', 'أبعد', 'أغلى']);
  });
});

it('budgetFit goes by the real price, then by what Google calls expensive', () => {
  expect(budgetFit(undefined, 3, 4)).toBeNull();
  expect(budgetFit(5, 4.5, 4)).toBe(true);
  expect(budgetFit(5, 6, 1)).toBe(false);
  expect(budgetFit(5, null, 3)).toBe(false);
  expect(budgetFit(100, null, 3)).toBeNull();
  expect(budgetFit(5, null, 1)).toBeNull();
});

it("storedOpenNow ignores Google's hours after 30 days, not the vendor's own", () => {
  const now = new Date('2026-06-01T09:00:00Z');
  const old = { openingHours: '24/7', updatedAt: new Date('2026-01-01') };
  expect(storedOpenNow(old, true, now)).toBeNull();
  expect(storedOpenNow(old, false, now)).toBe(true);
  expect(storedOpenNow({ ...old, updatedAt: new Date('2026-05-20') }, true, now)).toBe(true);
});

describe('shops known to be shut', () => {
  const places = [
    place('مسكّر جنبك', { openNow: false, distanceMeters: 50, rating: 5, ratingCount: 900, priceLevel: 1 }),
    place('ما بنعرف', { distanceMeters: 300 }),
    place('فاتح', { openNow: true, distanceMeters: 600, rating: 4.2, ratingCount: 90, priceLevel: 2 }),
  ];
  it.each(['nearest', 'cheapest', 'best_rated'])('go last, without being asked (%s)', (rank) => expect(order(places, rank).at(-1)).toBe('مسكّر جنبك'));
  it('keep their order when every shop is shut', () =>
    expect(order(places.map((p) => ({ ...p, openNow: false })), 'nearest')).toEqual(['مسكّر جنبك', 'ما بنعرف', 'فاتح']));
});
