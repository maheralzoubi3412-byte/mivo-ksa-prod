import { normalizeArabic } from '../../learning/constants/normalize';
import { MarketTime, PartOfDay } from '../../common/utils/market-time.util';
import { professionRegistry } from '../../professionals/constants/professions.registry';

// Small talk with one right kind of answer, given without the model.

const JOKES: string[] = [
    'واحد سأل راعي التاكسي: بكم للمطار؟ قال: خمسين ريال. قال: والشنطة؟ قال: الشنطة ببلاش. قال: خلاص وصّل الشنطة، وأنا ألحقها مشي 😂',
    'واحد شرى مكيف مكتوب عليه «يوفّر نص الكهربا». رجع ثاني يوم شرى واحد ثاني، عشان يوفّر الكهربا كلها 😂',
    'واحد اتصل على المطعم: عندكم توصيل؟ قالوا: إيه طبعاً. قال: زين، تعالوا وصّلوني لعندكم، أنا جوعان 😂',
    'المدرس: ليش متأخر؟ الطالب: شفت لوحة مكتوب عليها «أمامك مدرسة، خفّف السرعة» 😂',
    'واحد دخل الصيدلية: عندكم دوا للنسيان؟ قالوا: إيه. قال: إيه وش؟ 😂',
    'واحد بدا رجيم، أول شي سواه شال المراية من البيت 😂',
    'سألوا كسلان: وش تسوي إذا تعبت من القعدة؟ قال: أنسدح شوي 😂',
    'الدكتور قال لواحد نحيف: كل زين ثلاث مرات باليوم. رجع له بعد أسبوع: يا دكتور، ثلاث كبسات باليوم كثير، ما أقدر أكمّل! 😂',
    'واحد يقول لخويّه: أنا أصحى كل يوم الساعة خمس الصبح. قال: ما شاء الله، ووش تسوي؟ قال: أشوف الساعة وأرجع أنام 😂',
  ];
const ASKS_JOKE = /^(?:(?:طيب|يلا|هات|هاتلي|قل لي|قول لي|قل|عطني|عطنا|ابي|ابغي|تعرف|لي|احكيلي|احكي لي|احكي|قلي|قوللي|بدي|بتعرف|عندك|في عندك|كمان|اعطيني|ضحكني|ممكن)\s+)*(?:ضحكني|(?:نكته|نكت|النكت|نكتتين)(?:\s+(?:حلوه|جديده|كمان|تانيه|ثانيه|بعد|بتضحك|تضحك|اردنيه|سعوديه))*)$/u;
const ANOTHER = /^(?:(?:كمان|بعد)(?: وحده| واحده)?|وحده (?:كمان|بعد|تانيه|ثانيه)|غيرها|هههه* (?:كمان|بعد)|نكته (?:تانيه|ثانيه))$/u;

const NO_MORE_JOKES: string = 'خلّصت النكت اللي عندي 😅 أحفظ لك كم وحدة وأرجع لك. الحين وش تحب أدلّك عليه؟';

type Turn = { role: string; content: string };

export function jokeFor(message: string, history: Turn[]): string | null {
  const jokes = JOKES;
  const text = normalizeArabic(message);
  const told = (joke: string) => history.some((h) => h.role === 'assistant' && h.content.slice(0, 40) === joke.slice(0, 40));
  const last = history[history.length - 1];
  const justTold = last?.role === 'assistant' && jokes.some((j) => last.content.slice(0, 40) === j.slice(0, 40));
  if (!ASKS_JOKE.test(text) && !(justTold && ANOTHER.test(text))) return null;
  const fresh = jokes.filter((j) => !told(j));
  return fresh.length ? fresh[Math.floor(Math.random() * fresh.length)] : NO_MORE_JOKES;
}

const WHO = /^(?:و?(انا)|(?:و?(?:اخوي|ابوي|عمي|خالي|جوزي|زوجي|ابني|صاحبي|خويي|ولدي|الوالد|رفيقي|جاري|جارنا|نسيبي|ابن عمي|ابن خالي)))\s+(?:هو\s+)?(?:بشتغل\s+|يشتغل\s+|اشتغل\s+|معلم\s+(?=\S+$))?(.+)$/u;

/** Trades people have that the list files under a shop or a fuller name. */
const OTHER_TRADES = new Set(['حلاق', 'خياط', 'ميكانيكي', 'طباخ', 'سواق', 'لحام', 'معلم', 'محاسب', 'محامي', 'مهندس']);

