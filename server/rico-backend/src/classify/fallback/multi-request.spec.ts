import { keywordClassifyInContext } from './keyword-classifier';
import { completeWithClauses, splitClauses } from './multi-request';
import { Intent } from '../intent-validation';
import { ClassifyService } from '../classify.service';
import { LlmService } from '../../llm/llm.service';
import { LearningService } from '../../learning/learning.service';

// «بدي تشوفلي اقرب سوبر ماركت وتشوف وين ارخص سعر بالأقرب علي» — أكثر من
// طلب برسالة وحدة، وMIVO لازم ينفّذهم كلهم، بالنموذج أو بدونه.

const classify = (message: string) => keywordClassifyInContext(message, { history: [], lastResults: null });

/** شكل مختصر للمقارنة: [kind, category|profession|placeName, rank, items]. */
const brief = (intents: Intent[]) =>
  intents.map((i) => {
    const what = i.kind === 'professional' ? i.profession : i.kind === 'order' || i.kind === 'call' ? i.placeName : i.category;
    const items = i.orderItems?.map((o) => (o.quantity > 1 ? `${o.quantity}×${o.name}` : o.name));
    return items?.length ? [i.kind, what, i.rank, items] : [i.kind, what, i.rank];
  });

describe('splitClauses', () => {
  it('splits where a new request starts', () => {
    expect(splitClauses('بدي تشوفلي اقرب سوبر ماركت وتشوف وين ارخص سعر').map((c) => c.text)).toEqual([
      'بدي تشوفلي اقرب سوبر ماركت',
      'تشوف وين ارخص سعر',
    ]);
    expect(splitClauses('اقرب صيدلية، وكمان مخبز').map((c) => c.text)).toEqual(['اقرب صيدلية', 'وكمان مخبز']);
  });

  it('keeps a list of products together', () => {
    expect(splitClauses('قارن جبنة وحليب وخبز')).toHaveLength(1);
    expect(splitClauses('اطلبلي شاورما وكنافة من الماهر')).toHaveLength(1);
  });
});

describe('several requests in one message, without the model', () => {
  it.each([
    [
      'بدي تشوفلي اقرب سوبر ماركت وتشوف وين ارخص سعر بالآقرب علي',
      [['place', 'supermarket', 'nearest'], ['place', 'supermarket', 'cheapest']],
    ],
    ['اقرب سوبر ماركت وارخص سوبر ماركت', [['place', 'supermarket', 'nearest'], ['place', 'supermarket', 'cheapest']]],
    ['اقرب مطعم وكمان الارخص', [['place', 'restaurant', 'nearest'], ['place', 'restaurant', 'cheapest']]],
    ['دلني على اقرب صيدلية وقارنلي وين ارخص حليب', [['place', 'pharmacy', 'nearest'], ['compare', null, 'nearest', ['حليب']]]],
    [
      'بدي اقرب كافيه واطلبلي من مطعم الماهر شاورما',
      [['place', 'cafe', 'nearest'], ['order', 'مطعم الماهر', 'nearest', ['شاورما']]],
    ],
    ['اتصل على مطعم الماهر ودلني على اقرب صيدلية', [['call', 'مطعم الماهر', 'nearest'], ['place', 'pharmacy', 'nearest']]],
    ['شو العروض واقرب سباك', [['deals', null, 'nearest'], ['professional', 'plumber', 'nearest']]],
    [
      'اقرب صيدلية واقرب مخبز واقرب محطة بنزين',
      [['place', 'pharmacy', 'nearest'], ['place', 'bakery', 'nearest'], ['place', 'fuel', 'nearest']],
    ],
  ])('"%s"', (message, expected) => {
    expect(brief(classify(message))).toEqual(expected);
  });

  it('reads «وكمان حمص» after an order as more of the same order, not a hummus restaurant', () => {
    expect(brief(classify('اطلبلي من مطعم الماهر شاورما وكمان ٢ حمص'))).toEqual([
      ['order', 'مطعم الماهر', 'nearest', ['شاورما', '2×حمص']],
    ]);
    // …but «وكمان اقرب صيدلية» is a request of its own.
    expect(brief(classify('اطلبلي من مطعم الماهر شاورما وكمان حمص وكمان اقرب صيدلية'))).toEqual([
      ['order', 'مطعم الماهر', 'nearest', ['شاورما', 'حمص']],
      ['place', 'pharmacy', 'nearest'],
    ]);
  });

  it('reads «call them and order» as an order from that shop — MIVO sends it itself', () => {
    expect(brief(classify('اتصل على مطعم الماهر واطلب لي شاورما'))).toEqual([['order', 'مطعم الماهر', 'nearest', ['شاورما']]]);
    expect(brief(classify('اتصل على مطعم الماهر واطلب لي شاورما ودلني على اقرب صيدلية'))).toEqual([
      ['order', 'مطعم الماهر', 'nearest', ['شاورما']],
      ['place', 'pharmacy', 'nearest'],
    ]);
  });

  it('leaves single requests to the reading they had before', () => {
    expect(brief(classify('قارن جبنة وحليب'))).toEqual([['compare', null, 'nearest', ['جبنة', 'حليب']]]);
    expect(brief(classify('اطلبلي من مطعم الماهر شاورما وكنافة'))).toEqual([
      ['order', 'مطعم الماهر', 'nearest', ['شاورما', 'كنافة']],
    ]);
    // «فيه جلسات خارجية» يضل مع مطعمه بدل ما يصير طلباً.
    expect(brief(classify('بدي مطعم فيه جلسات خارجية وقريب'))).toEqual([['place', 'restaurant', 'nearest']]);
  });

  it('reads «على قد الجيب» and «أقل سعر» as cheapest, not open now', () => {
    expect(brief(classify('بدي مطعم على قد الجيب'))).toEqual([['place', 'restaurant', 'cheapest']]);
    expect(brief(classify('وين في صيدلية اقل سعر'))).toEqual([['place', 'pharmacy', 'cheapest']]);
  });
});

