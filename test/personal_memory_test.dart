import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:rico_app/models/personal_memory.dart';
import 'package:rico_app/models/remembered_place.dart';
import 'package:rico_app/services/diet.dart';
import 'package:rico_app/services/personal_memory_service.dart';
import 'package:rico_app/services/personal_requests.dart';
import 'package:rico_app/services/session_memory_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

const nuts = DietFact(DietKind.allergy, 'فستق');
const vegetarian = DietFact(DietKind.diet, 'نباتي');
const noOnion = DietFact(DietKind.avoid, 'بصل');

Iterable<String> strings(Object? value) sync* {
  if (value is String) yield value;
  if (value is List) yield* value.expand(strings);
  if (value is Map) yield* value.values.expand(strings);
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('«ما باكل…»', () {
    const said = <String, List<DietFact>>{
      'عندي حساسية فستق': [nuts],
      'أنا عندي حساسية من الفستق والبيض': [nuts, DietFact(DietKind.allergy, 'بيض')],
      'بتحسس من السمك': [DietFact(DietKind.allergy, 'سمك')],
      'أنا نباتي': [vegetarian],
      'تذكر إني نباتية': [vegetarian],
      'ما آكل بصل': [noOnion],
      'ما أحب البصل': [noOnion],
      'أكره البصل': [noOnion],
      'ما أقدر آكل بصل': [noOnion],
      'تراني نباتي': [vegetarian],
      'ما باكل بصل': [noOnion],
      'ما بحب البصل': [noOnion],
      'ما بحبش البصل والثوم': [noOnion, DietFact(DietKind.avoid, 'ثوم')],
      'بطلت آكل لحمة': [DietFact(DietKind.avoid, 'لحم')],
    };
    said.forEach((text, facts) => test(text, () {
          final statement = parseDietStatement(text)!;
          expect(statement.facts, facts);
          expect(statement.whole, isTrue);
          expect(statement.forget, isFalse);
        }));

    test('معها طلب: تنحفظ والطلب بيكمل', () {
      final statement = parseDietStatement('عندي حساسية فستق وبدي محل حلويات قريب')!;
      expect(statement.facts, [nuts]);
      expect(statement.whole, isFalse);
    });
    for (final text in ['ما عندي حساسية فستق', 'بطلت نباتي', 'صرت آكل بصل']) {
      test('تراجع: $text', () => expect(parseDietStatement(text)!.forget, isTrue));
    }
    for (final text in [
      'صاحبي عنده حساسية فستق',
      'شو باكل إذا عندي حساسية فستق',
      'عندي حساسية بعيوني',
      'عندي حساسية من الغبار',
      'أقرب مطعم نباتي',
      'نباتي',
      'ما آكل لحم اليوم',
      'ما أحب الشاورما اللي عندهم',
      'ما أكره البصل',
      'أبي آكل سمك',
      'وش آكل إذا عندي حساسية فستق',
      'ما باكل لحمة اليوم',
      'ما بحب الشاورما اللي عندهم',
      'بدي آكل سمك',
      'شاورما بدون بصل',
    ]) {
      test('مش خبر عن أكله: $text', () => expect(parseDietStatement(text), isNull));
    }
  });

  group('أصناف السلّة', () {
    test('الاسم بيقولها صراحة، والحساسية أول', () {
      final found = dietConflicts([vegetarian, nuts], ['شاورما دجاج', 'كنافة بالفستق', 'عصير برتقال']);
      expect(found.map((c) => c.text), [
        '«كنافة بالفستق» فيه فستق، وعندك حساسية فستق.',
        '«شاورما دجاج» على الأغلب فيه لحم، وإنت نباتي.',
      ]);
    });
    test('بدون استنتاج من الاسم بنقول «على الأغلب»', () {
      expect(dietConflicts([nuts], ['بقلاوة']).single.named, isFalse);
    });
    test('«بدون بصل» و«برجر نباتي» مناسبين', () {
      expect(dietConflicts([noOnion, vegetarian], ['فلافل بدون بصل', 'برجر نباتي']), isEmpty);
    });
    test('ملاحظة المحل: الحساسية أول', () {
      expect(dietNoteForShop([noOnion, nuts]), 'عندي حساسية فستق، بدون بصل');
      expect(dietNoteForShop([]), isNull);
    });
    test('الذوق ما بيطلع بكل بحث', () {
      expect(dietReminder([noOnion]), isNull);
      expect(dietReminder([nuts]), contains('حساسية فستق'));
    });
  });

  group('المعتاد', () {
    for (final text in ['اطلب لي المعتاد', 'أبي المعتاد', 'أبغى طلبي المعتاد', 'اطلب لي زي كل مرة', 'اطلبلي المعتاد', 'بدي المعتاد', 'المعتاد', 'بدي طلبي المعتاد لو سمحت', 'اطلبلي زي كل مرة']) {
      test(text, () => expect(parseUsualRequest(text)!.terms, isEmpty));
    }
    test('من محل بالاسم', () => expect(parseUsualRequest('اطلبلي المعتاد من مطعم الماهر')!.terms, ['الماهر']));
    for (final text in ['مو المعتاد', 'وش السعر المعتاد للشاورما', 'مش المعتاد', 'الازدحام زي العادة', 'شو السعر المعتاد للشاورما', 'اطلب لي ٢ شاورما']) {
      test('مش هو: $text', () => expect(parseUsualRequest(text), isNull));
    }

    final now = DateTime(2026, 12, 30, 12);
    MemoryEvent order(int daysAgo, Map<String, int> items) => MemoryEvent(
          kind: MemoryKind.ordered,
          at: now.subtract(Duration(days: daysAgo)),
          items: [for (final e in items.entries) RememberedItem(e.key, e.value)],
        );
    final maher = RememberedPlace(id: 'm', name: 'مطعم الماهر', events: [
      order(1, {'كنافة': 1}),
      order(3, {'شاورما': 2, 'بيبسي': 1}),
      order(9, {'بيبسي': 1, 'شاورما': 2}),
    ]);
    final reem = RememberedPlace(id: 'r', name: 'مطعم ريم', events: [order(0, {'برجر': 1})]);

    test('الأكثر تكراراً، وترتيب الأصناف ما بيفرق', () {
      final usual = usualOrder([reem, maher])!;
      expect(usual.place.id, 'm');
      expect(usual.times, 2);
      expect(usual.itemsText, '2 شاورما، 1 بيبسي');
    });
    test('ولا إشي متكرر: آخر طلب، ومش عادة', () {
      final last = usualOrder([reem])!;
      expect(last.isHabit, isFalse);
      expect(last.itemsText, '1 برجر');
    });
    test('محل بالاسم', () => expect(usualOrder([reem, maher], terms: ['ريم'])!.place.id, 'r'));
    test('بلا طلبات', () => expect(usualOrder(const []), isNull));
  });

  group('البيت والشغل', () {
    for (final text in ['مخبز قريب من الشغل', 'أقرب كافيه من شغلي', 'مطعم جنب الدوام', 'بدي صيدلية قريبة للشغل']) {
      test('حول الشغل: $text', () => expect(searchesNearWork(text), isTrue));
    }
    for (final text in ['مضغوط من الشغل', 'طالع من الدوام بدي أقرب مطعم', 'أقرب كافيه أنا تعبان من الشغل', 'بدي كرسي مكتب', 'أقرب مكتبة']) {
      test('مش مكان: $text', () => expect(searchesNearWork(text), isFalse));
    }
    test('حفظ الموقع الحالي', () {
      expect(parseSpotStatement('احفظ موقعي كشغلي')!.spot, SavedSpot.work);
      expect(parseSpotStatement('احفظ بيتي')!.spot, SavedSpot.home);
      expect(parseSpotStatement('سجل موقعي هنا كبيتي')!.spot, SavedSpot.home);
      expect(parseSpotStatement('احفظ موقعي كشغلي')!.area, isNull);
    });
    test('منطقة بالاسم', () {
      expect(parseSpotStatement('شغلي بالعليا')!.area, 'العليا');
      expect(parseSpotStatement('أنا ساكن في الملقا')!.area, 'الملقا');
      expect(parseSpotStatement('بيتي بحي النرجس'), isNull); // «بحي» ملتصقة: بيكمل للمصنّف
    });
    for (final text in ['شغلي متعب', 'بيتي بعيد', 'شغلي بالليل', 'احفظ المكان', 'أقرب مطعم لبيتي']) {
      test('مش حفظ: $text', () => expect(parseSpotStatement(text), isNull));
    }
    test('آخر إشي بيغلب: النقطة بتلغي المنطقة', () async {
      final session = SessionMemoryService();
      await session.saveSpot(SavedSpot.work, area: 'العليا');
      expect((await session.getSpot(SavedSpot.work))!.area, 'العليا');
      await session.saveSpot(SavedSpot.work, lat: 31.9, lng: 35.9);
      expect((await session.getSpot(SavedSpot.work))!.area, isNull);
      await session.clearSpot(SavedSpot.work);
      expect(await session.getSpot(SavedSpot.work), isNull);
    });
    test('بيت محفوظ من نسخة قديمة بيضل', () async {
      SharedPreferences.setMockInitialValues({'home_lat': 31.9, 'home_lng': 35.9});
      expect((await SessionMemoryService().getSpot(SavedSpot.home))!.point!.lat, 31.9);
    });
  });

  group('أصحاب المهن', () {
    test('سؤال', () {
      final recall = parseProfessionalRecall('مين السباك اللي إجاني قبل؟')!;
      expect(recall.profession.slug, 'plumber');
      expect(recall.again, isFalse);
    });
    for (final text in ['أبي نفس السباك', 'أبغى السباك اللي جاني قبل', 'بدي نفس السباك', 'اطلبلي السباك اللي صلحلي الحنفية']) {
      test('طلب من جديد: $text', () => expect(parseProfessionalRecall(text)!.again, isTrue));
    }
    for (final text in ['أبي سباك', 'السباك اللي طلبته ما جا', 'السباك اللي جاني شاطر', 'أبي نفس الشاورما', 'بدي سباك', 'السباك اللي طلبته ما إجا', 'السباك اللي إجاني شاطر', 'بدي نفس الشاورما']) {
      test('مش هو: $text', () => expect(parseProfessionalRecall(text), isNull));
    }

    RememberedProfessional pro({String customer = 'c1', int daysAgo = 2, bool? liked}) => RememberedProfessional(
          customerId: customer,
          id: 'p1',
          name: 'أبو أحمد',
          profession: 'plumber',
          professionLabel: 'سبّاك',
          job: 'الحنفية بتسرّب',
          at: DateTime.now().subtract(Duration(days: daysAgo)),
          liked: liked,
        );
    test('كل حساب بيشوف جماعته بس', () async {
      final service = PersonalMemoryService();
      await service.rememberProfessional(pro());
      final memory = await service.load();
      expect(memory.professionalsOf('c1'), hasLength(1));
      expect(memory.professionalsOf('c2'), isEmpty);
      expect(memory.professionalsOf(null), isEmpty);
    });
    test('بنسأل بعد يوم، مرة وحدة، والرأي بيضل بعد طلب جديد', () async {
      final service = PersonalMemoryService();
      await service.rememberProfessional(pro(daysAgo: 0));
      expect(await service.pendingProfessional('c1'), isNull);
      await service.rememberProfessional(pro());
      final pending = (await service.pendingProfessional('c1'))!;
      await service.answerProfessional(pending, liked: true);
      expect(await service.pendingProfessional('c1'), isNull);
      await service.rememberProfessional(pro(daysAgo: 0));
      expect((await service.load()).professionals.single.liked, isTrue);
    });
    test('ما بنقول «إجا»: بنعرف إننا بعتنا طلب بس', () {
      expect(professionalPhrase(pro()), 'أرسلت طلب لأبو أحمد (سبّاك) قبل يومين، وكتبت له: «الحنفية بتسرّب»');
    });
  });

  group('الملاحظات', () {
    test('«هنا» و«هون»', () {
      final note = parseNoteStatement('تذكر إن الشاورما هنا مالحة')!;
      expect(note.text, 'الشاورما هنا مالحة');
      expect(note.here, isTrue);
      expect(parseNoteStatement('تذكر إن الشاورما هون مالحة')!.here, isTrue);
    });
    test('محل بالاسم قبل النقطتين', () {
      final note = parseNoteStatement('ملاحظة على مطعم الماهر: اطلب بدون بصل')!;
      expect(note.text, 'اطلب بدون بصل');
      expect(note.terms, contains('الماهر'));
      expect(note.explicit, isTrue);
    });
    for (final text in ['ضيف بيبسي للسلة', 'ذكرني بكرا أشتري خبز', 'اكتب لي شعر عن الرياض', 'سجل دخول']) {
      test('مش ملاحظة: $text', () => expect(parseNoteStatement(text), isNull));
    }
    test('الأحدث أول، والمسح لواحدة بس', () async {
      final service = PersonalMemoryService();
      final first = await service.addNote(placeId: 'm', placeName: 'الماهر', text: 'مالحة');
      await service.addNote(placeId: 'm', placeName: 'الماهر', text: 'بدون بصل');
      expect((await service.load()).notesFor('m').map((n) => n.text), ['بدون بصل', 'مالحة']);
      await service.removeNote(first);
      expect((await service.load()).notesFor('m').map((n) => n.text), ['بدون بصل']);
    });
  });

  test('كتابتين بنفس اللحظة ما بيضيّعوا بعض', () async {
    final service = PersonalMemoryService();
    await Future.wait([
      service.addDiet([nuts]),
      service.addDiet([vegetarian]),
      service.addNote(placeId: 'm', placeName: 'الماهر', text: 'مالحة'),
    ]);
    final memory = await service.load();
    expect(memory.diet, unorderedEquals([nuts, vegetarian]));
    expect(memory.notes, hasLength(1));
    expect(await service.removeDiet([const DietFact(DietKind.avoid, 'فستق')]), [nuts]);
  });

  test('«وش تعرف عني؟»', () {
    expect(asksWhatIsRemembered('وش تعرف عني؟'), isTrue);
    expect(asksWhatIsRemembered('ورّني ذاكرتي'), isTrue);
    expect(asksWhatIsRemembered('شو بتعرف عني؟'), isTrue);
    expect(asksWhatIsRemembered('ذاكرتي'), isTrue);
    expect(asksWhatIsRemembered('شو بتعرف عن مطعم الماهر'), isFalse);
  });

  test('جمل التقييم الحقيقية ما بتنخطف', () {
    if (!Directory('server/rico-backend/scripts').existsSync()) {
      markTestSkipped('مجلد الخادم غير موجود');
      return;
    }

    final caught = <String, Set<String>>{};
    var read = 0;
    for (final dir in ['agent-corpus', 'heldout-corpus']) {
      for (final file in Directory('server/rico-backend/scripts/$dir').listSync().whereType<File>()) {
        if (!file.path.endsWith('.jsonl')) continue;
        for (final line in file.readAsLinesSync().where((l) => l.trim().isNotEmpty)) {
          for (final text in strings(jsonDecode(line))) {
            read++;
            void check(String name, bool hit) {
              if (hit) caught.putIfAbsent(name, () => {}).add(text);
            }

            check('diet', parseDietStatement(text) != null);
            check('usual', parseUsualRequest(text) != null);
            check('work', searchesNearWork(text));
            check('spot', parseSpotStatement(text) != null);
            check('pro', parseProfessionalRecall(text) != null);
            check('note', parseNoteStatement(text) != null);
            check('screen', asksWhatIsRemembered(text));
          }
        }
      }
    }
    expect(read, greaterThan(500));
    // هدول فعلاً بيدوّروا حول شغلهم.
    expect(caught, {
      'work': {'بدي حضانة للبيبي قريبة من الدوام وفيها كاميرات', 'ابي كراج باشتراك شهري جنب الدوام'},
    });
  });
}
