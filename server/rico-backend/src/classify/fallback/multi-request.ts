// «بدي تشوفلي اقرب سوبر ماركت وتشوف وين ارخص سعر بالأقرب علي» — طلبان
// برسالة وحدة، وMIVO لازم ينفّذ الاثنين.
//
// المصنّف بالكلمات يقرأ الرسالة كلها كطلب واحد: رتبة وحدة للرسالة كلها
// («أقرب X وأرخص X» كانت تطلع «الأرخص» بس)، وأول محلل يلقط إشي بياخذ
// الرسالة كلها («اقرب كافيه واطلبلي من الماهر شاورما» كان يحط «اقرب كافيه»
// صنفاً بالسلّة، و«قارنلي وين ارخص حليب» بعد صيدلية كانت تضيع).
//
// هون الرسالة تنقسم لجمل عند كل بداية طلب جديد — «و» قبل فعل طلب أو كلمة
// رتبة، أو فاصلة — وكل جملة تتصنّف لحالها بنفس المحللات. جملة فيها رتبة
// بلا نوع محل («وكمان الأرخص») بتورث النوع من اللي قبلها. وجملة ما طلع منها
// إشي بترجع تنلزق باللي قبلها، فما بيضيع منها إشي ولا بتخترع طلباً.
//
// ما بيتدخّل إلا إذا طلع طلبان أو أكثر: الرسالة اللي فيها طلب واحد بتمشي
// بالطريق القديم كما هي.

import { normalizeArabic } from '../../learning/constants/normalize';
import { MAX_INTENTS } from '../constants/categories';
import { Intent, validateIntent } from '../intent-validation';

const folded = (words: string[]) => new Set(words.map((w) => normalizeArabic(w)));

/** أفعال تفتح طلباً جديداً لما تيجي بعد «و»: «وشوفلي…»، «واطلبلي…». */
const VERB_OPENERS = folded([
  'شوف', 'شوفلي', 'تشوف', 'تشوفلي', 'نشوف', 'دلني', 'تدلني', 'دلنا', 'دور', 'دورلي', 'تدورلي', 'دوري', 'ابحث', 'ابحثلي',
  'لاقيلي', 'تلاقيلي', 'اطلب', 'اطلبلي', 'تطلب', 'تطلبلي', 'اطلبي', 'وصلي', 'جيبلي', 'جيب', 'هاتلي', 'قارن', 'قارنلي',
  'تقارن', 'تقارنلي', 'اتصل', 'اتصللي', 'تتصل', 'كلم', 'كلملي', 'رن', 'رنلي', 'بدي', 'ابي', 'ابغى', 'ابغا', 'اريد', 'عايز',
  'عاوز', 'محتاج', 'محتاجه', 'احتاج', 'نبي', 'بدنا', 'وين', 'فين', 'رقم', 'اعطيني', 'عطيني', 'فرجيني', 'ورجيني', 'خبرني',
  'قلي', 'احكيلي',
]);

/** كلمات رتبة تفتح طلباً جديداً بعد «و»: «وأرخص سوبر ماركت». */
const RANK_OPENERS = folded(['اقرب', 'الاقرب', 'ارخص', 'الارخص', 'احسن', 'الاحسن', 'افضل', 'الافضل', 'اعلى', 'الاعلى', 'المفتوح', 'اوفر', 'الاوفر']);

/** وصلات ليّنة: «وكمان»، «وبعدين». تفتح طلباً، بس بعد طلب بسلّة غالباً
 * هي زيادة أصناف عليه («اطلبلي شاورما وكمان حمص»). */
const SOFT_OPENERS = folded(['كمان', 'بعدين', 'ثم', 'وبعدين', 'بعد', 'كذلك', 'وكمان']);

/** كلمات تدل على رتبة غير «الأقرب» — منها تورث جملة بلا محل رتبتها. */
const CHEAP = folded(['ارخص', 'الارخص', 'رخيص', 'رخيصه', 'اوفر', 'الاوفر', 'اقل']);
const RATED = folded(['احسن', 'الاحسن', 'افضل', 'الافضل', 'اعلى', 'الاعلى', 'تقييم', 'تقييما', 'مقيم']);
const OPEN = folded(['مفتوح', 'المفتوح', 'مفتوحه', 'فاتح', 'فاتحه', 'شغال', 'شغاله']);
const NEAR = folded(['اقرب', 'الاقرب', 'قريب', 'قريبه', 'بالاقرب']);