/** "اخوي سباك" tells, it doesn't ask. Exact trade names only: "اخوي مريض" is
 * one letter from a nurse. */
const LIST_YOUR_TRADE: { mine: string; theirs: string } = {
    mine: 'الله يعطيك العافية ويقوّيك 💪 سجّل مهنتك بحسابك هنا بالتطبيق، وأي أحد قريب منك يحتاجك يلقاك ويرسل لك.',
    theirs: 'ما شاء الله، الله يعطيه العافية 💪 خلّه يسجّل مهنته بحسابه هنا بالتطبيق، وأي أحد قريب منه يحتاجه يلقاه ويرسل له.',
  };

export function tradeOfSomeone(message: string): string | null {
  const m = WHO.exec(normalizeArabic(message));
  if (!m) return null;
  const known = OTHER_TRADES.has(m[2]) || professionRegistry.active().some((p) => [p.label, ...p.aliases].some((a) => normalizeArabic(a) === m[2]));
  if (!known) return null;
  return m[1] ? LIST_YOUR_TRADE.mine : LIST_YOUR_TRADE.theirs;
}

// ─── Hello, thanks, bye, what time is it ───────────────────────────────────

const pick = <T>(list: T[]): T => list[Math.floor(Math.random() * list.length)];

/** Something to offer that makes sense at this hour. */
const OFFERS: Record<PartOfDay, string[]> = {
    الصبح: ['إذا للحين ما أفطرت، أدلّك على أقرب فوّال 🥐', 'قهوة الصبح عليّ أدلّك وينها ☕', 'صحن فول وتميس من جنبك؟ 🧆'],
    الظهر: ['وش ودك على الغدا؟ 🍽️', 'إذا الغدا للحين ما انحل، قل لي وش نفسك فيه 😋', 'إذا جعت أدوّر لك على مطعم قريب 🍗'],
    العصر: ['قهوة العصر وين تبيها؟ ☕', 'وقت حلا صغير، وش رايك بكنافة؟ 🍰', 'تبي كافيه هادي تجلس فيه؟ ☕'],
    المسا: ['وش العشا اليوم؟ 😋', 'شاورما ولا بيتزا الليلة؟ 🌯', 'إذا طالع تسهر، أدلّك على كافيه حلو ☕'],
    'آخر الليل': ['للحين صاحي؟ أشوف لك مين فاتح الحين 🌙', 'إذا جعت بهالليل، أدوّر لك على شي فاتح 🌯', 'تبي صيدلية مناوبة ولا شي تاكله؟ 🌙'],
  };
const RAMADAN_OFFERS: string[] = ['وش ناقصكم للسفرة اليوم؟ 🌙', 'تبي سمبوسة أو لقيمات؟ أدلّك على أقرب محل 🌙', 'أي شي ناقص البيت، قل لي وأدلّك 🌙'];

