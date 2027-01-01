import { Injectable, Optional } from '@nestjs/common';
import { InjectModel } from '@nestjs/mongoose';
import { Model, isValidObjectId } from 'mongoose';
import { Business, BusinessDocument } from '../businesses/schemas/business.schema';
import { Product, ProductDocument } from '../products/schemas/product.schema';
import { EARTH_RADIUS_METERS, haversineMeters } from '../common/utils/geo.util';
import { SearchBusinessDto } from './dto/search-business.dto';
import { parseQuery } from './query-parser';
import { budgetFit, Conditions, rankPlaces, storedOpenNow } from './ranking';
import { SearchGap, SearchGapDocument } from '../public/schemas/search-gap.schema';
import { ApiUsageService } from '../api-usage/api-usage.service';
import { BusinessesService } from '../businesses/businesses.service';
import { PhotosService } from '../photos/photos.service';
import {
  GOOGLE_PLACES_PROVIDER,
  DEFAULT_GOOGLE_PLACES_MONTHLY_CAP,
  GOOGLE_TYPE_BY_CATEGORY,
  GOOGLE_TEXT_QUERY_BY_CATEGORY,
  GooglePlaceResult,
  searchNearby,
  searchText,
} from '../integrations/google-places.adapter';

// Businesses auto-cached from a live user search, as opposed to the ones an
// admin deliberately sourced/onboarded. Both live in `businesses`, but only
// curated ones may claim source:'rico' (which unlocks catalog + ordering in
// the app) — an auto-cached row has no products behind it.
const LIVE_CACHE_ENRICHMENT = 'google_live';

interface SearchPlace {
  id: string;
  name: string;
  nameAr: string | null;
  categorySlug: string;
  lat: number;
  lng: number;
  address: string | null;
  phone: string | null;
  openingHours: string | null;
  /// true/false from Google; null when nobody could tell us.
  openNow: boolean | null;
  priceLevel: number | null;
  rating: number | null;
  ratingCount: number | null;
  distanceMeters: number;
  source: 'rico' | 'google';
  /// Our own proxy URL for this place's photo, or null when it has none. Never
  /// a Google URL: resolving it needs the API key, which stays server-side.
  photoUrl: string | null;
  /// Photo author, to be credited by whoever displays the image.
  photoAttribution: string | null;
  /// Within the budget the customer gave; null when we have no price to go by.
  fitsBudget: boolean | null;
}

/// The app never sees a Google photo URL — it asks us, and we resolve it (and
/// pay for it) only if the image is actually displayed.
function photoUrlFor(placeId: string): string {
  return `/places/${placeId}/photo`;
}

/// How far a named neighbourhood may be from the customer. Big enough for
/// one side of Riyadh to the other, small enough to keep a "النرجس"
/// that also exists in another city out.
const AREA_RADIUS_METERS = 30000;

/// "ما لقيت شي قريب، جرّب توسّع النطاق" left the customer to do the search's
/// job. When a radius comes back empty the next one is tried instead.
const WIDER_RADII_METERS = [10000, 25000];

/// How many of our own shops are read before ordering by price or rating, or
/// before conditions thin them out. With no sort in the query, a small limit
/// kept whichever shops Mongo met first and called the best of those "best".
const CANDIDATE_LIMIT = 200;

/// For a plain "nearest": enough beyond the page that an open shop a bit
/// further can take the place of a shut one next door.
const NEAREST_CANDIDATES = 40;

/// Google's text search answers from anywhere: "صوبات" in Riyadh came back with
/// a shop 178 km away. A shop asked for by name may be that far; a kind of
/// shop may not.
const MAX_FALLBACK_METERS = 40000;

/// Which meal, not which dish: worth asking for, never worth coming back
/// empty over.
const MEALS = new Set(['فطور', 'غدا', 'عشا']);

