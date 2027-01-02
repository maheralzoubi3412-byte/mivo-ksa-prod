import '../models/personal_memory.dart';
import '../models/profession.dart';
import '../models/remembered_place.dart';
import 'arabic_normalizer.dart';
import 'intent_service.dart';
import 'memory_recall.dart';

/// فهم الكلام عن «المعتاد» والبيت والشغل وأصحاب المهن والملاحظات — دوال نقية.
/// نفس قاعدة [parseMemoryRequest]: اللي ما نتأكد منه يرجع null ويكمل للمصنّف.

List<String> _tokens(String text) => normalizeArabic(text).split(' ').where((t) => t.isNotEmpty).toList();

// ───────────────────────────────────────────────────────── طلبي المعتاد

/// «اطلبلي المعتاد (من مطعم الماهر)». [terms] كلمات اسم المحل إن انذكر.
class UsualRequest {
  final List<String> terms;
  const UsualRequest(this.terms);
}

const Set<String> _usualFillers = {
  'اطلب', 'اطلبلي', 'اطلبي', 'لي', 'ابي', 'ابغي', 'ودي', 'نبي', 'نبغي', 'بدي', 'بدنا', 'طلبي', 'طلب', 'الطلب', 'زي', 'متل', 'مثل', 'هات', 'هاتلي', 'جيبلي', 'جيب',
  'نفس', 'من', 'عند', 'لو', 'سمحت', 'يا', 'mivo', 'ميفو', 'مايفو', 'ريكو', 'وحياتك', 'الحين', 'اه', 'طيب', 'هلا', 'اليوم', 'واكد', 'واكده', 'اكده', 'مطعم', 'محل',
  'مخبز', 'كافيه', 'تبعي', 'حقي', 'كل', 'مره', 'جهزلي', 'جهز',
};

/// «أبي»، «أبغى»، «ودّي»، «بدي».
const Set<String> _wants = {'ابي', 'ابغي', 'ودي', 'نبي', 'نبغي', 'بدي'};

UsualRequest? parseUsualRequest(String text) {
  final tokens = _tokens(text);
  if (tokens.isEmpty || tokens.length > 10) return null;
  if (tokens.any(const {'مش', 'مو', 'غير', 'ما', 'بدل', 'شو', 'وش'}.contains)) return null;

  final usual = tokens.any(const {'المعتاد', 'معتاد', 'معتادي', 'المعتاده'}.contains);
  final asAlways = RegExp(r'(^| )(زي|متل|مثل) (كل مره|العاده|عادتي|دايما)( |$)').hasMatch(tokens.join(' '));
  final orders = tokens.any((t) => t.startsWith('اطلب') || const {'هات', 'هاتلي', 'جيبلي', 'طلبي', 'جهزلي'}.contains(t));
  // «الازدحام زي العادة»: بلا فعل طلب ولا كلمة «المعتاد» هي مش طلب.
  if (!usual && !(asAlways && orders)) return null;

  final terms = tokens
      .where((t) =>
          !_usualFillers.contains(t) &&
          !const {'المعتاد', 'معتاد', 'معتادي', 'المعتاده', 'العاده', 'عادتي', 'دايما'}.contains(t))
      .toList();
  // «السعر المعتاد للشاورما»: كلام كثير حولها يعني إنها وصف.
  if (terms.length > 2 || (!orders && !tokens.any(_wants.contains) && terms.isNotEmpty)) return null;
  return UsualRequest(terms);
}

/// طلب بيتكرر: نفس المحل ونفس الأصناف والكميات.
class UsualOrder {
  final RememberedPlace place;
  final List<RememberedItem> items;
  final int times;

  const UsualOrder(this.place, this.items, this.times);

  /// مرة وحدة مش عادة، هو آخر طلب وبس.
  bool get isHabit => times >= 2;

  String get itemsText => items.map((i) => '${i.quantity} ${i.label}').join('، ');
}

