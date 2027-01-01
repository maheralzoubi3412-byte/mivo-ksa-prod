// The rules that decide whether the model's answer is something MIVO can act
// on. Lifted out of classify.service so it can be reused without importing
// the service: the learning module validates a *proposed* lesson through the
// exact same gate a live answer goes through, and importing the service there
// would close an import cycle (the service now records gaps through that
// module).

import { CATEGORIES, OTHER_TAG_KEYS, RANKS } from './constants/classify.constants';
import { professionLabel, resolveProfession } from '../professionals/constants/professions.registry';
import { isJustTheCategory } from './fallback/typo';

export interface OrderItem {
  name: string;
  quantity: number;
}

export interface Intent {
  kind: 'place' | 'deals' | 'professional' | 'order' | 'call' | 'compare';
  category: string | null;
  rank: string;
  brandHint: string | null;
  customTag: { key: string; value: string } | null;
  label: string | null;
  referencedPosition: number | null;
  /** Trade slug, for kind='professional' only — null otherwise. */
  profession: string | null;
  /** Shop the customer named, for kind='order' or 'call' only — null otherwise. */
  placeName?: string | null;
  /** Dishes they asked for (kind='order'), or the products to compare
   * prices of (kind='compare'). */
  orderItems?: OrderItem[];
  /** What they want inside the category — a dish, a cuisine, a feature
   * ("مندي", "جلسات خارجية") — for kind='place' only. */
  keyword?: string | null;
  /** A neighbourhood they named instead of "near me" ("النرجس"), for
   * kind='place' only. */
  area?: string | null;

  // Conditions on a place search, absent unless asked for. `rank` alone can
  // carry one wish; app builds that know only `rank` still get that one.
  openNow?: boolean;
  minRating?: number;
  maxPrice?: number;
  maxDistance?: number;
  /** The order they asked for, when `rank` is taken up by "open_now"
   * ("ارخص مطعم فاتح هلأ"). */
  sortBy?: 'cheapest' | 'best_rated';
}

const CONDITION_RANGES = { minRating: [1, 5], maxPrice: [0.1, 10000], maxDistance: [100, 50000] } as const;

function conditionsFor(raw: any): Partial<Intent> {
  const out: Partial<Intent> = {};
  if (raw.openNow === true) out.openNow = true;
  for (const key of ['minRating', 'maxPrice', 'maxDistance'] as const) {
    const [min, max] = CONDITION_RANGES[key];
    if (typeof raw[key] === 'number' && raw[key] >= min && raw[key] <= max) out[key] = raw[key];
  }
  if (raw.sortBy === 'cheapest' || raw.sortBy === 'best_rated') out.sortBy = raw.sortBy;
  return out;
}