type Opener = 'verb' | 'rank' | 'soft' | 'punct';

interface Clause {
  text: string;
  /** شو فتحها — null لأول جملة. */
  opener: Opener | null;
}

/** «وتشوفلي» → «تشوفلي». الواو الملزوقة بس، مش أول حرف من كلمة زي «وين». */
function withoutJoiner(word: string): string | null {
  const f = normalizeArabic(word);
  if (f.length > 2 && f.startsWith('و')) return f.slice(1);
  return null;
}

function openerOf(word: string): Opener | null {
  const f = normalizeArabic(word);
  if (SOFT_OPENERS.has(f)) return 'soft';
  const rest = withoutJoiner(word);
  if (rest === null) return null;
  if (VERB_OPENERS.has(rest)) return 'verb';
  if (RANK_OPENERS.has(rest)) return 'rank';
  if (SOFT_OPENERS.has(rest)) return 'soft';
  return null;
}

/** الرسالة مقسومة عند كل بداية طلب محتملة. */
export function splitClauses(message: string): Clause[] {
  const clauses: Clause[] = [];
  let words: string[] = [];
  let opener: Opener | null = null;
  const close = (next: Opener | null) => {
    if (words.length) clauses.push({ text: words.join(' '), opener });
    words = [];
    opener = next;
  };

  // الفواصل وعلامات السؤال حدود صريحة؛ «و» وحدها ككلمة حد إذا اللي بعدها
  // يفتح طلباً.
  const tokens = (message ?? '').replace(/([،,؛;?؟.!\n])/gu, ' $1 ').split(/\s+/u).filter(Boolean);
  for (let i = 0; i < tokens.length; i++) {
    const token = tokens[i];
    if (/^[،,؛;?؟.!\n]$/u.test(token)) {
      close('punct');
      continue;
    }
    if (token === 'و' && i + 1 < tokens.length) {
      const next = normalizeArabic(tokens[i + 1]);
      const kind = VERB_OPENERS.has(next) ? 'verb' : RANK_OPENERS.has(next) ? 'rank' : SOFT_OPENERS.has(next) ? 'soft' : null;
      if (kind && words.length) {
        close(kind);
        continue;
      }
    }
    const kind = words.length ? openerOf(token) : null;
    if (kind) {
      close(kind);
      // «وتشوفلي» تبدأ الجملة الجديدة بلا الواو، فالمحللات تقرأ الفعل نفسه.
      // «كمان»/«وكمان» كلمة وحدها، فتضل كما هي.
      words.push(SOFT_OPENERS.has(normalizeArabic(token)) ? token : token.slice(1));
      continue;
    }
    words.push(token);
  }
  close(null);
  return clauses;
}

/** رتبة جملة بلا محل: غير «الأقرب» إذا ذكرها، وإلا «الأقرب» إذا ذكرها صراحة. */
function rankOfBareClause(text: string): string | null {
  const words = normalizeArabic(text).split(' ').map((w) => w.replace(/^(?:و|ب|بال|ال)(?=..)/u, ''));
  const has = (set: Set<string>) => words.some((w) => set.has(w) || set.has(`ال${w}`));
  if (has(CHEAP)) return 'cheapest';
  if (has(RATED)) return 'best_rated';
  if (has(OPEN)) return 'open_now';
  if (has(NEAR)) return 'nearest';
  return null;
}

const identity = (i: Intent) =>
  [i.kind, i.category ?? '', i.rank, i.profession ?? '', i.placeName ?? '', i.label ?? '', (i.orderItems ?? []).map((o) => o.name).join('+')].join('|');

/** طلب سلّة بلا محل ولا نوع محل — زيادة أصناف على الطلب اللي قبله. */
const isBareOrder = (i: Intent) => i.kind === 'order' && !i.placeName && !i.category && i.referencedPosition == null;

