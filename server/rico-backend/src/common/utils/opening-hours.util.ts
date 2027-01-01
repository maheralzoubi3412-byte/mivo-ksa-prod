// "فاتح هلأ؟" from the hours a shop has on file. Three ways of writing them
// reach the database: the vendor form's own output ("Mo-Th 08:00-23:00; Fr
// 16:00-23:00", which the app's parser reads too), what vendors typed before
// that form existed ("يومياً ٨ص – ١٢م، الجمعة من ٤م"), and Google's weekday
// lines ("الاثنين: 9:00 ص – 10:00 م").
//
// Anything not fully understood is null, never a guess: "فاتح" about a closed
// shop sends someone there for nothing.

const MARKET_TIME_ZONE = 'Asia/Riyadh';
const DAY = 1440;
const NOON = 720;

/** Minutes from midnight. `sureUntil` ends the part we are certain of, `end`
 * the part it may still be open; an end past DAY runs into the next day. */
interface Span {
  start: number;
  sureUntil: number;
  end: number;
}

/** Index 0 = Sunday, like Date.getDay(). null = nothing said about that day. */
type Week = (Span[] | null)[];

const ALL_DAYS = [0, 1, 2, 3, 4, 5, 6];
const OSM_DAYS = ['Su', 'Mo', 'Tu', 'We', 'Th', 'Fr', 'Sa'];

const DAY_WORDS: Record<string, number> = {
  احد: 0, حد: 0,
  اثنين: 1, اتنين: 1, تنين: 1,
  ثلاثاء: 2, ثلاثا: 2, تلاتا: 2, تلاتاء: 2,
  اربعاء: 3, اربعا: 3,
  خميس: 4,
  جمعه: 5,
  سبت: 6,
};

function normalize(text: string): string {
  return text
    .replace(/[٠-٩]/g, (d) => String(d.charCodeAt(0) - 0x0660))
    .replace(/[\u064B-\u0652\u0640\u200e\u200f\u202a-\u202e]/g, '')
    .replace(/[أإآ]/g, 'ا')
    .replace(/ة/g, 'ه')
    .replace(/[\u00a0\u2000-\u200a\u202f\t]/g, ' ')
    .replace(/[–—‑−]/g, '-')
    .trim();
}

function daysFrom(first: number, last: number): number[] {
  const days = [first];
  for (let d = first; d !== last; ) days.push((d = (d + 1) % 7));
  return days;
}

function spanOf(start: number, end: number): Span {
  const until = end <= start ? end + DAY : end;
  return { start, sureUntil: until, end: until };
}

// ─── "Mo-Fr 08:00-22:00; Fr off" ───────────────────────────────────────────

function parseOsm(text: string): Week | null {
  const week: Week = Array(7).fill(null);
  for (const rule of text.split(';').map((r) => r.trim()).filter(Boolean)) {
    const m = /^(?:([A-Z][a-z](?:[-,][A-Z][a-z])*) )?(off|closed|\d{2}:\d{2}-\d{2}:\d{2}(?:,\d{2}:\d{2}-\d{2}:\d{2})*)$/.exec(rule);
    if (!m) return null;
    const days: number[] = [];
    for (const part of m[1]?.split(',') ?? []) {
      const [first, last = first] = part.split('-').map((d) => OSM_DAYS.indexOf(d));
      if (first < 0 || last < 0) return null;
      days.push(...daysFrom(first, last));
    }
    const spans: Span[] = [];
    if (/\d/.test(m[2])) {
      for (const range of m[2].split(',')) {
        const [start, end] = range.split('-').map((t) => Number(t.slice(0, 2)) * 60 + Number(t.slice(3)));
        if (start > DAY || end > DAY) return null;
        spans.push(spanOf(start, end));
      }
    }
    for (const d of days.length ? days : ALL_DAYS) week[d] = spans;
  }
  return week;
}

// ─── "يومياً ٨ص – ١٢م، الجمعة من ٤م" ───────────────────────────────────────

/** Days named at the start of a clause, and what is left after them. */
function takeDays(clause: string): { days: number[]; rest: string } | null {
  const everyDay = /^(?:يوميا|كل يوم|كل الايام|طول الاسبوع|جميع الايام)\s*:?\s*/.exec(clause);
  if (everyDay) return { days: ALL_DAYS, rest: clause.slice(everyDay[0].length) };

  const days: number[] = [];
  let rest = clause;
  let ranged = false;
  for (;;) {
    const m = /^(?:من\s+)?(?:يوم\s+)?(و)?(?:ال|(ل)ل)?([\u0621-\u064A]+)\s*:?\s*/.exec(rest);
    const day = m ? DAY_WORDS[m[3]] : undefined;
    if (!m || day === undefined) break;
    if ((ranged || m[2]) && days.length) days.push(...daysFrom(days.pop()!, day));
    else days.push(day);
    rest = rest.slice(m[0].length);
    // "السبت - الخميس": a dash with another day after it, not the hours' own.
    const dash = /^-\s*(?=(?:ال)?[\u0621-\u064A])/.exec(rest);
    ranged = !!dash;
    if (dash) rest = rest.slice(dash[0].length);
  }
  return ranged ? null : { days, rest };
}

const TIME = String.raw`(\d{1,2})(?::(\d{2}))?\s*(صباحا|الصبح|ص|مساء|المسا|م|ليلا|بالليل|الظهر|ظهرا|العصر|المغرب)?`;
const RANGE_RE = new RegExp(`^(?:من\\s+)?${TIME}\\s*-\\s*${TIME}$`);
const FROM_RE = new RegExp(`^(?:من|بعد)\\s+${TIME}$`);

