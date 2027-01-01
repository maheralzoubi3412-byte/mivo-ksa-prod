// A yes to an offer runs the offer. From a customer's screenshot: MIVO
// offered the nearest sewage worker, and answered "اي بدي" and "اي ابعتلي
// التفاصيل" by offering it again.
import { ClassifyService } from './classify.service';
import { CANT_FIND_REPLY } from './accepted-offer';
import { LlmService } from '../llm/llm.service';
import { LearningService } from '../learning/learning.service';
import { resolveProfession } from '../professionals/constants/professions.registry';

type Call = { messages: { role: string; content: string }[] };
const user = (content: string) => ({ role: 'user', content });
const bot = (content: string) => ({ role: 'assistant', content });

const OFFER = 'هلا! بدك عامل صرف صحي قريب؟ إذا بدك، ببعثلك أقرب واحد عنا، أو إذا حابب شي تاني قوللي 😊';
const AGAIN = 'هلا والله! بدك عامل صرف صحي قريب، بدي لك أقرب واحد مسجّل بالموقع. إذا جاهز، ببعثلك تفاصيله أو بدك شي تاني؟';

function setup(answer: object | Error) {
  const calls: Call[] = [];
  const gaps: string[] = [];
  const llm = {
    complete: async (req: Call) => {
      calls.push(req);
      if (answer instanceof Error) throw answer;
      return { content: JSON.stringify(answer) };
    },
  };
  const learning = { record: async (g: { message: string }) => void gaps.push(g.message) };
  const service = new ClassifyService(llm as unknown as LlmService, learning as unknown as LearningService);
  const say = (message: string, history: object[], more: object = {}) => service.classify({ message, history, ...more } as any);
  return { say, calls, gaps };
}
const chat = { offTopic: true, notUnderstood: false, reply: OFFER, intents: [] };

describe('a yes to an offer', () => {
  it.each([
    ['اي بدي', [user('بدي عامل صرف صحي'), bot(OFFER)]],
    ['اي ابعتلي التفاصيل', [user('بدي عامل صرف صحي'), bot(OFFER), user('اي بدي'), bot(AGAIN)]],
  ])('the reported conversation: «%s» searches', async (message, history) => {
    const { say, calls } = setup(chat);
    const result = await say(message, history);
    expect(result.offTopic).toBe(false);
    expect(result.intents).toEqual([expect.objectContaining({ kind: 'professional', profession: 'drain_cleaning' })]);
    expect(calls).toHaveLength(0);
  });

  it.each([
    ['ايه ابي', 'تبي عامل صرف صحي قريب؟ أرسل لك أقرب واحد', { profession: 'drain_cleaning' }],
    ['ابشر', 'تبي أدوّر لك على أقرب صيدلية؟', { category: 'pharmacy' }],
    ['ايه عطني', 'أطلّع لك أقرب كافيه؟', { category: 'cafe' }],
    ['تمام ارسل لي التفاصيل', 'ودك أدلّك على أقرب مطعم؟', { category: 'restaurant' }],
  ])('Saudi: «%s» to «%s»', async (message, offer, want) => {
    const { say, calls } = setup(chat);
    expect((await say(message, [user('طيب'), bot(offer)])).intents).toEqual([expect.objectContaining(want)]);
    expect(calls).toHaveLength(0);
  });

  it('works when the app sends the message as the last turn too', async () => {
    const result = await setup(chat).say('اه', [user('جوعان'), bot('بدك أدورلك على أقرب مطعم؟'), user('اه')]);
    expect(result.intents).toEqual([expect.objectContaining({ category: 'restaurant' })]);
  });

  it('keeps what the customer asked for in their own words', async () => {
    const result = await setup(chat).say('اه', [user('بدي مطعم رخيص'), bot('بدك مطعم قريب؟')]);
    expect(result.intents).toEqual([expect.objectContaining({ category: 'restaurant', rank: 'cheapest' })]);
  });

  it('never repeats an offer it cannot carry out', async () => {
    const again = { ...chat, reply: 'بدك رائد فضاء قريب؟ ببعثلك أقرب واحد عنا' };
    const { say, calls, gaps } = setup(again);
    const result = await say('اي', [user('بدي رائد فضاء'), bot(again.reply)]);
    expect(result.reply).toBe(CANT_FIND_REPLY);
    expect(gaps).toEqual(['بدي رائد فضاء']);
    expect(calls[0].messages[0].content).toContain('العميل وافق على عرضك');
  });

  it('drops a promise with no search behind it', async () => {
    const promise = { offTopic: false, reply: 'تمام، رح ابعتلك أقرب مهندس ذرة عنا.', intents: [] };
    const result = await setup(promise).say('اي', [user('بدي مهندس ذرة'), bot('بدك مهندس ذرة قريب؟ ببعثلك أقرب واحد عنا')]);
    expect(result.reply).toBe(CANT_FIND_REPLY);
  });

  it('says so too when the model is down', async () => {
    const result = await setup(new Error('429')).say('اي', [user('بدي رائد فضاء'), bot('بدك رائد فضاء قريب؟')]);
    expect(result.reply).toBe(CANT_FIND_REPLY);
  });

  it('lets the model ask which one, when several were offered', async () => {
    const ask = { ...chat, reply: 'أي واحد بدك، الكافيه ولا الحديقة؟' };
    const result = await setup(ask).say('اه', [user('زعلان'), bot('بدك كافيه هادي ولا حديقة؟')]);
    expect(result.reply).toBe(ask.reply);
  });
});

