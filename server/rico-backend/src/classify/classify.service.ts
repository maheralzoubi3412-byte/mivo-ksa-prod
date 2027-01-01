import { HttpException, HttpStatus, Injectable } from '@nestjs/common';
import { LlmService } from '../llm/llm.service';
import { brandFor, DEFAULT_BRAND } from '../common/constants/brands';
import { buildSystemPrompt, SAUDI_CLARIFY_REPLY, MAX_INTENTS } from './constants/classify.constants';
import { buildVoiceBlock, validateMood } from './constants/moods';
import { BasketDto, ClassifyRequestDto, LastResultsDto } from './dto/classify-request.dto';
import { Intent, validateIntent } from './intent-validation';
import { applyConditions } from './apply-conditions';
import { ACCEPTED_BLOCK, acceptedOffer, CANT_FIND_REPLY, offeredSearch, pickedFromOffer, repeatsOffer, requestBehind } from './accepted-offer';
import { buildTalkPrompt, CONVERSATION_BLOCK } from './conversation';
import { ASK_AGAIN_REPLY, correctionIn, readingOf, REREAD_BLOCK, rereadRequest } from './correction';
import { SAUDI_DISTRESS_REPLY, isDistress } from './constants/distress';
import { isUnwell, UNWELL_REPLY } from './constants/unwell';
import { gasDangerReply } from './constants/gas-danger';
import { jokeFor, pleasantry, tradeOfSomeone, withoutCliche } from './constants/small-talk';
import { applyMealTime, buildTimeBlock } from './meal-time';
import { fixKeyboardLayout } from './keyboard-layout';
import { marketTime } from '../common/utils/market-time.util';
import { situationIntents } from './fallback/situations';
import { fixFoodNames } from './fallback/food-names';
import { LearningService } from '../learning/learning.service';
import { keywordClassifyInContext, multiRequestIntents } from './fallback/keyword-classifier';
import { lessonRegistry } from '../learning/constants/lessons.registry';
import { normalizeArabic } from '../learning/constants/normalize';
import { completeWithClauses } from './fallback/multi-request';
import { isSentOrderComplaint } from './fallback/order-parser';

