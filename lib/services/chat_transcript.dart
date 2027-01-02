import '../models/chat_message.dart';
import '../models/place_result.dart';
import '../models/place_section.dart';
import '../models/professional_flow.dart';
import '../models/request_flow.dart';
import '../models/search_conditions.dart';
import 'intent_service.dart';

/// كيف تنحفظ المحادثة على الجهاز وترجع بعد إغلاق التطبيق — دوال نقية.
///
/// بطاقات المحلات بترجع كما هي. السلّة والعروض وقوائم أصحاب المهن ما بترجع:
/// أسعارها وتوفّرها بيتغيّروا، فبيرجع نصها مع زر ([ChatMessage.again]) يجيبها
/// من جديد.

List<Map<String, dynamic>> encodeTranscript(List<ChatMessage> messages) => [
      for (var i = 0; i < messages.length; i++) _encode(messages[i], _askedBefore(messages, i)),
    ];

/// رسالة العميل اللي هذا جوابها.
ChatMessage? _askedBefore(List<ChatMessage> messages, int index) {
  for (var i = index; i >= 0; i--) {
    if (messages[i].sender == MessageSender.user) return messages[i];
  }
  return null;
}

Map<String, dynamic> _encode(ChatMessage m, ChatMessage? asked) {
  final saved = _settled(m, asked);
  return {
    'role': m.sender == MessageSender.user ? 'user' : 'assistant',
    'text': saved.text,
    'ts': m.timestamp.toIso8601String(),
    if (m.onDeviceOnly) 'local': true,
    if (saved.again case final again?) 'again': {'label': again.label, 'text': again.text},
    if (m.places?.isNotEmpty ?? false) 'places': [for (final p in m.places!) _encodePlace(p)],
    if (m.placeSections case final sections?)
      'sections': [
        for (final s in sections)
          {
            'intent': _encodeIntent(s.intent),
            'ids': [for (final p in s.places) p.osmId],
            if (s.emptyNote != null) 'empty': s.emptyNote,
            if (s.pickReason != null) 'reason': s.pickReason,
          },
      ],
    if (m.understandingIntent case final intent? when intent.kind == IntentKind.place) 'intent': _encodeIntent(intent),
    if (m.pickReason != null) 'reason': m.pickReason,
    if (m.privateNote != null) 'note': m.privateNote,
  };
}

/// النص والزر اللي بيحلّوا محل بطاقة ما بتنحفظ.
({String text, ({String label, String text})? again}) _settled(ChatMessage m, ChatMessage? asked) {
  if (m.requestFlow case final flow?) {
    final shop = flow.catalog.businessName;
    final items = flow.cart.lines.map((l) => '${l.quantity} ${l.label}').join('، ');
    return switch (flow.stage) {
      RequestFlowStage.submitted => (text: 'أرسلت طلبك لـ$shop ✅ ($items)\nتفاصيله بـ«طلباتي».', again: null),
      // انسكّر التطبيق وهو بينرسل: ما بنعرف وصل ولا لا، وزر إعادة ممكن يكرره.
      RequestFlowStage.submitting => (text: 'طلبك من $shop كان ينرسل ($items). شوف «طلباتي» إذا وصل.', again: null),
      _ when flow.cart.isEmpty => (text: m.text, again: (label: 'افتح قائمة $shop', text: 'أبي أطلب من $shop')),
      _ => (
          text: 'سلّتك من $shop: $items.\nما تأكّد هالطلب.',
          again: (label: 'كمّل الطلب', text: 'اطلب لي من $shop $items'),
        ),
    };
  }
  if (m.professionalFlow case final flow?) {
    final person = flow.selected;
    if (flow.stage == ProfessionalFlowStage.submitted && person != null) {
      return (text: 'أرسلت طلبك لـ${person.name} (${person.professionLabel}) ✅', again: null);
    }
    final label = flow.professionals.firstOrNull?.professionLabel;
    return (text: m.text, again: label == null ? null : (label: 'دوّر من جديد', text: 'أقرب $label'));
  }
  if (m.again != null) return (text: m.text, again: m.again);

  final lostCards = (m.deals?.isNotEmpty ?? false) ||
      (m.webOffers?.isNotEmpty ?? false) ||
      (m.shopOptions?.isNotEmpty ?? false) ||
      (m.priceComparisons?.isNotEmpty ?? false) ||
      (m.priceBaskets?.isNotEmpty ?? false);
  // «…وأكّد الطلب» ما بتنعاد بضغطة: بتبعت طلب للمحل بلا ما يشوف السلّة.
  final repeatable = asked != null && !asked.onDeviceOnly && !IntentService.asksToConfirm(asked.text);
  return (text: m.text, again: lostCards && repeatable ? (label: 'اعرضها من جديد', text: asked.text) : null);
}

