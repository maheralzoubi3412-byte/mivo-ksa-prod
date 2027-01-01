import { ClassifyService } from './classify.service';
import { fixKeyboardLayout } from './keyboard-layout';
import { applyMealTime, buildTimeBlock } from './meal-time';
import { gasDangerReply, FUMES_REPLY, GAS_LEAK_REPLY } from './constants/gas-danger';
import { jokeFor, pleasantry, tradeOfSomeone, withoutCliche } from './constants/small-talk';
import { situationIntents } from './fallback/situations';
import { fixFoodNames } from './fallback/food-names';
import { keywordClassify } from './fallback/keyword-classifier';
import { marketTime } from '../common/utils/market-time.util';
import { validateIntent } from './intent-validation';

function setup(answer?: object) {
  const complete = jest.fn(async (_r: any) => {
    if (!answer) throw new Error('no model');
    return { content: JSON.stringify(answer) };
  });
  const service = new ClassifyService({ complete } as any, { record: async () => undefined } as any);
  const ask = (message: string, extra: object = {}) => service.classify({ message, brand: 'rico', ...extra } as any) as Promise<any>;
  return { complete, ask };
}
const kinds = (message: string) => keywordClassify(message).map((i) => (i.category === 'other' ? i.customTag!.value : (i.category ?? i.profession)));

describe('gas and heaters', () => {
  it.each(['ريحة غاز بالبيت', 'في تسريب غاز', 'شامم ريحة غاز!!', 'الصوبة بتهرب غاز', 'الجرة بتسرب', 'الغاز بيهرب'])('%s → what to do, without the model', async (m) => {
    const { ask, complete } = setup();
    expect(await ask(m)).toMatchObject({ offTopic: true, reply: GAS_LEAK_REPLY, intents: [], mood: 'urgent' });
    expect(complete).not.toHaveBeenCalled();
  });
  it('knows a heater that makes people dizzy', () => expect(gasDangerReply('دايخ من الصوبة')).toBe(FUMES_REPLY));
  it.each(['بدي جرة غاز', 'خلص الغاز', 'بدي كاشف تسريب غاز', 'بدي صوبة غاز', 'راسي بوجعني', 'بدي فحم للشوي', 'مبارح كان في تسريب غاز'])('%s is not an emergency', (m) =>
    expect(gasDangerReply(m)).toBeNull());

  it.each(['فيه تسرب غاز', 'الدبة تسرب', 'الأسطوانة تهرب', 'شام ريحة غاز بالمطبخ', 'الغاز يسرب'])('%s', (m) => expect(gasDangerReply(m)).toBe(GAS_LEAK_REPLY));
  it.each(['راسي يعورني من الدفاية', 'دايخ والفحم مولع بالغرفة'])('%s', (m) => expect(gasDangerReply(m)).toBe(FUMES_REPLY));
  it('gives the Saudi emergency numbers', () => {
    expect(GAS_LEAK_REPLY).toContain('998');
    expect(FUMES_REPLY).toContain('997');
  });
  it.each([
    ['ابي دفاية', ['heater_shop']],
    ['الدفاية خربانة', ['appliance_repair']],
    ['ابي دبة غاز', ['gas_cylinders']],
    ['خلصت الدبة', ['gas_cylinders']],
    ['ابي اسطوانة غاز', ['gas_cylinders']],
    ['وش احسن دفاية', ['heater_shop']],
  ])('%s → %j', (m, want) => expect(kinds(m)).toEqual(want));

  it.each([
    ['بدي صوبة', ['heater_shop']],
    ['وين بلاقي صوبات', ['heater_shop']],
    ['دفاية كهربا', ['heater_shop']],
    ['الصوبة خربانة', ['appliance_repair']],
    ['الصوبة ما بتشتغل', ['appliance_repair']],
    ['الصوبة تبعتي ما عم تولع مين بصلحها', ['appliance_repair']],
    ['بدي محل يصلح صوبة غاز', ['appliance_repair']],
    ['الصوبة الكاز صارت تدخن بدي حدا يصلحها', ['appliance_repair']],
    ['بدي جرة غاز', ['gas_cylinders']],
    ['رقم موزع غاز', ['gas_cylinders']],
    ['بدي كاز للصوبة', ['kerosene_delivery']],
    ['خلصت الجرة والضيوف عالطريق', ['gas_cylinders']],
    ['بدي فني يركبلي صوبة الغاز', ['appliance_repair']],
    ['شو أحسن صوبة لغرفة صغيرة', ['heater_shop']],
    ['الكيزر خربان', ['plumber']],
    ['ما في مي بالبيت', ['water_tanker']],
    ['السيارة بنشرت', ['tire_service']],
  ])('%s → %j', (m, want) => expect(kinds(m)).toEqual(want));
});

