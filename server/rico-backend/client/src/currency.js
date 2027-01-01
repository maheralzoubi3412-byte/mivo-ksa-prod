// العملة كما يقرأها صاحب المحل والمالك. كانت «ر.س» مكتوبة يدوياً في عشر
// مواضع. نظيرها في الخادم MARKET_CURRENCY_CODE (src/common/constants/brands.ts).
export const CURRENCY = 'ر.س';

// الريال مية هللة، فالسعر يُكتب لخانتين.
export const PRICE_STEP = '0.01';

/** «١٢٫٥ ر.س»: بلا أصفار زائدة بالآخر. */
export function priceText(value) {
  const n = Number(value);
  if (!Number.isFinite(n)) return `— ${CURRENCY}`;
  return `${Number(n.toFixed(2))} ${CURRENCY}`;
}
