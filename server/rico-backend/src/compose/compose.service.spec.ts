import { ComposeService } from './compose.service';
import { distanceText } from './reply-facts';

const items = [
  { name: 'كافيه الركن', distanceMeters: 2100, rating: 4.9, priceLevel: 3 },
  { name: 'رومي كافيه', distanceMeters: 700, rating: 4.4 },
];
const base = { message: 'احسن كافيه', intentKind: 'place', intentLabel: 'كافيه', rank: 'best_rated', items, truncated: false, brand: 'rico' };

function setup(answer: string | Error) {
  const complete = jest.fn(async (_r: any) => {
    if (answer instanceof Error) throw answer;
    return { content: answer, model: null };
  });
  const service = new ComposeService({ complete } as any, { getFor: async () => null } as any);
  return { complete, compose: (extra: object = {}) => service.compose({ ...base, ...extra } as any).then((r) => r.reply) };
}
const says = (reply: string) => setup(JSON.stringify({ reply }));

describe('compose', () => {
  beforeEach(() => jest.spyOn(console, 'warn').mockImplementation(() => undefined));
  afterEach(() => jest.restoreAllMocks());

  it('hands the model the first card, why it is first, and facts in words', async () => {
    const { complete, compose } = says('كافيه الركن الأعلى تقييماً، ٤.٩');
    await compose();
    const sent = JSON.parse(complete.mock.calls[0][0].messages[1].content);
    expect(sent.lead).toMatchObject({ name: 'كافيه الركن', why: 'الأعلى تقييماً', distance: '٢.١ كيلو', price: 'غالي شوي' });
  });

  it('shows a true reply as written', async () => {
    const reply = 'الأعلى تقييماً حولك كافيه الركن، ٤.٩ وبعيد ٢.١ كيلو.';
    expect(await says(reply).compose()).toBe(reply);
  });

  it.each([
    ['an invented number', 'كافيه الركن عليه خصم ٣٠٪'],
    ['another shop first and the lead left out', 'رومي كافيه أقرب لك'],
    ['opening hours nobody gave us', 'كافيه الركن فاتح الحين'],
    ['calling the far one nearest', 'كافيه الركن أقرب لك، ٢.١ كيلو'],
    ['a leaked field name', 'كافيه الركن rating ٤.٩'],
    ['another dialect', 'كافيه الركن تقييمه منيح'],
  ])('replaces %s with a plain true sentence', async (_n, reply) => {
    expect(await says(reply).compose()).toBe('الأعلى تقييماً لك: كافيه الركن، بعيد عنك ٢.١ كيلو، وتقييمه ٤.٩.');
  });

  it.each([['the model is down', new Error('429')], ['the JSON is cut off', '{"reply": "كافيه']])('still answers when %s', async (_n, answer) => {
    expect(await setup(answer as any).compose()).toContain('كافيه الركن');
  });

  it('keeps an urgent reply to one line', async () => {
    expect(await says('كافيه الركن، بعيد ٢.١ كيلو. وإذا تبي غيره، رومي كافيه.').compose({ mood: 'urgent' })).toBe('كافيه الركن، بعيد ٢.١ كيلو.');
  });

  it('does not claim cheapest when nobody has a price', async () => {
    const reply = await setup(new Error('x')).compose({ rank: 'cheapest', items: [{ name: 'أ', distanceMeters: 500 }, { name: 'ب', distanceMeters: 300 }] });
    expect(reply).not.toContain('الأرخص');
  });

  it('does not take a shop name for the reply being in another dialect', async () => {
    const reply = 'أقرب شي لك كافيه هيك، ٥٠٠ متر.';
    expect(await says(reply).compose({ rank: 'nearest', items: [{ name: 'كافيه هيك', distanceMeters: 500 }] })).toBe(reply);
  });

  it.each([[40, 'جنبك تماماً'], [420, '٤٠٠ متر'], [960, '١ كيلو'], [1280, '١.٣ كيلو']])('%i m → %s', (m, text) => expect(distanceText(m)).toBe(text));

  describe('when a nearer place is shut', () => {
    const night = { rank: 'nearest', items: [{ name: 'صيدلية النور', distanceMeters: 900, openNow: true }, { name: 'صيدلية جنبك', distanceMeters: 200, openNow: false }] };
    it('says nearest open, not nearest', async () => {
      expect(await setup(new Error('x')).compose(night)).toBe('أقرب واحد فاتح الحين لك: صيدلية النور، بعيد عنك ٩٠٠ متر.');
      const ok = 'أقرب صيدلية فاتحة الحين صيدلية النور، ٩٠٠ متر.';
      expect(await says(ok).compose(night)).toBe(ok);
    });
    it('does not let the model call it simply the nearest', async () => {
      expect(await says('أقرب صيدلية لك صيدلية النور، ٩٠٠ متر.').compose(night)).toContain('أقرب واحد فاتح الحين');
    });
  });
});