describe('situations', () => {
  it.each([
    ['نسيت عيد ميلاد مرتي', ['gift_shop', 'florist', 'sweets']],
    ['يا زلمه نسيت عيد ميلاد مرتي شو اعمل', ['gift_shop', 'florist', 'sweets']],
    ['عيد ميلاد بنتي بكرا', ['toy_store', 'sweets', 'gift_shop']],
    ['جايني ضيوف', ['sweets', 'supermarket', 'bakery']],
    ['جايينا ضيوف وما عندي إشي', ['sweets', 'supermarket', 'bakery']],
    ['ابني سخن', ['pharmacy', 'clinic', 'hospital']],
    ['بنتي حرارتها ٣٩', ['pharmacy', 'clinic', 'hospital']],
    ['مرتي عم تولد', ['hospital']],
    ['أمي عيد ميلادها بكرا وما بعرف شو أجيبلها', ['gift_shop', 'florist', 'sweets']],
    ['رايح أزور عمي بالمستشفى', ['florist', 'sweets']],
    ['عندي مقابلة شغل بكرا', ['clothes', 'hairdresser']],
    ['نسيت عيد ميلاد زوجتي وش اسوي', ['gift_shop', 'florist', 'sweets']],
    ['بيجوني ضيوف الليلة وما عندي شي', ['sweets', 'supermarket', 'bakery']],
    ['ولدي عنده حرارة', ['pharmacy', 'clinic', 'hospital']],
    ['زوجتي جاها الطلق', ['hospital']],
    ['عندي مقابلة وظيفية بكره', ['clothes', 'hairdresser']],
  ])('%s', async (m, want) => {
    const { ask, complete } = setup();
    const r = await ask(m);
    expect(r.intents.map((i: any) => i.category)).toEqual(want);
    expect(complete).not.toHaveBeenCalled();
  });
  it.each(['جايني ضيوف وبدي مندي', 'اليوم عيد ميلادي', 'ابني سخن وبدي دكتور أطفال', 'نسيت عيد ميلاد مرتي وزعلت مني', 'عندي ضيوف مبارح', 'ابني بحب السخن'])('leaves "%s" to the model', (m) =>
    expect(situationIntents(m)).toEqual([]));
});

describe('time', () => {
  const at = (iso: string) => marketTime(new Date(iso));
  it('is market time', () => {
    expect(at('2026-12-30T10:55:00Z')).toEqual({ part: 'الظهر', text: 'الأربعاء، الساعة 1:55 الظهر', ramadan: false });
    expect(at('2026-12-30T21:30:00Z').part).toBe('آخر الليل');
    expect(at('2027-02-20T10:00:00Z').ramadan).toBe(true);
  });
  const restaurant = (keyword: string | null = null) => [validateIntent({ kind: 'place', category: 'restaurant', keyword })!];
  it('reads hungry in the morning as breakfast, and only then', () => {
    const morning = at('2026-12-30T05:30:00Z');
    expect(applyMealTime(restaurant(), 'جوعان', morning)[0].keyword).toBe('فطور');
    expect(applyMealTime(restaurant(), 'جيعان مرة', morning)[0].keyword).toBe('فطور');
    expect(applyMealTime(restaurant('بيتزا'), 'جوعان بدي بيتزا', morning)[0].keyword).toBe('بيتزا');
    expect(applyMealTime(restaurant(), 'أقرب مطعم', morning)[0].keyword).toBeNull();
    expect(applyMealTime(restaurant(), 'جوعان', at('2026-12-30T17:00:00Z'))[0].keyword).toBeNull();
  });
  it('knows breakfast in Ramadan is dinner', () => {
    const ramadan = at('2027-02-20T05:30:00Z');
    expect(applyMealTime(restaurant('فطور'), 'بدي مطعم فطور', ramadan)[0].keyword).toBeNull();
    expect(applyMealTime(restaurant(), 'جوعان', ramadan)[0].keyword).toBeNull();
    expect(buildTimeBlock(ramadan)).toContain('المغرب');
  });
  it('puts the time after everything Groq can cache', async () => {
    const { ask, complete } = setup({ offTopic: true, reply: 'هلا', intents: [] });
    await ask('كيف الدنيا معك هالأيام');
    expect(complete.mock.calls[0][0].messages[0].content.lastIndexOf('# الوقت الحين')).toBeGreaterThan(9000);
  });
});

describe('keyboard left on English', () => {
  it.each([["f]d l'ul", 'بدي مطعم'], ['hrvf wd]gdm', 'اقرب صيدلية'], ['lvpfh', 'مرحبا'], ["hfd l'ul", 'ابي مطعم']])('%s → %s', (typed, meant) => expect(fixKeyboardLayout(typed)).toBe(meant));
  it.each(['wen a2rab mat3am', 'KFC', 'pizza', 'ok', 'hi', 'bdi sabbak', 'starbucks', '123', 'thanks', 'hello how are you'])('leaves %s alone', (m) => expect(fixKeyboardLayout(m)).toBe(m));
  it('reads it, though the app repeats it in the history', async () => {
    const { ask } = setup();
    const typed = "f]d l'ul";
    expect((await ask(typed, { history: [{ role: 'user', content: typed }] })).intents[0].category).toBe('restaurant');
  });
});

