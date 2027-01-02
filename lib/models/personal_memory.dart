/// أشياء حكاها العميل عن نفسه: شو ما بياكل، وملاحظاته على المحلات، ومين من
/// أصحاب المهن بعتله طلب. كلها على الجهاز ([PersonalMemoryService]).
library;

/// الحساسية بتنقال أول ومع تنبيه، والنظام («نباتي») بيغطي أصنافاً كثيرة،
/// و«ما بحب البصل» ذوق بس.
enum DietKind { allergy, diet, avoid }

class DietFact {
  final DietKind kind;

  /// «فستق»، «نباتي»، «بصل».
  final String label;

  const DietFact(this.kind, this.label);

  /// كما تُقال للعميل وللمحل: «عندي حساسية فستق».
  String get phrase => switch (kind) {
        DietKind.allergy => 'عندي حساسية $label',
        DietKind.diet => 'أنا $label',
        DietKind.avoid => 'بدون $label',
      };

  Map<String, dynamic> toJson() => {'kind': kind.name, 'label': label};

  static DietFact? tryParse(Object? raw) {
    if (raw is! Map<String, dynamic>) return null;
    final kind = DietKind.values.where((k) => k.name == raw['kind']).firstOrNull;
    final label = raw['label'];
    return kind == null || label is! String || label.isEmpty ? null : DietFact(kind, label);
  }

  @override
  bool operator ==(Object other) => other is DietFact && other.kind == kind && other.label == label;

  @override
  int get hashCode => Object.hash(kind, label);

  @override
  String toString() => phrase;
}

/// ملاحظة العميل على محل: «الشاورما هون مالحة».
class PlaceNote {
  final String placeId;
  final String placeName;
  final String text;
  final DateTime at;

  const PlaceNote({required this.placeId, required this.placeName, required this.text, required this.at});

  Map<String, dynamic> toJson() =>
      {'placeId': placeId, 'placeName': placeName, 'text': text, 'at': at.toIso8601String()};

  static PlaceNote? tryParse(Object? raw) {
    try {
      final json = raw as Map<String, dynamic>;
      return PlaceNote(
        placeId: json['placeId'] as String,
        placeName: json['placeName'] as String,
        text: json['text'] as String,
        at: DateTime.parse(json['at'] as String),
      );
    } catch (_) {
      return null;
    }
  }
}

/// صاحب مهنة انبعت له طلب من التطبيق.
class RememberedProfessional {
  /// الحساب اللي بعت الطلب. جهاز بيستعمله اثنين: كل واحد يشوف جماعته بس.
  final String customerId;
  final String id;
  final String name;
  final String profession;
  final String professionLabel;

  /// وصف الشغلة كما كتبه: «الحنفية بتسرّب».
  final String? job;
  final DateTime at;

  /// رأيه بالشغل، و null إذا ما حكى.
  final bool? liked;

  /// سألناه «كيف كان شغله؟» وانتهينا.
  final bool asked;

  const RememberedProfessional({
    required this.customerId,
    required this.id,
    required this.name,
    required this.profession,
    required this.professionLabel,
    required this.at,
    this.job,
    this.liked,
    this.asked = false,
  });

  RememberedProfessional answered({bool? liked}) => RememberedProfessional(
        customerId: customerId,
        id: id,
        name: name,
        profession: profession,
        professionLabel: professionLabel,
        job: job,
        at: at,
        liked: liked ?? this.liked,
        asked: true,
      );

  Map<String, dynamic> toJson() => {
        'customerId': customerId,
        'id': id,
        'name': name,
        'profession': profession,
        'professionLabel': professionLabel,
        if (job != null) 'job': job,
        'at': at.toIso8601String(),
        if (liked != null) 'liked': liked,
        if (asked) 'asked': true,
      };

  static RememberedProfessional? tryParse(Object? raw) {
    try {
      final json = raw as Map<String, dynamic>;
      return RememberedProfessional(
        customerId: json['customerId'] as String,
        id: json['id'] as String,
        name: json['name'] as String,
        profession: json['profession'] as String,
        professionLabel: json['professionLabel'] as String,
        job: json['job'] as String?,
        at: DateTime.parse(json['at'] as String),
        liked: json['liked'] as bool?,
        asked: json['asked'] == true,
      );
    } catch (_) {
      return null;
    }
  }
}
