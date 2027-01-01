import mongoose, { Model } from 'mongoose';
import { MongoMemoryServer } from 'mongodb-memory-server';
import { PublicService } from './public.service';
import { isSameProduct } from './order-matching.util';
import { Business, BusinessDocument, BusinessSchema } from '../businesses/schemas/business.schema';
import { Product, ProductDocument, ProductSchema } from '../products/schemas/product.schema';
import { VendorImpression, VendorImpressionDocument, VendorImpressionSchema } from './schemas/vendor-impression.schema';
import { SearchGap, SearchGapDocument, SearchGapSchema } from './schemas/search-gap.schema';
import { CatalogGap, CatalogGapDocument, CatalogGapSchema } from './schemas/catalog-gap.schema';
import { CustomerRequest, CustomerRequestDocument, CustomerRequestSchema } from '../requests/schemas/request.schema';

describe('isSameProduct', () => {
  it.each([
    ['جبنة', 'جبنة شيدر 500غ'],
    ['جبنة', 'جبنه بيضاء'],
    ['جبنة', 'الجبنة البيضاء'],
    ['جبنة', 'جبنة'],
    ['جبنه شيدار', 'جبنة شيدر'],
    ['جبنة شيدر', 'جبنة شيدر كرافت'],
    ['حليب', 'حليب طازج كامل الدسم ١ لتر'],
  ])('"%s" is "%s"', (query, name) => {
    expect(isSameProduct(query, name)).toBe(true);
  });

  it.each([
    // Mentions the product, but is something else.
    ['جبنة', 'فطيرة جبنة'],
    ['جبنة', 'خبز بالجبنة'],
    ['جبنة', 'كنافة بالجبنة'],
    ['حليب', 'أرز بحليب'],
    // Asked for a kind the row isn't.
    ['جبنة شيدر', 'جبنة بيضاء'],
  ])('"%s" is not "%s"', (query, name) => {
    expect(isSameProduct(query, name)).toBe(false);
  });

  it('reads past a brand written first', () => {
    expect(isSameProduct('جبنة', 'كرافت جبنة شيدر', 'كرافت')).toBe(true);
    expect(isSameProduct('جبنة', 'كرافت جبنة شيدر')).toBe(false);
  });
});

