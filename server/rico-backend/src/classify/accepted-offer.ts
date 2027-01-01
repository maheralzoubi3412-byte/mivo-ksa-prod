// "بدك عامل صرف صحي قريب؟ ببعثلك أقرب واحد" → "اي بدي" → the same question
// again, three times over. The model read the yes as small talk and repeated
// its offer. A yes to an offer has one right meaning — do it — so it is worked
// out here from what was offered, and the model is only asked when the words
// don't say.
import { normalizeArabic } from '../learning/constants/normalize';
import { keywordClassify } from './fallback/keyword-classifier';
import { Intent, validateIntent } from './intent-validation';

type Turn = { role: string; content: string };

const words = (list: string) => new Set(list.split(/\s+/u).map(normalizeArabic));

/** A yes, or "go on then". */
const YES = words('اه آه اي أي ايه ايوه ايوا اكيد نعم طبعا يلا ياريت ياليت موافق ابشر زين yes yeah yep ok okay اوكي اوك تمام ماشي طيب');
/** These also close a conversation, so alone they only answer a question. */
const SOFT = words('ok okay اوكي اوك تمام ماشي طيب يلا زين');
const GO = words(
  'ابعت ابعث ابعتلي ابعثلي ابعتلو ابعته ابعثه ابعتلنا هات هاتلي هاته هاتو اعطيني اعطني عطيني وريني ورجيني فرجيني دور دورلي طلع طلعلي دلني جيب جيبلي لاقيلي شوفلي بدي بدنا جاهز جاهزه ابي ابيه ابيها ابغي ابغاه نبي ودي ارسل ارسله ارسلي عطني عطنا ورني وريني جب شف شوف',
);
/** What can come along without asking for anything new. */
const ALONG = words(
  'التفاصيل تفاصيل تفاصيله تفاصيلو المعلومات معلومات معلوماته رقمه رقمو الرقم اياه ياه ياهم اياهم هو هاد هادا هاي هالواحد اقرب الاقرب واحد وحده قريب والله لو سمحت فضلك من هلا هلأ هسا هسه بسرعه ضروري كمان انا يا ريت غالي حبيبي اخي لي له الحين هذا هذي ذا مره بعد تكفي بليز please هيك عليه عليهم منيح ممتاز',
);

/** Offering to look for something: "بدك …؟", "ببعثلك …", "بدوّرلك …". */
const OFFER = /(?:^|\s)(?:بدك|تبي|تبين|تبغي|ودك|تحب|بتحب|حابب|حابه|اذا جاهز|(?:ب|ا)(?:بعت|بعث|طلع|دور|جيب|لاقي|شوف|عطي|لقي)(?: ?لك|ك)?|(?:ب|ا)دلك|(?:ا|ب)رسل ?لك|القي ?لك)(?=\s|$)/u;
const OFFER_WORDS = new RegExp(OFFER.source, 'gu');
/** An offer to order, call or confirm is not a search to run. */
const NOT_A_SEARCH = /(?:^|\s)(?:[اب]طلب|[اب]طلبلك|[اب]جهز|[اب]تصل|[اب]كد|[اب]اكد|نطلب|السله|سلتك|الطلب|طلبك)(?:\S*)(?=\s|$)/u;

const clean = (text: string) => normalizeArabic(text).replace(/[^\p{L}\p{N}\s]/gu, ' ').replace(/\s+/gu, ' ').trim();

/** "اي بدي", "اي ابعتلي التفاصيل", "يا ريت": agreement and nothing else. */
export function isAgreement(message: string): boolean {
  const said = clean(message).split(' ').filter(Boolean);
  if (!said.length || said.length > 8) return false;
  const reading = said.map((w) => (YES.has(w) || GO.has(w) ? 'yes' : ALONG.has(w) ? 'along' : 'new'));
  return !reading.includes('new') && (reading.includes('yes') || clean(message).match(/^يا (?:ريت|ليت)/u) !== null);
}

const ALL_OF_THEM = /^(?:و?(?:اه|اي|ايه)\s+)?(?:(?:بدي|ابي|ابغي)\s+)?(?:ال)?(?:تنتين|ثنتين|ثنين|تنين|اثنين|اتنين|كلهم|كلهن|كلها|كلهم مع بعض)$/u;

export interface Offer {
  /** The offering sentences, cleaned. */
  sentences: string[];
  asked: boolean;
  /** "التنتين": a yes to everything offered. */
  all?: boolean;
}

export function offerIn(reply: string): Offer | null {
  const parts = reply.match(/[^.!؟?\n]+[.!؟?\n]*/gu) ?? [];
  const offering = parts.filter((p) => OFFER.test(clean(p)));
  if (!offering.length || offering.some((p) => NOT_A_SEARCH.test(clean(p)))) return null;
  return { sentences: offering.map(clean), asked: offering.some((p) => /[؟?]/u.test(p)) };
}

/** Offering the same thing again. A new offer after doing the first ("هاي
 * الطريقة… بدك أقرب سوبرماركت؟") is the conversation moving on. */
