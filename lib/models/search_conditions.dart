import '../utils/money.dart';

/// شروط على البحث فوق الترتيب: «مطعم مندي رخيص وفاتح هلأ وتقييمه منيح» ترتيب
/// واحد وشرطان. تجي من المصنّف وتروح للخادم كما هي، وهو اللي يطبّقها.
class SearchConditions {
  final bool openNow;
  final double? minRating;

  /// بالريال، للصنف اللي سمّاه أو لصنف عادي بالقائمة.
  final double? maxPrice;
  final double? maxDistanceMeters;

  const SearchConditions({this.openNow = false, this.minRating, this.maxPrice, this.maxDistanceMeters});

  factory SearchConditions.fromJson(Map<String, dynamic> json) => SearchConditions(
        openNow: json['openNow'] == true,
        minRating: (json['minRating'] as num?)?.toDouble(),
        maxPrice: (json['maxPrice'] as num?)?.toDouble(),
        maxDistanceMeters: (json['maxDistance'] as num?)?.toDouble(),
      );

  Map<String, String> toQuery() => {
        if (openNow) 'openNow': 'true',
        if (minRating != null) 'minRating': '$minRating',
        if (maxPrice != null) 'maxPrice': '$maxPrice',
        if (maxDistanceMeters != null) 'maxDistance': '$maxDistanceMeters',
      };

  static String _short(double v) => v.toStringAsFixed(1).replaceFirst('.0', '');

  String? get budgetLabel => maxPrice == null ? null : 'لحد ${priceLabel(maxPrice!)}';
  String? get ratingLabel => minRating == null ? null : 'تقييمه ${_short(minRating!)} وفوق';
  String? get distanceLabel {
    final meters = maxDistanceMeters;
    if (meters == null) return null;
    return meters < 1000 ? 'ضمن ${meters.round()} م' : 'ضمن ${_short(meters / 1000)} كم';
  }

  /// كل شرط بكلمات تنحط ورا اسم المكان: «فاتح هلأ»، «سعره لحد 5 د.أ».
  List<String> get phrases => [
        if (openNow) 'فاتح الحين',
        if (budgetLabel != null) 'سعره $budgetLabel',
        if (ratingLabel != null) ratingLabel!,
        if (distanceLabel != null) distanceLabel!,
      ];

  @override
  String toString() => phrases.join(' و');
}