// "قارن لي وين أرخص جبنة" — the same product across the shops near the
// customer, cheapest first, one row per shop.
describe('PublicService.comparePrices', () => {
  let mongod: MongoMemoryServer;
  let service: PublicService;
  let businessModel: Model<BusinessDocument>;
  let productModel: Model<ProductDocument>;

  const deals = { findActiveForBusiness: jest.fn().mockResolvedValue([]) };

  const HERE = { lat: 24.7136, lng: 46.6753 };
  const at = (kmEast: number) => ({
    type: 'Point' as const,
    coordinates: [HERE.lng + kmEast / 101, HERE.lat],
  });

  beforeAll(async () => {
    mongod = await MongoMemoryServer.create();
    await mongoose.connect(mongod.getUri());
    businessModel = mongoose.model(Business.name, BusinessSchema) as unknown as Model<BusinessDocument>;
    productModel = mongoose.model(Product.name, ProductSchema) as unknown as Model<ProductDocument>;
    const impressionModel = mongoose.model(
      VendorImpression.name,
      VendorImpressionSchema,
    ) as unknown as Model<VendorImpressionDocument>;
    const gapModel = mongoose.model(SearchGap.name, SearchGapSchema) as unknown as Model<SearchGapDocument>;
    const catalogGapModel = mongoose.model(CatalogGap.name, CatalogGapSchema) as unknown as Model<CatalogGapDocument>;
    const requestModel = mongoose.model(CustomerRequest.name, CustomerRequestSchema) as unknown as Model<CustomerRequestDocument>;

    service = new PublicService(businessModel, productModel, impressionModel, gapModel, catalogGapModel, requestModel, deals as any);
    await businessModel.syncIndexes();
  }, 60_000);

  afterAll(async () => {
    await mongoose.disconnect();
    await mongod.stop();
  });

  beforeEach(async () => {
    await Promise.all([businessModel.deleteMany({}), productModel.deleteMany({})]);
  });

  const shop = async (
    nameAr: string,
    kmEast: number,
    products: {
      name: string;
      price: number;
      finalPrice?: number;
      unit?: string;
      inStock?: boolean;
      brand?: string;
      attributes?: Record<string, unknown>;
    }[],
    extra: Record<string, unknown> = {},
  ) => {
    const doc = await businessModel.create({
      name: nameAr,
      nameAr,
      categorySlug: 'supermarket',
      isActive: true,
      location: at(kmEast),
      ...extra,
    });
    for (const p of products) {
      await productModel.create({ businessId: doc._id, finalPrice: p.price, ...p });
    }
    return doc;
  };

  const compare = (names: (string | { name: string; quantity: number })[], categorySlug?: string) =>
    service.comparePrices({
      items: names.map((n) => (typeof n === 'string' ? { name: n } : n)),
      lat: HERE.lat,
      lng: HERE.lng,
      categorySlug,
    });

  const shopsIn = (res: { comparisons: any[] }, i = 0) => res.comparisons[i].offers.map((o: any) => o.businessName);

  it('ranks the shops by price, cheapest first, not by distance', async () => {
    await shop('بقالة قريبة', 0.3, [{ name: 'جبنة بيضاء', price: 14 }]);
    await shop('سوبرماركت بعيد', 4, [{ name: 'جبنه بيضاء', price: 9 }]);
    await shop('ماركت الوسط', 2, [{ name: 'الجبنة البيضاء', price: 11 }]);

    const res = await compare(['جبنة']);

    expect(shopsIn(res)).toEqual(['سوبرماركت بعيد', 'ماركت الوسط', 'بقالة قريبة']);
    expect(res.comparisons[0].requested).toBe('جبنة');
    expect(res.comparisons[0].offers[0]).toMatchObject({ productName: 'جبنه بيضاء', finalPrice: 9 });
    expect(res.comparisons[0].offers[0].distanceMeters).toBeGreaterThan(3000);
  });

  it("uses the price after discount, and each shop's cheapest cheese", async () => {
    await shop('بقالة النور', 1, [
      { name: 'جبنة شيدر', price: 20, finalPrice: 20 },
      { name: 'جبنة مثلثات', price: 12, finalPrice: 7, unit: 'علبة' },
    ]);
    await shop('بقالة الريم', 1, [{ name: 'جبنة بيضاء', price: 8 }]);

    const res = await compare(['جبنة']);

    expect(res.comparisons[0].offers).toHaveLength(2);
    expect(res.comparisons[0].offers[0]).toMatchObject({
      businessName: 'بقالة النور',
      productName: 'جبنة مثلثات',
      price: 12,
      finalPrice: 7,
      unit: 'علبة',
    });
  });

  it('leaves out rows that only mention the product, sold-out rows and paused shops', async () => {
    await shop('مخبز الحي', 0.5, [{ name: 'فطيرة جبنة', price: 3 }, { name: 'خبز بالجبنة', price: 2 }]);
    await shop('بقالة خلصت', 0.6, [{ name: 'جبنة بيضاء', price: 5, inStock: false }]);
    await shop('بقالة مسكّرة', 0.7, [{ name: 'جبنة بيضاء', price: 4 }], { ordersPaused: true });
    await shop('بقالة شغّالة', 3, [{ name: 'جبنة بيضاء', price: 10 }]);

    const res = await compare(['جبنة']);

    expect(shopsIn(res)).toEqual(['بقالة شغّالة']);
  });

  it('ignores shops beyond the comparison radius', async () => {
    await shop('بقالة بمدينة ثانية', 25, [{ name: 'جبنة', price: 1 }]);

    const res = await compare(['جبنة']);

    expect(res.comparisons[0].offers).toEqual([]);
  });

  it('compares each product on its own, and the same product named twice once', async () => {
    await shop('بقالة النور', 1, [{ name: 'حليب طازج', price: 6 }, { name: 'جبنة', price: 10 }]);
    await shop('بقالة الريم', 2, [{ name: 'حليب طازج', price: 5 }, { name: 'جبنة', price: 12 }]);

    const res = await compare(['جبنة', 'حليب', 'الجبنة']);

    expect(res.comparisons.map((c) => c.requested)).toEqual(['جبنة', 'حليب']);
    expect(shopsIn(res, 0)).toEqual(['بقالة النور', 'بقالة الريم']);
    expect(shopsIn(res, 1)).toEqual(['بقالة الريم', 'بقالة النور']);
  });

  it('keeps to one kind of shop when the customer named it', async () => {
    await shop('بقالة النور', 1, [{ name: 'جبنة', price: 10 }]);
    await shop('مخبز الحي', 1, [{ name: 'جبنة', price: 6 }], { categorySlug: 'bakery' });

    expect(shopsIn(await compare(['جبنة']))).toEqual(['مخبز الحي', 'بقالة النور']);
    expect(shopsIn(await compare(['جبنة'], 'supermarket'))).toEqual(['بقالة النور']);
  });

  describe('price per kilo or litre', () => {
    it('reads the size off the name or the unit', async () => {
      await shop('بقالة النور', 1, [{ name: 'جبنة شيدر 500غ', price: 3 }]);
      await shop('بقالة الريم', 2, [{ name: 'جبنة بيضاء', price: 5, unit: 'كيلو' }]);
      await shop('بقالة السلام', 3, [{ name: 'جبنة مثلثات', price: 2, unit: 'علبة' }]);

      const offers = (await compare(['جبنة'])).comparisons[0].offers;
      const byShop = Object.fromEntries(offers.map((o) => [o.businessName, o.unitPrice]));

      expect(byShop['بقالة النور']).toEqual({ value: 6, per: 'كيلو' });
      expect(byShop['بقالة الريم']).toEqual({ value: 5, per: 'كيلو' });
      // No size stated: no per-kilo price made up for it.
      expect(byShop['بقالة السلام']).toBeNull();
    });

    it("reads the shop's «الحجم / الوزن» field", async () => {
      await shop('بقالة النور', 1, [{ name: 'جبنة مثلثات', price: 1.2, unit: 'علبة', attributes: { size: '120 غرام' } }]);

      const offers = (await compare(['جبنة'])).comparisons[0].offers;

      expect(offers[0].unitPrice).toEqual({ value: 10, per: 'كيلو' });
    });

    it('marks a dearer row that is clearly cheaper per kilo', async () => {
      await shop('بقالة صغيرة', 1, [{ name: 'جبنة 200غ', price: 2 }]);
      await shop('سوبرماركت', 2, [{ name: 'جبنة 1كغ', price: 6 }]);
      await shop('بقالة ثالثة', 3, [{ name: 'جبنة 500غ', price: 4.5 }]);

      const offers = (await compare(['جبنة'])).comparisons[0].offers;

      expect(offers.map((o) => o.businessName)).toEqual(['بقالة صغيرة', 'بقالة ثالثة', 'سوبرماركت']);
      expect(offers.map((o) => o.bestValue)).toEqual([false, false, true]);
    });

    it("claims no better value when the cheapest row's size is unknown or the gap is small", async () => {
      await shop('بقالة صغيرة', 1, [{ name: 'جبنة', price: 2 }]);
      await shop('سوبرماركت', 2, [{ name: 'جبنة 1كغ', price: 6 }]);
      expect((await compare(['جبنة'])).comparisons[0].offers.some((o) => o.bestValue)).toBe(false);

      await businessModel.deleteMany({});
      await productModel.deleteMany({});
      await shop('بقالة صغيرة', 1, [{ name: 'جبنة 500غ', price: 3 }]);
      await shop('سوبرماركت', 2, [{ name: 'جبنة 1كغ', price: 5.8 }]);
      expect((await compare(['جبنة'])).comparisons[0].offers.some((o) => o.bestValue)).toBe(false);
    });
  });

  describe('the whole list at one shop', () => {
    it('is not offered for a single product', async () => {
      await shop('بقالة النور', 1, [{ name: 'جبنة', price: 10 }]);
      const res = await compare(['جبنة']);
      expect(res.baskets).toEqual([]);
      expect(res.split).toBeNull();
    });

    it('puts the shop with the whole list first, even when one with less of it is cheaper', async () => {
      await shop('بقالة ناقصة', 1, [{ name: 'جبنة', price: 1 }, { name: 'حليب', price: 1 }]);
      await shop('بقالة كاملة', 2, [{ name: 'جبنة', price: 5 }, { name: 'حليب', price: 4 }, { name: 'خبز', price: 1 }]);
      await shop('بقالة كاملة وأغلى', 1, [{ name: 'جبنة', price: 6 }, { name: 'حليب', price: 4 }, { name: 'خبز', price: 1 }]);

      const res = await compare(['جبنة', 'حليب', 'خبز']);

      expect(res.baskets.map((b) => b.businessName)).toEqual(['بقالة كاملة', 'بقالة كاملة وأغلى', 'بقالة ناقصة']);
      expect(res.baskets[0]).toMatchObject({ total: 10, complete: true, missing: [] });
      expect(res.baskets[2]).toMatchObject({ total: 2, complete: false, missing: ['خبز'] });
    });

    it('multiplies by the quantity asked for', async () => {
      await shop('بقالة النور', 1, [{ name: 'جبنة', price: 2.5 }, { name: 'حليب طازج', price: 1.1 }]);

      const res = await compare([{ name: 'جبنة', quantity: 1 }, { name: 'حليب', quantity: 3 }]);

      expect(res.comparisons.map((c) => c.quantity)).toEqual([1, 3]);
      expect(res.baskets[0].lines.map((l) => [l.requested, l.quantity, l.lineTotal])).toEqual([
        ['جبنة', 1, 2.5],
        ['حليب', 3, 3.3],
      ]);
      expect(res.baskets[0].total).toBe(5.8);
    });

    it('leaves out shops with only one of the products', async () => {
      await shop('بقالة النور', 1, [{ name: 'جبنة', price: 2 }, { name: 'حليب', price: 1 }]);
      await shop('محل جبنة', 1, [{ name: 'جبنة', price: 1 }]);

      const res = await compare(['جبنة', 'حليب']);

      expect(res.baskets.map((b) => b.businessName)).toEqual(['بقالة النور']);
    });

    it('prices buying each product where it is cheapest, and how many shops that takes', async () => {
      await shop('بقالة النور', 1, [{ name: 'جبنة', price: 5 }, { name: 'حليب', price: 1 }]);
      await shop('بقالة الريم', 2, [{ name: 'جبنة', price: 4 }, { name: 'حليب', price: 2 }]);

      const res = await compare([{ name: 'جبنة', quantity: 1 }, { name: 'حليب', quantity: 2 }]);

      expect(res.split).toEqual({ total: 6, shopCount: 2 });
      expect(res.baskets[0]).toMatchObject({ businessName: 'بقالة النور', total: 7 });
    });

    it('has no split price when a product is stocked nowhere nearby', async () => {
      await shop('بقالة النور', 1, [{ name: 'جبنة', price: 5 }, { name: 'حليب', price: 1 }]);
      const res = await compare(['جبنة', 'حليب', 'زعتر']);
      expect(res.split).toBeNull();
      expect(res.comparisons[2].offers).toEqual([]);
    });

    it('takes the larger quantity when the same product is named twice', async () => {
      await shop('بقالة النور', 1, [{ name: 'جبنة', price: 2 }, { name: 'حليب', price: 1 }]);

      const res = await compare([{ name: 'جبنة', quantity: 1 }, { name: 'حليب', quantity: 1 }, { name: 'الجبنة', quantity: 2 }]);

      expect(res.comparisons.map((c) => [c.requested, c.quantity])).toEqual([
        ['جبنة', 2],
        ['حليب', 1],
      ]);
    });
  });
});