/// A short free-text field from the model, or null. These end up in a
/// search query and a Google text search, so only a few plain words pass —
/// a sentence here means the model put the whole request in it.
function shortText(raw: unknown, max = 40): string | null {
  if (typeof raw !== 'string') return null;
  const text = raw.replace(/[\r\n\t"`<>{}]+/g, ' ').replace(/\s+/g, ' ').trim();
  return text && text.length <= max && text.split(' ').length <= 4 ? text : null;
}

const MAX_ORDER_ITEMS = 20;
// Matches ComparePricesDto: each product is its own query on the server.
const MAX_COMPARE_ITEMS = 5;

// The model is told to copy item names verbatim, so nothing here tries to
// correct them — it only enforces shape and size. Matching them to a real
// catalogue happens later, against real data (PublicService.resolveOrder).
function parseOrderItems(raw: any): OrderItem[] {
  if (!Array.isArray(raw)) return [];
  const items: OrderItem[] = [];
  for (const entry of raw.slice(0, MAX_ORDER_ITEMS)) {
    const name = typeof entry?.name === 'string' ? entry.name.trim() : '';
    if (!name || name.length > 80) continue;
    const q = entry?.quantity;
    items.push({ name, quantity: Number.isInteger(q) && q >= 1 && q <= 99 ? q : 1 });
  }
  return items;
}

/// OpenStreetMap's names for places that have a fixed category. The model
/// answers "محل ورد" with other + shop=florist about as often as with
/// "florist"; the fixed one searches Google by type and filters our own shops.
const FIXED_BY_TAG = new Map(Object.entries({
  pet: 'pet_store', toys: 'toy_store', jewelry: 'jewelry_store', furniture: 'furniture_store', shoes: 'shoe_store', gift: 'gift_shop',
  books: 'bookstore', estate_agent: 'real_estate', hardware: 'hardware_store', sports: 'sporting_goods', car_parts: 'auto_parts',
  dry_cleaning: 'laundry', bureau_de_change: 'money_exchange', gym: 'fitness_centre',
}));

function fixedCategoryFor(raw: any): any {
  const value = raw.customTag?.value;
  if (raw.category !== 'other' || typeof value !== 'string') return raw.category;
  if ((CATEGORIES as readonly string[]).includes(value)) return value;
  return FIXED_BY_TAG.get(value) ?? 'other';
}

function keywordFor(raw: unknown, category: string): string | null {
  const keyword = shortText(raw);
  return keyword && isJustTheCategory(keyword, category) ? null : keyword;
}

// A valid 1-30 position (the most a merged answer lists), or null if
// absent/out of range — same "drop, don't reject" philosophy as the rest of
// this function. Whether the position exists on the list the customer is
// actually looking at is checked by the caller, which has that list.
function parseReferencedPosition(raw: any): number | null {
  const n = raw?.referencedPosition;
  return typeof n === 'number' && Number.isInteger(n) && n >= 1 && n <= 30 ? n : null;
}

// Validates one intent element, or returns null if it's unsalvageable — an
// invalid element is dropped rather than rejecting the whole message.
export function validateIntent(raw: any): Intent | null {
  if (!raw || typeof raw !== 'object') return null;

  if (raw.kind === 'deals') {
    const rawLabel = typeof raw.label === 'string' ? raw.label.trim() : '';
    return {
      kind: 'deals',
      category: null,
      rank: 'nearest',
      brandHint: null,
      customTag: null,
      label: rawLabel && rawLabel.length <= 40 ? rawLabel : 'العروض',
      referencedPosition: parseReferencedPosition(raw),
      profession: null,
    };
  }

  // A person who does a trade, not a place that sells something. Dropped
  // unless the profession is one we actually have a slug for: an invented
  // trade would search for nobody, and falling back to a place search would
  // answer "أبغى دهان" with a paint shop — a different thing than a painter.
  if (raw.kind === 'professional') {
    // النموذج يرجّع اسم المهنة عربياً كما نطقه العميل، والخادم يحلّه لسلوق —
    // القائمة ما عادت تُحقن بالبرومبت. انظر resolveProfession.
    const profession = resolveProfession(raw.profession);
    if (!profession) return null;
    return {
      kind: 'professional',
      category: null,
      rank: 'nearest',
      brandHint: null,
      customTag: null,
      label: professionLabel(profession),
      referencedPosition: parseReferencedPosition(raw),
      profession,
    };
  }

  // An order needs somewhere to order *from*, in one of two ways.
  //
  // Either the customer named the shop ("بدي أطلب من مطعم الماهر") — then the
  // dishes are optional, since naming a shop alone is a request to see its
  // menu. Or they named only a kind of shop and the dishes ("وصّلي من مطعم
  // وجبتين شاورما") — then the dishes are what makes it an order at all, and
  // the server picks the shop by which nearby one actually sells them.
  //
  // A kind of shop with no dishes ("وصّلي من مطعم") is neither: it is a plain
  // search for restaurants, and the place path answers it better. The prompt
  // says so; this drops it if the model forgets.
  //
  // There is a third way, and it is the one a conversation produces: the
  // customer points at a shop MIVO just listed ("بدي أطلب من التاني"). The
  // position is enough on its own — the app holds that list and resolves it
  // to the exact shop, by id, without guessing from a name.
  if (raw.kind === 'order') {
    const placeName = typeof raw.placeName === 'string' ? raw.placeName.trim() : '';
    const orderItems = parseOrderItems(raw.orderItems);
    const category = (CATEGORIES as readonly string[]).includes(raw.category) ? raw.category : null;
    const referencedPosition = parseReferencedPosition(raw);
    if (placeName.length > 120) return null;
    if (!placeName && referencedPosition === null && !(category && orderItems.length > 0)) return null;
    return {
      kind: 'order',
      category: placeName || referencedPosition !== null ? null : category,
      rank: 'nearest',
      brandHint: null,
      customTag: null,
      label: null,
      referencedPosition,
      profession: null,
      placeName: placeName || null,
      orderItems,
    };
  }

  // "اتصل على مطعم الماهر" — the customer wants the shop's number, to call it
  // themselves. MIVO doesn't place the call: the app finds the shop and hands
  // its number to the phone's dialer. A name or a position on the last list
  // is enough; with neither there's no one to call.
  if (raw.kind === 'call') {
    const placeName = typeof raw.placeName === 'string' ? raw.placeName.trim() : '';
    const referencedPosition = parseReferencedPosition(raw);
    if (placeName.length > 120) return null;
    if (!placeName && referencedPosition === null) return null;
    return {
      kind: 'call',
      category: null,
      rank: 'nearest',
      brandHint: null,
      customTag: null,
      label: null,
      referencedPosition,
      profession: null,
      placeName: placeName || null,
    };
  }

  // "قارن لي وين أرخص جبنة" — one product's price across the shops nearby.
  // The products are the whole question, so without one there is nothing to
  // compare. A kind of shop is kept only when the customer named one ("أرخص
  // حليب بالبقالات"); otherwise every shop selling it is in the running.
  // The quantity is kept: «قارن ٣ حليب وجبنة» prices the whole list per shop,
  // and «اطلبه» fills the basket with as many as were asked for.
  if (raw.kind === 'compare') {
    const orderItems = parseOrderItems(raw.orderItems).slice(0, MAX_COMPARE_ITEMS);
    if (orderItems.length === 0) return null;
    return {
      kind: 'compare',
      category: (CATEGORIES as readonly string[]).includes(raw.category) ? raw.category : null,
      rank: 'nearest',
      brandHint: null,
      customTag: null,
      label: null,
      referencedPosition: null,
      profession: null,
      placeName: null,
      orderItems,
    };
  }

  if (raw.kind !== 'place') return null;

  const category = fixedCategoryFor(raw);
  if (category !== 'other' && !(CATEGORIES as readonly string[]).includes(category)) return null;

  const rank = (RANKS as readonly string[]).includes(raw.rank) ? raw.rank : 'nearest';

  let customTag: { key: string; value: string } | null = null;
  let label: string | null = null;
  if (category === 'other') {
    const tag = raw.customTag;
    const key = tag && typeof tag.key === 'string' ? tag.key : '';
    const value = tag && typeof tag.value === 'string' ? tag.value : '';
    const rawLabel = typeof raw.label === 'string' ? raw.label.trim() : '';

    if (!(OTHER_TAG_KEYS as readonly string[]).includes(key) || !/^[a-z0-9_]+$/.test(value) || !rawLabel || rawLabel.length > 40) {
      return null;
    }

    customTag = { key, value };
    label = rawLabel;
  }

  const brandHintRaw = typeof raw.brandHint === 'string' ? raw.brandHint.trim() : '';
  const referencedPosition = parseReferencedPosition(raw);

  return {
    kind: 'place',
    category,
    rank,
    // referencedPosition and brandHint are mutually exclusive by design (see
    // SYSTEM_PROMPT's "الإشارة لنتيجة سابقة" section) — enforce it here too
    // rather than trusting the model never mixes them.
    brandHint: referencedPosition === null && brandHintRaw && brandHintRaw.length <= 60 ? brandHintRaw : null,
    customTag,
    label,
    referencedPosition,
    profession: null,
    keyword: keywordFor(raw.keyword, category),
    area: shortText(raw.area),
    ...conditionsFor(raw),
  };
}
