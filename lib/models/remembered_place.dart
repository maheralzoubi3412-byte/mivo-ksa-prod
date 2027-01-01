import 'place_result.dart';

/// كيف تعامل العميل مع المكان. كل نوع يُقال بصيغته: فتح الطريق على مخبز مش
/// دليل إنه وصله، فما نقول له «رحت» إلا إذا حكاها هو بنفسه.
enum MemoryKind {
  ordered,
  directions,
  called,
  visited;

  static MemoryKind? byName(Object? raw) {
    for (final kind in values) {
      if (kind.name == raw) return kind;
    }
    return null;
  }
}

/// رأي العميل بالمكان — إله وحده، غير تقييم الطلب اللي بيوصل المحل.
enum PlaceOpinion { liked, disliked }

/// جواب «كيف كان؟».
enum VisitAnswer { liked, disliked, didNotGo, dismissed }

/// صنف من طلب سابق — الاسم والكمية بس، يكفيان لـ«شو طلبت؟» وإعادة الطلب.
class RememberedItem {
  final String label;
  final int quantity;

  const RememberedItem(this.label, this.quantity);

  Map<String, dynamic> toJson() => {'label': label, 'quantity': quantity};
}

/// مرة وحدة تعامل فيها العميل مع المكان.
class MemoryEvent {
  final MemoryKind kind;
  final DateTime at;

  /// رقم الطلب عند الخادم، و null لطلب انرسل للتو ولسا ما تزامن.
  final String? orderId;
  final List<RememberedItem> items;

  /// سألناه «كيف كان؟» عن هالمرة وانتهينا، جاوب أو سكّر السؤال.
  final bool asked;

  /// طلب اكتمل عند المحل. قبلها ما في شي ينسأل عنه.
  final bool completed;

  const MemoryEvent({
    required this.kind,
    required this.at,
    this.orderId,
    this.items = const [],
    this.asked = false,
    this.completed = false,
  });

  MemoryEvent copyWith({MemoryKind? kind, bool? asked}) => MemoryEvent(
        kind: kind ?? this.kind,
        at: at,
        orderId: orderId,
        items: items,
        asked: asked ?? this.asked,
        completed: completed,
      );

  String get itemsText => items.map((i) => '${i.quantity} ${i.label}').join('، ');

  Map<String, dynamic> toJson() => {
        'kind': kind.name,
        'at': at.toIso8601String(),
        if (orderId != null) 'orderId': orderId,
        if (items.isNotEmpty) 'items': [for (final i in items) i.toJson()],
        if (asked) 'asked': true,
        if (completed) 'completed': true,
      };

  static MemoryEvent? tryParse(Map<String, dynamic> json) {
    final kind = MemoryKind.byName(json['kind']);
    final at = DateTime.tryParse(json['at'] as String? ?? '');
    if (kind == null || at == null) return null;
    return MemoryEvent(
      kind: kind,
      at: at,
      orderId: json['orderId'] as String?,
      asked: json['asked'] == true,
      completed: json['completed'] == true,
      items: [
        for (final i in (json['items'] as List? ?? const []).cast<Map<String, dynamic>>())
          RememberedItem(i['label'] as String, (i['quantity'] as num?)?.toInt() ?? 1),
      ],
    );
  }
}

/// مكان بذاكرة التطبيق وكل المرات اللي تعامل معه فيها العميل، الأحدث أولاً.
class RememberedPlace {
  final String id;
  final String name;
  final String? categorySlug;

  /// بيانات البطاقة كاملة، و null لمكان ما عرفنا إلا اسمه (طلب قديم من
  /// الخادم، أو مكان حكى عنه العميل).
  final PlaceResult? place;
  final List<MemoryEvent> events;

  final PlaceOpinion? opinion;
  final DateTime? opinionAt;

  const RememberedPlace({
    required this.id,
    required this.name,
    this.categorySlug,
    this.place,
    this.events = const [],
    this.opinion,
    this.opinionAt,
  });

  /// المرات اللي أكيد تعامل فيها مع المكان: فتح الطريق والاتصال ما بيكفوا.
  List<MemoryEvent> get confirmedVisits =>
      events.where((e) => e.kind == MemoryKind.ordered || e.kind == MemoryKind.visited).toList();

  RememberedPlace copyWith({
    String? categorySlug,
    PlaceResult? place,
    List<MemoryEvent>? events,
    PlaceOpinion? opinion,
    DateTime? opinionAt,
  }) =>
      RememberedPlace(
        id: id,
        name: name,
        categorySlug: categorySlug ?? this.categorySlug,
        place: place ?? this.place,
        events: events ?? this.events,
        opinion: opinion ?? this.opinion,
        opinionAt: opinionAt ?? this.opinionAt,
      );

  /// نقدر نطلب منه من التطبيق: محل مسجّل عندنا، أو طلبنا منه من هون قبل.
  bool get isOrderable => (place?.isOurs ?? false) || events.any((e) => e.kind == MemoryKind.ordered);

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        if (categorySlug != null) 'categorySlug': categorySlug,
        // «مفتوح هلأ» يصدق لحظة البحث بس؛ حفظه يخلي بطاقة الأسبوع الماضي
        // تقول مفتوح على محل مسكّر.
        if (place != null) 'place': place!.toJson()..remove('openNow'),
        'events': [for (final e in events) e.toJson()],
        if (opinion != null) 'opinion': opinion!.name,
        if (opinionAt != null) 'opinionAt': opinionAt!.toIso8601String(),
      };

  static RememberedPlace? tryParse(Object? raw) {
    try {
      final json = raw as Map<String, dynamic>;
      final events = [
        for (final e in (json['events'] as List).cast<Map<String, dynamic>>())
          if (MemoryEvent.tryParse(e) case final event?) event,
      ];
      if (events.isEmpty) return null;
      final place = json['place'] as Map<String, dynamic>?;
      return RememberedPlace(
        id: json['id'] as String,
        name: json['name'] as String,
        categorySlug: json['categorySlug'] as String?,
        place: place == null ? null : PlaceResult.fromJson(place),
        events: events,
        opinion: PlaceOpinion.values.where((o) => o.name == json['opinion']).firstOrNull,
        opinionAt: DateTime.tryParse(json['opinionAt'] as String? ?? ''),
      );
    } catch (_) {
      return null;
    }
  }
}