describe('completeWithClauses', () => {
  const place = (category: string, rank = 'nearest') =>
    ({ kind: 'place', category, rank, brandHint: null, customTag: null, label: null, referencedPosition: null, profession: null }) as Intent;

  it('adds the request the model dropped', () => {
    const out = completeWithClauses([place('supermarket')], [place('supermarket'), place('supermarket', 'cheapest')]);
    expect(brief(out)).toEqual([['place', 'supermarket', 'nearest'], ['place', 'supermarket', 'cheapest']]);
  });

  it('trusts the model when it found as many requests', () => {
    const model = [place('supermarket'), place('supermarket', 'cheapest')];
    expect(completeWithClauses(model, [place('grocery'), place('grocery', 'cheapest')])).toBe(model);
    expect(completeWithClauses(model, null)).toBe(model);
  });

  it("doesn't add a place the model already gave under another name", () => {
    // النموذج قال supermarket والقسمة grocery لنفس الجملة، والطلب الثاني ضاع.
    const out = completeWithClauses([place('supermarket')], [place('grocery'), place('pharmacy')]);
    expect(brief(out)).toEqual([['place', 'supermarket', 'nearest'], ['place', 'pharmacy', 'nearest']]);
  });
});

describe('classify: the model drops one of two requests', () => {
  const serviceReplying = (intents: unknown[]) =>
    new ClassifyService(
      { complete: async () => ({ content: JSON.stringify({ offTopic: false, reply: null, mood: 'neutral', intents }) }) } as unknown as LlmService,
      { record: async () => {} } as unknown as LearningService,
    );

  it('still answers both — the backup model does this two times in six', async () => {
    const service = serviceReplying([{ kind: 'place', category: 'supermarket', rank: 'nearest' }]);
    const result = await service.classify({ message: 'بدي تشوفلي اقرب سوبر ماركت وتشوف وين ارخص سعر بالآقرب علي' } as any);
    expect(brief(result.intents as Intent[])).toEqual([
      ['place', 'supermarket', 'nearest'],
      ['place', 'supermarket', 'cheapest'],
    ]);
  });

  it('keeps the model\'s answer as it is for a single request', async () => {
    const service = serviceReplying([{ kind: 'place', category: 'supermarket', rank: 'cheapest' }]);
    const result = await service.classify({ message: 'وين ارخص سوبر ماركت' } as any);
    expect(brief(result.intents as Intent[])).toEqual([['place', 'supermarket', 'cheapest']]);
  });
});
