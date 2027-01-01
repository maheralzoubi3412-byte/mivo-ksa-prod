import '../models/remembered_place.dart';
import '../utils/arabic_dates.dart';
import 'arabic_normalizer.dart';
import 'intent_service.dart';

/// فهم الكلام عن الذاكرة والجواب منها — دوال نقية بلا شبكة ولا تخزين.
///
/// المطابقة ضيّقة عمداً: «المخبز اللي رحت عليه» سؤال، و«الشاورما اللي طلبتها
/// وصلت باردة» شكوى فيها نفس الكلمات. أي رسالة ما نتأكد منها ترجع null
/// وتكمل طريقها للمصنّف كأن الذاكرة مش موجودة.
sealed class MemoryRequest {
  const MemoryRequest();
}

/// أي تعامل يسأل عنه: «رحت» و«طلبت» و«اتصلت»، أو أي شي («أكلت»، «اشتريت»).
enum MemoryVerb { went, ordered, called, any }

/// «شو اسم المخبز اللي رحت عليه امبارح؟»
class RecallQuestion extends MemoryRequest {
  final MemoryVerb verb;
  final ({String slug, String label, String word})? category;

  /// كلمات ما عرفناها: اسم محل أو صنف («الصفدي»، «كنافة»).
  final List<String> terms;
  final MemoryRange? range;

  /// بده يطلب من المكان، مش بس يعرف اسمه.
  final bool wantsOrder;

  const RecallQuestion({
    required this.verb,
    this.category,
    this.terms = const [],
    this.range,
    this.wantsOrder = false,
  });
}

/// «رحت على مخبز الصفدي» — [name] null لما يحكي النوع بلا اسم.
class VisitStatement extends MemoryRequest {
  final String? name;
  final ({String slug, String label, String word}) category;
  final MemoryRange? range;

  const VisitStatement({required this.name, required this.category, this.range});
}

/// «امسح ذاكرتك»
class ForgetEverything extends MemoryRequest {
  const ForgetEverything();
}

/// «انسى مخبز الصفدي»
class ForgetPlace extends MemoryRequest {
  final List<String> terms;
  const ForgetPlace(this.terms);
}

/// فترة سمّاها العميل: [from] داخلة و[to] برّا.
class MemoryRange {
  final DateTime from;
  final DateTime to;
  final String label;

  const MemoryRange(this.from, this.to, this.label);

  bool contains(DateTime t) => !t.isBefore(from) && t.isBefore(to);
}

final RegExp _went = RegExp(r'^و?(رحت|رحنا|زرت|زرنا)(ه|ها|و|له|لها|لو)?$');
final RegExp _ordered = RegExp(r'^و?(طلبت|طلبنا)(ه|ها|و|هم)?$');
final RegExp _called = RegExp(r'^و?(اتصلت|اتصلنا|دقيت|رنيت)$');
final RegExp _consumed =
    RegExp(r'^و?(اكلت|اكلنا|اشتريت|اشترينا|شربت|شربنا|جبت|اخذت|تغديت|تغدينا|تعشيت|تعشينا|فطرت|فطرنا)(ه|ها|و|هم)?$');

const Set<String> _relative = {'اللي', 'يلي', 'الي'};
const Set<String> _asking = {
  'وين', 'فين', 'لوين', 'متي', 'امتي', 'ايمتي', 'ايمتا', 'وش', 'ايش', 'شو', 'منو', 'اي', 'اخر', 'كم',
  'ذكرني', 'تتذكر', 'بتتذكر', 'متذكر', 'فاكر', 'اسم', 'رقم', 'ورني', 'وريني', 'فرجيني', 'هل',
};
const Set<String> _ordering = {'اطلب', 'اطلبلي', 'نطلب', 'كرر', 'كررلي', 'عيد', 'عيدلي'};

/// كلمات تقلب الرسالة شكوى أو متابعة طلب أو بحثاً جديداً — مش سؤالاً عن الماضي.
final RegExp _notRecall = RegExp(
  r'^و?(طلبي|طلبيتي|وصل.*|توصل|تاخر.*|الغي.*|الغاء|كان|كانت|طلع|طلعت|ما|مو|مش|للحين|لسا|لسه|'
  r'ال?اقرب|ال?ارخص|ال?احسن|ال?افضل|غير|غيره|غيرها|تاني|ثاني|بدل|دلني|قريب|قريبه|جنبي|حولي|'
  r'بارد|بارده|زفت|ناقص|ناقصه|غلط)$',
);