/// الأكثر تكراراً، وعند التعادل الأحدث. null إذا ما في ولا طلب.
UsualOrder? usualOrder(List<RememberedPlace> places, {List<String> terms = const []}) {
  final pool = terms.isEmpty ? places : placesNamed(places, terms);
  UsualOrder? best;
  DateTime? bestAt;
  for (final place in pool) {
    final groups = <String, ({List<RememberedItem> items, int times, DateTime at})>{};
    for (final event in place.events) {
      if (event.kind != MemoryKind.ordered || event.items.isEmpty) continue;
      final key = (event.items.map((i) => '${normalizeArabic(i.label)}×${i.quantity}').toList()..sort()).join('|');
      final seen = groups[key];
      groups[key] = (
        items: seen?.items ?? event.items,
        times: (seen?.times ?? 0) + 1,
        at: seen == null || event.at.isAfter(seen.at) ? event.at : seen.at,
      );
    }
    for (final group in groups.values) {
      final better = best == null || group.times > best.times || (group.times == best.times && group.at.isAfter(bestAt!));
      if (better) {
        best = UsualOrder(place, group.items, group.times);
        bestAt = group.at;
      }
    }
  }
  return best;
}

// ───────────────────────────────────────────────────────── البيت والشغل

enum SavedSpot {
  home('بيتك', 'بيتي'),
  work('شغلك', 'شغلي');

  /// «بيتك» لما نحكي معه، و«بيتي» لما يحكي هو.
  final String yours;
  final String mine;
  const SavedSpot(this.yours, this.mine);
}

const Set<String> _homeWords = {'بيتي', 'البيت', 'منزلي', 'المنزل', 'الدار', 'داري'};
const Set<String> _workWords = {'شغلي', 'الشغل', 'دوامي', 'الدوام', 'مكتبي', 'المكتب', 'عملي', 'الشركه', 'شركتي'};

/// «مخبز قريب من الشغل». كلمة الشغل وحدها ما بتكفي: «مضغوط من الشغل» و«طالع
/// من الدوام» مش مكان بدور حوله.
final RegExp _nearWork = RegExp(
  r'(?:^| )(?:'
  r'(?:قريب|قريبه|قراب|جنب|بجنب|حد|حول|حوالي|حولين|عند|يم)(?: (?:من|ل|ع|علي))? (?:ال|لل)?(?:شغل|دوام|مكتب|شغلي|دوامي|مكتبي)'
  r'|(?:قريب|قريبه) (?:لل|ل)(?:شغل|دوام|مكتب|شغلي|دوامي|مكتبي)'
  r'|اقرب (?:\S+ ){1,3}(?:(?:من|ل|ع|علي) )?(?:ال|لل|ل)?(?:شغلي|شغل|دوام|دوامي|مكتبي)'
  r')(?: |$)',
);
final RegExp _leavingWork = RegExp(r'(?:طالع|طالعه|راجع|راجعه|خارج|تعبان|تعبانه|خلصت|مروح|مروحه|مضغوط|مضغوطه|زهقان) (?:من )?(?:ال)?(?:شغل|دوام)');

/// هل يدوّر حول شغله؟ البيت إله فحصه القديم بشاشة المحادثة.
bool searchesNearWork(String text) {
  final normalized = _tokens(text).join(' ');
  return _nearWork.hasMatch(normalized) && !_leavingWork.hasMatch(normalized);
}

/// كلمة البيت أو الشغل نفسها، لا اسم منطقة. المصنّف أحياناً يرجّعها كمنطقة.
bool isSpotWord(String area) {
  final tokens = _tokens(area);
  return tokens.length == 1 && (_homeWords.contains(tokens.single) || _workWords.contains(tokens.single));
}

/// «احفظ موقعي كشغلي» ([area] null)، أو «شغلي بالعليا».
class SpotStatement {
  final SavedSpot spot;
  final String? area;
  const SpotStatement(this.spot, {this.area});
}

SavedSpot? _spotOf(String token) {
  for (final form in [token, if (token.startsWith('ك') || token.startsWith('ب')) token.substring(1)]) {
    if (_homeWords.contains(form)) return SavedSpot.home;
    if (_workWords.contains(form)) return SavedSpot.work;
  }
  return null;
}