describe('small talk', () => {
  it('tells a joke, then a different one', () => {
    const first = jokeFor('احكيلي نكتة', [])!;
    const history = [{ role: 'user', content: 'احكيلي نكتة' }, { role: 'assistant', content: first }];
    for (let i = 0; i < 20; i++) expect(jokeFor('كمان وحدة', history)).not.toBe(first);
    expect(jokeFor('كمان وحدة', [])).toBeNull();
    expect(jokeFor('قل لي نكتة', [])).toBeTruthy();
    expect(jokeFor('وحدة ثانية', history)).toBeTruthy();
    expect(jokeFor('بدي مطعم', history)).toBeNull();
  });
  it.each(['اخوي سباك', 'أبوي نجار', 'انا كهربجي', 'صاحبي بشتغل حلاق', 'خويي يشتغل حلاق'])('%s is not a request', (m) => expect(tradeOfSomeone(m)).toContain('مهنت'));
  it.each(['اخوي مريض', 'اخوي بدو سباك', 'بدي سباك', 'انا جوعان', 'جاري بدي نجار'])('%s is left alone', (m) => expect(tradeOfSomeone(m)).toBeNull());
  const noon = marketTime(new Date('2026-12-30T10:55:00Z'));
  it.each(['مرحبا', 'هلا يا MIVO', 'هلا ميفو', 'مرحبا ريكو', 'مرحبا كيفك', 'السلام عليكم ورحمة الله', 'صباح الخير', 'يسلمو ما قصرت', 'شكراً كتير', 'باي', 'هلاااا', 'يعطيك العافية', 'هلا وش أخبارك', 'شخبارك', 'هلا وغلا', 'مشكور ما قصرت', 'في أمان الله', 'هلا MIVO'])('answers "%s" itself', (m) =>
    expect(pleasantry(m, [], noon)).toBeTruthy());
  it.each(['مرحبا بدي مطعم', 'شكرا وكمان بدي صيدلية', 'سلامتك', 'كم الساعة بفتح المطعم', 'محل ساعات', 'الساعة خربانة', 'هلا في إشي فاتح', 'السلام', 'هلا ابي مطعم'])('leaves "%s" to the search', (m) =>
    expect(pleasantry(m, [], noon)).toBeNull());
  it('offers choices to someone cold', () => {
    expect(pleasantry('بردان كتير', [], noon)).toContain('دفاية');
    expect(pleasantry('بردان مرة', [], noon)).toContain('دفاية');
    expect(pleasantry('بردان وبدي صوبة', [], noon)).toBeNull();
    expect(pleasantry('البرد قوي وبدي قهوة', [], noon)).toBeNull();
  });
  it('tells the time and never repeats its last line', () => {
    expect(pleasantry('كم الساعة هلأ؟', [], noon)).toBe('الأربعاء، والساعة الحين 1:55 الظهر ⏰');
    expect(pleasantry('كم الساعة الحين؟', [], noon)).toBe('الأربعاء، والساعة الحين 1:55 الظهر ⏰');
    expect(pleasantry('وش اليوم', [], noon)).toBe('اليوم الأربعاء 📅');
    expect(pleasantry('شو اليوم', [], noon)).toBe('اليوم الأربعاء 📅');
    const last = pleasantry('شكرا', [], noon)!;
    for (let i = 0; i < 20; i++) expect(pleasantry('شكرا', [{ role: 'assistant', content: last }], noon)).not.toBe(last);
  });
  it('drops the stock closing line but never the whole reply', () => {
    expect(withoutCliche('ألف مبروك! احكيلي شو بدك وأنا بجهّزلك الطلب.')).toBe('ألف مبروك!');
    expect(withoutCliche('ألف مبروك! قل لي وش تبي وأنا أجهّز لك الطلب 🛒')).toBe('ألف مبروك!');
    expect(withoutCliche('احكيلي شو بدك وأنا بجهّزلك الطلب')).toBe('احكيلي شو بدك وأنا بجهّزلك الطلب');
    expect(withoutCliche(null)).toBeNull();
  });
});

it('fixes a food word one letter off, and nothing else', () => {
  const order = (names: string[]) => [validateIntent({ kind: 'order', placeName: 'الماهر', orderItems: names.map((name) => ({ name, quantity: 1 })) })!];
  const fixed = (names: string[]) => fixFoodNames(order(names))[0].orderItems!.map((o) => o.name);
  expect(fixed(['كولل', 'شورما', 'بيبسسي', 'فلافل حار'])).toEqual(['كولا', 'شاورما', 'بيبسي', 'فلافل حار']);
  expect(fixed(['كولر', 'بطاطس', 'فلفل', 'عصير', 'بروست', 'كنافة ناعمة', 'سلطات'])).toEqual(['كولر', 'بطاطس', 'فلفل', 'عصير', 'بروست', 'كنافة ناعمة', 'سلطات']);
});