/// كلمات ربط ما تحمل اسم محل ولا صنف.
const Set<String> _filler = {
  'من', 'عن', 'علي', 'ع', 'عند', 'الي', 'في', 'هو', 'هي', 'انا', 'اني', 'انو', 'انه', 'يا', 'طيب', 'هلا', 'اه', 'لو', 'سمحت',
  'ابي', 'ابغي', 'ودي', 'نبي', 'بدي', 'بدنا', 'لي', 'نفس', 'نفسه', 'نفسها', 'هذاك', 'هذيك', 'ذاك', 'هذا', 'هذي', 'هداك', 'هديك', 'هاد', 'هاي', 'منه', 'منها', 'منو', 'منهم',
  'عليه', 'عليها', 'عليهم', 'عنده', 'عندها', 'عندهم', 'فيه', 'فيها', 'مره', 'مرات', 'المره', 'الماضيه', 'الاخيره', 'قبل',
  'كل', 'كلها', 'مكان', 'اماكن', 'محل', 'محلات', 'مطرح', 'طلب', 'طلبيه', 'شي', 'اشي', 'اسمه', 'اسمها', 'رقمه', 'رقمها',
  'mivo', 'ميفو', 'مايفو', 'ريكو', 'الحين', 'وانا', 'ايام', 'يوم', 'فاتت', 'لعند', 'اكل', 'اصناف', 'غراض',
};

const Map<String, int> _weekdays = {
  'الاثنين': DateTime.monday,
  'الاتنين': DateTime.monday,
  'الثلاثاء': DateTime.tuesday,
  'التلاتا': DateTime.tuesday,
  'الاربعاء': DateTime.wednesday,
  'الاربعا': DateTime.wednesday,
  'الخميس': DateTime.thursday,
  'الجمعه': DateTime.friday,
  'السبت': DateTime.saturday,
  'الاحد': DateTime.sunday,
};

/// يفهم الرسالة ككلام عن الذاكرة، أو null لأي شي ثاني.
MemoryRequest? parseMemoryRequest(String text, {DateTime? now}) {
  final tokens = _tokens(text);
  if (tokens.isEmpty || tokens.length > 14) return null;
  return _parseForget(tokens) ?? _parseRecall(text, tokens, now ?? DateTime.now()) ?? _parseVisit(text, now ?? DateTime.now());
}

/// مطبَّعة، و«عالمخبز» مفكوكة لـ«ع المخبز».
List<String> _tokens(String text) => [
      for (final token in normalizeArabic(text).split(' '))
        if (token.length > 5 && token.startsWith('عال')) ...['ع', token.substring(1)] else if (token.isNotEmpty) token,
    ];

MemoryVerb? _verbOf(String token) {
  if (_went.hasMatch(token)) return MemoryVerb.went;
  if (_ordered.hasMatch(token)) return MemoryVerb.ordered;
  if (_called.hasMatch(token)) return MemoryVerb.called;
  if (_consumed.hasMatch(token)) return MemoryVerb.any;
  return null;
}

/// يشيل أداة التعريف وحروف الجر الملتصقة: «بالمخبز» و«المخبز» → «مخبز».
String _bare(String token) {
  for (final prefix in const ['وال', 'بال', 'لل', 'ال']) {
    if (token.startsWith(prefix) && token.length - prefix.length >= 2) return token.substring(prefix.length);
  }
  return token;
}

MemoryRequest? _parseForget(List<String> tokens) {
  const verbs = {'انسي', 'انسا', 'امسح', 'احذف', 'امحي'};
  const memory = {'ذاكرتك', 'ذاكرتي', 'ذاكره', 'الذاكره', 'سجلي', 'السجل'};
  if (!verbs.contains(tokens.first) || tokens.length > 8) return null;
  final rest = tokens.skip(1).toList();
  final everywhere = rest.any((t) => t == 'وين') && rest.any((t) => _went.hasMatch(t) || _ordered.hasMatch(t));
  final terms = _unknown(rest.where((t) => !memory.contains(t)).toList(), null);
  if (everywhere) return const ForgetEverything();
  if (rest.any(memory.contains)) return terms.isEmpty ? const ForgetEverything() : ForgetPlace(terms);
  // «انسى الموضوع» مش عن مكان — المستدعي يمررها للمصنّف إذا ما طابقت شي.
  return tokens.first.startsWith('انس') && terms.isNotEmpty ? ForgetPlace(terms) : null;
}

