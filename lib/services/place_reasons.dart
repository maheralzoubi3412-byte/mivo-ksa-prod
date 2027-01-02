import '../models/place_result.dart';
import 'intent_service.dart';

/// «ليش هاد؟» — سبب كل اقتراح من بيانات النتائج نفسها. دوال نقية، وما في سبب
/// بينكتب إلا إذا البيانات بتثبته: «الأقرب» يعني فعلاً ما في أقرب منه بالقائمة.

/// أقل من هيك تقييمات ما بيسوى نحكي عنه «الأعلى تقييماً».
const int _enoughRatings = 20;

String _rated(PlaceResult p) {
  final count = p.ratingCount;
  return count == null ? p.rating!.toStringAsFixed(1) : '${p.rating!.toStringAsFixed(1)} من $count تقييم';
}

/// الوحيد الأعلى (أو الأقل) بالقائمة، أو null إذا في تعادل أو ما في مين يتقارن.
PlaceResult? _best(Iterable<PlaceResult> places, num? Function(PlaceResult) value, {bool lowest = false}) {
  final known = [for (final p in places) if (value(p) != null) p];
  if (known.length < 2) return null;
  known.sort((a, b) => lowest ? value(a)!.compareTo(value(b)!) : value(b)!.compareTo(value(a)!));
  return value(known[0]) == value(known[1]) ? null : known[0];
}

/// ليش الأول أول. [shown] كل اللي معروض معه، والترتيب من الخادم.
String whyFirst(PlaceResult first, QueryIntent intent, List<PlaceResult> shown) {
  final label = intent.label;
  final conditions = intent.conditions;
  final others = shown.where((p) => p.osmId != first.osmId);
  final distance = first.distanceMeters;
  final nearer = [
    for (final p in others)
      if (distance != null && p.distanceMeters != null && p.distanceMeters! < distance) p,
  ];

  final reasons = <String>[
    switch (intent.rank) {
      RankMode.cheapest when first.fitsBudget == true => 'سعره ضمن اللي قلته',
      RankMode.cheapest when first.priceLevel != null => 'الأرخص ضمن $label القريبة منك حسب الأسعار اللي عندنا',
      RankMode.cheapest => 'الأقرب لك ضمن $label، وما عندي أسعارهم لأقارن',
      RankMode.bestRated when first.rating == null => 'أحسن خيار متاح ضمن $label القريبة منك',
      RankMode.bestRated when others.any((p) => (p.rating ?? 0) > first.rating!) =>
        'تقييمه ${_rated(first)}، وهذا أضمن من تقييم أعلى من عدد ناس أقل',
      RankMode.bestRated => 'الأعلى تقييماً ضمن $label القريبة منك: ${_rated(first)}',
      RankMode.openNow when first.isOpenNow == true => 'من أقرب $label المتأكد إنها فاتحة الحين',
      RankMode.openNow => 'من الأقرب لك، بس ما قدرت أتأكد من دوامه',
      RankMode.nearest when nearer.isEmpty => 'الأقرب لك ضمن $label',
      RankMode.nearest when nearer.every((p) => p.isOpenNow == false) => 'أقرب واحد لك، لأن اللي أقرب منه مسكّر الحين',
      RankMode.nearest => 'من الأقرب لك ضمن $label',
    },
    if (conditions.openNow && intent.rank != RankMode.openNow)
      first.isOpenNow == true ? 'فاتح الحين' : 'بس ما قدرت أتأكد من دوامه',
    if (conditions.maxPrice != null && first.fitsBudget != true) 'بس ما قدرت أتأكد من سعره',
    if (conditions.minRating != null && intent.rank != RankMode.bestRated)
      first.rating == null ? 'بس ما له تقييم للحين' : 'تقييمه ${_rated(first)}',
  ];
  return reasons.join('، ');
}

/// شو بيميّز كل واحد من الباقي، لمن في إشي بيميّزه. كل ميزة لمحل واحد.
Map<String, String> standouts(List<PlaceResult> shown) {
  final result = <String, String>{};
  void add(PlaceResult? p, String Function(PlaceResult) text) {
    if (p != null) result.putIfAbsent(p.osmId, () => text(p));
  }

  final open = [for (final p in shown) if (p.isOpenNow == true) p];
  if (open.length == 1 && shown.any((p) => p.isOpenNow == false)) add(open.single, (_) => 'الوحيد المتأكد إنه فاتح الحين');
  add(_best(shown, (p) => p.distanceMeters, lowest: true), (_) => 'الأقرب لك بينهم');
  add(
    _best(shown.where((p) => (p.ratingCount ?? 0) >= _enoughRatings), (p) => p.rating),
    (p) => 'الأعلى تقييماً بينهم: ${_rated(p)}',
  );
  add(_best(shown, (p) => p.priceLevel, lowest: true), (_) => 'الأوفر بينهم');
  return result;
}