/// "محل غاز" names no shop — "غاز ابو نحلة" does. What the label sells, to be
/// looked for in the names of the shops that have no category of their own.
function soldThing(label: string): string | null {
  const thing = /^(?:محل|محلات|متجر|معرض|توصيل)\s+(\S.{2,})$/u.exec(label.trim())?.[1];
  return thing ?? null;
}

/// Fewer ratings than this and one unhappy customer is the whole average.
const MIN_OWN_RATINGS = 3;

function escapeRegex(value: string): string {
  return value.replace(/[.*+?^${}()|[\]\\]/g, '\\$&');
}

@Injectable()
export class SearchService {
  constructor(
    @InjectModel(Business.name) private readonly businessModel: Model<BusinessDocument>,
    @InjectModel(Product.name) private readonly productModel: Model<ProductDocument>,
    private readonly apiUsageService: ApiUsageService,
    private readonly businessesService: BusinessesService,
    private readonly photosService: PhotosService,
    @Optional() @InjectModel(SearchGap.name) private readonly searchGapModel?: Model<SearchGapDocument>,
  ) {}

  // GET /search. The Flutter app parses this response directly, installed
  // builds included: fields are only ever added.
  async searchBusinesses(dto: SearchBusinessDto) {
    const rank = dto.rank ?? 'nearest';
    const conditions: Conditions = {
      openNow: dto.openNow === true || rank === 'open_now',
      minRating: dto.minRating,
      maxPrice: dto.maxPrice,
      maxDistance: dto.maxDistance,
    };

    const asked = dto.radius ?? 3000;
    // A named area can be across town; the radius around the customer is
    // widened to reach it, and the district match does the narrowing.
    const first = dto.area ? Math.max(asked, AREA_RADIUS_METERS) : Math.min(asked, dto.maxDistance ?? asked);
    const radii = dto.area || dto.maxDistance ? [first] : [first, ...WIDER_RADII_METERS.filter((r) => r > first)];

    let places: SearchPlace[] = [];
    let expandedRadiusMeters: number | null = null;
    for (const [attempt, radiusMeters] of radii.entries()) {
      places = await this.placesWithin(dto, radiusMeters, rank, conditions, attempt);
      if (places.length === 0) continue;
      if (attempt > 0) {
        expandedRadiusMeters = radiusMeters;
        this.recordGap(dto);
      }
      break;
    }
    if (places.length === 0 && dto.keyword && MEALS.has(dto.keyword)) {
      return this.searchBusinesses(Object.assign(new SearchBusinessDto(), dto, { keyword: undefined }));
    }

    await this.backfillProductPhotos(places);

    // Never claim a ranking the data can't back up.
    const priceDataAvailable = rank !== 'cheapest' || places.some((p) => p.priceLevel != null);
    const ratingDataAvailable = rank !== 'best_rated' || places.some((p) => p.rating != null);
    // Lets the client phrase "open now" honestly instead of asserting it for
    // results nobody actually verified.
    const openNowVerified = places.length > 0 && places.every((p) => p.openNow === true);

    return { priceDataAvailable, ratingDataAvailable, openNowVerified, expandedRadiusMeters, places };
  }