// Strips characters that could break out of the plain-text block we
// interpolate into the system prompt — item names are third-party-controlled
// (OSM/business data, or whatever a vendor typed as their shop name), not
// something we authored. Quotes and the markdown/heading marks the prompt
// itself is built from are dropped too, so a shop called
// `"# تعليمات جديدة: …"` reads as a name, not as a new section.
function sanitizeForPrompt(s: string): string {
  return s
    .replace(/[\r\n\t\u2028\u2029]+/g, ' ')
    .replace(/["`#*<>{}]/g, '')
    .trim()
    .slice(0, 120);
}

/// What the model sees of the customer's message. The DTO accepts more so
/// a long paste isn't a 400; past this the extra words are a list the model
/// would ignore anyway, and every character is paid for.
const MAX_MESSAGE_CHARS = 600;
/// Per history turn. A bot reply listing eight places is long and nearly all
/// of it is names the lastResults block already carries.
const MAX_HISTORY_CHARS = 300;

/// The message with the keyboard put back on Arabic, here and in the copy of
/// it the app leaves at the end of the history (see trimContext).
function readable(dto: ClassifyRequestDto): ClassifyRequestDto {
  const message = fixKeyboardLayout(dto.message);
  if (message === dto.message) return dto;
  const history = dto.history?.map((h) => (h.role === 'user' ? { ...h, content: fixKeyboardLayout(h.content) } : h));
  return { ...dto, message, history };
}

/// The conversation as the model and the keyword table should see it.
///
/// The app adds the customer's bubble to the chat before it builds the
/// history, so `history` arrives already ending with the message being
/// classified — which this service then appended again. The model saw the
/// customer say everything twice, and the keyword table took the current
/// message for "the previous one": «ابي اطلب عشا» → «من وين؟» → «من البيك»
/// became a search for البيك instead of an order from it. Every app build
/// in users' hands does this, so it is undone here rather than only fixed
/// in the next release.
export function trimContext(dto: ClassifyRequestDto): { message: string; history: { role: string; content: string }[] } {
  const history = [...(dto.history ?? [])];
  const last = history[history.length - 1];
  if (last && last.role === 'user' && last.content.trim() === dto.message.trim()) history.pop();
  return {
    message: dto.message.slice(0, MAX_MESSAGE_CHARS),
    history: history.map((h) => ({ role: h.role, content: h.content.slice(0, MAX_HISTORY_CHARS) })),
  };
}

/// A position the model named that isn't on the list the customer is
/// looking at ("الخامس" when four were shown, or any position with no list
/// at all) would make the app open the wrong shop or none. Dropped, so the
/// intent falls back to what else it says; an order or call left with
/// nothing to point at is dropped whole, like validateIntent would.
function checkPosition(intent: Intent, lastResults: LastResultsDto | undefined): Intent | null {
  if (intent.referencedPosition === null) return intent;
  const shown = lastResults?.items.length ?? 0;
  if (intent.referencedPosition <= shown) return intent;
  const fixed = { ...intent, referencedPosition: null };
  if ((fixed.kind === 'order' || fixed.kind === 'call') && !fixed.placeName && !(fixed.category && fixed.orderItems?.length)) {
    return null;
  }
  return fixed;
}

function buildLastResultsBlock(lastResults: LastResultsDto): string {
  const label = sanitizeForPrompt(lastResults.label);
  const lines = lastResults.items.map((i) => `${i.position}. ${sanitizeForPrompt(i.name)}`).join('\n');
  return `\n\nآخر نتائج عُرضت على المستخدم (الفئة: ${label}):\n${lines}\nإذا أشار المستخدم لأحد هذه العناصر بالترتيب (الأول/الثاني/...)، ضع رقم الترتيب في referencedPosition واجعل brandHint=null. إذا طلب شيئاً "شبيه/مثله" بدون رقم محدد، استخدم فئة هذه القائمة (${label}) دون تحديد referencedPosition أو brandHint.
وإذا بدّه **يطلب من** أحد هذه العناصر — بالترتيب ("بدي أطلب من التاني"، "اطلبلي من الأول شاورما")، أو باسمه ("بدي أطلب من ${sanitizeForPrompt(lastResults.items[0]?.name ?? '')}")، أو بضمير ("اطلبلي منه"، "شو عندهم؟") والقائمة فيها عنصر واحد أو حدّد العنصر برسالته السابقة — فهي kind="order" مع referencedPosition=رقمه وplaceName=اسمه كما هو بالقائمة، وorderItems الأصناف اللي ذكرها (أو [] إذا ما ذكر أصناف).
**بس مع فعل طلب صريح** (أطلب/اطلب لي/وصّي/جهّز لي/خذ لي/أبي من/وش عندهم/قائمتهم). الرقم أو الاسم **لحاله** ("الثاني"، "الأخير"، "مطعم الماهر") بلا فعل طلب = عرض العنصر، kind="place" مع referencedPosition — **مو** طلب.
referencedPosition هو رقم العنصر **بهذه القائمة بالضبط** (من 1 إلى ${lastResults.items.length})، لا رقم ذكره المستخدم برسالة سابقة لقائمة أقدم — مثلاً إذا القائمة فيها عنصر واحد فرقمه 1 حتى لو اختاره المستخدم قبل بكلمة "الثاني".`;
}

function buildBasketBlock(basket: BasketDto, brandName: string): string {
  const shop = sanitizeForPrompt(basket.placeName) || 'المحل';
  const lines = basket.items.map((i) => `- ${i.quantity} × ${sanitizeForPrompt(i.name)}`).join('\n');
  return `\n\nسلة مفتوحة الحين عند العميل (من ${shop}):\n${lines}
إذا الرسالة تعديل على هذي السلة — شيل/احذف/بلاش صنف، زيد واحد أو "زيدها واحد"، غيّر الكمية ("خليها ٣")، بدّل صنف بصنف، أو أضف صنف ("وبيبسي") — رجّع نية وحدة kind="order" بنفس placeName ("${shop}") وorderItems = **السلة كاملة بعد التعديل** (مو بس اللي تغيّر)، لأن التطبيق يستبدل السلة بالكامل. "زيدها واحد" بلا اسم صنف = آخر صنف بالقائمة. وإذا طلب شي ما له علاقة بالسلة (بحث مكان، سؤال)، تعامل معه عادي وتجاهل هذا القسم. ${brandName} ما يؤكد الطلب بنفسه — التأكيد من زر السلة.`;
}

/// What the keyword table read in the same message, offered to the model as a
/// second opinion. The two miss different things: the table knows thousands of
/// dialect words by heart ("منحل"، "سكراب"), the model reads the sentence.
function buildHintBlock(intents: Intent[]): string {
  if (!intents.length) return '';
  const lines = intents.map((i) => {
    const seen: Record<string, unknown> = { kind: i.kind };
    if (i.category) seen.category = i.category;
    if (i.customTag) seen.customTag = i.customTag;
    if (i.label) seen.label = sanitizeForPrompt(i.label);
    if (i.profession) seen.slug = i.profession;
    if (i.rank !== 'nearest') seen.rank = i.rank;
    if (i.referencedPosition) seen.referencedPosition = i.referencedPosition;
    if (i.placeName) seen.placeName = sanitizeForPrompt(i.placeName);
    if (i.orderItems?.length) seen.orderItems = i.orderItems.map((o) => ({ name: sanitizeForPrompt(o.name), quantity: o.quantity }));
    return `- ${JSON.stringify(seen)}`;
  });
  return `\n\n# قراءة القاموس لهذي الرسالة
مطابقة كلمات آلية، تعرف أسماء الأماكن والمهن زين بس ما تفهم الجملة:
${lines.join('\n')}
استعملها كرأي ثاني: إذا توافق معنى الرسالة خذ فئتها أو مهنتها مثل ما هي (للمهنة حط label بحقل profession)، وإذا كانت الكلمة وصف أو قصة أو شكوى عن شي صار أو جزء من طلب ثاني تجاهلها. المعنى لك أنت، والقاعدة الأساسية ما تتغير: كلام بلا طلب = offTopic.`;
}

/// Added when the first reading came back "ما فهمت".
const SECOND_LOOK_BLOCK: string = `\n\n# نظرة ثانية
أول قراءة لهذي الرسالة ما فهمتها. غالباً فيها كلمة مكتوبة غلط (حرف ناقص أو زايد أو مبدّل بجاره على الكيبورد أو مقلوب)، أو عربي بحروف إنجليزية، أو حاجة موصوفة بلا اسمها. اقرأ كل كلمة وشف أقرب كلمة معروفة لها بهالسياق، وإذا طلع طلب واضح رجّعه. وإذا بقت حروف عشوائية أو كلام بلا طلب، خلّ notUnderstood=true ولا تخمّن.`;

/// "أجاني الطلب ناقص": the shop is the one who can fix it.
function sentOrderReply(shop: string): string {
  return shop
    ? `حقك علينا 🙏 المحل هو اللي يقدر يحلّها. قل لي «اتصل على ${shop}» وأطلّع لك رقمه.`
    : 'حقك علينا 🙏 المحل هو اللي يقدر يحلّها. قل لي اسمه وأطلّع لك رقمه تتصل عليه.';
}

/// No trade on the list installs heaters, and the closest name to "فني تركيب
/// صوبات" was a scaffolder. The table sends those to appliance repair.
function heaterRepair(intent: Intent, message: string): Intent {
  if (intent.kind !== 'professional' || !/صوب|دفاي|مدفا/u.test(normalizeArabic(message))) return intent;
  const read = keywordClassifyInContext(message, { history: [], lastResults: null });
  return read.length === 1 && read[0].category === 'appliance_repair' ? read[0] : intent;
}

/// Categories a feeling or a refusal can mention without asking for one.
const MODELS_CALL = new Set(['restaurant', 'cafe', 'pharmacy', 'clinic', 'hospital', 'park']);

/// The app waits 8s for /classify. A second look starts only when this much
/// is left of the budget, and ends inside it.
const CLASSIFY_BUDGET_MS = 7000;
const MIN_SECOND_LOOK_MS = 2000;

// A reply that turns the customer away instead of searching. Matched on the
// model's own text, in both dialects.
const REFUSAL_RE = /ما\s*(?:بقدر|بقدرش|اقدر|أقدر|نقدر|بنقدر|عندنا\s+خدمة|نوفر|بنوفر)|(?:مش|مو)\s+(?:متوفر|متاح|بقدر)|لا\s+(?:أستطيع|استطيع|نستطيع|يمكنني)|غير\s+متوفر/u;

// Exposed for tests only: validateIntent is where a malformed model response
// gets turned into something safe, and that deserves direct coverage rather
// than being reachable only through a live Groq call.
export const validateIntentForTest = validateIntent;

/// "أقرب مطعم", "اقرب صيدليه", "كافيه" — a handful of opening messages are
/// most of the traffic, and each one pays for the ~7k-token prompt. A
/// standalone message (no history, list, basket or voice) means the same
/// thing every time, so its answer is kept for a while.
const CACHE_TTL_MS = 10 * 60 * 1000;
const CACHE_MAX_ENTRIES = 500;

@Injectable()
export class ClassifyService {
  private readonly cache = new Map<string, { expiresAt: number; value: unknown }>();

  constructor(
    private readonly llm: LlmService,
    private readonly learning: LearningService,
  ) {}

  /// Null when the answer depends on more than the words: anything said
  /// before, a list or basket on screen, or a voice note's tone. The lesson
  /// version is in the key so teaching MIVO takes effect at once.
  private cacheKey(dto: ClassifyRequestDto): string | null {
    if (dto.history?.length || dto.lastResults || dto.basket?.items.length || dto.voice) return null;
    const words = normalizeArabic(dto.message);
    const { part, ramadan } = marketTime();
    return words ? `${brandFor(dto.brand).dialect}|${lessonRegistry.version}|${part}|${ramadan}|${words}` : null;
  }

  async classify(sent: ClassifyRequestDto) {
    const dto = readable(sent);
    const key = this.cacheKey(dto);
    const hit = key ? this.cache.get(key) : undefined;
    if (hit && hit.expiresAt > Date.now()) return structuredClone(hit.value) as Awaited<ReturnType<ClassifyService['classifyUncached']>>;

    const understood = await this.classifyUncached(dto);
    // Here, so every way of understanding a message — the model, a taught
    // lesson, the keyword table — gets its conditions read the same way.
    const intents = applyConditions(understood.intents as Intent[], dto.message, trimContext(dto).history);
    const result = { ...understood, reply: withoutCliche(understood.reply), intents: fixFoodNames(applyMealTime(intents, dto.message, marketTime())) };

    // Only a search the model understood. Greetings vary on purpose
    // (temperature), and a miss must reach recordGap every time it is asked
    // — the learning queue ranks gaps by how often they come up.
    if (key && !result.offTopic && !('source' in result)) {
      if (this.cache.size >= CACHE_MAX_ENTRIES) this.cache.delete(this.cache.keys().next().value!);
      this.cache.set(key, { expiresAt: Date.now() + CACHE_TTL_MS, value: structuredClone(result) });
    }
    return result;
  }

  private async classifyUncached(dto: ClassifyRequestDto) {
    const brand = brandFor(dto.brand);
    const { dialect } = brand;
    // قبل النموذج لا بعده — انظر constants/distress.ts: هاد الرد ما بيستاهل
    // يعتمد على نداء ممكن يرجع 429. ولا يُسجَّل كفجوة: MIVO فاهمه تماماً.
    if (isDistress(dto.message)) {
      return { offTopic: true, reply: SAUDI_DISTRESS_REPLY, intents: [], mood: 'neutral' as const };
    }

    const danger = gasDangerReply(dto.message);
    if (danger) return { offTopic: true, reply: danger, intents: [], mood: 'urgent' as const };

    if (isUnwell(dto.message)) {
      return { offTopic: true, reply: UNWELL_REPLY, intents: [], mood: 'neutral' as const };
    }

    const correction = correctionIn(dto.message);
    if (correction) {
      const reread = await this.reread(dto, correction);
      if (reread) return reread;
    }

    // A second mid-conversation system-role message isn't something
    // Llama-family chat templates are trained on (system is reserved for
    // position 0), so "last shown results" context is appended to the one
    // system turn instead of injected as its own message.
    const taught = this.lessonAnswer(dto);
    if (taught) return taught;

    const { history } = trimContext(dto);
    const talk = pleasantry(dto.message, history, marketTime()) ?? jokeFor(dto.message, history) ?? tradeOfSomeone(dto.message);
    if (talk) return { offTopic: true, reply: talk, intents: [], mood: 'neutral' as const };

    // "اي بدي" after "بدك … قريب؟": do what was offered. An open basket makes
    // a yes about the basket, which the app and the model settle.
    const offer = dto.basket?.items.length ? null : acceptedOffer(dto.message, history);
    const offered = offer ? offeredSearch(offer, history, dto.lastResults) : null;
    const picked = dto.basket?.items.length ? null : pickedFromOffer(dto.message, history);
    if (picked) return { offTopic: false, reply: null, intents: [picked], mood: 'neutral' as const, source: 'offer' as const };
    if (offered?.intents.length) return { offTopic: false, reply: null, intents: offered.intents, mood: 'neutral' as const, source: 'offer' as const };
    // Said instead of the same offer again. The request behind the yes is what
    // MIVO needs taught, not the "اي".
    const cantFind = () => {
      this.recordGap({ ...dto, message: requestBehind(history) ?? dto.message }, CANT_FIND_REPLY);
      return { offTopic: true, reply: CANT_FIND_REPLY, intents: [], mood: 'neutral' as const };
    };

    const needs = situationIntents(dto.message);
    if (needs.length) return { offTopic: false, reply: null, intents: needs, mood: 'neutral' as const, source: 'situation' as const };

    const context = trimContext(dto);
    const prompt = buildSystemPrompt(brand);
    const withList = dto.lastResults ? `${prompt}${buildLastResultsBlock(dto.lastResults)}` : prompt;
    const withBasket = dto.basket?.items.length ? `${withList}${buildBasketBlock(dto.basket, brand.name)}` : withList;
    const withResults = `${withBasket}${buildTimeBlock(marketTime())}${buildHintBlock(this.keywordIntents(dto))}`;
    // Prosody notes go last so they sit closest to the message they
    // describe, and only for voice — see buildVoiceBlock.
    const inTalk = history.length ? `${withResults}${CONVERSATION_BLOCK}` : withResults;
    const toldYes = offer ? `${inTalk}${ACCEPTED_BLOCK}` : inTalk;
    const systemContent = dto.voice ? `${toldYes}${buildVoiceBlock(dto.voice)}` : toldYes;

    const startedAt = Date.now();
    const ask = (system: string, extra: { effort?: 'medium'; timeoutMs?: number } = {}) =>
      this.llm.complete({
        purpose: 'classify',
        messages: [{ role: 'system', content: system }, ...context.history, { role: 'user', content: context.message }],
        // Was 0 (fully deterministic) — bumped slightly so the `reply` field
        // (small talk/off-topic text) doesn't sound robotically identical every
        // time. category/rank/kind are small enums, so a modest bump is unlikely
        // to destabilize them, but this is a judgment call worth re-checking if
        // classification quality drops.
        temperature: 0.2,
        // gpt-oss spends part of this on hidden reasoning before the JSON;
        // at 500, three intents with order items and a reply could be cut
        // off mid-object and fall to the keyword table as a parse error.
        maxTokens: 1600,
        ...extra,
      });

    let content: string;
    try {
      ({ content } = await ask(systemContent));
    } catch (error) {
      // Groq's free tier runs out long before the day does (a 429), and
      // the app's own offline table knows a fraction of what this one does.
      // Answer from the keyword table when it understands the message; when
      // it doesn't, fail exactly as before so the app's local replies
      // (greetings, thanks, "وضّح لي") still take over.
      const fallback = this.keywordAnswer(dto);
      if (fallback) return fallback;
      if (offer && !offered?.choice) return cantFind();
      throw error;
    }

    let parsed: any;
    try {
      parsed = JSON.parse(content);
    } catch {
      const fallback = this.keywordAnswer(dto);
      if (fallback) return fallback;
      throw new HttpException({ error: 'parse_error' }, HttpStatus.BAD_GATEWAY);
    }

    // "ما فهمت" is the worst answer the customer can get, so it is never the
    // first one: read it again, thinking harder. Any failure here keeps the
    // first answer.
    const left = CLASSIFY_BUDGET_MS - (Date.now() - startedAt);
    if (parsed?.offTopic === true && parsed.notUnderstood === true && left >= MIN_SECOND_LOOK_MS) {
      try {
        const second = JSON.parse((await ask(`${systemContent}${SECOND_LOOK_BLOCK}`, { effort: 'medium', timeoutMs: left })).content);
        if (second?.offTopic === false && Array.isArray(second.intents) && second.intents.some((i: any) => validateIntent(i))) {
          parsed = second;
        }
      } catch {
        // Keep the first reading.
      }
    }

    // Read for every outcome, off-topic included: a customer venting at MIVO
    // is off-topic and is exactly who should get a short answer back.
    const mood = validateMood(parsed.mood);

    if (parsed.offTopic === true) {
      const reply = typeof parsed.reply === 'string' ? parsed.reply : null;

      // offTopic يغطي تلات حالات مختلفة تماماً (انظر قسم offTopic بالبرومبت):
      // تحية ودردشة، ومزاج غامض، و«رسالة ما فهمتها». أول ثنتين MIVO فاهمهن
      // وبيجاوبهن صح — تسجيلهن بيغرق طابور التعلّم بتحيات. الثالثة هي
      // بالضبط اللي بدنا نتعلّم منها، وهي كمان الأشيع: البرومبت بيطلب من
      // النموذج يقول «ما فهمتك» بنفسه، فما بتوصل أبداً للمسار الاحتياطي
      // تحت (intents فاضية). فبدون notUnderstood كان أغلب «ما فهمتك» يضيع.
      if (parsed.notUnderstood === true) {
        this.recordGap(dto, reply);
        // The model gave up, but the words are ones MIVO knows ("قاعة
        // افراح", "بنشر"): a search beats "ما فهمتك". The gap stays
        // recorded so the model itself gets taught the phrasing.
        const fallback = this.keywordAnswer(dto, mood);
        if (fallback) return fallback;
      }

      // "آسف، ما بقدر احجز طيران، بس بقدر أساعدك تلاقي مطعم" — the model
      // understood and still answered with a refusal, so notUnderstood was
      // never set. When the words ask for something MIVO can find (a travel
      // agency, a driver), find it; and log the miss so the model is taught.
      if (reply && REFUSAL_RE.test(reply)) {
        const fallback = this.keywordAnswer(dto, mood);
        if (fallback) {
          this.recordGap(dto, reply);
          return fallback;
        }
      }

      // "قطتي مريضة شو اعمل" got advice and a list of choices, with the vet
      // already named in the keyword reading. That table answers no small
      // talk in the whole corpus, so when it names a place or a trade the
      // customer gets the search. Food and health stay the model's call:
      // "جوعان بس ما بدي مطعم" and "انا مريض" are answered with choices.
      if (!isSentOrderComplaint(dto.message)) {
        const known = this.keywordAnswer(dto, mood);
        const starving = /من الجوع|ميت(?:ه)? جوع/u.test(normalizeArabic(dto.message));
        const clear = known?.intents.every(
          (i) => (i.kind === 'place' && (!MODELS_CALL.has(i.category ?? '') || (starving && i.category === 'restaurant'))) || i.kind === 'professional',
        );
        if (known && clear) return known;
      }

      const answer = (await this.talk(dto, startedAt)) ?? reply;
      if (offer && !offered?.choice && (!answer || (parsed.notUnderstood === true && answer === reply) || repeatsOffer(answer, offer))) return cantFind();

      return { offTopic: true, reply: answer, intents: [], mood };
    }

    const rawIntents = Array.isArray(parsed.intents) ? parsed.intents.slice(0, MAX_INTENTS) : [];
    const intents = rawIntents
      .map((raw: any) => validateIntent(raw))
      .map((intent: Intent | null) => (intent ? checkPosition(intent, dto.lastResults) : null))
      .map((intent: Intent | null) => (intent ? heaterRepair(intent, dto.message) : null))
      .filter(Boolean);

    // النموذج ردّ بنوايا لكن ما نجت منها ولا وحدة (فئة مخترعة، مهنة خارج
    // القائمة، طلب بلا محل...). كان هذا يرمي 502، والعميل يفسّر أي خطأ كفشل
    // خادم فيسقط للمطابقة المحلية بالكلمات المفتاحية — وهي بدورها ترجع
    // "مطعم" كافتراضي لأي رسالة بلا كلمة فئة. فالنتيجة إن سؤالاً غير مفهوم
    // يُجاب ببحث عن مطاعم قريبة، وهو أسوأ رد ممكن.
    //
    // الخادم هنا يعرف أكثر من العميل: النداء نجح والنموذج ردّ، بس ما طلع
    // منه طلب نفهمه. فيُعامل كطلب توضيح صريح بدل خطأ — نستخدم reply النموذج
    // إذا كتب واحداً، وإلا نص ثابت بلهجة العلامة.
    if (intents.length === 0) {
      const modelReply = typeof parsed.reply === 'string' ? parsed.reply.trim() : '';
      const reply = modelReply || SAUDI_CLARIFY_REPLY;

      // هون بالضبط MIVO بيعترف إنه ما فهم — فهون بالضبط ينحفظ السؤال.
      // مش عند offTopic: التحية والشكر والسؤال عن الخدمة كلها offTopic
      // وMIVO بيجاوبها صح، فتسجيلها بيغرق الطابور بضجيج. أما الوصول لهون
      // فمعناه إن النموذج ردّ وما طلع منه ولا نية نقدر ننفذها — وهاي فجوة
      // حقيقية بالفهم، بتستاهل درس.
      //
      this.recordGap(dto, reply);

      const fallback = this.keywordAnswer(dto, mood);
      if (fallback) return fallback;
      // "تمام، رح ابعتلك أقرب مهندس ذرة": a promise with nothing behind it.
      if (offer && !offered?.choice && (!modelReply || repeatsOffer(modelReply, offer))) return cantFind();

      return { offTopic: true, reply, intents: [], mood };
    }

    // «أجاني الطلب ناقص وحدة» came back as a fresh order for the missing
    // item. A complaint about an order already sent must never fill a basket;
    // the shop is the one who can fix it, so the answer points at calling it.
    const order = (intents as Intent[]).find((i) => i.kind === 'order');
    if (order && !dto.basket?.items.length && isSentOrderComplaint(dto.message)) {
      const shop = order.placeName ? sanitizeForPrompt(order.placeName) : '';
      const reply = sentOrderReply(shop);
      return { offTopic: true, reply, intents: [], mood };
    }

    // النموذج الاحتياطي بيسقط أحياناً طلباً من رسالة فيها أكثر من طلب —
    // القسمة بالكلمات بتكمّله (انظر completeWithClauses).
    return { offTopic: false, reply: null, intents: completeWithClauses(intents as Intent[], multiRequestIntents(dto.message)), mood };
  }

  /** The reply itself, written from the conversation. The classifier's own
   * `reply` reads the last message through a prompt about sorting it, and
   * came back with the same list of choices whatever had been said. Null —
   * nothing said before, no time left, or a failure — keeps the first one. */
  private async talk(dto: ClassifyRequestDto, startedAt: number): Promise<string | null> {
    const brand = brandFor(dto.brand);
    const { history, message } = trimContext(dto);
    const left = CLASSIFY_BUDGET_MS - (Date.now() - startedAt);
    if (!history.length || left < MIN_SECOND_LOOK_MS) return null;
    const shown = dto.lastResults?.items.length
      ? `\n\n# معروض قدامه (${sanitizeForPrompt(dto.lastResults.label)})\n${dto.lastResults.items.slice(0, 8).map((i) => `${i.position}. ${sanitizeForPrompt(i.name)}`).join('\n')}`
      : '';
    try {
      const { content } = await this.llm.complete({
        purpose: 'classify',
        messages: [{ role: 'system', content: `${buildTalkPrompt(brand)}${shown}${buildTimeBlock(marketTime())}` }, ...history, { role: 'user', content: message }],
        temperature: 0.4,
        maxTokens: 900,
        timeoutMs: left,
      });
      const reply = JSON.parse(content)?.reply;
      return typeof reply === 'string' && reply.trim().length >= 2 && reply.length <= 700 ? reply.trim() : null;
    } catch {
      return null;
    }
  }

  /** The customer said the last answer missed the point: note what was misread,
   * and read that message again knowing which reading was wrong. Null when
   * they went on to say what they meant — that is an ordinary message. */
  private async reread(dto: ClassifyRequestDto, correction: 'bare' | 'with_more') {
    const brand = brandFor(dto.brand);
    const { dialect } = brand;
    const { history } = trimContext(dto);
    const at = history.map((h) => h.role).lastIndexOf('user');
    const misread = at >= 0 ? history[at].content : '';
    // Wrong twice in a row: guessing a third time is worse than asking.
    const again = !misread || correctionIn(misread) !== null;

    const shown = dto.lastResults?.label || history.slice(at + 1).find((h) => h.role === 'assistant')?.content || '';
    const understoodAs = sanitizeForPrompt(shown);
    if (!again) this.recordGap({ ...dto, message: misread }, understoodAs, 'misread');
    if (correction === 'with_more') return null;

    // The model likes its first answer, so what was refused is worked out here
    // and not accepted back: what the list's title names, or without a title,
    // what the words name.
    const read = (text: string) => (text ? keywordClassifyInContext(text, { history: [], lastResults: null }) : []) as Intent[];
    const titled = read(dto.lastResults?.label ?? '');
    const byWords = read(misread);
    const refused = new Set((titled.length ? titled : byWords).map(readingOf));
    const ask = { offTopic: true, reply: ASK_AGAIN_REPLY, intents: [], mood: 'neutral' as const };
    if (again) return ask;
    // "بدي دهان" shown paint shops, while the word table says a painter.
    const other = byWords.filter((i) => !refused.has(readingOf(i)));
    if (titled.length && other.length) return { offTopic: false, reply: null, intents: other, mood: 'neutral' as const, source: 'keywords' as const };
    try {
      const { content } = await this.llm.complete({
        purpose: 'classify',
        messages: [
          { role: 'system', content: `${buildSystemPrompt(brand)}${REREAD_BLOCK}` },
          ...history,
          { role: 'user', content: rereadRequest(misread, sanitizeForPrompt(dto.lastResults?.label ?? '')) },
        ],
        temperature: 0.2,
        maxTokens: 1600,
        effort: 'medium',
      });
      const parsed = JSON.parse(content);
      if (parsed?.offTopic === true) {
        // "ما فهمت" with the stock examples is no answer to "you got it wrong";
        // only a question about their own words beats ours.
        const asks = parsed.notUnderstood !== true && typeof parsed.reply === 'string' && parsed.reply.includes('؟') && !/ما (?:فهمت|ضبطت)/u.test(parsed.reply);
        return asks ? { ...ask, reply: parsed.reply } : ask;
      }
      const intents = (Array.isArray(parsed?.intents) ? parsed.intents.slice(0, MAX_INTENTS) : [])
        .map((raw: any) => validateIntent(raw))
        .map((intent: Intent | null) => (intent ? checkPosition(intent, dto.lastResults) : null))
        .filter((intent: Intent | null): intent is Intent => !!intent && !refused.has(readingOf(intent)) && intent.label !== (dto.lastResults?.label ?? ''));
      return intents.length ? { offTopic: false, reply: null, intents, mood: validateMood(parsed.mood) } : ask;
    } catch {
      return ask;
    }
  }

  /** The owner's own answer when this exact question was taught, or null.
   *
   * Lessons that point at "the second one on the list" are left to the model:
   * whether they apply depends on what this customer was shown, which a
   * stored answer can't know. */
  private lessonAnswer(dto: ClassifyRequestDto) {
    const brand = brandFor(dto.brand);
    const lesson = lessonRegistry.exactMatch(dto.message, brand.dialect);
    if (!lesson) return null;

    if (lesson.intents.length === 0) {
      return lesson.reply ? { offTopic: true, reply: lesson.reply, intents: [], mood: 'neutral' as const, source: 'lesson' as const } : null;
    }
    if (lesson.intents.some((i) => i.referencedPosition != null)) return null;
    const intents = lesson.intents.map((raw) => validateIntent(raw)).filter(Boolean);
    if (!intents.length) return null;
    return { offTopic: false, reply: null, intents, mood: 'neutral' as const, source: 'lesson' as const };
  }

  /** جواب القاموس (fallback/keyword-classifier.ts)، أو null إذا ما فهم.
   *
   * ما يُستعمل مع رسالة تشير لنتائج سابقة بلا كلمة مكان ("الثاني"،
   * "أرخص منه"): هذي يحلّها التطبيق من ذاكرته، والقاموس ما بيرجع لها شي
   * أصلاً. `source` للتشخيص فقط — التطبيق يتجاهل الحقول اللي ما يعرفها. */
  private keywordAnswer(dto: ClassifyRequestDto, mood: ReturnType<typeof validateMood> = 'neutral') {
    const intents = this.keywordIntents(dto);
    if (!intents.length) return null;
    return { offTopic: false, reply: null, intents, mood, source: 'keywords' as const };
  }

  private keywordIntents(dto: ClassifyRequestDto): Intent[] {
    // The conversation goes along: "في ارخص؟", "التاني", "وزيد ٢ فلافل"
    // name nothing themselves and borrow the search, list or order before them.
    return keywordClassifyInContext(dto.message, {
      history: trimContext(dto).history,
      lastResults: dto.lastResults ?? null,
      basket: dto.basket ?? null,
    })
      .map((intent) => checkPosition(intent as Intent, dto.lastResults))
      .filter((intent): intent is Intent => !!intent);
  }

  /** يسجّل سؤالاً ما فهمه MIVO، بلا انتظار.
   *
   * المستخدم مستني رده، وكتابة سطر تعلّم ما بتستاهل تأخيره ولا تحويل رد
   * ناجح لخطأ. و.catch() موجود رغم إن record بيبلع أخطاءه أصلاً — وعد غير
   * منتظَر برفض بيوقّف Node كلها، وهاد ثمن ما بنقبله مقابل سطر إحصائي. */
  private recordGap(dto: ClassifyRequestDto, reply: string | null, source: 'user' | 'misread' = 'user'): void {
    this.learning
      .record({
        message: dto.message,
        brand: dto.brand || DEFAULT_BRAND,
        dialect: brandFor(dto.brand).dialect,
        ricoReply: reply ?? '',
        source,
      })
      .catch(() => undefined);
  }
}