RecallQuestion? _parseRecall(String text, List<String> tokens, DateTime now) {
  var verbAt = tokens.indexWhere((t) => _verbOf(t) != null);
  // «وين كنت امبارح؟» — «كنت» وحدها تجي بكل كلام، فما تُحسب إلا بعد «وين».
  if (verbAt == -1) verbAt = _indexOfPair(tokens, const {'وين', 'فين'}, 'كنت');
  if (verbAt == -1) return null;

  final before = tokens.sublist(0, verbAt);
  final relative = before.isNotEmpty && _relative.contains(before.last);
  final asked = before.take(3).any(_asking.contains);
  final wantsOrder = before.any(_ordering.contains);
  if (tokens.any(_notRecall.hasMatch)) return null;

  final category = IntentService.placeCategoryIn(_withoutVerbs(tokens));
  final found = _findRange(tokens, now);
  final terms = _unknown(tokens, category?.word, skip: found?.used ?? const {});

  final accepted = relative
      // «اطلب كنافة من المطعم اللي…»: صنف جديد من مكان قديم، والمصنّف أدرى فيه.
      ? (wantsOrder ? terms.isEmpty : terms.length <= (asked ? 3 : 0))
      : asked
          ? terms.length <= 3
          // «رحت على مخبز قبل؟» — و«طلبت من كودو قبل ساعة» خبر مش سؤال.
          : verbAt == 0 && tokens.last == 'قبل' && terms.length <= 3;
  if (!accepted) return null;

  return RecallQuestion(
    verb: _verbOf(tokens[verbAt]) ?? MemoryVerb.went,
    category: category,
    terms: terms,
    range: found?.range,
    wantsOrder: wantsOrder,
  );
}

int _indexOfPair(List<String> tokens, Set<String> first, String second) {
  for (var i = 1; i < tokens.length; i++) {
    if (tokens[i] == second && first.contains(tokens[i - 1])) return i;
  }
  return -1;
}

String _withoutVerbs(List<String> tokens) => tokens.where((t) => _verbOf(t) == null).join(' ');

/// الكلمات اللي ما إلها دور معروف بالجملة — اسم محل أو صنف على الأغلب.
List<String> _unknown(List<String> tokens, String? categoryWord, {Set<String> skip = const {}}) {
  final categoryTokens = categoryWord == null ? const <String>{} : _tokens(categoryWord).map(_bare).toSet();
  return [
    for (final token in tokens)
      if (_verbOf(token) == null &&
          token != 'كنت' &&
          token.length > 1 &&
          !skip.contains(token) &&
          !_relative.contains(token) &&
          !_asking.contains(token) &&
          !_ordering.contains(token) &&
          !_filler.contains(token) &&
          !_filler.contains(_bare(token)) &&
          !categoryTokens.contains(_bare(token)))
        _bare(token),
  ];
}

