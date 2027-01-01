// The client says which brand is asking, and the prompt builders take the
// assistant's name, dialect and currency from here rather than hardcoding
// them in each prompt.

export type DialectSlug = 'saudi';

export interface Brand {
  /** الاسم الذي يعرّف به المساعد عن نفسه */
  name: string;
  /** لهجة الردود — تُختار بها نسخة البرومبت */
  dialect: DialectSlug;
  /** رمز العملة بالعربي، كما يُلحق بكل سعر يقرأه العميل */
  currency: string;
  /** رمز العملة بالمعيار الدولي، لما تطلبه واجهة خارجية */
  currencyCode: string;
}

export const BRANDS: Record<string, Brand> = {
  rico: { name: 'MIVO', dialect: 'saudi', currency: 'ر.س', currencyCode: 'SAR' },
};

// Clients already in users' hands send no brand at all, so the default has
// to stay the original one — anything else would silently rename the
// assistant, and now also re-dialect it, for every installed MIVO build.
export const DEFAULT_BRAND = 'rico';

/**
 * The ISO code of the market this server serves by default — what goes on an
 * offer or a price whose source never named its currency.
 */
export const MARKET_CURRENCY_CODE = BRANDS[DEFAULT_BRAND].currencyCode;

/** Resolves a client-supplied brand slug to its name and dialect, falling
 * back to the default for anything unknown. Never throws: an unrecognized
 * slug is a stale or hand-edited client, and answering as MIVO in Saudi
 * beats a 400. */
export function brandFor(slug?: string): Brand {
  return (slug && BRANDS[slug]) || BRANDS[DEFAULT_BRAND];
}

/** A price as the customer reads it: the amount, then the market's currency. */
export function priceLabel(amount: number, slug?: string): string {
  return `${amount} ${brandFor(slug).currency}`;
}

export const BRAND_SLUGS = Object.keys(BRANDS);