SpotStatement? parseSpotStatement(String text) {
  // الكلمات كما كتبها: اسم المنطقة بينعرض عليه وبينبعت للبحث.
  final words = text.trim().replaceAll(RegExp(r'[.!؟?،,]+'), ' ').split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
  final tokens = [for (final w in words) normalizeArabic(w)];
  if (tokens.length < 2 || tokens.length > 7) return null;

  const saving = {'احفظ', 'احفظلي', 'سجل', 'غير', 'عدل', 'حدث', 'خزن'};
  if (saving.contains(tokens.first)) {
    const fillers = {'لي', 'موقعي', 'موقع', 'مكاني', 'مكان', 'هنا', 'هذا', 'هون', 'هاد', 'الحالي', 'الحين', 'انو', 'انه', 'علي', 'كـ', 'ك', 'هلا', 'هو'};
    final rest = tokens.skip(1).where((t) => !fillers.contains(t)).toList();
    final spot = rest.length == 1 ? _spotOf(rest.single) : null;
    return spot == null ? null : SpotStatement(spot);
  }

  // «شغلي بالعليا»، «بيتي في الملقا»، «أنا ساكن بالملقا».
  var at = 0;
  if (const {'انا', 'وانا'}.contains(tokens.first)) at = 1;
  final SavedSpot? spot = const {'ساكن', 'ساكنه'}.contains(tokens[at])
      ? SavedSpot.home
      : const {'بيتي', 'منزلي', 'داري'}.contains(tokens[at])
          ? SavedSpot.home
          : const {'شغلي', 'دوامي', 'مكتبي'}.contains(tokens[at])
              ? SavedSpot.work
              : null;
  if (spot == null || at + 1 >= words.length) return null;
  var area = words.sublist(at + 1);
  if (const {'في', 'ب', 'عند'}.contains(normalizeArabic(area.first))) {
    area = area.sublist(1);
  } else if (area.first.startsWith('بال') && area.first.length > 4) {
    area[0] = area.first.substring(1);
  } else {
    // «شغلي متعب»، «بيتي بعيد»: بلا «بـ» أو «في» مش اسم منطقة.
    return null;
  }
  if (area.isEmpty || area.length > 3) return null;
  final normalized = [for (final w in area) normalizeArabic(w)];
  const notAreas = {'الليل', 'النهار', 'الايجار', 'اخر', 'نفس', 'الطابق', 'الصيف', 'الشتا'};
  if (normalized.any((t) => notAreas.contains(t) || t.startsWith('و') && t.length > 5)) return null;
  if (IntentService.placeCategoryIn(area.join(' ')) != null) return null;
  return SpotStatement(spot, area: area.join(' '));
}

// ───────────────────────────────────────────────────────── أصحاب المهن

/// «مين السبّاك اللي إجاني؟» أو «بدي نفس الكهربائي».
class ProfessionalRecall {
  final Profession profession;

  /// بده يطلبه مرة تانية، مش بس يعرف اسمه.
  final bool again;
  const ProfessionalRecall(this.profession, {required this.again});
}

final RegExp _cameOrCalled = RegExp(
  r'^(اجاني|اجانا|اجا|جاني|طلبت(ه|و)?|طلبناه?|كلمت(ه|و)?|حكيت|بعتل(ه|و)|جبت(ه|و)?|جبناه?|دقيت|جا|جانا|ارسلت(ه|و)?|'
  r'صلح(لي|لنا)?|ضبط(لي|لنا)?|زبط(لي|لنا)?|دهن(لي|لنا)?|ركب(لي|لنا)?|نظف(لي|لنا)?|اشتغل(لي)?)$',
);
const Set<String> _lateOrBad = {'ما', 'مو', 'مش', 'للحين', 'لسا', 'لسه', 'تاخر', 'وينه', 'خرب', 'غشني', 'الغي', 'وصل'};

ProfessionalRecall? parseProfessionalRecall(String text) {
  final tokens = _tokens(text);
  if (tokens.length < 2 || tokens.length > 12 || tokens.any(_lateOrBad.contains)) return null;

  final relative = tokens.indexWhere(const {'اللي', 'يلي', 'الي'}.contains);
  final past = relative != -1 && tokens.skip(relative + 1).any(_cameOrCalled.hasMatch);
  final same = tokens.contains('نفس');
  if (!past && !same) return null;

  final again = tokens.any((t) => _wants.contains(t) || t.startsWith('اطلب') || const {'ارسل', 'ارسلي', 'ابعت', 'ابعتلي', 'رجعلي', 'احجز', 'احجزلي'}.contains(t));
  final asks = tokens.any(const {'مين', 'منو', 'وش', 'شو', 'اسم', 'وين', 'ذكرني', 'رقم', 'بتتذكر', 'تتذكر', 'متذكر'}.contains);
  // «السبّاك اللي إجاني شاطر» خبر، مش سؤال ولا طلب.
  if (!again && !asks) return null;
  final profession = IntentService.professionFor(text);
  return profession == null ? null : ProfessionalRecall(profession, again: again);
}