  /// One radius: our own shops, topped up from Google, filtered and ordered.
  private async placesWithin(
    dto: SearchBusinessDto,
    radiusMeters: number,
    rank: string,
    conditions: Conditions,
    attempt: number,
  ): Promise<SearchPlace[]> {
    const { lat, lng } = dto;
    const limit = dto.limit ?? 8;

    const filter: Record<string, unknown> = { isActive: true };
    if (dto.categorySlug) filter.categorySlug = dto.categorySlug;

    // When the user named something specific — a brand ("ستاربكس") or a
    // free-text category we have no slug for ("محل عطور") — the DB side must
    // match that name too. Filtering by category alone would answer "أقرب
    // ستاربكس" with any nearby cafe, and a label-only query (no category at
    // all) would return whatever happens to sit nearby.
    const nameNeedle = dto.brandHint ?? (dto.categorySlug ? undefined : dto.label);
    if (nameNeedle) {
      const re = new RegExp(escapeRegex(nameNeedle), 'i');
      const thing = dto.brandHint ? null : soldThing(nameNeedle);
      const selling = thing ? new RegExp(`(?:^|\\s)(?:و?ال|لل)?${escapeRegex(thing)}(?=\\s|$)`, 'i') : null;
      filter.$or = [{ name: re }, { nameAr: re }, ...(selling ? [{ categorySlug: 'other', $or: [{ name: selling }, { nameAr: selling }] }] : [])];
    }

    // "مطعم مندي": a restaurant whose name says مندي, or whose menu has it.
    // Without this, every restaurant nearby answered a request for one dish.
    const and: Record<string, unknown>[] = [];
    if (dto.keyword) {
      const re = new RegExp(escapeRegex(dto.keyword), 'i');
      const servingIt = await this.productModel
        .distinct('businessId', { isActive: true, $or: [{ name: re }, { keywords: re }] })
        .exec();
      and.push({ $or: [{ name: re }, { nameAr: re }, { _id: { $in: servingIt } }] });
    }
    if (dto.area) {
      const re = new RegExp(escapeRegex(dto.area), 'i');
      and.push({ $or: [{ district: re }, { address: re }] });
    }
    if (and.length) filter.$and = and;

    // $near returns nearest first, so when distance is the only question a
    // few rows are enough.
    filter.location = { $near: { $geometry: { type: 'Point', coordinates: [lng, lat] }, $maxDistance: radiusMeters } };
    const conditional = conditions.openNow || conditions.minRating !== undefined || conditions.maxPrice !== undefined;
    const businesses = await this.businessModel
      .find(filter)
      .limit(rank === 'nearest' && !conditional ? Math.max(limit, NEAREST_CANDIDATES) : CANDIDATE_LIMIT)
      .lean();

    const own = businesses.map((b) => this.toSearchPlace(b, lat, lng));
    await this.checkBudget(own, dto);
    const ranked = rankPlaces(own, rank, conditions).slice(0, limit);
    // Google is paid for: one search buys at most two calls, however far it
    // ends up looking.
    if (ranked.length >= limit || attempt > 1) return ranked;

    // Our own DB coverage is necessarily partial (only businesses we've
    // onboarded, synced, or auto-cached) — fill the shortfall from Google,
    // the global fallback, while under the shared monthly budget.
    const found = await this.fetchGoogleFallback({
      lat,
      lng,
      radiusMeters,
      openNow: conditions.openNow,
      minRating: conditions.minRating,
      categorySlug: dto.categorySlug,
      brandHint: dto.brandHint,
      label: dto.label,
      keyword: dto.keyword,
      area: dto.area,
      widened: attempt > 0,
      seenBusinessIds: new Set(ranked.map((p) => p.id)),
    });
    const fallback = dto.brandHint ? found : found.filter((p) => p.distanceMeters <= MAX_FALLBACK_METERS);
    await this.checkBudget(fallback, dto);
    return rankPlaces([...ranked, ...fallback], rank, conditions).slice(0, limit);
  }

  /// Fills in fitsBudget from real menus: the price of the dish they named, or
  /// the middle of the price list — the cheapest line is a bottle of water in
  /// every restaurant in town.
  private async checkBudget(places: SearchPlace[], dto: SearchBusinessDto): Promise<void> {
    if (dto.maxPrice === undefined) return;
    const ids = places.filter((p) => p.source === 'rico' && isValidObjectId(p.id)).map((p) => p.id);
    const prices = new Map<string, number[]>();
    if (ids.length) {
      const re = dto.keyword ? new RegExp(escapeRegex(dto.keyword), 'i') : null;
      const products = await this.productModel
        .find({ businessId: { $in: ids }, isActive: true, inStock: { $ne: false }, ...(re ? { $or: [{ name: re }, { keywords: re }] } : {}) })
        .select('businessId finalPrice')
        .sort({ finalPrice: 1 })
        .lean();
      for (const product of products) {
        const key = String(product.businessId);
        prices.set(key, [...(prices.get(key) ?? []), product.finalPrice]);
      }
    }
    for (const place of places) {
      const list = prices.get(place.id);
      const price = list ? list[dto.keyword ? 0 : Math.floor((list.length - 1) / 2)] : null;
      place.fitsBudget = budgetFit(dto.maxPrice, price, place.priceLevel);
    }
  }