/**
 * نوايا رسالة فيها أكثر من طلب، أو null إذا ما فيها إلا طلب واحد (والمستدعي
 * يكمل بطريقه العادي).
 *
 * [classify] يصنّف جملة وحدة لحالها — نفس المحللات اللي بتقرأ الرسالة كلها.
 */
export function classifyMultiRequest(message: string, classify: (clause: string) => Intent[]): Intent[] | null {
  const clauses = splitClauses(message);
  if (clauses.length < 2) return null;

  // كل جملة مع نواياها. جملة ما طلع منها إشي بتنلزق باللي قبلها وتتصنّف
  // معها من جديد، فكلمة زي «جلسات خارجية» تضل مع مطعمها.
  const groups: { text: string; intents: Intent[] }[] = [];
  let pending = '';
  // صار فيه أصناف انضافت لسلّة من جملة لاحقة — جواب القسمة أصح من قراءة
  // الرسالة كلها حتى لو طلع طلب واحد («اطلبلي شاورما وكمان حمص»).
  let addedToOrder = false;
  for (const clause of clauses) {
    const text = pending ? `${pending} ${clause.text}` : clause.text;
    const prev = groups[groups.length - 1];

    // بعد طلب بسلّة، «وكمان حمص» زيادة أصناف عليه، مش بحث عن مطعم حمص.
    // «وكمان اقرب صيدلية» فيها رتبة، فهي طلب جديد وبتكمل تحت.
    const order = prev?.intents.find((i) => i.kind === 'order');
    if (prev && order && clause.opener === 'soft') {
      const rest = text.replace(/^\S+\s*/u, '');
      const restStartsRequest = VERB_OPENERS.has(normalizeArabic(rest.split(' ')[0] ?? ''));
      if (rest && !rankOfBareClause(rest) && !restStartsRequest) {
        // نوع المحل اللي يخمّنه المحلل («حمص» → مطعم) ما بيهم هون: الأصناف
        // رايحة للسلّة اللي قبلها.
        const added = classify(`اطلبلي ${rest}`).filter((i) => i.kind === 'order' && !i.placeName && i.referencedPosition == null);
        if (added.length) {
          order.orderItems = [...(order.orderItems ?? []), ...added.flatMap((i) => i.orderItems ?? [])];
          addedToOrder = true;
          prev.text = `${prev.text} و${text}`;
          pending = '';
          continue;
        }
      }
    }

    let intents = classify(text);

    // «وكمان الأرخص»، «وتشوف وين ارخص سعر بالأقرب علي»: رتبة بلا محل —
    // نفس المحل اللي قبلها، بالرتبة الجديدة. وإذا الرتبة نفسها، مش طلب جديد.
    if (intents.length === 0 && prev) {
      const rank = rankOfBareClause(text);
      const base = prev.intents.find((i) => i.kind === 'place' || i.kind === 'professional');
      if (rank && base && !prev.intents.some((i) => i.kind === base.kind && i.category === base.category && i.profession === base.profession && i.rank === rank)) {
        const inherited = validateIntent({ ...base, rank });
        if (inherited) intents = [inherited];
      }
    }

    // سلّة بلا محل بعد سلّة: أصناف زيادة على الطلب نفسه.
    if (prev && intents.length && intents.every(isBareOrder) && prev.intents.some((i) => i.kind === 'order')) {
      const order = prev.intents.find((i) => i.kind === 'order')!;
      order.orderItems = [...(order.orderItems ?? []), ...intents.flatMap((i) => i.orderItems ?? [])];
      addedToOrder = true;
      prev.text = `${prev.text} و${text}`;
      pending = '';
      continue;
    }

    if (intents.length === 0) {
      if (prev) {
        prev.text = `${prev.text} ${text}`;
        prev.intents = classify(prev.text);
        pending = '';
      } else {
        pending = text;
      }
      continue;
    }
    groups.push({ text, intents });
    pending = '';
  }

  // «اتصل على مطعم الماهر واطلب لي شاورما»: الاتصال كان طريقته يطلب، وMIVO
  // بيوصّل الطلب بنفسه — فهي سلّة من مطعم الماهر، مش اتصال وسلّة بلا محل.
  for (let g = 0; g + 1 < groups.length; g++) {
    const call = groups[g].intents.find((i) => i.kind === 'call' && i.placeName);
    const next = groups[g + 1].intents.find((i) => i.kind === 'order' && !i.placeName && i.referencedPosition == null);
    if (!call || !next) continue;
    const order = validateIntent({ ...next, placeName: call.placeName, category: null });
    if (!order) continue;
    groups[g].intents = groups[g].intents.filter((i) => i !== call);
    groups[g + 1].intents = groups[g + 1].intents.map((i) => (i === next ? order : i));
    addedToOrder = true;
  }

  const withIntents = groups.filter((g) => g.intents.length > 0);
  if (withIntents.length < 2 && !addedToOrder) return null;

  const seen = new Set<string>();
  const out: Intent[] = [];
  for (const g of withIntents) {
    for (const intent of g.intents) {
      const k = identity(intent);
      if (seen.has(k)) continue;
      seen.add(k);
      out.push(intent);
    }
  }
  return out.length >= 2 || (addedToOrder && out.length > 0) ? out.slice(0, MAX_INTENTS) : null;
}