/// «بعتت طلب لأبو أحمد (سبّاك) قبل 5 أيام» — بعتنا طلب، وما بنعرف إذا إجا.
String professionalPhrase(RememberedProfessional p, {DateTime? now}) => [
      'أرسلت طلب ل${p.name} (${p.professionLabel}) ${memoryWhen(p.at, now: now)}',
      if (p.job != null && p.job!.isNotEmpty) '، وكتبت له: «${p.job}»',
      if (p.liked != null) p.liked! ? '. وعجبك شغله 👍' : '. وما عجبك شغله 👎',
    ].join();

// ───────────────────────────────────────────────────────── الملاحظات

/// «تذكر إن الشاورما هون مالحة»، «ملاحظة على مطعم الماهر: اطلب بدون بصل».
class NoteStatement {
  final String text;

  /// كلمات الجملة كلها، لندوّر فيها على اسم محل نعرفه.
  final List<String> terms;

  /// قال «هون» أو «عندهم»: يقصد المحل اللي قدامه بالمحادثة.
  final bool here;

  /// قال «ملاحظة» صراحة، فلو ما عرفنا المحل بنسأل بدل ما نمررها.
  final bool explicit;

  const NoteStatement(this.text, {required this.terms, required this.here, required this.explicit});
}

const Set<String> _hereWords = {'هنا', 'عندهم', 'هون', 'هان', 'منهم', 'هالمحل', 'هالمطعم', 'هالمخبز', 'هالكافيه'};

NoteStatement? parseNoteStatement(String text) {
  final trimmed = text.trim();
  final words = trimmed.split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
  if (words.length < 3 || words.length > 40) return null;
  String at(int i) => i < words.length ? normalizeArabic(words[i]) : '';

  var i = 0;
  var explicit = false;
  const noteWord = {'ملاحظه', 'ملاحظتي'};
  if (const {'تذكر', 'تذكري', 'اتذكر', 'اتذكري'}.contains(at(0))) {
    i = 1;
  } else if (noteWord.contains(at(0))) {
    explicit = true;
    i = 1;
  } else if (const {'سجل', 'سجلي', 'اكتب', 'اكتبلي', 'ضيف', 'حط', 'احفظ'}.contains(at(0))) {
    // «ضيف بيبسي» للسلّة. لازم يقول «ملاحظة».
    i = at(1) == 'لي' ? 2 : 1;
    if (!noteWord.contains(at(i))) return null;
    explicit = true;
    i++;
  } else {
    return null;
  }

  // «ملاحظة على مطعم الماهر: …» — قبل النقطتين اسم المحل، وبعدها الملاحظة.
  final colon = trimmed.indexOf(':');
  final hasName = explicit && colon != -1 && colon < trimmed.length - 1;
  while (i < words.length && const {'ان', 'انو', 'انه', 'لي', 'عندك', ''}.contains(at(i))) {
    i++;
  }
  final body = hasName ? trimmed.substring(colon + 1).trim() : words.skip(i).join(' ').trim();
  if (body.split(RegExp(r'\s+')).length < 2 && !hasName) return null;
  if (body.isEmpty) return null;

  final all = [for (final w in words.skip(i)) normalizeArabic(w)];
  return NoteStatement(
    body,
    terms: _tokens(hasName ? trimmed.substring(0, colon) : all.join(' ')),
    here: all.any(_hereWords.contains),
    explicit: explicit,
  );
}

// ───────────────────────────────────────────────────────── شاشة «ذاكرتي»

/// «شو بتعرف عني؟»
bool asksWhatIsRemembered(String text) => RegExp(
      r'^(افتح(لي)?|ورني|وريني|فرجيني|ورجيني)?( ?علي)? ?ذاكرتي$|^(شو|ايش|وش) (تعرف|بتعرف|تتذكر|بتتذكر|بتذكر|متذكر|حافظ) (كل )?(شي )?عني$',
    ).hasMatch(_tokens(text).join(' '));