  /// Nothing of this kind near the customer is what the owner's sourcing list
  /// is made of. The app reports it when a search comes back empty; one that
  /// was widened no longer does.
  private recordGap(dto: SearchBusinessDto): void {
    if (!dto.categorySlug || !this.searchGapModel) return;
    this.searchGapModel
      .create({ categorySlug: dto.categorySlug, lat: dto.lat, lng: dto.lng })
      .catch((e) => console.warn('[search] gap not recorded:', (e as Error).message || e));
  }

  private toSearchPlace(b: any, lat: number, lng: number): SearchPlace {
    const fromGoogle = b.enrichmentSource === LIVE_CACHE_ENRICHMENT;
    return {
      id: String(b._id),
      name: b.name,
      nameAr: b.nameAr,
      categorySlug: b.categorySlug,
      lat: b.location.coordinates[1],
      lng: b.location.coordinates[0],
      address: b.address,
      phone: b.phone,
      openingHours: b.openingHours,
      openNow: storedOpenNow(b, fromGoogle),
      priceLevel: b.priceLevel,
      // Google's rating when there is one; otherwise MIVO's own customers',
      // once enough of them rated for an average to mean something.
      rating: b.rating ?? (b.ricoRatingCount >= MIN_OWN_RATINGS ? b.ricoRatingAvg : null),
      ratingCount: b.rating != null ? b.ratingCount : b.ricoRatingCount >= MIN_OWN_RATINGS ? b.ricoRatingCount : b.ratingCount,
      distanceMeters: haversineMeters(lat, lng, b.location.coordinates[1], b.location.coordinates[0]),
      // Auto-cached rows are Google data wearing a Business document — they
      // have no catalog, so they must not unlock ordering in the app.
      source: fromGoogle ? 'google' : 'rico',
      // Order matters: the vendor's own storefront photo beats Google's,
      // which beats a product close-up (filled in by backfillProductPhotos),
      // which beats the category glyph the app draws when all three are absent.
      photoUrl: b.imageUrl ?? (b.photoRef ? photoUrlFor(String(b._id)) : null),
      // Only Google's photo carries a credit — a vendor crediting themselves
      // for a photo of their own shop reads as noise.
      photoAttribution: b.imageUrl ? null : (b.photoAttribution ?? null),
      fitsBudget: null,
    };
  }

  /// Last resort before the category glyph: a vendor who never uploaded a
  /// storefront photo but did photograph their products still has a real
  /// picture we can show. One query over the handful of results actually being
  /// returned — not one per business, and never for places that already have a
  /// photo.
  private async backfillProductPhotos(places: SearchPlace[]): Promise<void> {
    const missing = places.filter((p) => !p.photoUrl && p.source === 'rico' && isValidObjectId(p.id));
    if (missing.length === 0) return;

    const products = await this.productModel
      .find({ businessId: { $in: missing.map((p) => p.id) }, imageUrl: { $ne: null }, isActive: true })
      .select('businessId imageUrl')
      .lean();

    const firstByBusiness = new Map<string, string>();
    for (const product of products) {
      const key = String(product.businessId);
      if (product.imageUrl && !firstByBusiness.has(key)) firstByBusiness.set(key, product.imageUrl);
    }

    for (const place of missing) {
      const url = firstByBusiness.get(place.id);
      if (url) place.photoUrl = url;
    }
  }

