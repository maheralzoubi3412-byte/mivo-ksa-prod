// "ما فهمت" is never the first answer: the model gets the keyword table's
// reading up front, and a second, harder look when it still gives up.
import { ClassifyService } from './classify.service';

const GAVE_UP = JSON.stringify({ offTopic: true, notUnderstood: true, reply: 'ما فهمت', mood: 'neutral', intents: [] });
const FOUND = JSON.stringify({ offTopic: false, notUnderstood: false, reply: null, mood: 'neutral', intents: [{ kind: 'place', category: 'pharmacy', rank: 'nearest' }] });

function setup(...answers: (string | Error)[]) {
  const complete = jest.fn(async (_request: any) => {
    const next = answers.shift()!;
    if (next instanceof Error) throw next;
    return { content: next, model: null };
  });
  const record = jest.fn(async () => undefined);
  return { complete, record, service: new ClassifyService({ complete } as any, { record } as any) };
}
const ask = (service: ClassifyService, message: string) => service.classify({ message, brand: 'rico' } as any);
const systemOf = (complete: jest.Mock, call: number) => complete.mock.calls[call][0].messages[0].content as string;

describe('classify: second look', () => {
  it('reads again, thinking harder, before saying it did not understand', async () => {
    const { service, complete, record } = setup(GAVE_UP, FOUND);
    expect((await ask(service, 'زعبوط قلنسوه')).intents).toMatchObject([{ category: 'pharmacy' }]);
    expect(complete.mock.calls[1][0]).toMatchObject({ effort: 'medium' });
    expect(record).not.toHaveBeenCalled();
  });

  it.each([['still lost', GAVE_UP], ['the call failed', new Error('429')]])('keeps the first answer when %s', async (_n, second) => {
    const { service, record } = setup(GAVE_UP, second as any);
    expect(await ask(service, 'زعبوط قلنسوه')).toMatchObject({ offTopic: true, reply: 'ما فهمت', intents: [] });
    expect(record).toHaveBeenCalledTimes(1);
  });

  it('asks once when the first reading is fine', async () => {
    const { service, complete } = setup(FOUND);
    await ask(service, 'اقرب صيدلية');
    expect(complete).toHaveBeenCalledTimes(1);
  });
});

describe('classify: the keyword reading goes to the model', () => {
  it('is in the prompt when there is one, and absent otherwise', async () => {
    const known = setup(FOUND);
    await ask(known.service, 'بدي سباك');
    expect(systemOf(known.complete, 0)).toContain('"slug":"plumber"');

    const unknown = setup(FOUND);
    await ask(unknown.service, 'زعبوط قلنسوه');
    expect(systemOf(unknown.complete, 0)).not.toContain('قراءة القاموس');
  });
});

describe('classify: a free tag that has a fixed category', () => {
  it.each([['florist', 'florist'], ['pet', 'pet_store'], ['perfumery', 'other'], ['constructor', 'other']])('%s → %s', async (value, category) => {
    const { service } = setup(JSON.stringify({ offTopic: false, intents: [{ kind: 'place', category: 'other', customTag: { key: 'shop', value }, label: 'محل' }] }));
    expect((await ask(service, 'زعبوط قلنسوه')).intents).toMatchObject([{ category }]);
  });
});

describe('classify: a complaint about an order already sent', () => {
  const REORDER = JSON.stringify({ offTopic: false, intents: [{ kind: 'order', placeName: 'الصفدي', orderItems: [{ name: 'شاورما', quantity: 1 }] }] });

  it('never becomes a new order', async () => {
    const result = await ask(setup(REORDER).service, 'اجاني الطلب ناقص وحدة!');
    expect(result).toMatchObject({ offTopic: true, intents: [] });
    expect(result.reply).toContain('اتصل على الصفدي');
  });

  it.each(['الطلب ناقص، اطلبلي كمان شاورما من الصفدي', 'بدي شاورما من الصفدي'])('leaves a real order alone: %s', async (message) => {
    expect((await ask(setup(REORDER).service, message)).intents).toMatchObject([{ kind: 'order', placeName: 'الصفدي' }]);
  });
});

describe('classify: small talk from the model, a known need from the table', () => {
  const CHAT = JSON.stringify({ offTopic: true, notUnderstood: false, reply: 'سلامتها', intents: [] });

  it('searches for the vet instead of giving advice', async () => {
    expect((await ask(setup(CHAT).service, 'قطتي مريضة شو اعمل')).intents).toMatchObject([{ category: 'veterinary' }]);
  });

  it('reads "dying of hunger" as hunger', async () => {
    expect((await ask(setup(CHAT).service, 'بدي موت من الجوع')).intents).toMatchObject([{ category: 'restaurant' }]);
  });

  it.each(['مين رح يفوز الليلة الفيصلي ولا الوحدات', 'جوعان بس ما بدي مطعم', 'حلمت مبارح حلم غريب'])('keeps the reply for: %s', async (message) => {
    expect(await ask(setup(CHAT).service, message)).toMatchObject({ offTopic: true, reply: 'سلامتها', intents: [] });
  });
});

describe('classify: "أنا مريض"', () => {
  it.each(['انا مريض', 'أنا مريضة كتير', 'والله انا موجوع'])('offers choices without asking the model: %s', async (message) => {
    const { service, complete } = setup();
    expect((await ask(service, message)).reply).toContain('سلامتك');
    expect(complete).not.toHaveBeenCalled();
  });

  it('still searches when the message says for what', async () => {
    const { service } = setup(FOUND);
    expect((await ask(service, 'انا مريض وين اقرب صيدلية')).intents).toMatchObject([{ category: 'pharmacy' }]);
  });
});
