import '../models/personal_memory.dart';
import 'arabic_normalizer.dart';

/// فهم «عندي حساسية فستق» و«أنا نباتي» و«ما باكل لحمة»، ومقارنتها بأصناف
/// السلّة — دوال نقية.
///
/// ما عندنا مكونات أي صنف، والاسم وحده مش دليل سلامة. فالكود بيقول «فيها على
/// الأغلب» لما الاسم يدل، وما بيقول أبداً إن صنفاً آمن.

/// أكلة معروفة: صيغ اسمها، وأصناف بتكون فيها عادةً. الكل مطبَّع
/// ([normalizeArabic]).
class _Food {
  final String label;
  final Set<String> names;
  final Set<String> foundIn;

  const _Food(this.label, this.names, [this.foundIn = const {}]);
}

const _meatDishes = {
  'كباب', 'كفته', 'مشاوي', 'شقف', 'برجر', 'برغر', 'همبرجر', 'منسف', 'ستيك', 'سجق', 'نقانق', 'مرتديلا', 'شاورما', 'لحوم',
  'كبسه', 'مندي', 'مظبي', 'حنيذ', 'مفطح', 'مقلقل', 'كبده', 'حاشي', 'مضغوط', 'برياني', 'جريش',
};
const _chickenDishes = {
  'فروج', 'زنجر', 'بروستد', 'مسخن', 'ناجتس', 'كرسبي', 'اجنحه', 'شاورما', 'مشاوي', 'زرب', 'شيش',
  'كبسه', 'مندي', 'مظبي', 'مضغوط', 'برياني', 'بخاري',
};

const List<_Food> _foods = [
  _Food('فستق', {'فستق'}, {'مكسرات', 'بقلاوه', 'كنافه'}),
  _Food('مكسرات', {'مكسرات'}, {'فستق', 'لوز', 'كاجو', 'جوز', 'بندق', 'صنوبر', 'نوتيلا', 'بقلاوه', 'كنافه', 'معمول'}),
  _Food('لوز', {'لوز'}, {'مكسرات', 'بقلاوه'}),
  _Food('جوز', {'جوز'}, {'مكسرات', 'بقلاوه', 'معمول'}),
  _Food('كاجو', {'كاجو'}, {'مكسرات', 'بقلاوه'}),
  _Food('بندق', {'بندق'}, {'مكسرات', 'نوتيلا'}),
  _Food('حليب', {'حليب', 'لاكتوز', 'اللاكتوز', 'البان'}, {
    'لبن', 'لبنه', 'جبنه', 'جبن', 'قشطه', 'كريمه', 'زبده', 'بوظه', 'كنافه', 'بيتزا', 'لاتيه', 'كابتشينو', 'موزاريلا',
    'شيدر', 'منسف', 'ميلك',
  }),
  _Food('جبنة', {'جبنه', 'جبن'}, {'كنافه', 'بيتزا', 'موزاريلا', 'شيدر'}),
  _Food('لبن', {'لبن'}, {'لبنه', 'منسف'}),
  _Food('بيض', {'بيض', 'بيضه'}, {'اومليت', 'شكشوكه', 'مايونيز', 'كيك', 'كيكه', 'عجه'}),
  _Food('سمسم', {'سمسم'}, {'طحينه', 'طحينيه', 'حمص', 'حلاوه', 'فلافل', 'متبل', 'برازق'}),
  _Food('جلوتين', {'جلوتين', 'غلوتين', 'قمح', 'طحين'}, {
    'خبز', 'كعك', 'معجنات', 'معكرونه', 'باستا', 'برغل', 'فريكه', 'كيك', 'كيكه', 'بيتزا', 'شاورما', 'برجر', 'برغر',
    'ساندويش', 'ساندويشه', 'كنافه', 'مناقيش', 'فطاير', 'بقلاوه', 'معمول', 'تبوله',
    'سمبوسه', 'لقيمات', 'مطبق', 'جريش', 'قرصان', 'مرقوق', 'تميس', 'صامولي',
  }),
  _Food('سمك', {'سمك', 'سمكه', 'اسماك'}, {'تونه', 'تونا', 'سلمون', 'هامور', 'سردين', 'سوشي', 'فيليه', 'صياديه'}),
  _Food('مأكولات بحرية', {'بحريات', 'بحريه'}, {'سمك', 'جمبري', 'روبيان', 'قريدس', 'كاليماري', 'محار', 'سوشي', 'تونه', 'سلمون'}),
  _Food('روبيان', {'جمبري', 'روبيان', 'قريدس'}, {'بحريات', 'بحريه', 'سوشي'}),
  _Food('صويا', {'صويا'}, {'سوشي'}),
  _Food('لحم', {'لحمه', 'لحم', 'لحوم'}, _meatDishes),
  _Food('دجاج', {'دجاج', 'جاج', 'جاجه', 'فراخ'}, _chickenDishes),
  _Food('بصل', {'بصل', 'بصله'}),
  _Food('ثوم', {'ثوم', 'توم'}, {'ثوميه', 'توميه'}),
  _Food('طماطم', {'بندوره', 'طماطم'}, {'كاتشب', 'كتشب'}),
  _Food('شطة', {'شطه'}, {'حار', 'حاره', 'سبايسي'}),
  _Food('فلفل', {'فلفل', 'فليفله'}),
  _Food('مايونيز', {'مايونيز'}),
  _Food('مخلل', {'مخلل', 'مخللات'}),
  _Food('كزبرة', {'كزبره'}),
  _Food('فطر', {'فطر', 'مشروم'}),
  _Food('باذنجان', {'باذنجان', 'بتنجان'}, {'متبل', 'مقلوبه'}),
  _Food('فول', {'فول'}),
  _Food('عدس', {'عدس'}),
  _Food('حمص', {'حمص'}, {'فلافل'}),
  _Food('فراولة', {'فراوله'}),
  _Food('موز', {'موز'}),
  _Food('كيوي', {'كيوي'}),
  _Food('مانجا', {'مانجا', 'منجا'}),
  _Food('شوكولاتة', {'شوكولاته', 'شوكولا'}, {'نوتيلا', 'براونيز'}),
  _Food('سكر', {'سكر'}, {'حلويات'}),
  _Food('عسل', {'عسل'}),
];

