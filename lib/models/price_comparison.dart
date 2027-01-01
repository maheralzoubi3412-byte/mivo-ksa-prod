import '../utils/money.dart';

/// سعر صنف عند محل واحد — أرخص صف عنده هو فعلاً الصنف المطلوب (انظر
/// PublicService.comparePrices على الخادم).
class PriceOffer {
  final String businessId;
  final String businessName;
  final int? distanceMeters;
  final String productId;
  final String productName;

  /// وش يشتري السعر — "علبة"، "كيلو". null إذا ما حدّده المحل.
  final String? unit;
  final double price;

  /// السعر بعد الخصم — عليه تُرتّب المقارنة.
  final double finalPrice;
  final String? imageUrl;

  /// السعر لكل كيلو أو لتر إذا ذكر الصنف حجمه («٥٠٠غ»، «١ لتر»، وحدة
  /// «كيلو»). null إذا ما ذكره — الخادم ما يخمّن حجماً.
  final double? unitPrice;

  /// «كيلو» أو «لتر» — على شو [unitPrice].
  final String? unitPricePer;

  /// أغلى على الرف من الأرخص بس أرخص منه بالكيلو بفرق يستاهل — الخادم ما
  /// يعلّمه إلا إذا الحجمين معروفين.
  final bool bestValue;

  const PriceOffer({
    required this.businessId,
    required this.businessName,
    required this.productId,
    required this.productName,
    required this.price,
    required this.finalPrice,
    this.distanceMeters,
    this.unit,
    this.imageUrl,
    this.unitPrice,
    this.unitPricePer,
    this.bestValue = false,
  });

  factory PriceOffer.fromJson(Map<String, dynamic> json, {String baseUrl = ''}) {
    final imagePath = json['imageUrl'] as String?;
    final perUnit = json['unitPrice'] is Map ? json['unitPrice'] as Map : null;
    return PriceOffer(
      businessId: json['businessId'] as String,
      businessName: json['businessName'] as String? ?? '',
      distanceMeters: (json['distanceMeters'] as num?)?.toInt(),
      productId: json['productId'] as String,
      productName: json['productName'] as String? ?? '',
      unit: json['unit'] as String?,
      price: (json['price'] as num).toDouble(),
      finalPrice: (json['finalPrice'] as num).toDouble(),
      imageUrl: imagePath == null ? null : '$baseUrl$imagePath',
      unitPrice: (perUnit?['value'] as num?)?.toDouble(),
      unitPricePer: perUnit?['per'] as String?,
      bestValue: json['bestValue'] == true,
    );
  }

  /// «٦ د.أ/كيلو» — null إذا ما في سعر للكيلو.
  String? get unitPriceLabel {
    final value = unitPrice;
    final per = unitPricePer;
    if (value == null || per == null) return null;
    return '${priceLabel(value)}/$per';
  }

  bool get hasDiscount => finalPrice < price;

  String? get distanceLabel {
    final meters = distanceMeters;
    if (meters == null) return null;
    return meters < 1000 ? '$meters م' : '${(meters / 1000).toStringAsFixed(1)} كم';
  }
}

/// مقارنة صنف واحد بين المحلات القريبة، الأرخص أولاً.
class PriceComparison {
  /// الصنف كما قاله العميل.
  final String requested;

  /// كم حبة طلب — بها تمتلئ السلّة لما يضغط «اطلبه».
  final int quantity;
  final List<PriceOffer> offers;

  const PriceComparison({required this.requested, required this.offers, this.quantity = 1});

  factory PriceComparison.fromJson(Map<String, dynamic> json, {String baseUrl = ''}) => PriceComparison(
        requested: json['requested'] as String? ?? '',
        quantity: (json['quantity'] as num?)?.toInt().clamp(1, 99) ?? 1,
        offers: ((json['offers'] as List?) ?? [])
            .map((o) => PriceOffer.fromJson(o as Map<String, dynamic>, baseUrl: baseUrl))
            .toList(),
      );

  /// كم يوفّر الأرخص عن أغلى محل بالقائمة — null إذا ما فيه فرق يُذكر.
  double? get savings {
    if (offers.length < 2) return null;
    final diff = offers.last.finalPrice - offers.first.finalPrice;
    return diff > 0 ? diff : null;
  }
}