describe('the conversation goes on', () => {
  const list = { label: 'كافيه', items: [{ position: 1, name: 'كافيه الدرج' }, { position: 2, name: 'ركن القهوة' }] };

  it('opens the shop it suggested by name', async () => {
    const history = [user('بدي كافيه'), bot('كافيه الدرج أقرب إشي.'), user('كان مسكر'), bot('آسف! بدك نجرب ركن القهوة؟')];
    const result = await setup(chat).say('اه يلا', history, { lastResults: list });
    expect(result.intents).toEqual([expect.objectContaining({ category: 'cafe', referencedPosition: 2 })]);
  });

  it('takes the one they name, and both when they say both', async () => {
    const asked = [user('سيارتي وقفت'), bot('ولا يهمك، بدك ونش ولا ميكانيكي؟')];
    expect((await setup(chat).say('ونش', asked)).intents).toEqual([expect.objectContaining({ profession: 'tow_truck' })]);
    expect((await setup(chat).say('التنتين', asked)).intents).toHaveLength(2);
  });

  it('writes a chat reply from the whole conversation, not from the last message', async () => {
    const { say, calls } = setup({ offTopic: true, reply: 'اسمك أحمد', intents: [] });
    const result = await say('شو اسمي؟', [user('مرحبا أنا اسمي أحمد'), bot('هلا والله أحمد!')]);
    expect(result.reply).toBe('اسمك أحمد');
    expect(calls).toHaveLength(2);
    expect(calls[1].messages.map((m) => m.content)).toEqual(expect.arrayContaining(['مرحبا أنا اسمي أحمد', 'شو اسمي؟']));
  });

  it('asks the model once when nothing was said before', async () => {
    const { say, calls } = setup({ offTopic: true, reply: 'على راسي!', intents: [] });
    await say('مين رح يفوز اليوم', []);
    expect(calls).toHaveLength(1);
  });

  it('moving on to a new offer after doing the first is not repeating it', async () => {
    const recipe = { offTopic: true, reply: 'حمّر الدجاج وحط الرز فوقه. بدك أدوّرلك على سوبرماركت؟', intents: [] };
    const result = await setup(recipe).say('اه احكيلي', [user('شو أطبخ؟'), bot('مقلوبة! بدك أحكيلك طريقتها؟')]);
    expect(result.reply).toBe(recipe.reply);
  });
});

describe('not a yes to an offer', () => {
  const plain = { offTopic: true, notUnderstood: false, reply: 'على راسي!', intents: [] };
  it.each([
    ['a refusal', 'لا شكرا', [user('جوعان'), bot('بدك أقرب مطعم؟')], {}],
    ['thanks after results', 'تمام', [user('زعلان'), bot('مطعم السهل بعيد عنك ٣٠٠ متر.')], {}],
    ['a closing word after a greeting', 'تمام', [user('مرحبا'), bot('نوّرت! إذا جعت بدوّرلك على مطعم قريب 🍗')], {}],
    ['an offer to order', 'اه', [user('كيفك'), bot('بدك أطلبلك من مطعم الماهر؟')], {}],
    ['a Saudi offer to order', 'ايه', [user('كيفك'), bot('تبي أطلب لك من مطعم الماهر؟')], {}],
    ['an open basket', 'اه', [user('كيفك'), bot('بدك مطعم قريب؟')], { basket: { placeName: 'مطعم الماهر', items: [{ name: 'شاورما', quantity: 1 }] } }],
  ])('%s is left to the model', async (_what, message, history, more) => {
    const { say, calls } = setup(plain);
    const result = await say(message, history, more);
    expect((result as { source?: string }).source).not.toBe('offer');
    expect(calls.every((c) => !c.messages[0].content.includes('العميل وافق على عرضك'))).toBe(true);
  });
});

it.each(['عامل صرف صحي', 'الصرف الصحي', 'تنكر نضح'])('«%s» is a trade it knows', (spoken) => {
  expect(resolveProfession(spoken)).toBe('drain_cleaning');
});
it.each([
  ['بدي بليط', 'tiler'],
  ['بدي جنايني', 'gardener'],
  ['بدي عمال تحميل وتنزيل', 'mover'],
  ['بدي معلم جبصين', 'plasterer'],
  ['بدي فني ثلاجات', 'appliance_repair'],
])('«%s» finds its trade with the model down', async (message, profession) => {
  expect((await setup(new Error('429')).say(message, [])).intents).toEqual([expect.objectContaining({ kind: 'professional', profession })]);
});
it('a shared «فني» does not make two trades alike', () => expect(resolveProfession('فني ثلاجات')).toBe('appliance_repair'));
it('«فني صحي» stays the plumber', () => expect(resolveProfession('فني صحي')).toBe('plumber'));
