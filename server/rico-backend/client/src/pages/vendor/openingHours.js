// Weekly hours as the search and the installed apps read them:
// "Sa-Th 08:00-23:00; Fr 16:00-01:00". Both readers treat an end before the
// start as "after midnight", and 00:00 as an end means midnight.

export const DAYS = [
  { key: 'Sa', label: 'السبت' },
  { key: 'Su', label: 'الأحد' },
  { key: 'Mo', label: 'الاثنين' },
  { key: 'Tu', label: 'الثلاثاء' },
  { key: 'We', label: 'الأربعاء' },
  { key: 'Th', label: 'الخميس' },
  { key: 'Fr', label: 'الجمعة' },
];

const ORDER = DAYS.map((d) => d.key);
const ALL_DAY = '00:00-24:00';
export const DEFAULT_SHIFT = { from: '09:00', to: '22:00' };

/** One entry per day of DAYS; an empty `shifts` is a closed day. */
export const defaultWeek = () => ORDER.map(() => ({ allDay: false, shifts: [{ ...DEFAULT_SHIFT }] }));

const isTime = (t) => /^([01]\d|2[0-3]):[0-5]\d$/.test(t);
const ranges = (day) => (day.allDay ? ALL_DAY : day.shifts.map((s) => `${s.from}-${s.to}`).join(',') || 'off');

/** What is wrong with the week, for the shop to fix, or null. */
export function weekProblem(week) {
  for (const [i, day] of week.entries()) {
    const name = DAYS[i].label;
    if (day.allDay) continue;
    if (day.shifts.some((s) => !isTime(s.from) || !isTime(s.to))) return `كمّل أوقات يوم ${name}.`;
    if (day.shifts.some((s) => s.from === s.to)) return `وقت الفتح والتسكير نفس الشي يوم ${name}.`;
    const [first, second] = day.shifts;
    if (second && (first.to <= first.from || second.from < first.to)) return `الفترة الثانية يوم ${name} لازم تبدأ بعد ما تخلص الأولى.`;
  }
  return null;
}

export function formatWeek(week) {
  const all = week.map(ranges);
  if (all.every((r) => r === ALL_DAY)) return '24/7';
  const rules = [];
  for (let i = 0; i < all.length; ) {
    let last = i;
    while (all[last + 1] === all[i]) last++;
    rules.push(`${last > i ? `${ORDER[i]}-${ORDER[last]}` : ORDER[i]} ${all[i]}`);
    i = last + 1;
  }
  return rules.join('; ');
}

/** The week behind a saved text, or null when it was typed by hand. */
export function parseWeek(text) {
  const value = (text || '').trim();
  if (value === '24/7') return ORDER.map(() => ({ allDay: true, shifts: [] }));
  const week = ORDER.map(() => null);
  for (const rule of value.split(';')) {
    const m = /^([A-Z][a-z])(?:-([A-Z][a-z]))? (off|\d{2}:\d{2}-\d{2}:\d{2}(?:,\d{2}:\d{2}-\d{2}:\d{2})?)$/.exec(rule.trim());
    if (!m) return null;
    const first = ORDER.indexOf(m[1]);
    const last = m[2] ? ORDER.indexOf(m[2]) : first;
    if (first < 0 || last < 0) return null;
    const allDay = m[3] === ALL_DAY;
    const shifts = allDay || m[3] === 'off' ? [] : m[3].split(',').map((r) => ({ from: r.slice(0, 5), to: r.slice(6) }));
    if (shifts.some((s) => !isTime(s.from) || !isTime(s.to))) return null;
    for (let d = first; ; d = (d + 1) % 7) {
      week[d] = { allDay, shifts: shifts.map((s) => ({ ...s })) };
      if (d === last) break;
    }
  }
  return week.every(Boolean) ? week : null;
}