/// سطر من سلّة محل واحد: أرخص صف عنده للصنف المطلوب، مضروباً بالكمية.
class BasketLine {
  final String requested;
  final String productId;
  final String productName;
  final String? unit;
  final int quantity;
  final double finalPrice;
  final double lineTotal;

  const BasketLine({
    required this.requested,
    required this.productId,
    required this.productName,
    required this.quantity,
    required this.finalPrice,
    required this.lineTotal,
    this.unit,
  });

  factory BasketLine.fromJson(Map<String, dynamic> json) => BasketLine(
        requested: json['requested'] as String? ?? '',
        productId: json['productId'] as String,
        productName: json['productName'] as String? ?? '',
        unit: json['unit'] as String?,
        quantity: (json['quantity'] as num?)?.toInt().clamp(1, 99) ?? 1,
        finalPrice: (json['finalPrice'] as num).toDouble(),
        lineTotal: (json['lineTotal'] as num).toDouble(),
      );
}

/// «قارن جبنة وحليب وخبز»: كم تكلّف القائمة كلها من محل واحد — الطلب من
/// محل واحد بالمرة، فهذا الجواب اللي ينطلب، مو ثلاث فائزين متفرّقين.
class BasketOption {
  final String businessId;
  final String businessName;
  final int? distanceMeters;
  final List<BasketLine> lines;

  /// الأصناف المطلوبة اللي ما عنده.
  final List<String> missing;
  final double total;

  const BasketOption({
    required this.businessId,
    required this.businessName,
    required this.lines,
    required this.missing,
    required this.total,
    this.distanceMeters,
  });

  bool get complete => missing.isEmpty;

  factory BasketOption.fromJson(Map<String, dynamic> json) => BasketOption(
        businessId: json['businessId'] as String,
        businessName: json['businessName'] as String? ?? '',
        distanceMeters: (json['distanceMeters'] as num?)?.toInt(),
        lines: ((json['lines'] as List?) ?? [])
            .map((l) => BasketLine.fromJson(l as Map<String, dynamic>))
            .toList(),
        missing: ((json['missing'] as List?) ?? []).map((m) => m.toString()).toList(),
        total: (json['total'] as num).toDouble(),
      );
}

/// كل صنف من أرخص محل عنده — الحد اللي ما يقدر محل واحد ينزل تحته.
class SplitBasket {
  final double total;
  final int shopCount;

  const SplitBasket({required this.total, required this.shopCount});

  static SplitBasket? fromJson(Object? json) {
    if (json is! Map) return null;
    final total = json['total'];
    final shops = json['shopCount'];
    if (total is! num || shops is! num) return null;
    return SplitBasket(total: total.toDouble(), shopCount: shops.toInt());
  }
}

/// جواب POST /orders/compare كامل.
class PriceComparisonResult {
  final List<PriceComparison> comparisons;

  /// أحسن سلّات المحل الواحد أولاً — فاضية لمقارنة صنف واحد، أو من خادم قديم.
  final List<BasketOption> baskets;
  final SplitBasket? split;

  const PriceComparisonResult({required this.comparisons, this.baskets = const [], this.split});

  factory PriceComparisonResult.fromJson(Map<String, dynamic> json, {String baseUrl = ''}) => PriceComparisonResult(
        comparisons: ((json['comparisons'] as List?) ?? [])
            .map((c) => PriceComparison.fromJson(c as Map<String, dynamic>, baseUrl: baseUrl))
            .toList(),
        baskets: ((json['baskets'] as List?) ?? [])
            .map((b) => BasketOption.fromJson(b as Map<String, dynamic>))
            .toList(),
        split: SplitBasket.fromJson(json['split']),
      );

  /// أرخص سلّة فيها القائمة كلها، إن وُجدت.
  BasketOption? get bestCompleteBasket {
    for (final basket in baskets) {
      if (basket.complete) return basket;
    }
    return null;
  }

  /// كم يوفّر شراء كل صنف من أرخص محل عن أرخص سلّة كاملة من محل واحد —
  /// null إذا الفرق ما يستاهل اللفّة على أكثر من محل.
  double? get splitSaving {
    final best = bestCompleteBasket;
    final s = split;
    if (best == null || s == null || s.shopCount < 2) return null;
    final saving = best.total - s.total;
    // أقل من ريالين ما يستاهل مشوار محل ثاني.
    return saving >= 2 ? saving : null;
  }
}