/**
 * نوايا رجّعها النموذج، مكمَّلة بطلبات قالها العميل وسقطت منها.
 *
 * النموذج الاحتياطي (الأصغر) بيسقط الطلب الثاني من رسائل زي «اقرب سوبر
 * ماركت وتشوف وين ارخص سعر» مرتين من كل ست، والكبير بينشغل بحد الاستهلاك
 * كثير. فالقسمة بالكلمات شبكة أمان: ما تضيف إلا طلباً واضحاً من جملة لحالها،
 * وبس لما النموذج رجّع أقل من عدد الطلبات اللي لقيتها.
 */
export function completeWithClauses(fromModel: Intent[], fromClauses: Intent[] | null): Intent[] {
  if (!fromClauses || fromModel.length >= fromClauses.length) return fromModel;
  // سلة بأكثر من صنف: «بيتزا بيبروني، بيتزا خضار» فواصلها بين أصناف مش بين
  // طلبات، والقسمة كانت تضيف فوقها بحث مطعم ومحل خضار.
  const isBasket = fromModel.some((m) => m.kind === 'order' && (m.orderItems?.length ?? 0) > 1);
  const out = [...fromModel];
  // أماكن النموذج اللي ما قابلها ولا مكان بالقسمة: غالباً نفس الطلب بتسمية
  // تانية (supermarket عنده، grocery عندنا)، فمكان بنفس الرتبة ما يُضاف فوقه.
  const clauseCategories = new Set(fromClauses.filter((i) => i.kind === 'place').map((i) => i.category));
  const modelOnly = fromModel.filter((m) => m.kind === 'place' && !clauseCategories.has(m.category));
  for (const intent of fromClauses) {
    if (out.length >= MAX_INTENTS) break;
    const covered = out.some((m) => {
      if (m.kind !== intent.kind) return false;
      if (intent.kind === 'place') return m.category === intent.category && m.rank === intent.rank;
      if (intent.kind === 'professional') return m.profession === intent.profession && m.rank === intent.rank;
      // سلّة واتصال ومقارنة وعروض: وحدة من كل نوع كفاية — تفاصيلها من النموذج أدق.
      return true;
    });
    if (covered || (isBasket && intent.kind === 'place' && intent.rank === 'nearest')) continue;
    // كل مكان من النموذج بلا مقابل يغطّي جملة وحدة بس، بالترتيب: «سوبر
    // ماركت» عنده هو «بقالة» عندنا، مش «الصيدلية» اللي بعدها كمان.
    if (intent.kind === 'place' && !fromModel.some((m) => m.kind === 'place' && m.category === intent.category)) {
      const synonym = modelOnly.findIndex((m) => m.rank === intent.rank);
      if (synonym >= 0) {
        modelOnly.splice(synonym, 1);
        continue;
      }
    }
    out.push(intent);
  }
  return out;
}