({MemoryRange range, Set<String> used})? _findRange(List<String> tokens, DateTime now) {
  final today = DateTime(now.year, now.month, now.day);
  DateTime day(int back) => DateTime(today.year, today.month, today.day - back);
  MemoryRange one(int back, String label) => MemoryRange(day(back), day(back - 1), label);
  bool has(String t) => tokens.contains(t);

  for (final yesterday in const ['امس', 'البارح', 'البارحه', 'امبارح', 'مبارح']) {
    if (!has(yesterday)) continue;
    if (has('اول')) return (range: one(2, 'أول أمس'), used: {yesterday, 'اول'});
    return (range: one(1, 'أمس'), used: {yesterday});
  }
  if (has('اليوم')) return (range: one(0, 'اليوم'), used: {'اليوم'});
  for (final week in const ['الاسبوع', 'هالاسبوع', 'اسبوع']) {
    if (has(week)) return (range: MemoryRange(day(13), day(-1), 'بآخر أسبوعين'), used: {week, 'الماضي', 'هذا', 'هاد', 'الفايت'});
  }
  for (final month in const ['الشهر', 'هالشهر', 'شهر']) {
    if (has(month)) return (range: MemoryRange(day(61), day(-1), 'بآخر شهرين'), used: {month, 'الماضي', 'هذا', 'هاد', 'الفايت'});
  }
  for (final entry in _weekdays.entries) {
    if (!has(entry.key)) continue;
    // «يوم الجمعة» وهو الجمعة: يقصد اللي فاتت، واليوم إله كلمته.
    final back = (today.weekday - entry.value + 7) % 7;
    return (range: one(back == 0 ? 7 : back, 'يوم ${_weekdayName(entry.value)}'), used: {entry.key, 'الماضي', 'الماضيه'});
  }
  return null;
}

/// الفترة المذكورة بالنص («امبارح»، «يوم الجمعة»)، أو null.
MemoryRange? memoryRangeIn(String text, {DateTime? now}) => _findRange(_tokens(text), now ?? DateTime.now())?.range;

String _weekdayName(int weekday) =>
    const ['الإثنين', 'الثلاثاء', 'الأربعاء', 'الخميس', 'الجمعة', 'السبت', 'الأحد'][weekday - 1];

final RegExp _punctuation = RegExp(r'[،,.؛:!?؟\n]');
const Set<String> _toPlace = {'ع', 'علي', 'عند', 'لعند', 'من', 'الي', 'في'};

/// أوصاف تجي مكان الاسم: «رحت على مطعم حلو» ما سمّى المطعم.
const Set<String> _adjectives = {
  'حلو', 'زين', 'منيح', 'كويس', 'سيء', 'سيئ', 'زاكي', 'لذيذ', 'غالي', 'رخيص', 'جديد', 'قديم', 'بعيد', 'كبير', 'صغير', 'مع', 'عشان',
  'وبعدين', 'بعدين', 'بس', 'وكان', 'ورجعت', 'ثلاث', 'مرتين', 'كثير', 'كتير', 'مره', 'قبل', 'الحين', 'هلا', 'هسا', 'لحالي',
};

bool _alsoHappened(String token) =>
    token.length > 3 &&
    token.startsWith('و') &&
    !const {'واولاده', 'واخوانه', 'وشركاه'}.contains(token) &&
    IntentService.placeCategoryIn(token) == null;

/// «رحت (اليوم) على مخبز الصفدي (امبارح)» ولا كلمة زيادة. أي تكملة تعني إن
/// الكلام عن شي ثاني، وحفظها كاسم محل يوسّخ الذاكرة.
VisitStatement? _parseVisit(String text, DateTime now) {
  final trimmed = text.trim();
  final body = trimmed.replaceFirst(RegExp(r'[.!\s]+$'), '');
  if (_punctuation.hasMatch(body)) return null;

  // الكلمات كما كتبها هو: الاسم بينعرض عليه بعدين، فما ينحفظ مطبَّعاً.
  final words = body.split(RegExp(r'\s+'));
  final found = _findRange([for (final w in words) normalizeArabic(w)], now);
  final rest = [
    for (final w in words)
      if (!(found?.used.contains(normalizeArabic(w)) ?? false)) w,
  ];
  if (rest.length < 2 || rest.length > 7) return null;
  final verb = _verbOf(normalizeArabic(rest.first));
  if (verb != MemoryVerb.went && verb != MemoryVerb.any) return null;

  var name = rest.sublist(1);
  if (_toPlace.contains(normalizeArabic(name.first))) name = name.sublist(1);
  if (name.isEmpty) return null;
  name[0] = name[0].replaceFirst(RegExp('^(?:عال|بال)(?=..)'), 'ال').replaceFirst(RegExp('^لل(?=..)'), 'ال');

  final full = name.join(' ');
  final normalized = [for (final w in name) normalizeArabic(w)];
  if (normalized.any((t) => _notRecall.hasMatch(t) || _adjectives.contains(t) || _asking.contains(t) || _relative.contains(t))) {
    return null;
  }
  // «رحت عالمول ولقيت صاحبي»: الواو بداية خبر ثاني، إلا بأسماء المحلات
  // نفسها («مخبز ومطعم…»، «حلويات نفيسة وأولاده»).
  if (name.skip(1).any((w) => _alsoHappened(normalizeArabic(w)))) return null;
  final category = IntentService.placeCategoryIn(full);
  if (category == null) return null;
  // نوع المكان لازم يبدأ الاسم: «اشتريت من الشب كتاب» مش زيارة مكتبة.
  if (IntentService.placeCategoryIn(name.take(2).join(' ')) == null) return null;

  final named = _unknown(_tokens(full), category.word).isNotEmpty;
  return VisitStatement(name: named ? full : null, category: category, range: found?.range);
}

