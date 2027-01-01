import { ClassifyService } from './classify.service';
import { ASK_AGAIN_REPLY, correctionIn } from './correction';

const PAINT = { kind: 'professional', profession: 'دهّين' };

function setup(answer: object | Error) {
  const complete = jest.fn(async (_r: any) => {
    if (answer instanceof Error) throw answer;
    return { content: JSON.stringify(answer), model: null };
  });
  const record = jest.fn(async (_e: any) => undefined);
  const service = new ClassifyService({ complete } as any, { record } as any);
  const say = (message: string, over: object = {}) =>
    service.classify({
      message,
      brand: 'rico',
      history: [{ role: 'user', content: 'بدي دهان للصالون' }, { role: 'assistant', content: 'هاي أقرب محلات الدهانات' }],
      lastResults: { label: 'محل دهانات', items: [{ position: 1, name: 'دهانات الوطن' }] },
      ...over,
    } as any);
  return { complete, record, say };
}
const found = (...intents: object[]) => ({ offTopic: false, reply: null, mood: 'neutral', intents });

describe('«مش هيك قصدي»', () => {
  it.each(['مش هيك قصدي', 'لا مش قصدي هيك', 'مش هاد اللي بدي ياه', 'فهمتني غلط', 'مو قصدي!', 'مو كذا قصدي', 'لا مو هذا اللي أبيه', 'مو هذا اللي ابي', 'ما كان قصدي كذا'])('hears %s', (m) => expect(correctionIn(m)).toBe('bare'));
  it.each(['بدي مطعم', 'قصدي الثاني', 'مش بدي شاورما بدي بيتزا', 'الطلب غلط', 'مو ابي شاورما ابي بيتزا'])('not in %s', (m) => expect(correctionIn(m)).toBeNull());
  it('tells when they went on to explain', () => expect(correctionIn('مش هيك قصدي، بدي حدا يدهن')).toBe('with_more'));

  const CAFE = {
    history: [{ role: 'user', content: 'بدي مكان اقعد فيه' }, { role: 'assistant', content: 'هاي الكافيهات' }],
    lastResults: { label: 'كافيه', items: [{ position: 1, name: 'رومي' }] },
  };

  it('reads the earlier message again, knowing what was wrong', async () => {
    const { complete, say } = setup(found({ kind: 'place', category: 'park', rank: 'nearest' }));
    expect((await say('مش هيك قصدي', CAFE)).intents).toEqual([expect.objectContaining({ category: 'park' })]);
    const { messages } = complete.mock.calls[0][0];
    expect(messages[messages.length - 1].content).toMatch(/ما أبي كافيه.*بدي مكان اقعد فيه/);
  });

  it('takes the other meaning the words have, without a model call', async () => {
    const { complete, record, say } = setup(new Error('not needed'));
    expect((await say('مش هيك قصدي')).intents).toEqual([expect.objectContaining({ kind: 'professional', profession: 'painter' })]);
    expect(complete).not.toHaveBeenCalled();
    expect(record).toHaveBeenCalledWith(expect.objectContaining({ message: 'بدي دهان للصالون', source: 'misread', ricoReply: 'محل دهانات' }));
  });

  it.each([['the same answer comes back', found({ kind: 'place', category: 'cafe', rank: 'nearest' })], ['the model is down', new Error('429')], ['nothing comes back', found()]])(
    'asks when %s',
    async (_n, answer) => expect(await setup(answer).say('مش هيك قصدي', CAFE)).toMatchObject({ offTopic: true, reply: ASK_AGAIN_REPLY }),
  );

  it('keeps a question about their own words, not the stock «ما فهمت»', async () => {
    const chat = (reply: string) => setup({ offTopic: true, notUnderstood: false, reply, intents: [] }).say('مش هيك قصدي', CAFE);
    expect((await chat('آسف! بدك حديقة ولا مطعم؟')).reply).toBe('آسف! بدك حديقة ولا مطعم؟');
    expect((await chat('آسف ما فهمت، ممكن توضح أكتر؟')).reply).toBe(ASK_AGAIN_REPLY);
  });

  it('does not take back a category that comes without a label', async () => {
    const { say } = setup(found({ kind: 'place', category: 'restaurant', rank: 'best_rated' }));
    const about = { history: [{ role: 'user', content: 'اقرب مطعم' }, { role: 'assistant', content: 'هاي المطاعم' }], lastResults: { label: 'مطعم', items: [{ position: 1, name: 'هاشم' }] } };
    expect(await say('مش هيك قصدي', about)).toMatchObject({ offTopic: true, reply: ASK_AGAIN_REPLY });
  });

  it('asks instead of guessing a third time, or with nothing to go back to', async () => {
    const twice = setup(found(PAINT));
    expect(await twice.say('مش هيك قصدي', { history: [{ role: 'user', content: 'مش هيك قصدي' }, { role: 'assistant', content: 'هاي…' }] })).toMatchObject({ reply: ASK_AGAIN_REPLY });
    expect(twice.complete).not.toHaveBeenCalled();
    expect(twice.record).not.toHaveBeenCalled();
    expect(await setup(found()).say('مش هيك قصدي', { history: [], lastResults: undefined })).toMatchObject({ reply: ASK_AGAIN_REPLY });
  });

  it('treats an explained correction as the new request it is', async () => {
    const { complete, record, say } = setup(found(PAINT));
    await say('مش هيك قصدي، بدي حدا يدهن');
    const { messages } = complete.mock.calls[0][0];
    expect(messages[messages.length - 1].content).toBe('مش هيك قصدي، بدي حدا يدهن');
    expect(record).toHaveBeenCalledWith(expect.objectContaining({ source: 'misread' }));
  });
});
