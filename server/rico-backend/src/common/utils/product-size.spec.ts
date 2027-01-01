import { pricePerUnit, productSize } from './product-size.util';

describe('productSize', () => {
  it.each([
    ['جبنة شيدر 500غ', null, 'mass', 0.5],
    ['جبنة شيدر ٥٠٠ غرام', null, 'mass', 0.5],
    ['Kraft Cheddar 500g', null, 'mass', 0.5],
    ['أرز بسمتي ٢ كغ', null, 'mass', 2],
    ['أرز 4.5kg', null, 'mass', 4.5],
    ['حليب طازج كامل الدسم ١ لتر', null, 'volume', 1],
    ['زيت ١٫٥ لتر', null, 'volume', 1.5],
    ['عصير برتقال 250 مل', null, 'volume', 0.25],
    ['عصير 6×200مل', null, 'volume', 1.2],
    ['مياه 12 x 330ml', null, 'volume', 3.96],
    ['لحمة عجل كيلو', null, 'mass', 1],
    ['لبنة بالكيلو', null, 'mass', 1],
    ['زيت زيتون نص لتر', null, 'volume', 0.5],
    // الاسم بلا حجم، والوحدة تقوله.
    ['جبنة بيضاء', 'كيلو', 'mass', 1],
    ['جبنة بيضاء', 'نص كيلو', 'mass', 0.5],
    ['لبن', 'ربع كيلو', 'mass', 0.25],
    ['جبنة', '400 غرام', 'mass', 0.4],
    // الاسم أدق من الوحدة: علبة ٥٠٠غ حجمها ٥٠٠غ.
    ['جبنة 500غ', 'علبة', 'mass', 0.5],
  ])('"%s" (%s) is %s %d', (name, unit, dimension, amount) => {
    const size = productSize(name, unit);
    expect(size?.dimension).toBe(dimension);
    expect(size?.amount).toBeCloseTo(amount as number, 5);
  });

  it('reads the shop\'s own «الحجم / الوزن» field first', () => {
    expect(productSize('جبنة مثلثات', 'علبة', '120 غرام')).toEqual({ dimension: 'mass', amount: 0.12 });
    expect(productSize('حليب', 'حبة', 'لتر')).toEqual({ dimension: 'volume', amount: 1 });
    expect(productSize('جبنة 1كغ', null, '500غ')).toEqual({ dimension: 'mass', amount: 0.5 });
  });

  it('falls back to the name when that field says nothing it can read', () => {
    // قطاع المطاعم: «الحجم» اختيار صغير/وسط/كبير.
    expect(productSize('عصير 250 مل', null, 'large')).toEqual({ dimension: 'volume', amount: 0.25 });
    expect(productSize('جبنة 500غ', null, '')).toEqual({ dimension: 'mass', amount: 0.5 });
    expect(productSize('جبنة 500غ', null, 3)).toEqual({ dimension: 'mass', amount: 0.5 });
  });

  it.each([
    ['جبنة مثلثات', 'علبة'],
    ['خبز عربي', 'ربطة'],
    ['بيض', 'كرتونة'],
    ['حلاقة', 'جلسة'],
    // «غداء» فيها «غ» بعد رقم، بس مو غرامات.
    ['وجبة 2 غداء', null],
    // «غرام» وحدها ما تعني صنفاً بيباع بالغرام.
    ['زعفران', 'غرام'],
  ])('"%s" (%s) has no size', (name, unit) => {
    expect(productSize(name, unit)).toBeNull();
  });
});

describe('pricePerUnit', () => {
  it('divides by the size in kilos or litres', () => {
    expect(pricePerUnit(2, { dimension: 'mass', amount: 0.5 })).toBe(4);
    expect(pricePerUnit(1, { dimension: 'volume', amount: 0.25 })).toBe(4);
  });

  it('rounds to the fils', () => {
    expect(pricePerUnit(1, { dimension: 'mass', amount: 0.3 })).toBe(3.333);
  });

  it('says nothing without a size or a price', () => {
    expect(pricePerUnit(2, null)).toBeNull();
    expect(pricePerUnit(0, { dimension: 'mass', amount: 1 })).toBeNull();
  });
});