/// جواب من الذاكرة. [hits] الأماكن المذكورة بالرد، الأول هو الجواب نفسه.
class MemoryAnswer {
  final String text;
  final List<RememberedPlace> hits;

  /// التعامل اللي حكينا عنه من [hits] الأول.
  final MemoryEvent? event;

  const MemoryAnswer(this.text, {this.hits = const [], this.event});
}

/// الأماكن اللي اسمها فيه كلمة من [terms] — الأكثر تطابقاً فقط.
List<RememberedPlace> placesNamed(List<RememberedPlace> places, List<String> terms) {
  final wanted = terms.toSet();
  var best = 0;
  final scored = <(RememberedPlace, int)>[];
  for (final place in places) {
    final category = IntentService.placeCategoryIn(place.name);
    final score = _unknown(_tokens(place.name), category?.word).toSet().where(wanted.contains).length;
    if (score > best) best = score;
    scored.add((place, score));
  }
  if (best == 0) return const [];
  return [
    for (final (place, score) in scored)
      if (score == best) place,
  ];
}

const int _maxOthers = 3;

MemoryAnswer answerFromMemory(RecallQuestion question, List<RememberedPlace> places, {DateTime? now}) {
  final reference = now ?? DateTime.now();
  final range = question.range;
  final category = question.category;

  if (places.isEmpty) {
    return const MemoryAnswer(
      'للحين ما عندي شي بذاكرتي 🙂 من الحين أتذكر أي محل تطلب منه أو تفتح طريقه أو تتصل عليه من هنا، '
      'وتقدر تقول لي كمان «رحت على مخبز …» وأحفظه.',
    );
  }

  // الاسم أو الصنف أدق من النوع: «من وين طلبت الكنافة؟» جوابها المطعم اللي
  // طلبها منه، حتى لو مش محل حلويات.
  final itemWords = {...question.terms, if (category != null) _bare(normalizeArabic(category.word))};
  bool hasItem(MemoryEvent e) => e.items.any((i) => _tokens(i.label).map(_bare).any(itemWords.contains));

  var pool = [
    for (final p in places)
      for (final e in p.events) (place: p, event: e),
  ];
  var unknownName = false;
  final named = question.terms.isEmpty ? const <RememberedPlace>[] : placesNamed(places, question.terms);
  if (named.isNotEmpty) {
    pool = pool.where((h) => named.contains(h.place)).toList();
  } else if (pool.any((h) => hasItem(h.event))) {
    pool = pool.where((h) => hasItem(h.event) || (question.terms.isEmpty && h.place.categorySlug == category?.slug)).toList();
  } else {
    unknownName = question.terms.isNotEmpty;
    if (category != null) pool = pool.where((h) => h.place.categorySlug == category.slug).toList();
  }

  final matchesKind = switch (question.verb) {
    MemoryVerb.went => (MemoryKind k) => k == MemoryKind.visited || k == MemoryKind.directions,
    MemoryVerb.ordered => (MemoryKind k) => k == MemoryKind.ordered,
    MemoryVerb.called => (MemoryKind k) => k == MemoryKind.called,
    MemoryVerb.any => (MemoryKind k) => k != MemoryKind.called,
  };
  // ما لقينا نفس الفعل: طلب من عنده ولا مرة فتح طريقه — نقول اللي نعرفه،
  // والصيغة بالرد بتقول شو صار فعلاً.
  final sameKind = pool.where((h) => matchesKind(h.event.kind)).toList();
  if (sameKind.isNotEmpty) pool = sameKind;

  final inRange = range == null ? pool : pool.where((h) => range.contains(h.event.at)).toList();
  final where = category?.label ?? 'محل';
  final asked = unknownName ? 'ما لقيت «${question.terms.join(' ')}» بذاكرتي' : null;

  if (inRange.isEmpty) {
    if (pool.isEmpty) return MemoryAnswer('${asked ?? 'ما عندي $where بذاكرتي'} 🤔');
    pool.sort((a, b) => b.event.at.compareTo(a.event.at));
    final last = pool.first;
    return MemoryAnswer(
      '${asked ?? 'ما عندي شي ${range!.label} بذاكرتي'} 🤔 بس آخر شي أتذكره: ${_describe(last.place, last.event, reference)}.',
      hits: [last.place],
      event: last.event,
    );
  }

  inRange.sort((a, b) => b.event.at.compareTo(a.event.at));
  final first = inRange.first;
  final others = <String, ({RememberedPlace place, MemoryEvent event})>{};
  for (final hit in inRange.skip(1)) {
    if (hit.place.id != first.place.id) others.putIfAbsent(hit.place.id, () => hit);
  }
  final shown = others.values.take(_maxOthers).toList();
  final times = inRange.where((h) => h.place.id == first.place.id && h.event.kind == first.event.kind).length;

  final lines = [
    unknownName
        ? '$asked، بس آخر شي أتذكره: ${_describe(first.place, first.event, reference)}.'
        : 'أتذكر 👌 ${_describe(first.place, first.event, reference)}.',
    if (first.event.items.isNotEmpty) 'وكان طلبك: ${first.event.itemsText}.',
    if (first.place.opinion case final opinion?) opinion == PlaceOpinion.liked ? 'وعجبك 👍' : 'وما عجبك 👎',
    if (times > 1) 'وهذي مو أول مرة، أتذكر منها $times.',
    if (shown.isNotEmpty) ...['وقبلها:', for (final h in shown) '• ${_describe(h.place, h.event, reference)}'],
  ];
  return MemoryAnswer(lines.join('\n'), hits: [first.place, for (final h in shown) h.place], event: first.event);
}