// Customers in Saudi write in more than one dialect, so "كيفك" and "شلونك" are
// both understood; the answer is Saudi.
const TAIL = '(?:\\s+(?:كيفك|كيف حالك|كيف الحال|شو اخبارك|شو الاخبار|وش اخبارك|شخبارك|وش الاخبار|شلونك|وشلونك|كيفكم|يا (?:غالي|الغالي|حلو|كبير|طيب|زلمه|بعدي)|يالغالي|(?:يا )?(?:mivo|ميفو|مايفو|ريكو)|كتير|مره|والله|ورحمه الله|وبركاته|ورحمه الله وبركاته|اخي|حبيبي|تمام|طيب|انا منيح|انا بخير))*';
const TALK: { re: RegExp; says: string[]; offer: boolean }[] = [
  {
    re: new RegExp(`^(?:السلام عليكم|سلام عليكم|سلام)${TAIL}$`, 'u'),
    says: ['وعليكم السلام ورحمة الله، هلا والله!', 'وعليكم السلام، يا هلا ومرحبا!'],
    offer: true,
  },
  {
    re: new RegExp(`^(?:صباح الخير|صباحو|صباح النور|يسعد صباحك)${TAIL}$`, 'u'),
    says: ['صباح النور والسرور ☀️', 'يا صباح الورد! ☀️'],
    offer: true,
  },
  {
    re: new RegExp(`^(?:مسا الخير|مساء الخير|يسعد مساك|مساء النور)${TAIL}$`, 'u'),
    says: ['مساء النور والسرور!', 'يا مساء الورد!'],
    offer: true,
  },
  {
    re: new RegExp(`^(?:مرحبا|مرحبتين|هلا|هلا والله|هلا وغلا|اهلا|اهلين|يا هلا|ياهلا|هاي|hi|hello|hey|هلو|الو|كيفك|كيف حالك|كيف الحال|شو اخبارك|وش اخبارك|شخبارك|شلونك|وشلونك|حياك|حياك الله)${TAIL}$`, 'u'),
    says: ['هلا والله، نوّرت!', 'حياك الله!', 'يا هلا، بخير الحمدلله وعساك بخير.', 'هلا وغلا!'],
    offer: true,
  },
  {
    re: /^(?:باي|باي باي|مع السلامه|يلا باي|في امان الله|فمان الله|تصبح علي خير|تصبحو علي خير|bye|سلام عليكم مع السلامه)(?:\s+(?:يسلمو|شكرا|مشكور|حبيبي))*$/u,
    says: ['مع السلامة، الله معك 👋', 'انتبه لنفسك، وأنا هنا أي وقت 👋', 'الله يسعدك، أشوفك على خير 👋'],
    offer: false,
  },
  // Cold alone is a feeling with choices; "البيت برد" and "بدي صوبة" are not this.
  {
    re: /^(?:(?:انا|والله|كتير|مره|ميت من)\s+)*(?:بردان|بردانه|بردانين|سقعان|البرد)(?:\s+(?:كتير|مره|حيل|والله|اليوم|الحين|هلا|جدا))*$/u,
    says: ['الله يدفّيك 🤍 وش يدفّيك أكثر؟\n☕ مشروب سخن من كافيه قريب\n🍲 شوربة من مطعم قريب\n🔥 دفاية للبيت'],
    offer: false,
  },
  {
    re: /^(?:يسلمو|يسلموا|شكرا|شكرا كتير|مشكور|مشكوره|تسلم|كفو|ما قصرت|جزاك الله خير|يعطيك العافيه|الله يعطيك العافيه|thanks|thank you|thx)(?:\s+(?:ما قصرت|كتير|مره|جزيلا|الك|لك|والله|يا غالي|يالغالي|حبيبي|يسلمو|شكرا|مشكور|يعطيك العافيه|الله يعطيك العافيه|تسلم|ايديك))*$/u,
    says: ['العفو، تحت أمرك!', 'ولو، ما سوينا شي 😊', 'حاضرين 😊', 'الله يعافيك، هذا واجبنا!'],
    offer: false,
  },
];
const ASKS_TIME = /^(?:(?:كم|قديش|شو|وش|اديش)\s+)?(?:صارت\s+)?الساعه(?:\s+(?:كم|قديش|الحين|هلا|هلق|هسا|لو سمحت|صارت))*$/u;
const ASKS_DAY = /^(?:شو|وش|اي|انو|ايش)\s+(?:اليوم|يوم اليوم|يوم احنا|يوم حنا|احنا اليوم)(?:\s+(?:اليوم|الحين|هلا))?$/u;

/** The few messages everyone sends, answered for this hour and never with the
 * line said last. Anything more than the greeting goes to the model. */
export function pleasantry(message: string, history: Turn[], time: MarketTime): string | null {
  const text = normalizeArabic(message).replace(/(\p{L})\1{2,}/gu, '$1');
  if (ASKS_TIME.test(text) && text !== 'الساعه') return `${time.text.replace('، الساعة', '، والساعة الحين')} ⏰`;
  if (ASKS_DAY.test(text)) return `اليوم ${time.text.split('،')[0]} 📅`;
  const talk = TALK.find((t) => t.re.test(text));
  if (!talk) return null;
  const last = [...history].reverse().find((h) => h.role === 'assistant')?.content ?? '';
  const unsaid = (list: string[]) => {
    const rest = list.filter((s) => !last.includes(s));
    return pick(rest.length ? rest : list);
  };
  const said = unsaid(talk.says);
  return talk.offer ? `${said} ${unsaid(time.ramadan ? RAMADAN_OFFERS : OFFERS[time.part])}` : said;
}

/** The closing line every reply used to end with, whatever was said. */
const CLICHE = /(?:^|(?<=[.!؟\n🤍😊😄😅❤️☕]))[^.!؟\n]*(?:بجهّ?زلك|[أا]جهّ?ز\s?لك)\s+(?:ال)?طلب(?:ك)?[^.!؟\n]*[.!؟]?/gu;

export function withoutCliche(reply: string | null): string | null {
  if (!reply) return reply;
  const rest = reply.replace(CLICHE, '').replace(/\n{2,}/g, '\n').trim();
  return rest.length >= 8 ? rest : reply;
}