/// رسالة تالفة وحدة ما بتضيّع المحادثة كلها.
List<ChatMessage> decodeTranscript(List<dynamic> raw) => [
      for (final entry in raw)
        if (_decode(entry) case final message?) message,
    ];

ChatMessage? _decode(Object? raw) {
  try {
    final json = raw as Map<String, dynamic>;
    final places = [
      for (final p in (json['places'] as List? ?? const []).cast<Map<String, dynamic>>()) _decodePlace(p),
    ];
    final byId = {for (final p in places) p.osmId: p};
    final sections = json['sections'] as List?;
    final again = json['again'] as Map<String, dynamic>?;
    return ChatMessage(
      text: json['text'] as String,
      sender: json['role'] == 'user' ? MessageSender.user : MessageSender.bot,
      timestamp: DateTime.tryParse(json['ts'] as String? ?? '') ?? DateTime.now(),
      onDeviceOnly: json['local'] == true,
      places: places.isEmpty ? null : places,
      placeSections: sections == null
          ? null
          : [
              for (final s in sections.cast<Map<String, dynamic>>())
                PlaceSection(
                  intent: _decodeIntent(s['intent'] as Map<String, dynamic>),
                  places: [
                    for (final id in s['ids'] as List)
                      if (byId[id] case final place?) place,
                  ],
                  emptyNote: s['empty'] as String?,
                  pickReason: s['reason'] as String?,
                ),
            ],
      understandingIntent:
          json['intent'] == null ? null : _decodeIntent(json['intent'] as Map<String, dynamic>),
      pickReason: json['reason'] as String?,
      privateNote: json['note'] as String?,
      again: again == null ? null : (label: again['label'] as String, text: again['text'] as String),
    );
  } catch (_) {
    return null;
  }
}

Map<String, dynamic> _encodePlace(PlaceResult p) => {
      // «مفتوح هلأ» بيصدق لحظة البحث بس. بعدها البطاقة بتحسبها من المواعيد.
      ...p.toJson()..remove('openNow'),
      if (p.distanceMeters != null) 'distanceMeters': p.distanceMeters,
    };

PlaceResult _decodePlace(Map<String, dynamic> json) {
  final place = PlaceResult.fromJson(json);
  final distance = (json['distanceMeters'] as num?)?.toDouble();
  return distance == null ? place : place.copyWithDistance(distance);
}

Map<String, dynamic> _encodeIntent(QueryIntent i) => {
      'label': i.label,
      'rank': i.rank.name,
      if (i.slug != null) 'slug': i.slug,
      if (i.brandHint != null) 'brand': i.brandHint,
      if (i.keyword != null) 'keyword': i.keyword,
      if (i.area != null) 'area': i.area,
      if (i.conditions.toQuery().isNotEmpty)
        'conditions': {
          if (i.conditions.openNow) 'openNow': true,
          if (i.conditions.minRating != null) 'minRating': i.conditions.minRating,
          if (i.conditions.maxPrice != null) 'maxPrice': i.conditions.maxPrice,
          if (i.conditions.maxDistanceMeters != null) 'maxDistance': i.conditions.maxDistanceMeters,
        },
    };

QueryIntent _decodeIntent(Map<String, dynamic> json) => QueryIntent(
      label: json['label'] as String,
      rank: RankMode.values.where((r) => r.name == json['rank']).firstOrNull ?? RankMode.nearest,
      slug: json['slug'] as String?,
      brandHint: json['brand'] as String?,
      keyword: json['keyword'] as String?,
      area: json['area'] as String?,
      conditions: SearchConditions.fromJson(json['conditions'] as Map<String, dynamic>? ?? const {}),
    );
