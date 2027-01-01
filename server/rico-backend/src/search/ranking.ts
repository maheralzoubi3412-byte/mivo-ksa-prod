import { isOpenAt } from '../common/utils/opening-hours.util';

// What the customer asked for besides the kind of place, and how the results
// that meet it are ordered. Pure functions: the service fetches, this decides.

/** Everything ranking needs to know about a place. */
export interface Rankable {
  distanceMeters: number;
  rating: number | null;
  ratingCount: number | null;
  priceLevel: number | null;
  openNow: boolean | null;
  /** Whether what they sell is within the customer's budget; null when no
   * price of theirs is known, or no budget was given. */
  fitsBudget: boolean | null;
}

export interface Conditions {
  openNow: boolean;
  minRating?: number;
  maxPrice?: number;
  maxDistance?: number;
}

/** A place is pulled toward this rating until enough people have rated it:
 * 5.0 from two friends is not better than 4.7 from three thousand strangers. */
const TYPICAL_RATING = 4;
const RATINGS_TO_TRUST = 30;

/** Rating points a kilometre costs, so of two equally good places the closer
 * one wins without a mediocre neighbour beating a great one. */
const RATING_COST_PER_KM = 0.04;
const MAX_DISTANCE_COST = 0.3;

export function ratingScore(place: Pick<Rankable, 'rating' | 'ratingCount' | 'distanceMeters'>): number | null {
  if (place.rating == null) return null;
  const count = place.ratingCount ?? 0;
  const trusted = (place.rating * count + TYPICAL_RATING * RATINGS_TO_TRUST) / (count + RATINGS_TO_TRUST);
  return trusted - Math.min((place.distanceMeters / 1000) * RATING_COST_PER_KM, MAX_DISTANCE_COST);
}

/** Riyals below which a place Google calls expensive (3) or very expensive
 * (4) is no answer to a budget. The cheaper levels say too little to judge. */
const BUDGET_FLOOR: Record<number, number> = { 3: 80, 4: 150 };

/** [price] is what the asked-for thing costs there, null when unknown. */
export function budgetFit(maxPrice: number | undefined, price: number | null, priceLevel: number | null): boolean | null {
  if (maxPrice === undefined) return null;
  if (price !== null) return price <= maxPrice;
  const floor = priceLevel === null ? undefined : BUDGET_FLOOR[priceLevel];
  return floor !== undefined && maxPrice < floor ? false : null;
}

/** Only what is known to miss a condition goes. A shop whose hours or prices
 * nobody recorded stays, below the ones that are known to fit. */
export function meets(place: Rankable, c: Conditions): boolean {
  if (c.openNow && place.openNow === false) return false;
  if (c.minRating !== undefined && place.rating !== null && place.rating < c.minRating) return false;
  if (c.maxPrice !== undefined && place.fitsBudget === false) return false;
  return c.maxDistance === undefined || place.distanceMeters <= c.maxDistance;
}

function unknowns(place: Rankable, c: Conditions): number {
  return (
    Number(c.openNow && place.openNow === null) +
    Number(c.minRating !== undefined && place.rating === null) +
    Number(c.maxPrice !== undefined && place.fitsBudget === null)
  );
}

const nullsLast = (a: number | null, b: number | null, compare: (x: number, y: number) => number) =>
  a === null || b === null ? Number(a === null) - Number(b === null) : compare(a, b);

export function rankPlaces<T extends Rankable>(places: T[], rank: string, conditions: Conditions): T[] {
  const byRank = (a: T, b: T): number => {
    if (rank === 'cheapest') return nullsLast(a.priceLevel, b.priceLevel, (x, y) => x - y);
    if (rank === 'best_rated') return nullsLast(ratingScore(a), ratingScore(b), (x, y) => y - x);
    return 0;
  };
  return places
    .filter((p) => meets(p, conditions))
    .sort(
      (a, b) =>
        // Known to be shut right now goes last, asked for or not: at midnight
        // the nearest pharmacy is the nearest one with its lights on.
        Number(a.openNow === false) - Number(b.openNow === false) ||
        unknowns(a, conditions) - unknowns(b, conditions) ||
        byRank(a, b) ||
        a.distanceMeters - b.distanceMeters,
    );
}

/** Google's hours may be kept for 30 days; older ones are not evidence. */
const GOOGLE_HOURS_TTL_MS = 30 * 24 * 60 * 60 * 1000;

export function storedOpenNow(
  business: { openingHours?: string | null; updatedAt?: Date | null },
  fromGoogle: boolean,
  now = new Date(),
): boolean | null {
  if (fromGoogle && !(business.updatedAt && now.getTime() - business.updatedAt.getTime() < GOOGLE_HOURS_TTL_MS)) return null;
  return isOpenAt(business.openingHours, now);
}
