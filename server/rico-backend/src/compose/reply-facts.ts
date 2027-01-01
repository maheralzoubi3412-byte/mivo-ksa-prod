import { ComposeRequestDto } from './dto/compose-request.dto';

// What the reply may say, worked out here instead of by the model. Handed raw
// numbers it wrote "١٢٨٠ م", called a price level of 3 «متوسط», and answered
// "احسن كافيه" with the nearest one.

type Item = ComposeRequestDto['items'][number];

/** The fixed words of a reply. Facts are compared with
 * these same strings in CLAIMS, so both sides read them from here. */
const SAYS = {
    open: 'فاتح الحين',
    shut: 'مسكّر الحين',
    bestOpen: 'أعلى تقييم بين الفاتحين الحين',
    cheapestOpen: 'أرخص واحد فاتح الحين',
    nearestAndOpen: 'الأقرب وفاتح الحين',
    nearestOpen: 'أقرب واحد فاتح الحين',
    found: 'لقيت لك',
    forYou: 'لك',
    sorry: 'حقك علينا. ',
    foreign: /(?:^|[\s،.!؟])(?:شو|بدك|بدي|هلأ|هلق|هلا|هيك|هاد|هاي|إشي|اشي|كتير|منيح|إلك|مش|عايز|إزاي|ازاي|كده|يمكنك|أستطيع|لدينا)(?=$|[\s،.!؟])/u,
  };

const PRICE = ['', 'سعره رخيص', 'سعره معقول', 'غالي شوي', 'غالي'];

const latinDigits = (s: string) => s.replace(/[٠-٩]/g, (d) => String(d.charCodeAt(0) - 0x0660)).replace(/٫/g, '.');
const arabicDigits = (s: string) => s.replace(/\d/g, (d) => String.fromCharCode(0x0660 + Number(d)));

/** The way a person says it: "٤٠٠ متر", "١.٣ كيلو". */
export function distanceText(meters: number): string {
  if (meters < 100) return 'جنبك تماماً';
  if (meters < 950) return `${arabicDigits(String(Math.round(meters / 50) * 50))} متر`;
  return `${arabicDigits(String(Math.round(meters / 100) / 10))} كيلو`;
}

export interface ItemFacts {
  name: string;
  profession?: string;
  distance?: string;
  rating?: string;
  price?: string;
  open?: string;
  deal?: string;
}

function factsOf(item: Item, person: boolean): ItemFacts {
  const facts: ItemFacts = { name: item.name };
  if (item.distanceMeters !== undefined) facts.distance = distanceText(item.distanceMeters);
  if (person) {
    if (item.professionLabel) facts.profession = item.professionLabel;
    return facts;
  }
  if (item.rating) facts.rating = arabicDigits(String(Math.round(item.rating * 10) / 10));
  if (item.priceLevel) facts.price = PRICE[item.priceLevel];
  if (item.openNow !== undefined) facts.open = item.openNow ? SAYS.open : SAYS.shut;
  if (item.dealLabel) facts.deal = item.dealLabel;
  return facts;
}

export interface ReplyFacts {
  /** The first card on the customer's screen: what the reply leads with. */
  lead: ItemFacts & { why: string };
  others: ItemFacts[];
}

/** Search puts shops known to be shut last, so an open first card may have a
 * shut one that is nearer, cheaper or better rated below it. True when only
 * shut ones beat it. */
function beatenOnlyByShut(dto: ComposeRequestDto, item: Item, beats: (other: Item) => boolean): boolean {
  const better = dto.items.filter((i) => i !== item && beats(i));
  return item.openNow === true && better.length > 0 && better.every((i) => i.openNow === false);
}
const isNearer = (than: Item) => (i: Item) => (i.distanceMeters ?? Infinity) < (than.distanceMeters ?? Infinity);
const isBetterRated = (than: Item) => (i: Item) => (i.rating ?? 0) > (than.rating ?? 0);

/** Why the first card is first. Claimed only when the data shows it: a list
 * sorted by price where nobody has a price is just a list. */
function whyFirst(dto: ComposeRequestDto): string {
  const say = SAYS;
  const [first] = dto.items;
  if (dto.intentKind === 'deals') return first.dealLabel ? 'عليه عرض' : 'أول نتيجة';
  if (dto.intentKind !== 'professional') {
    if (dto.rank === 'best_rated' && first.rating) {
      // Search weighs how many people rated, so a 4.7 from thousands can lead
      // a 5.0 from two — which the customer sees on the next card.
      if (beatenOnlyByShut(dto, first, isBetterRated(first))) return say.bestOpen;
      return dto.items.every((i) => (i.rating ?? 0) <= first.rating!) ? 'الأعلى تقييماً' : 'الأوثق تقييماً';
    }
    if (dto.rank === 'cheapest' && first.priceLevel) {
      const cheaper = (i: Item) => (i.priceLevel ?? Infinity) < first.priceLevel!;
      return beatenOnlyByShut(dto, first, cheaper) ? say.cheapestOpen : 'الأرخص';
    }
    if (dto.rank === 'open_now' && first.openNow) return say.nearestAndOpen;
  }
  if (first.distanceMeters !== undefined && beatenOnlyByShut(dto, first, isNearer(first))) return say.nearestOpen;
  const nearest = first.distanceMeters !== undefined && dto.items.every((i) => i.distanceMeters === undefined || i.distanceMeters >= first.distanceMeters!);
  return nearest ? 'الأقرب' : 'أول نتيجة';
}

