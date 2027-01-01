// «جبنة مثلثات ٨ قطع ١٢٠غ» بـ٢ وجبنة شيدر كيلو بـ٦: الأولى أرخص على الرف
// وأغلى بثلاث مرات بالكيلو. مقارنة بلا حجم تقول نصف الحقيقة، فهذا الملف
// يقرأ الحجم من اسم الصنف ووحدته — كما يكتبها البائع، بالعربي أو بالإنجليزي،
// بأرقام عربية أو هندية — ويرجّعه بوحدة واحدة لكل بُعد: الكيلو للوزن،
// واللتر للحجم.
//
// لا يخمّن: صنف ما فيه رقم ووحدة صريحان (أو وحدة بيعه «كيلو»/«لتر») حجمه
// null، والمقارنة بالكيلو تسكت عنه بدل ما تحسب على حجم مفترض.

export type SizeDimension = 'mass' | 'volume';

export interface ProductSize {
  dimension: SizeDimension;
  /** بالكيلو للوزن، باللتر للحجم. */
  amount: number;
}

/** وحدات الوزن والحجم، مضروبةً بما يحوّلها لكيلو أو لتر. */
const UNITS: { words: string[]; dimension: SizeDimension; factor: number }[] = [
  { words: ['كيلوغرام', 'كيلوجرام', 'كيلو', 'كغم', 'كغ', 'كجم', 'kg', 'kgs', 'kilo'], dimension: 'mass', factor: 1 },
  { words: ['غرام', 'جرام', 'غم', 'جم', 'غ', 'gr', 'gm', 'g'], dimension: 'mass', factor: 0.001 },
  { words: ['ليتر', 'لتر', 'ltr', 'lt', 'l'], dimension: 'volume', factor: 1 },
  { words: ['مليلتر', 'ملليتر', 'مللتر', 'مل', 'ml'], dimension: 'volume', factor: 0.001 },
];

// الأطول أولاً، فـ«كيلو» ما تنقرأ «ك» و«مل» ما تنقرأ «م».
const UNIT_WORDS = UNITS.flatMap((u) => u.words.map((w) => ({ word: w, unit: u }))).sort(
  (a, b) => b.word.length - a.word.length,
);
const UNIT_ALTERNATION = UNIT_WORDS.map((u) => u.word).join('|');

// رقم، ثم (اختيارياً) «× رقم» للعبوات المتعددة، ثم الوحدة — ملتصقة أو
// مفصولة بمسافة. الحدّ بعد الوحدة حرف ليس حرفاً: «غ» داخل «غداء» ما تنعد.
const SIZE_PATTERN = new RegExp(
  `(\\d+(?:\\.\\d+)?)\\s*(?:[x×*]\\s*(\\d+(?:\\.\\d+)?)\\s*)?(${UNIT_ALTERNATION})(?![\\p{L}])`,
  'giu',
);

/** كسور الكيلو واللتر كما تُقال: «نص كيلو»، «ربع لتر». */
const FRACTIONS: Record<string, number> = { نص: 0.5, نصف: 0.5, ربع: 0.25, ثلث: 1 / 3 };

const DIACRITICS = /[\u064B-\u0652\u0670\u0640]/g;

function prepare(text: string): string {
  return (
    text
      .replace(DIACRITICS, '')
      .replace(/[٠-٩]/g, (d) => String(d.charCodeAt(0) - 0x0660))
      .replace(/[۰-۹]/g, (d) => String(d.charCodeAt(0) - 0x06f0))
      // «١٫٥ لتر» و«1,5 L»: الفاصلة العشرية بين رقمين.
      .replace(/(\d)\s*[٫,]\s*(\d)/g, '$1.$2')
      .toLowerCase()
  );
}

function unitFor(word: string) {
  return UNIT_WORDS.find((u) => u.word === word)?.unit ?? null;
}

/** الحجم المكتوب بالاسم: «حليب ١ لتر»، «جبنة 500g»، «عصير 6×200مل». */
function sizeInText(text: string): ProductSize | null {
  const prepared = prepare(text);
  for (const match of prepared.matchAll(SIZE_PATTERN)) {
    const unit = unitFor(match[3]);
    if (!unit) continue;
    // «6×200مل»: الرقم الأول عدد العبوات والثاني حجم الواحدة.
    const count = match[2] ? Number(match[1]) : 1;
    const each = Number(match[2] ?? match[1]);
    const amount = count * each * unit.factor;
    if (Number.isFinite(amount) && amount > 0) return { dimension: unit.dimension, amount };
  }
  return null;
}

/**
 * الكيلو أو اللتر مكتوباً كلمة: «لحمة عجل كيلو»، «زيت نص لتر»، «بالكيلو».
 * «غرام» وحدها ما تعني بيعاً بالغرام الواحد بالعادة، فبس الكيلو واللتر
 * يُقرآن بلا رقم.
 */
function sizeInWords(text: string): ProductSize | null {
  const words = prepare(text).split(/[^\p{L}\p{N}.]+/u).filter(Boolean);
  for (let i = 0; i < words.length; i++) {
    const word = words[i].replace(/^(?:بال|ب|ال)(?=كيلو|لتر|ليتر)/u, '');
    const found = unitFor(word);
    if (!found || found.factor !== 1) continue;
    const fraction = i > 0 ? FRACTIONS[words[i - 1]] : undefined;
    return { dimension: found.dimension, amount: fraction ?? 1 };
  }
  return null;
}

/**
 * حجم الصنف بالكيلو أو اللتر، أو null إذا ما في حجم صريح.
 *
 * [declared] حقل «الحجم / الوزن» بلوحة المحل (attributes.size) — البائع
 * كتبه لهالغرض بالذات، فهو الأدق إذا انقرأ. بعده رقم ووحدة صريحان بالاسم
 * ثم بوحدة البيع — «جبنة ٥٠٠غ» بوحدة «علبة» حجمها ٥٠٠غ — وآخر شي الكيلو
 * واللتر مكتوبين كلمة.
 *
 * حقل الحجم بقطاع المطاعم اختيار «صغير/وسط/كبير»، وما بينقرأ — فيرجع
 * للاسم والوحدة بلا ضرر.
 */
export function productSize(name: string, unit?: string | null, declared?: unknown): ProductSize | null {
  const stated = typeof declared === 'string' && declared.trim() ? declared : null;
  return (
    (stated ? sizeInText(stated) ?? sizeInWords(stated) : null) ??
    sizeInText(name) ??
    (unit ? sizeInText(unit) : null) ??
    sizeInWords(name) ??
    (unit ? sizeInWords(unit) : null)
  );
}

/** حجم صف منتج كما هو بقاعدة البيانات. */
export function sizeOfProduct(row: { name: string; unit?: string | null; attributes?: Record<string, unknown> | null }) {
  return productSize(row.name, row.unit, row.attributes?.size);
}

/** السعر لكل كيلو أو لتر، مقرّباً لثلاث خانات (فلس الدينار). */
export function pricePerUnit(price: number, size: ProductSize | null): number | null {
  if (!size || !(price > 0)) return null;
  return Math.round((price / size.amount) * 1000) / 1000;
}

/** اسم الوحدة كما يقرأها العميل بعد «/». */
export function perUnitLabel(dimension: SizeDimension): string {
  return dimension === 'mass' ? 'كيلو' : 'لتر';
}
