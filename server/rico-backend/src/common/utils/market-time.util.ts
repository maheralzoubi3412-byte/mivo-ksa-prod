// What a person in Riyadh would say the time is, whatever clock the server runs on.

const TIME_ZONE = 'Asia/Riyadh';

export type PartOfDay = 'الصبح' | 'الظهر' | 'العصر' | 'المسا' | 'آخر الليل';

export interface MarketTime {
  part: PartOfDay;
  /** "الأربعاء، الساعة 1:55 الظهر" */
  text: string;
  ramadan: boolean;
}

function partOf(hour: number): PartOfDay {
  if (hour < 4) return 'آخر الليل';
  if (hour < 11) return 'الصبح';
  if (hour < 15) return 'الظهر';
  if (hour < 18) return 'العصر';
  return 'المسا';
}

export function marketTime(now: Date = new Date()): MarketTime {
  const parts = new Intl.DateTimeFormat('en-US', { timeZone: TIME_ZONE, hour: 'numeric', minute: '2-digit', hourCycle: 'h23' }).formatToParts(now);
  const get = (type: string) => parts.find((p) => p.type === type)!.value;
  const hour = Number(get('hour'));
  const weekday = new Intl.DateTimeFormat('ar', { timeZone: TIME_ZONE, weekday: 'long' }).format(now);
  // Computed, not sighted: the real month can start a day either side.
  const month = new Intl.DateTimeFormat('en-u-ca-islamic-umalqura', { timeZone: TIME_ZONE, month: 'numeric' }).formatToParts(now).find((p) => p.type === 'month')!.value;
  const part = partOf(hour);
  return { part, text: `${weekday}، الساعة ${hour % 12 || 12}:${get('minute')} ${part}`, ramadan: month === '9' };
}