const _vegetarian = 'نباتي';
const _vegan = 'فيجن';

/// شو ما بياكل كل نظام، بأسماء [_foods].
const Map<String, List<String>> _dietExcludes = {
  _vegetarian: ['لحم', 'دجاج', 'سمك', 'مأكولات بحرية'],
  _vegan: ['لحم', 'دجاج', 'سمك', 'مأكولات بحرية', 'حليب', 'جبنة', 'لبن', 'بيض', 'عسل'],
};

/// أسماء جاهزة للاختيار بشاشة «ذاكرتي».
List<String> get commonAllergies => const ['فستق', 'مكسرات', 'حليب', 'بيض', 'سمسم', 'جلوتين', 'سمك', 'روبيان', 'صويا'];
List<String> get diets => const [_vegetarian, _vegan];

/// ما قاله العميل عن أكله. [whole] الرسالة كلها هاد الخبر؛ وإلا معه طلب
/// («عندي حساسية فستق وبدي حلويات») لازم يكمل طريقه.
class DietStatement {
  final List<DietFact> facts;

  /// «ما عندي حساسية فستق»، «بطلت نباتي»: يُشال بدل ما ينحفظ.
  final bool forget;
  final bool whole;

  const DietStatement(this.facts, {this.forget = false, this.whole = true});
}

const Set<String> _around = {
  'انا', 'اني', 'انو', 'انه', 'ان', 'يا', 'mivo', 'ميفو', 'مايفو', 'ريكو', 'من', 'تذكر', 'اتذكر', 'للعلم', 'علي', 'فكره', 'كمان', 'بس', 'تري', 'هلا', 'الحين', 'ابد', 'تراني',
  'مرحبا', 'ابدا', 'بالمره', 'نهاييا', 'وانا', 'اصلا', 'والله',
};
const Set<String> _allergyLinks = {'من', 'علي', 'ع', 'ضد', 'تجاه', 'كل', 'اي', 'او', 'و', 'انواع'};
const Set<String> _hypothetical = {'اذا', 'لو', 'كنت', 'كان', 'حدا', 'احد', 'اللي'};
const Set<String> _allergyWords = {'حساسيه', 'بتحسس', 'اتحسس', 'متحسس', 'متحسسه'};
const Set<String> _eatVerbs = {'اكل', 'احب', 'اشرب', 'اطيق', 'باكل', 'بوكل', 'بحب', 'بشرب', 'بطيق'};
const Set<String> _negatedEat = {'اكره', 'باكلش', 'بوكلش', 'بحبش', 'بشربش', 'بطيقش'};
const Map<String, String> _dietWords = {
  'نباتي': _vegetarian, 'نباتيه': _vegetarian, 'فيجن': _vegan, 'فيغن': _vegan, 'vegan': _vegan, 'vegetarian': _vegetarian,
};

List<String> _tokens(String text) => normalizeArabic(text).split(' ').where((t) => t.isNotEmpty).toList();

/// الكلمة وصيغها بلا حروف ملتصقة: «بالفستق»، «والبيض»، «وبيض».
Set<String> _forms(String token) => {
      token,
      for (final prefix in const ['وبال', 'وال', 'بال', 'فال', 'لل', 'ال', 'و', 'ب', 'ل'])
        if (token.startsWith(prefix) && token.length - prefix.length >= 3) token.substring(prefix.length),
    };

