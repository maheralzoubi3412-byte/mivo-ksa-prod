import '../models/place_result.dart';
import '../models/remembered_place.dart';
import 'arabic_normalizer.dart';
import 'intent_service.dart';
import 'memory_recall.dart';

/// الترشيح حسب تجربة العميل — دوال نقية: نتائج بحث وذاكرة تدخل، وترتيب
/// وسببه يطلعوا. كله على الجهاز، ورأيه بالمحلات ما ينبعت لحدا.

/// كم أبعد من الأقرب مسموح يكون محل عجبه ويطلع أول. قال «أقرب»، فمحل بآخر
/// المدينة ما يسبق اللي جنبه مهما عجبه.
const double _worthTheTripMeters = 2000;

/// من كم مرة مؤكدة يصير المكان «بيروح عليه كثير» حتى لو ما حكى رأيه.
const int _regularVisits = 3;

/// أنواع ينسأل عنها «كيف كان؟». قائمة مسموح لا ممنوع: مستشفى أو مخفر أو
/// صيدلية سؤالها مزعج، ونوع جديد ما فكرنا فيه الأسلم ما ينسأل عنه.
const Set<String> reviewableCategories = {
  'restaurant', 'cafe', 'bakery', 'sweets', 'supermarket', 'butcher', 'clothes', 'shoe_store', 'hairdresser', 'beauty',
  'cosmetics', 'car_wash', 'fitness_centre', 'hotel', 'electronics', 'mobile_phone', 'phone_repair', 'car_repair',
  'laundry', 'tailor', 'florist', 'gift_shop', 'toy_store', 'bookstore', 'furniture_store', 'cinema', 'amusement',
  'sporting_goods', 'pet_store', 'hardware_store',
};

bool isFavoured(RememberedPlace p) =>
    p.opinion == PlaceOpinion.liked || (p.opinion == null && p.confirmedVisits.length >= _regularVisits);

/// «طلبت منه 3 مرات وعجبك» — من الأحداث المؤكدة بس.
String favouredReason(RememberedPlace p) {
  final visits = p.confirmedVisits;
  final orders = visits.where((e) => e.kind == MemoryKind.ordered).length;
  final (action, times) = orders > 0 ? ('طلبت منه', orders) : ('رحت عليه', visits.length);
  final count = switch (times) { 0 || 1 => '', 2 => ' مرتين', <= 10 => ' $times مرات', _ => ' $times مرة' };
  return p.opinion == PlaceOpinion.liked ? '$action$count وعجبك' : '$action$count';
}

class PersonalRanking {
  final List<PlaceResult> places;

  /// سبب تقديم الأول، أو null إذا الترتيب الأصلي هو اللي حطّه أول.
  final String? pickReason;

  /// سطر يُضاف للرد: ترتيب تغيّر بلا ما نقول ليش يبيّن غلط بالبحث.
  final String? note;

  const PersonalRanking(this.places, {this.pickReason, this.note});
}