String _describe(RememberedPlace place, MemoryEvent event, DateTime now) =>
    // زيارة حكاها هو نعرف يومها بس، فساعة بجنبها رقم مخترع.
    '${memoryPhrase(event.kind, place.name)} '
    '${memoryWhen(event.at, now: now, withTime: event.kind != MemoryKind.visited)}';

String memoryPhrase(MemoryKind kind, String name) => switch (kind) {
      MemoryKind.ordered => 'طلبت من $name',
      MemoryKind.directions => 'فتحت الطريق على $name',
      MemoryKind.called => 'اتصلت على $name',
      MemoryKind.visited => 'رحت على $name',
    };

/// وسم البطاقة: «طلبت منه امبارح».
String memoryChipLabel(MemoryEvent event, {DateTime? now, PlaceOpinion? opinion}) {
  final action = switch (event.kind) {
    MemoryKind.ordered => 'طلبت منه',
    MemoryKind.directions => 'فتحت طريقه',
    MemoryKind.called => 'اتصلت عليه',
    MemoryKind.visited => 'رحت عليه',
  };
  final when = '$action ${memoryWhen(event.at, now: now)}';
  return switch (opinion) {
    PlaceOpinion.liked => 'عجبك · $when',
    PlaceOpinion.disliked => 'ما عجبك · $when',
    null => when,
  };
}

String memoryWhen(DateTime at, {DateTime? now, bool withTime = false}) {
  final reference = now ?? DateTime.now();
  // بالـUTC: يوم تغيير التوقيت ٢٣ ساعة، وفرقه بالأيام كان ينزل لصفر.
  final days = DateTime.utc(reference.year, reference.month, reference.day)
      .difference(DateTime.utc(at.year, at.month, at.day))
      .inDays;
  final time = withTime ? ' ${ArabicDates.time(at)}' : '';
  if (days <= 0) return 'اليوم$time';
  if (days == 1) return 'أمس$time';
  if (days == 2) return 'قبل يومين';
  if (days <= 10) return 'قبل $days أيام';
  return 'يوم ${ArabicDates.date(at)}';
}
