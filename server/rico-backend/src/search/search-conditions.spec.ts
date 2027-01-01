import mongoose, { Model } from 'mongoose';
import { MongoMemoryServer } from 'mongodb-memory-server';
import { plainToInstance } from 'class-transformer';
import { validateSync } from 'class-validator';
import { SearchService } from './search.service';
import { SearchBusinessDto } from './dto/search-business.dto';
import { Business, BusinessDocument, BusinessSchema } from '../businesses/schemas/business.schema';
import { Product, ProductDocument, ProductSchema } from '../products/schemas/product.schema';
import { SearchGap, SearchGapDocument, SearchGapSchema } from '../public/schemas/search-gap.schema';
import * as google from '../integrations/google-places.adapter';

jest.mock('../integrations/google-places.adapter', () => ({
  ...jest.requireActual('../integrations/google-places.adapter'),
  searchNearby: jest.fn(async () => []),
  searchText: jest.fn(async () => []),
}));

describe('SearchService conditions and widening', () => {
  let mongod: MongoMemoryServer;
  let service: SearchService;
  let businessModel: Model<BusinessDocument>;
  let productModel: Model<ProductDocument>;
  let gapModel: Model<SearchGapDocument>;

  const AMMAN = { lat: 31.9539, lng: 35.9106 };
  const north = (km: number) => [AMMAN.lng, AMMAN.lat + km / 111.2];

  const seed = (name: string, km = 0.5, extra: Record<string, unknown> = {}) =>
    businessModel.create({
      name,
      nameAr: name,
      categorySlug: 'restaurant',
      location: { type: 'Point', coordinates: north(km) },
      enrichmentSource: 'manual',
      ...extra,
    });
  const menu = (business: { _id: unknown }, items: Record<string, number>) =>
    productModel.create(Object.entries(items).map(([name, price]) => ({ businessId: business._id, name, price, finalPrice: price })) as any);
  const search = (dto: Record<string, unknown> = {}) =>
    service.searchBusinesses({ ...AMMAN, radius: 3000, categorySlug: 'restaurant', ...dto } as any);
  const names = async (dto?: Record<string, unknown>) => (await search(dto)).places.map((p) => p.name);

  beforeAll(async () => {
    mongod = await MongoMemoryServer.create();
    await mongoose.connect(mongod.getUri());
    businessModel = mongoose.model(Business.name, BusinessSchema) as unknown as Model<BusinessDocument>;
    productModel = mongoose.model(Product.name, ProductSchema) as unknown as Model<ProductDocument>;
    gapModel = mongoose.model(SearchGap.name, SearchGapSchema) as unknown as Model<SearchGapDocument>;
    await businessModel.createIndexes();
  }, 60_000);

  afterAll(async () => {
    await mongoose.disconnect();
    await mongod?.stop();
  }, 30_000);

  beforeEach(async () => {
    jest.clearAllMocks();
    await Promise.all([businessModel.deleteMany({}), productModel.deleteMany({}), gapModel.deleteMany({})]);
    service = new SearchService(
      businessModel,
      productModel,
      { tryConsume: async () => true } as any,
      { upsertBySource: async () => ({}) } as any,
      { rememberPendingRef: () => {} } as any,
      gapModel,
    );
  });

  it('checks a budget against the dish that was asked for', async () => {
    await menu(await seed('مندي رخيص'), { 'مندي دجاج': 4, 'مندي لحم': 9 });
    await menu(await seed('مندي غالي'), { مندي: 7, ماء: 0.3 });
    expect(await names({ keyword: 'مندي', maxPrice: 5 })).toEqual(['مندي رخيص']);
  });

  it('does not call a restaurant cheap because its water is', async () => {
    await menu(await seed('فخم'), { ماء: 0.5, ستيك: 18, سلمون: 20 });
    await menu(await seed('شعبي'), { ماء: 0.3, فلافل: 1, حمص: 1.5 });
    await seed('بلا قائمة', 0.1);
    const { places } = await search({ maxPrice: 5 });
    expect(places.map((p) => [p.name, p.fitsBudget])).toEqual([['شعبي', true], ['بلا قائمة', null]]);
  });

  it('knows a shop is shut from the hours it gave', async () => {
    await seed('مسكّر', 0.1, { openingHours: 'Su-Sa off' });
    await seed('فاتح', 0.9, { openingHours: '24/7' });
    await seed('مش معروف', 0.2);
    expect(await names({ openNow: true })).toEqual(['فاتح', 'مش معروف']);
    expect(await names({ rank: 'open_now' })).toEqual(['فاتح', 'مش معروف']);
    expect(await names()).toEqual(['مش معروف', 'فاتح', 'مسكّر']);
  });

  it('ranks the best of all shops in range, not of the first few read', async () => {
    await businessModel.insertMany(
      Array.from({ length: 40 }, (_, i) => ({
        name: `عادي ${i}`, categorySlug: 'restaurant', rating: 3.5, ratingCount: 100, location: { type: 'Point', coordinates: north(0.2) },
      })),
    );
    await seed('الأحسن', 2.5, { rating: 4.8, ratingCount: 900 });
    expect((await names({ rank: 'best_rated' }))[0]).toBe('الأحسن');
  });

  it('looks further when nothing is near, and says so', async () => {
    await seed('بعيد', 6);
    const result = await search();
    expect(result.places.map((p) => p.name)).toEqual(['بعيد']);
    expect(result.expandedRadiusMeters).toBe(10000);
    await new Promise((r) => setTimeout(r, 100));
    expect(await gapModel.countDocuments()).toBe(1);
  });

  it('stays put when something is near, or when told not to go far', async () => {
    await seed('بعيد', 6);
    expect((await search({ maxDistance: 2000 })).places).toEqual([]);
    await seed('قريب', 1);
    const result = await search();
    expect(result.places.map((p) => p.name)).toEqual(['قريب']);
    expect(result.expandedRadiusMeters).toBeNull();
  });

  it('does not buy the same text search again for a wider radius', async () => {
    await search({ keyword: 'مندي' });
    expect(google.searchText).toHaveBeenCalledTimes(1);
    await search();
    expect(google.searchNearby).toHaveBeenCalledTimes(2);
  });

  it('passes the conditions Google can check to Google', async () => {
    await search({ openNow: true, minRating: 4.2 });
    expect(google.searchText).toHaveBeenCalledWith(expect.objectContaining({ openNow: true, minRating: 4.2 }));
  });

  it('reads conditions from a query string', () => {
    const dto = plainToInstance(SearchBusinessDto, { lat: '31.9', lng: '35.9', openNow: 'false', maxPrice: '5', minRating: '4', maxDistance: '2000' }, { enableImplicitConversion: true });
    expect(validateSync(dto)).toEqual([]);
    expect(dto).toMatchObject({ openNow: false, maxPrice: 5, minRating: 4, maxDistance: 2000 });
  });
});