export function replyFacts(dto: ComposeRequestDto): ReplyFacts {
  const person = dto.intentKind === 'professional';
  const [first, ...rest] = dto.items;
  return { lead: { ...factsOf(first, person), why: whyFirst(dto) }, others: rest.slice(0, 2).map((i) => factsOf(i, person)) };
}

// A claim, and the fact that has to back it up.
const CLAIMS: [RegExp, (f: ItemFacts) => boolean][] = [
  [/فاتح|مفتوح/u, (f) => f.open === SAYS.open],
  [/مسكّ?ر|مغلق/u, (f) => f.open === SAYS.shut],
  [/خصم|عرض|عروض/u, (f) => !!f.deal],
  [/رخيص|[أا]رخص|[أا]وفر|غالي|سعره/u, (f) => !!f.price],
];

/** Every claim is true of a card named in the same sentence (or of the first
 * card, when the sentence names none): "فاتح" about a place whose hours
 * we don't know sends someone to a closed door. */
function claimsHold(reply: string, facts: ReplyFacts, dto: ComposeRequestDto): boolean {
  const cards = [facts.lead, ...facts.others];
  // "Nearest" and "best rated" are true of one card each, whichever leads —
  // or of the first open one, in a sentence that says so.
  const nearest = Math.min(...dto.items.map((i) => i.distanceMeters ?? Infinity));
  const best = Math.max(...dto.items.map((i) => i.rating ?? 0));
  const item = (f: ItemFacts) => dto.items.find((i) => i.name === f.name)!;
  const superlatives: [RegExp, (f: ItemFacts, saysOpen: boolean) => boolean][] = [
    [/[أا]قرب/u, (f, saysOpen) => item(f).distanceMeters === nearest || (saysOpen && beatenOnlyByShut(dto, item(f), isNearer(item(f))))],
    [
      /[أا]على تقييم|تقييم(?:ه)? [أا]على|الأعلى/u,
      (f, saysOpen) => best > 0 && (item(f).rating === best || (saysOpen && beatenOnlyByShut(dto, item(f), isBetterRated(item(f))))),
    ],
  ];
  return reply.split(/[.!؟\n]+(?!\d)/u).every((sentence) => {
    const named = cards.filter((c) => sentence.includes(c.name));
    const about = named.length ? named : [facts.lead];
    const saysOpen = /فاتح|مفتوح/u.test(sentence);
    return (
      CLAIMS.every(([re, holds]) => !re.test(sentence) || about.some((f) => holds(f))) &&
      superlatives.every(([re, holds]) => !re.test(sentence) || about.some((f) => holds(f, saysOpen)))
    );
  });
}

/** A shop may be called «شو» or «هيك»; its own name is not the reply's dialect. */
const withoutNames = (reply: string, dto: ComposeRequestDto) =>
  dto.items.reduce((text, i) => text.split(i.name).join(' '), reply);

/** Whether a written reply can be shown: it names the first card, every
 * number and claim in it is one we supplied, and it is in the brand's
 * dialect. */
export function isGrounded(reply: string, dto: ComposeRequestDto, facts: ReplyFacts): boolean {
  if (!reply.includes(facts.lead.name) || SAYS.foreign.test(withoutNames(reply, dto)) || !claimsHold(reply, facts, dto)) return false;
  const known = latinDigits(JSON.stringify([facts, dto.items.map((i) => i.name), dto.message]));
  // "بيت المنسف rating ٤.٨": a field name that leaked into the sentence.
  const source = JSON.stringify([dto.items, dto.message]).replace(/"\w+":/g, '').toLowerCase();
  const latin: string[] = reply.match(/[A-Za-z]{2,}/g) ?? [];
  if (latin.some((w) => !source.includes(w.toLowerCase()))) return false;
  const allowed = new Set(known.match(/\d+(?:\.\d+)?/g) ?? []);
  return (latinDigits(reply).match(/\d+(?:\.\d+)?/g) ?? []).every((n) => allowed.has(n));
}

/** The reply when the model has none to offer, or wrote one that isn't true. */
export function plainReply(dto: ComposeRequestDto, facts: ReplyFacts): string {
  const say = SAYS;
  const { lead } = facts;
  const away = !lead.distance ? '' : lead.distance === 'جنبك تماماً' ? '، جنبك تماماً' : `، بعيد عنك ${lead.distance}`;
  if (dto.mood === 'urgent') return `${lead.name}${away}.`;
  const sorry = dto.mood === 'angry' ? say.sorry : '';
  if (lead.deal) return `${sorry}${lead.name} عليه ${lead.deal}${away} 🔥`;
  const why = lead.why === 'أول نتيجة' ? say.found : `${lead.why} ${say.forYou}`;
  return `${sorry}${why}: ${lead.name}${away}${lead.rating ? `، وتقييمه ${lead.rating}` : ''}.`;
}

/** A rushed or annoyed customer gets one line, whatever the model wrote. */
export function clampForMood(reply: string, mood: string | undefined): string {
  if (mood !== 'urgent' && mood !== 'angry') return reply;
  const sentences = reply.split(/(?<=[.!؟])\s+|\n+/u).filter(Boolean);
  return sentences.slice(0, mood === 'angry' ? 2 : 1).join(' ');
}