/// يقدّم محل عجب العميل، وينزّل اللي ما عجبوه لآخر القائمة.
///
/// «الأرخص» و«الأعلى تقييماً» معيار حدده بنفسه والرد بيقول إنها مرتبة عليه،
/// فما نلمسه؛ والوسم على البطاقة بيكفي. ومحل سمّاه بالاسم كذلك.
PersonalRanking rankByExperience(
  List<PlaceResult> places,
  List<RememberedPlace> memory, {
  required QueryIntent intent,
  bool promote = true,
}) {
  final keepOrder =
      intent.rank == RankMode.cheapest || intent.rank == RankMode.bestRated || intent.brandHint != null || places.length < 2;
  if (keepOrder || memory.isEmpty) return PersonalRanking(places);

  final known = {for (final p in memory) p.id: p};
  final disliked = [for (final p in places) if (known[p.osmId]?.opinion == PlaceOpinion.disliked) p];
  // كلها ما عجبته: ما في ترتيب أحسن من الأصلي.
  final ranked = disliked.length == places.length ? [...places] : [...places.where((p) => !disliked.contains(p)), ...disliked];

  final notes = <String>[];
  String? reason;
  final nearest = places.map((p) => p.distanceMeters).whereType<double>().fold<double?>(null, (a, b) => a == null || b < a ? b : a);
  final favourite = !promote
      ? null
      : ranked.where((p) {
          final memory = known[p.osmId];
          if (memory == null || !isFavoured(memory)) return false;
          // مسكّر هلأ ما بيتقدّم على فاتح، مهما عجبه.
          if (p.isOpenNow == false || (intent.wantsOpenNow && p.isOpenNow != true)) return false;
          final distance = p.distanceMeters;
          return distance == null || nearest == null || distance - nearest <= _worthTheTripMeters;
        }).firstOrNull;
  if (favourite != null) {
    reason = favouredReason(known[favourite.osmId]!);
    if (!identical(places.first, favourite)) {
      ranked
        ..remove(favourite)
        ..insert(0, favourite);
      notes.add('حطيت لك ${favourite.name} أول لأنك $reason 👌');
    }
  }
  // بس لما كان رح يطلع أول: غيره نزوله ما بيغيّر شي يلاحظه.
  if (disliked.contains(places.first) && disliked.length != places.length) {
    notes.add('نزّلت ${places.first.name} لتحت لأنه ما عجبك.');
  }
  return PersonalRanking(ranked, pickReason: reason, note: notes.isEmpty ? null : notes.join('\n'));
}

final RegExp _neverTried = RegExp(
  r'(^| )(ما|مش|مو) (جربته|جربتها|جربتو|مجربه|مجربها|رحت عليه|رحت عليها|رحتله|رحتلها|زرته|زرتها)( |$)'
  // «جديد» بعد مكان بس: «موبايل جديد» و«لبس جديد» وصف للغرض.
  r'|(^| )(مكان|مطرح|محل|مطعم|كافيه|مقهي|مخبز) جديد( |$)',
);
final RegExp _otherThan = RegExp(r'(^| )غير (اللي|يلي|الي) (رحت|رحنا|زرت|طلبت|طلبنا|اكلت)');

/// الأماكن اللي طلب العميل يستثنيها: «مطعم ما جربته» كل اللي يعرفه، و«غير
/// اللي رحت عليه امبارح» اللي بهالفترة. null إذا ما طلب استثناء.
Set<String>? excludedByRequest(String text, List<RememberedPlace> memory, {DateTime? now}) {
  final normalized = normalizeArabic(text);
  final other = _otherThan.hasMatch(normalized);
  if (!other && !_neverTried.hasMatch(normalized)) return null;
  final range = other ? memoryRangeIn(text, now: now) : null;
  return {
    for (final p in memory)
      if (p.events.any((e) => e.kind != MemoryKind.called && (range == null || range.contains(e.at)))) p.id,
  };
}

/// جواب مكتوب على «كيف كان؟» بدل ضغط الزر، أو null لأي كلام ثاني.
VisitAnswer? parseVisitAnswer(String text) {
  const good = {'حلو', 'زين', 'منيح', 'كويس', 'زاكي', 'لذيذ', 'ممتاز', 'رائع', 'عجبني', 'بجنن', 'يجنن', 'خرافي', 'رهيب'};
  const bad = {'سيء', 'سيي', 'شين', 'خايس', 'زفت', 'بخزي', 'وحش'};
  const extra = {'كان', 'كثير', 'كتير', 'جدا', 'والله', 'اه', 'لا', 'المكان', 'هو', 'مره', 'للحين', 'لسا', 'عليه'};
  final tokens = normalizeArabic(text).split(' ').where((t) => t.isNotEmpty).toList();
  if (tokens.isEmpty || tokens.length > 5) return null;
  final negated = tokens.any(const {'ما', 'مش', 'مو'}.contains);
  final rest = tokens.where((t) => !extra.contains(t) && !const {'ما', 'مش', 'مو'}.contains(t)).toList();
  if (rest.length != 1) return null;
  if (negated && const {'رحت', 'رحتله', 'وصلت'}.contains(rest.single)) return VisitAnswer.didNotGo;
  if (good.contains(rest.single)) return negated ? VisitAnswer.disliked : VisitAnswer.liked;
  return !negated && bad.contains(rest.single) ? VisitAnswer.disliked : null;
}
