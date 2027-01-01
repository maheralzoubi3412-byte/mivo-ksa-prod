import { readConditions } from './conditions';

const read = (m: string) => readConditions(m).conditions;

describe('readConditions', () => {
  it.each([
    ['مطعم مندي رخيص وفاتح هلأ وتقييمه منيح', { minRating: 4, openNow: true }],
    ['مطعم تحت ٥ ريالات', { maxPrice: 5 }],
    ['بدي اتغدى بخمس ريالات', { maxPrice: 5 }],
    ['كافيه بأقل من ٣.٥ ريال', { maxPrice: 3.5 }],
    ['مطعم وما معي غير ريالين', { maxPrice: 2 }],
    ['معي بس ريالين وين بتغدى', { maxPrice: 2 }],
    ['ميزانيتي ١٠ وبدي مطعم فاتح', { maxPrice: 10, openNow: true }],
    ['صيدلية مناوبة', { openNow: true }],
    ['مطعم مفتوح هلأ وما بدي ابعد من ٢ كيلو', { openNow: true, maxDistance: 2000 }],
    ['كافيه ضمن كيلو ونص', { maxDistance: 1500 }],
    ['كافيه بأقل من ٥٠٠ متر', { maxDistance: 500 }],
    ['مطعم تقييمه فوق ٤.٥', { minRating: 4.5 }],
    ['مطعم تقييمه اربع نجوم', { minRating: 4 }],
    ['مطعم فوق ٤ نجوم وتحت ٧ ريالات', { minRating: 4, maxPrice: 7 }],
  ])('%s', (message, expected) => {
    expect(read(message)).toEqual(expected);
  });

  it.each([
    'أقرب مطعم',
    'فندق ٥ نجوم',
    'مطعم فاتح جديد',
    'المطعم مش فاتح',
    'مطعم فاتح بكرا',
    'بدي ابعد من ٢ كيلو',
    'مطعم بأقل من ١٠ دقايق',
    'اطلبلي ٥ شاورما',
    'بدي كهربجي من تحت البيت',
    'أعلى تقييم',
    'المغسلة بتنقط من تحت',
  ])('nothing in "%s"', (message) => expect(read(message)).toEqual({}));

  it.each([
    ['مطعم مندي رخيص وفاتح الحين وتقييمه زين', { minRating: 4, openNow: true }],
    ['مطعم تحت ٢٠ ريال', { maxPrice: 20 }],
    ['ابي اتغدى بخمسين ريال', { maxPrice: 50 }],
    ['كافيه بأقل من ١٥.٥ ريال', { maxPrice: 15.5 }],
    ['مطعم تحت ٣٠ ر.س', { maxPrice: 30 }],
    ['مطعم تحت مية ريال', { maxPrice: 100 }],
    ['مطعم ما يتعدى ميتين ريال', { maxPrice: 200 }],
    ['معي بس ٤٠ ريال وين اتغدى', { maxPrice: 40 }],
    ['ميزانيتي ٦٠ وابي مطعم فاتح', { maxPrice: 60, openNow: true }],
    ['مطعم مفتوح الحين وما ابي ابعد من ٢ كيلو', { openNow: true, maxDistance: 2000 }],
    ['مطعم تقييمه مو اقل من ٤', { minRating: 4 }],
  ])('%s', (message, expected) => {
    expect(read(message)).toEqual(expected);
  });

  it.each(['أقرب مطعم', 'مطعم تحت ٥ دينار', 'كافيه بأقل من ٣ دينار', 'المطعم مو فاتح', 'مطعم فاتح بكره', 'اطلب لي ٥ شاورما', 'مطعم بأقل من ١٠ دقايق'])('nothing in "%s"', (message) =>
    expect(read(message)).toEqual({}));

  it('hands back the message without the numbers it used', () => {
    expect(readConditions('كافيه اقل من ٢ كيلو').rest).toBe('كافيه');
  });
});