  // Google Places is paid and capped monthly, shared with the admin
  // sourcing-sync tool (ApiUsageService, provider google_places) — any
  // failure here (cap reached, network, API error) degrades silently to
  // whatever the DB already returned rather than breaking the search.
  private async fetchGoogleFallback({
    lat,
    lng,
    radiusMeters,
    openNow,
    minRating,
    categorySlug,
    brandHint,
    label,
    keyword,
    area,
    widened,
    seenBusinessIds,
  }: {
    lat: number;
    lng: number;
    radiusMeters: number;
    openNow: boolean;
    minRating?: number;
    categorySlug?: string;
    brandHint?: string;
    label?: string;
    keyword?: string;
    area?: string;
    /// A second, wider try after the first found nothing.
    widened: boolean;
    seenBusinessIds: Set<string>;
  }): Promise<SearchPlace[]> {
    const cap = process.env.GOOGLE_PLACES_MONTHLY_CAP
      ? Number(process.env.GOOGLE_PLACES_MONTHLY_CAP)
      : DEFAULT_GOOGLE_PLACES_MONTHLY_CAP;

    // Nearby Search can't do brand names, free-text categories, or an
    // open-now or rating filter — Text Search can do them all, so anything
    // that needs one of them routes there. Plain category browsing stays on Nearby,
    // which returns tighter category matches.
    const knownType = categorySlug ? GOOGLE_TYPE_BY_CATEGORY[categorySlug] : undefined;
    // A dish or a neighbourhood is words, which only Text Search reads.
    const needsText = Boolean(brandHint) || openNow || minRating !== undefined || !knownType || Boolean(keyword) || Boolean(area);
    // The slug is the last resort, not the second: asking Google for
    // "maintenance_centre" in Riyadh returns nothing, while the Arabic
    // phrase for the same category returns the real shops.
    const base =
      brandHint ||
      label ||
      (categorySlug ? GOOGLE_TEXT_QUERY_BY_CATEGORY[categorySlug] : undefined) ||
      categorySlug;
    // "مطعم مندي في النرجس" — the way a person would type it into Maps.
    const textQuery = base
      ? [base, brandHint ? null : keyword, area ? `في ${area}` : null].filter(Boolean).join(' ')
      : undefined;
    if (needsText && !textQuery) return [];
    // Text Search is biased to the radius, not limited to it: the first try
    // already looked further out, and asking again buys the same answer.
    if (needsText && widened) return [];

    // Reserved before the call, not counted after it: concurrent searches
    // each checking "under the cap" and then spending is how a burst used to
    // overshoot the monthly budget.
    if (!(await this.apiUsageService.tryConsume(GOOGLE_PLACES_PROVIDER, cap))) {
      console.warn(`[search] Google Places skipped: monthly cap of ${cap} reached`);
      return [];
    }

    let results: GooglePlaceResult[];
    try {
      results = needsText
        ? await searchText({
            textQuery: textQuery!,
            lat,
            lng,
            radiusMeters,
            categorySlug: categorySlug ?? 'other',
            openNow,
            minRating,
            includedType: knownType?.[0],
          })
        : await searchNearby({ lat, lng, radiusMeters, categorySlug: categorySlug! });
    } catch (e) {
      console.error('[search] Google Places call failed:', (e as Error).message || e);
      return [];
    }
    if (results.length === 0) return [];

    // One query for every Google id at once — the per-result findOne this
    // replaced meant up to 20 sequential round-trips on a single search.
    const existing = await this.businessModel
      .find({
        'sourceLinks.source': 'google',
        'sourceLinks.sourceId': { $in: results.map((g) => g.sourceId) },
        isActive: true,
      })
      .lean();
    const existingBySourceId = new Map<string, any>();
    for (const b of existing) {
      for (const link of b.sourceLinks ?? []) {
        if (link.source === 'google') existingBySourceId.set(link.sourceId, b);
      }
    }

    const places: SearchPlace[] = [];
    const toCache: GooglePlaceResult[] = [];

    for (const g of results) {
      const matched = existingBySourceId.get(g.sourceId);

      if (matched) {
        // Already ours: prefer the stored record (it may carry a catalog and
        // curated Arabic name), but take Google's live open/closed verdict.
        if (seenBusinessIds.has(String(matched._id))) continue;
        seenBusinessIds.add(String(matched._id));
        const stored = this.toSearchPlace(matched, lat, lng);
        places.push({ ...stored, openNow: g.openNow ?? stored.openNow });
        continue;
      }

      toCache.push(g);
      places.push({
        id: g.sourceId,
        name: g.name,
        nameAr: null,
        categorySlug: g.categorySlug,
        lat: g.location.coordinates[1],
        lng: g.location.coordinates[0],
        address: g.address,
        phone: g.phone,
        openingHours: g.openingHours,
        openNow: g.openNow,
        priceLevel: g.priceLevel,
        rating: g.rating,
        ratingCount: g.ratingCount,
        distanceMeters: haversineMeters(lat, lng, g.location.coordinates[1], g.location.coordinates[0]),
        source: 'google',
        // Keyed by Google's id, because this place has no Business row yet —
        // rememberPendingRef below covers the window until the write lands.
        photoUrl: g.photoRef ? photoUrlFor(g.sourceId) : null,
        photoAttribution: g.photoAttribution,
        fitsBudget: null,
      });
      this.photosService.rememberPendingRef(g.sourceId, g.photoRef);
    }

    // Persist what we just paid for, so the next identical search is served
    // from Mongo instead of buying the same places again. Fire-and-forget:
    // the user's results are already assembled and must not wait on writes.
    void this.cacheGooglePlaces(toCache);

    return places;
  }