const isMorning = (word: string | undefined) => word === 'ص' || word === 'صباحا' || word === 'الصبح';

function minutesOf(hour: string, minute: string | undefined, word: string | undefined): number | null {
  const h = Number(hour);
  const m = Number(minute ?? 0);
  if (m > 59) return null;
  if (!word) return h <= 24 ? h * 60 + m : null;
  if (h < 1 || h > 12) return null;
  if (isMorning(word)) return (h % 12) * 60 + m;
  if (h === 12 && /ليل/.test(word)) return m;
  return (h % 12) * 60 + NOON + m;
}

function parseSpan(text: string, literalNoon: boolean): Span | null {
  const from = FROM_RE.exec(text);
  if (from) {
    if (!from[3]) return null;
    const start = minutesOf(from[1], from[2], from[3]);
    // Closing time not given: shut before it, unknown after.
    return start === null ? null : { start, sureUntil: start, end: DAY };
  }

  const m = RANGE_RE.exec(text);
  if (!m) return null;
  const [, h1, m1, w1, h2, m2, w2] = m;
  if (!w1 && !w2) {
    // "08:00-22:00" is a 24-hour clock; "8-5" could be anything.
    const clock24 = m1 !== undefined && m2 !== undefined && (Number(h1) > 12 || Number(h2) > 12 || h1[0] === '0' || h2[0] === '0');
    if (!clock24) return null;
  } else if (!w2) return null;

  const start = minutesOf(h1, m1, w1 ?? w2);
  const end = minutesOf(h2, m2, w2);
  if (start === null || end === null) return null;
  // "4:00 - 11:00 م" shares its م; "9:00 - 5:00 م" can't.
  if (!w1 && w2 && start >= end) return null;

  // "٨ص - ١٢م": noon on paper, midnight to most people who write it.
  if (end === NOON && !literalNoon && w2 !== 'الظهر' && w2 !== 'ظهرا') {
    return start < NOON ? { start, sureUntil: NOON, end: DAY } : spanOf(start, DAY);
  }
  return spanOf(start, end);
}

function parseArabic(text: string): Week | null {
  const week: Week = Array(7).fill(null);
  let current: number[] = ALL_DAYS;
  for (const line of text.split(/[\n;؛]/).map((l) => l.trim()).filter(Boolean)) {
    // Google's lines are exact: "الاثنين: 9:00 ص - 12:00 م" does close at noon.
    const literalNoon = /^[\u0621-\u064A]+\s*:/.test(line) && /12:00/.test(line);
    for (const clause of line.split(/[،,]/).map((c) => c.trim()).filter(Boolean)) {
      const taken = takeDays(clause);
      if (!taken) return null;
      const { days, rest } = taken;
      if (days.length) current = days;

      let spans: Span[];
      if (/^(?:مغلق|مسكر|عطله|اجازه)$/.test(rest)) spans = [];
      else if (/^(?:مفتوح\s+|فاتح\s+|نعمل\s+)?(?:على مدار\s+)?(?:ال)?24 ساعه$/.test(rest)) spans = [spanOf(0, DAY)];
      else {
        // "٨ص الى ١٠م" — after the day names, so "السبت الى الخميس" is not touched here.
        const span = parseSpan(rest.replace(/\s+(?:الى|لحد|حتى|ل)\s*(?=\d)/g, ' - ').trim(), literalNoon);
        if (!span) return null;
        spans = [span];
      }
      // Named days replace what an earlier "يومياً" said; a clause with no day
      // is a second shift of the one before it.
      for (const d of current) week[d] = days.length || !week[d] ? spans : [...week[d]!, ...spans];
    }
  }
  return week;
}

function parseHours(raw: string): Week | null {
  const text = normalize(raw);
  if (!text) return null;
  if (text === '24/7') return Array(7).fill([spanOf(0, DAY)]);
  if (/^[A-Z][a-z][-, ]|^\d{2}:\d{2}-\d{2}:\d{2}/.test(text)) return parseOsm(text);
  return parseArabic(text.replace(/(سبت|احد|اثنين|ثلاثاء|اربعاء|خميس|جمعه)\s+(?:الى|لحد|حتى)\s+/g, '$1 - '));
}

function marketClock(now: Date): { day: number; minute: number } {
  const parts = new Intl.DateTimeFormat('en-US', {
    timeZone: MARKET_TIME_ZONE,
    weekday: 'short',
    hour: '2-digit',
    minute: '2-digit',
    hourCycle: 'h23',
  }).formatToParts(now);
  const part = (type: string) => parts.find((p) => p.type === type)!.value;
  return { day: OSM_DAYS.indexOf(part('weekday').slice(0, 2)), minute: Number(part('hour')) * 60 + Number(part('minute')) };
}

/** true / false when the hours settle it, null when they don't. */
export function isOpenAt(openingHours: string | null | undefined, now: Date = new Date()): boolean | null {
  if (!openingHours) return null;
  const week = parseHours(openingHours);
  if (!week) return null;

  const { day, minute } = marketClock(now);
  const today = week[day];
  // Last night's shift, seen from after midnight.
  const spans = [
    ...(today ?? []).map((s) => ({ ...s, at: minute })),
    ...(week[(day + 6) % 7] ?? []).map((s) => ({ ...s, at: minute + DAY })),
  ];
  if (spans.some((s) => s.at >= s.start && s.at < s.sureUntil)) return true;
  if (!today || spans.some((s) => s.at >= s.start && s.at < s.end)) return null;
  return false;
}