export function repeatsOffer(reply: string, before: Offer): boolean {
  const content = (sentences: string[]) =>
    new Set(sentences.flatMap((s) => s.replace(OFFER_WORDS, ' ').replace(OFFER_WORDS, ' ').split(' ')).filter((w) => w.length > 2 && !ALONG.has(w) && !YES.has(w) && w !== 'اذا'));
  const now = offerIn(reply);
  if (!now) return false;
  const old = content(before.sentences);
  return [...content(now.sentences)].filter((w) => old.has(w)).length >= Math.min(2, old.size);
}

/** The offer this message says yes to, or null when it is anything else. */
export function acceptedOffer(message: string, history: Turn[]): Offer | null {
  const last = history[history.length - 1];
  if (last?.role !== 'assistant') return null;
  const all = ALL_OF_THEM.test(clean(message));
  if (!all && !isAgreement(message)) return null;
  const offer = offerIn(last.content);
  if (!offer) return null;
  if (all) return { ...offer, all };
  const soft = clean(message).split(' ').every((w) => SOFT.has(w));
  return soft && !offer.asked ? null : offer;
}

const SEARCHES = new Set(['place', 'professional', 'deals']);
const same = (i: Intent) => `${i.kind}:${i.category ?? ''}:${i.customTag?.value ?? ''}:${i.profession ?? ''}`;
const searches = (text: string) => keywordClassify(text).filter((i) => SEARCHES.has(i.kind));

/** The customer's last message that was more than a yes. */
export function requestBehind(history: Turn[]): string | null {
  const said = history.filter((h) => h.role === 'user').map((h) => h.content).reverse();
  return said.find((m) => !isAgreement(m)) ?? null;
}

function namedIn(offer: Offer): Map<string, Intent> {
  const named = new Map<string, Intent>();
  for (const sentence of offer.sentences) {
    const thing = sentence.replace(OFFER_WORDS, ' ').replace(OFFER_WORDS, ' ').replace(/(?:^|\s)(?:اذا|او|لو)(?=\s|$)/gu, ' ').replace(/\s+/gu, ' ').trim();
    for (const i of searches(`بدي ${thing}`)) if (!named.has(same(i))) named.set(same(i), i);
  }
  return named;
}

/** "ونش" after "بدك ونش ولا ميكانيكي؟": one of the things offered, by name. */
export function pickedFromOffer(message: string, history: Turn[]): Intent | null {
  const last = history[history.length - 1];
  if (last?.role !== 'assistant' || clean(message).split(' ').length > 3) return null;
  const offer = offerIn(last.content);
  const named = offer && namedIn(offer);
  if (!named || named.size < 2) return null;
  const said = searches(message);
  return said.length === 1 && said[0].rank === 'nearest' && named.has(same(said[0])) ? said[0] : null;
}

/**
 * The search that was offered. Their own words win when they name the same
 * thing ("مطعم رخيص" says more than "بدك مطعم؟"). `choice` means the offer
 * named several things, and a yes doesn't pick one.
 */
export function offeredSearch(
  offer: Offer,
  history: Turn[],
  shown?: { label: string; items: { position: number; name: string }[] } | null,
): { intents: Intent[]; choice: boolean } {
  // "كان مسكر" → "بدك نجرب ركن القهوة؟" → "اه": that shop, off the list.
  const meant = (shown?.items ?? []).filter((it) => clean(it.name).length > 2 && offer.sentences.some((s) => ` ${s} `.includes(` ${clean(it.name)} `)));
  if (meant.length === 1) {
    const kind = searches(shown!.label).find((i) => i.kind === 'place') ?? searches(requestBehind(history) ?? '').find((i) => i.kind === 'place');
    const pointed = kind && validateIntent({ ...kind, referencedPosition: meant[0].position, brandHint: null });
    if (pointed) return { intents: [pointed], choice: false };
  }
  const named = namedIn(offer);
  const request = requestBehind(history);
  const asked = request ? searches(request) : [];
  if (named.size > 1) {
    if (offer.all) return { intents: [...named.values()], choice: false };
    const both = asked.filter((i) => named.has(same(i)));
    return both.length === named.size ? { intents: asked, choice: false } : { intents: [], choice: true };
  }
  if (named.size === 1) {
    const [only] = named.values();
    return { intents: [asked.find((i) => same(i) === same(only)) ?? only], choice: false };
  }
  return { intents: asked, choice: false };
}

/** Added to the prompt when the yes has to be worked out by the model. */
export const ACCEPTED_BLOCK: string = `\n\n# العميل وافق على عرضك
رسالته موافقة على آخر شي عرضته عليه. نفّذه الحين: رجّع نية البحث نفسها (offTopic=false) حسب عرضك وطلبه اللي قبله. **ممنوع** ترجع تسأله إذا يبيه أو تعيد نفس العرض. وإذا عرضت أكثر من خيار، اسأله بجملة وحدة أي واحد فيهم. وإذا ما تقدر تحدد وش تبحث، خلّ notUnderstood=true.`;

/** When even that can't be searched: say so, instead of offering it again. */
export const CANT_FIND_REPLY: string = 'حقك عليّ 🙏 عرضت عليك وما عرفت أدوّر لك على هالشي. قل لي اسم المهنة أو المحل بكلمة ثانية، أو وش المشكلة بالضبط، مثلاً:\n🔧 «أبي سباك»\n🚿 «المجاري مسدودة»';