_Food? _foodIn(String token) {
  final forms = _forms(token);
  for (final food in _foods) {
    if (food.names.any(forms.contains)) return food;
  }
  return null;
}

/// يقرأ أصنافاً متتالية من [start]: «فستق وبيض»، «من الحليب والجبنة».
({List<String> labels, int end}) _foodsFrom(List<String> tokens, int start) {
  final labels = <String>[];
  var i = start;
  for (; i < tokens.length; i++) {
    final food = _foodIn(tokens[i]);
    if (food != null) {
      if (!labels.contains(food.label)) labels.add(food.label);
    } else if (!_allergyLinks.contains(tokens[i])) {
      break;
    }
  }
  return (labels: labels, end: i);
}

DietStatement? parseDietStatement(String text) {
  final tokens = _tokens(text);
  if (tokens.isEmpty || tokens.length > 25) return null;
  return _parseAllergy(tokens) ?? _parseDiet(tokens) ?? _parseAvoid(tokens);
}

bool _onlyAround(Iterable<String> tokens) => tokens.every(_around.contains);

DietStatement? _parseAllergy(List<String> tokens) {
  final at = tokens.indexWhere(_allergyWords.contains);
  if (at == -1) return null;
  var start = at;
  if (tokens[at] == 'حساسيه') {
    // «عندي» لازم تكون إله هو: «صاحبي عنده حساسية» مش عن العميل.
    start = tokens.sublist(0, at).lastIndexWhere(const {'عندي', 'وعندي', 'معي', 'ومعي'}.contains);
    if (start == -1 || at - start > 2) return null;
  }
  final before = start == 0 ? null : tokens[start - 1];
  if (tokens.sublist(0, start).any(_hypothetical.contains)) return null;
  final negated = const {'ما', 'مش', 'مو', 'وما'}.contains(before);

  final foods = _foodsFrom(tokens, at + 1);
  if (foods.labels.isEmpty) return null;
  final lead = tokens.sublist(0, negated ? start - 1 : start);
  return DietStatement(
    [for (final label in foods.labels) DietFact(DietKind.allergy, label)],
    forget: negated,
    whole: _onlyAround(lead) && _onlyAround(tokens.sublist(foods.end)),
  );
}

DietStatement? _parseDiet(List<String> tokens) {
  final at = tokens.indexWhere(_dietWords.containsKey);
  if (at <= 0) return null;
  final fact = DietFact(DietKind.diet, _dietWords[tokens[at]]!);
  final before = tokens.sublist(0, at);
  if (before.any(_hypothetical.contains)) return null;
  const stopped = {'بطلت', 'مش', 'مو', 'عدت', 'ماعدت'};
  if (before.any(stopped.contains)) {
    final rest = [...before, ...tokens.sublist(at + 1)].where((t) => !stopped.contains(t) && t != 'ما');
    return _onlyAround(rest) ? DietStatement([fact], forget: true) : null;
  }
  // «أنا نباتي» لا «مطعم نباتي»: الكلمة لازم تكون وصفاً إله.
  if (!const {'انا', 'وانا', 'اني', 'صرت', 'لاني', 'تراني'}.contains(before.last)) return null;
  return DietStatement(
    [fact],
    whole: _onlyAround(before.where((t) => t != 'صرت')) && _onlyAround(tokens.sublist(at + 1)),
  );
}

/// «ما باكل لحمة» — رسالة كاملة بس. «ما بحب الشاورما اللي عندهم» رأي بمحل،
/// و«ما باكل لحمة اليوم» مش عادة.
DietStatement? _parseAvoid(List<String> tokens) {
  final negatedVerb = tokens.indexWhere(_negatedEat.contains);
  final verb = negatedVerb != -1 ? negatedVerb : tokens.indexWhere(_eatVerbs.contains);
  if (verb == -1) return null;
  final before = tokens.sublist(0, verb).where((t) => !_around.contains(t)).toList();
  final foods = _foodsFrom(tokens, verb + 1);
  if (foods.labels.isEmpty || !_onlyAround(tokens.sublist(foods.end))) return null;

  bool said(List<String> words) => before.join(' ') == words.join(' ');
  final avoids = negatedVerb != -1
      // «ما أكره البصل» عكس «ما باكلش».
      ? before.isEmpty || (tokens[verb] != 'اكره' && said(['ما']))
      : said(['ما']) || said(['بطلت']) || said(['ما', 'اقدر']) || said(['ما', 'بقدر']);
  final again = tokens[verb] == 'اكل' && (said(['صرت']) || said(['رجعت']));
  if (!avoids && !again) return null;
  return DietStatement([for (final label in foods.labels) DietFact(DietKind.avoid, label)], forget: again);
}

