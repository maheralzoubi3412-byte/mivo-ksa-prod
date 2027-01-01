import { isOpenAt } from './opening-hours.util';

// 2026-01-04 is a Sunday. Riyadh is UTC+3 all year.
const at = (day: number, hour: number, minute = 0) => new Date(Date.UTC(2026, 0, 4 + day, hour - 3, minute));
const [SUN, MON, , , THU, FRI, SAT] = [0, 1, 2, 3, 4, 5, 6];

describe('isOpenAt', () => {
  it.each([null, '', 'حسب الموسم', 'اتصل قبل ما تيجي', '8-5', 'يومياً من الصبح', 'Mo-Fr 08:00-22:00; PH off', 'السبت - ٨ص'])(
    'does not guess from %p',
    (hours) => expect(isOpenAt(hours, at(MON, 10))).toBeNull(),
  );

  it('reads what the vendor form writes', () => {
    const hours = 'Sa-Th 08:00-23:00; Fr 16:00-01:00';
    expect(isOpenAt(hours, at(MON, 10))).toBe(true);
    expect(isOpenAt(hours, at(MON, 23, 30))).toBe(false);
    expect(isOpenAt(hours, at(FRI, 12))).toBe(false);
    expect(isOpenAt(hours, at(FRI, 23, 30))).toBe(true);
    // Friday's shift, half past midnight on Saturday.
    expect(isOpenAt(hours, at(SAT, 0, 30))).toBe(true);
    expect(isOpenAt(hours, at(SAT, 2))).toBe(false);
    expect(isOpenAt('Su-Th 09:00-13:00,16:00-21:00; Fr off', at(SUN, 14))).toBe(false);
    expect(isOpenAt('Su-Th 09:00-13:00,16:00-21:00; Fr off', at(FRI, 10))).toBe(false);
    expect(isOpenAt('Su-Th 09:00-13:00; Fr off', at(SAT, 10))).toBeNull();
  });

  it('reads every shape the vendor form writes', () => {
    const hours = 'Sa-Tu 08:00-00:00; We 09:00-13:00,16:00-21:00; Th 00:00-24:00; Fr off';
    expect(isOpenAt(hours, at(MON, 23, 59))).toBe(true);
    expect(isOpenAt(hours, at(THU, 3))).toBe(true);
    expect(isOpenAt(hours, at(FRI, 0, 30))).toBe(false);
    expect(isOpenAt('Sa-Fr 16:00-01:00', at(MON, 0, 30))).toBe(true);
    expect(isOpenAt('24/7', at(MON, 4))).toBe(true);
  });

  it('reads what vendors typed by hand', () => {
    const hours = 'يومياً ٨ص – ١٠م، الجمعة من ٤م';
    expect(isOpenAt(hours, at(MON, 9))).toBe(true);
    expect(isOpenAt(hours, at(MON, 22, 30))).toBe(false);
    expect(isOpenAt(hours, at(FRI, 10))).toBe(false);
    expect(isOpenAt(hours, at(FRI, 18))).toBeNull(); // no closing time given
    expect(isOpenAt('من السبت للخميس ٩ص - ٩م، الجمعة مغلق', at(THU, 20))).toBe(true);
    expect(isOpenAt('السبت الى الخميس ٩ص الى ٩م، الجمعة عطلة', at(FRI, 12))).toBe(false);
    expect(isOpenAt('٢٤ ساعة', at(SAT, 4))).toBe(true);
    expect(isOpenAt('يوميا ٩ص - ١م، ٤م - ٩م', at(MON, 15))).toBe(false);
    expect(isOpenAt('يوميا ٩ص - ١م، ٤م - ٩م', at(MON, 17))).toBe(true);
  });

  it('is unsure whether «٨ص - ١٢م» ends at noon or midnight', () => {
    expect(isOpenAt('يومياً ٨ص – ١٢م', at(MON, 10))).toBe(true);
    expect(isOpenAt('يومياً ٨ص – ١٢م', at(MON, 18))).toBeNull();
    expect(isOpenAt('يومياً ٨ص – ١٢م', at(MON, 6))).toBe(false);
    expect(isOpenAt('يومياً ٤م – ١٢م', at(MON, 11))).toBe(false);
    expect(isOpenAt('يومياً ٤م – ١٢ ليلا', at(MON, 23))).toBe(true);
    expect(isOpenAt('يومياً ٤م ل ١٢ ليلاً', at(MON, 23))).toBe(true);
    expect(isOpenAt('يومياً ٤م ل١١ بالليل', at(MON, 23, 30))).toBe(false);
  });

  it("reads Google's weekday lines", () => {
    const hours = ['الأحد: 9:00 ص – 12:00 م', 'الاثنين: 9:00 ص – 1:00 م، 4:00 – 11:00 م', 'الجمعة: مغلق', 'السبت: مفتوح ٢٤ ساعة'].join('\n');
    expect(isOpenAt(hours, at(SUN, 13))).toBe(false);
    expect(isOpenAt(hours, at(MON, 14))).toBe(false);
    expect(isOpenAt(hours, at(MON, 17))).toBe(true);
    expect(isOpenAt(hours, at(FRI, 17))).toBe(false);
    expect(isOpenAt(hours, at(SAT, 3))).toBe(true);
    expect(isOpenAt(hours, at(THU, 12))).toBeNull();
  });
});