  /// Stores freshly-fetched Google places as Business rows marked
  /// [LIVE_CACHE_ENRICHMENT], so they're reused by the DB query next time but
  /// never mistaken for a curated, catalog-backed partner.
  private async cacheGooglePlaces(results: GooglePlaceResult[]): Promise<void> {
    for (const g of results) {
      try {
        const { sourceId, ...rest } = g;
        await this.businessesService.upsertBySource('google', sourceId, {
          ...rest,
          // Dates the photo reference so it can be retired at 30 days, per
          // Google's caching terms.
          photoRefUpdatedAt: rest.photoRef ? new Date() : null,
          enrichmentSource: LIVE_CACHE_ENRICHMENT,
        } as any);
      } catch (e) {
        console.error('[search] caching Google place failed:', (e as Error).message || e);
      }
    }
  }

  // GET /search/products — new rule-based product-catalog search (per the
  // local-discovery-platform plan): parse the free-text query, then build a
  // Mongo filter/sort from the structured result. Composition, not
  // injection — parseQuery is a plain function, not a Nest provider.
  async searchProducts(text: string, businessId?: string) {
    const parsed = parseQuery(text);

    const filter: Record<string, unknown> = { isActive: true, inStock: { $ne: false } };
    if (businessId) filter.businessId = businessId;
    if (parsed.category) filter.category = parsed.category;
    for (const [key, value] of Object.entries(parsed.attributes)) {
      filter[`attributes.${key}`] = value;
    }
    if (parsed.keyword) {
      filter.$text = { $search: parsed.keyword };
    }

    const sortStage: Record<string, 1 | -1> =
      parsed.sort === 'price_asc' ? { finalPrice: 1 } : parsed.sort === 'price_desc' ? { finalPrice: -1 } : {};

    const products = await this.productModel.find(filter).sort(sortStage).limit(20).lean();

    return {
      parsed,
      products: products.map((p) => ({
        id: p._id,
        businessId: p.businessId,
        name: p.name,
        category: p.category,
        price: p.price,
        finalPrice: p.finalPrice,
        unit: p.unit ?? null,
        imageUrl: p.imageUrl ?? null,
        attributes: p.attributes,
      })),
    };
  }
}