/// صنف بالسلّة اسمه بيدل على شي العميل ما بياكله.
class DietConflict {
  final String item;
  final DietFact fact;

  /// الأكلة نفسها: «دجاج» لنباتي طلب شاورما دجاج.
  final String food;

  /// الاسم قالها صراحة («كنافة بالفستق»)، مش استنتاج من نوع الصنف.
  final bool named;

  const DietConflict(this.item, this.fact, this.food, {required this.named});

  String get text {
    final has = named ? 'فيه $food' : 'على الأغلب فيه $food';
    return switch (fact.kind) {
      DietKind.allergy => '«$item» $has، وعندك حساسية ${fact.label}.',
      DietKind.diet => '«$item» $has، وإنت ${fact.label}.',
      DietKind.avoid => '«$item» $has، وإنت ما تاكله.',
    };
  }
}

const Set<String> _without = {'بدون', 'بلا', 'خالي', 'خاليه', 'نباتي', 'نباتيه', 'فيجن'};

/// أصناف [items] اللي اسمها بيتعارض مع [facts]، والحساسية أول. قائمة فاضية
/// معناها «ما بعرف»، مش «آمن».
List<DietConflict> dietConflicts(List<DietFact> facts, Iterable<String> items) {
  final found = <DietConflict>[];
  for (final fact in [...facts]..sort((a, b) => a.kind.index.compareTo(b.kind.index))) {
    final labels = _dietExcludes[fact.label] ?? [fact.label];
    for (final item in items) {
      // «شاورما بدون بصل» و«برجر نباتي»: الكلمة موجودة والصنف مناسب. إلا
      // الحساسية، ما بنعتمد فيها إلا على اسم الأكلة نفسها بعد «بدون».
      final tokens = _tokens(item);
      final free = tokens.indexWhere(_without.contains);
      if (fact.kind == DietKind.diet && tokens.any(_dietWords.containsKey)) continue;
      final present = free == -1 ? tokens : tokens.sublist(0, free);
      final excluded = free == -1 ? const <String>[] : tokens.sublist(free + 1);

      for (final label in labels) {
        final food = _foods.where((f) => f.label == label).firstOrNull ?? _Food(label, _tokens(label).toSet());
        bool mentions(List<String> words, Set<String> names) => words.any((w) => _forms(w).any(names.contains));
        if (mentions(excluded, food.names)) continue;
        final named = mentions(present, food.names);
        if (!named && !mentions(present, food.foundIn)) continue;
        found.add(DietConflict(item, fact, food.label, named: named));
        break;
      }
    }
  }
  return found;
}

/// أنواع محلات بينطلب منها أكل، فالتذكير إله معنى.
const Set<String> foodCategories = {'restaurant', 'cafe', 'bakery', 'sweets'};

/// سطر تحت نتائج البحث عن محل أكل، أو null. الذوق («بدون بصل») مكانه السلّة.
String? dietReminder(List<DietFact> facts) {
  final allergies = facts.where((f) => f.kind == DietKind.allergy).map((f) => f.label).toList();
  final diet = facts.where((f) => f.kind == DietKind.diet).firstOrNull;
  final lines = [
    if (allergies.isNotEmpty) 'عندك حساسية ${allergies.join(' و')}: اسأل المحل عن المكونات قبل ما تاكل، أنا ما أعرفها.',
    if (diet != null) 'متذكر إنك ${diet.label}، بس ما أعرف مين من هذولا عنده أكل يناسبك.',
  ];
  return lines.isEmpty ? null : lines.join('\n');
}

/// نص الملاحظة اللي بتوصل المحل إذا وافق العميل: «عندي حساسية فستق، بدون بصل».
String? dietNoteForShop(List<DietFact> facts) {
  if (facts.isEmpty) return null;
  final sorted = [...facts]..sort((a, b) => a.kind.index.compareTo(b.kind.index));
  final text = sorted.map((f) => f.phrase).join('، ');
  return text.length <= 300 ? text : text.substring(0, 300).trimRight();
}

/// «فستق وبيض» لرد الحفظ: «تمام، بتذكر إن عندك حساسية فستق وبيض».
String dietSummary(List<DietFact> facts) {
  String list(DietKind kind) => facts.where((f) => f.kind == kind).map((f) => f.label).join(' و');
  return [
    if (facts.any((f) => f.kind == DietKind.allergy)) 'عندك حساسية ${list(DietKind.allergy)}',
    if (facts.any((f) => f.kind == DietKind.diet)) 'إنت ${list(DietKind.diet)}',
    if (facts.any((f) => f.kind == DietKind.avoid)) 'ما تاكل ${list(DietKind.avoid)}',
  ].join('، و');
}
