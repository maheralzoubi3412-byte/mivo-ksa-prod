import { Copy, Plus, X } from 'lucide-react';
import { DAYS, DEFAULT_SHIFT, defaultWeek } from './openingHours';

const MODES = [
  { key: 'open', label: 'فاتح' },
  { key: 'allDay', label: '٢٤ ساعة' },
  { key: 'closed', label: 'مسكّر' },
];

// index.css styles bare buttons and fields (green, full width), so both say
// what they want here.
const FIELD = 'bg-surface-container border-none rounded-xl px-3 py-2 text-sm outline-none focus:ring-2 focus:ring-primary/20';
const LINK = 'bg-transparent px-1.5 py-1 text-xs font-bold text-primary flex items-center gap-1';

const modeOf = (day) => (day.allDay ? 'allDay' : day.shifts.length ? 'open' : 'closed');
const copyDay = (day) => ({ allDay: day.allDay, shifts: day.shifts.map((s) => ({ ...s })) });

function TimeInput({ value, label, onChange }) {
  return (
    <input
      type="time"
      dir="ltr"
      required
      aria-label={label}
      value={value}
      onChange={(e) => onChange(e.target.value)}
      className={`${FIELD} w-32`}
    />
  );
}

/** The shop's hours, a row per day. `week` is null while none were set here:
 * hours typed by hand before this existed are shown and kept until replaced. */
export default function WeeklyHours({ week, typed, onChange }) {
  if (!week) {
    return (
      <div className="flex flex-wrap items-center justify-between gap-3 bg-surface-container rounded-xl px-4 py-3">
        <p className="text-xs text-on-surface-variant">
          {typed ? `المكتوب الحين: ${typed}` : 'للحين ما حددت أوقاتك، فالعميل ما يعرف إذا أنت فاتح.'}
        </p>
        <button type="button" onClick={() => onChange(defaultWeek())} className="text-xs font-bold px-3 py-1.5 rounded-xl bg-primary/10 text-primary">
          حدّد أوقات كل يوم
        </button>
      </div>
    );
  }

  const setDay = (i, day) => onChange(week.map((d, at) => (at === i ? day : d)));
  const setShift = (i, at, patch) => setDay(i, { ...week[i], shifts: week[i].shifts.map((s, n) => (n === at ? { ...s, ...patch } : s)) });
  const setMode = (i, mode) => setDay(i, { allDay: mode === 'allDay', shifts: mode === 'open' ? [{ ...DEFAULT_SHIFT }] : [] });

  return (
    <div className="space-y-2">
      {DAYS.map(({ key, label }, i) => {
        const day = week[i];
        const mode = modeOf(day);
        return (
          <div key={key} className="flex flex-wrap items-center gap-2">
            <span className="w-16 shrink-0 text-sm font-semibold">{label}</span>
            <select
              aria-label={`دوام ${label}`}
              value={mode}
              onChange={(e) => setMode(i, e.target.value)}
              className={`${FIELD} w-28`}
            >
              {MODES.map((m) => (
                <option key={m.key} value={m.key}>
                  {m.label}
                </option>
              ))}
            </select>
            {day.shifts.map((shift, at) => (
              <span key={at} className="flex items-center gap-1.5 text-xs text-on-surface-variant">
                {at > 0 && 'وبعد '}
                من
                <TimeInput value={shift.from} label={`${label}: يفتح`} onChange={(from) => setShift(i, at, { from })} />
                لـ
                <TimeInput value={shift.to} label={`${label}: يسكّر`} onChange={(to) => setShift(i, at, { to })} />
                {at > 0 && (
                  <button type="button" aria-label={`شيل الفترة الثانية يوم ${label}`} onClick={() => setDay(i, { ...day, shifts: day.shifts.slice(0, 1) })} className={LINK}>
                    <X className="w-4 h-4" />
                  </button>
                )}
              </span>
            ))}
            {mode === 'open' && day.shifts.length === 1 && (
              <button
                type="button"
                onClick={() => setDay(i, { ...day, shifts: [...day.shifts, { from: '', to: '' }] })}
                className={LINK}
              >
                <Plus className="w-3.5 h-3.5" />
                فترة ثانية
              </button>
            )}
            {i === 0 && (
              <button type="button" onClick={() => onChange(week.map(() => copyDay(day)))} className={LINK}>
                <Copy className="w-3.5 h-3.5" />
                انسخه لكل الأيام
              </button>
            )}
          </div>
        );
      })}
      <p className="text-xs text-on-surface-variant">إذا تسكّر بعد نص الليل، حط الوقت عادي (مثلاً من 4:00 العصر لـ 1:00 الفجر).</p>
    </div>
  );
}
