import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:rico_app/models/customer_order.dart';
import 'package:rico_app/models/place_result.dart';
import 'package:rico_app/models/remembered_place.dart';
import 'package:rico_app/services/memory_recall.dart';
import 'package:rico_app/services/place_memory_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// ذاكرة الأماكن: شو ينحفظ، وأي كلام يُعتبر سؤالاً عنها، وشو الجواب.
void main() {
  final now = DateTime(2026, 12, 30, 18); // أربعاء
  DateTime ago(int days, [int hour = 17]) => DateTime(2026, 12, 30 - days, hour, 30);

  PlaceResult card(String id, String name, {String? slug, String source = 'google', bool? open}) => PlaceResult(
        osmId: id,
        name: name,
        address: 'الرياض',
        lat: 31.9,
        lng: 35.9,
        categorySlug: slug,
        source: source,
        serverOpenNow: open,
      );

  RememberedPlace known(String id, String name, String slug, List<MemoryEvent> events) =>
      RememberedPlace(id: id, name: name, categorySlug: slug, events: events);

  final safadi = known('b1', 'مخبز الصفدي', 'bakery', [MemoryEvent(kind: MemoryKind.directions, at: ago(1))]);
  final salah = known('b2', 'مخابز صلاح الدين', 'bakery', [MemoryEvent(kind: MemoryKind.visited, at: ago(8))]);
  final maher = known('r1', 'مطعم الماهر', 'restaurant', [
    MemoryEvent(kind: MemoryKind.ordered, at: ago(3), orderId: 'o1', items: const [
      RememberedItem('شاورما سوبر', 2),
      RememberedItem('كنافة', 1),
    ]),
  ]);
  final all = [safadi, maher, salah];

  String ask(String text, [List<RememberedPlace>? places]) {
    final request = parseMemoryRequest(text, now: now);
    expect(request, isA<RecallQuestion>(), reason: text);
    return answerFromMemory(request! as RecallQuestion, places ?? all, now: now).text;
  }

  group('أسئلة عن الذاكرة وجوابها', () {
    final cases = {
      'وش اسم المخبز اللي رحت له؟': 'فتحت الطريق على مخبز الصفدي أمس',
      'وين رحت البارح؟': 'مخبز الصفدي',
      'تتذكر المطعم اللي طلبت منه؟': 'طلبت من مطعم الماهر قبل 3 أيام',
      'شو اسم المخبز اللي رحت عليه؟': 'فتحت الطريق على مخبز الصفدي أمس',
      'وين المخبز اللي رحت عليه امبارح': 'مخبز الصفدي أمس',
      'المخبز اللي رحت عليه': 'مخبز الصفدي',
      'وين رحت آخر مرة؟': 'مخبز الصفدي',
      'رحت ع مخبز قبل؟': 'مخبز الصفدي',
      'بتتذكر المطعم اللي طلبت منه؟': 'طلبت من مطعم الماهر قبل 3 أيام',
      'من وين طلبت آخر مرة': 'مطعم الماهر',
      'شو طلبت من مطعم الماهر؟': '2 شاورما سوبر، 1 كنافة',
      'من وين طلبت الكنافة؟': 'مطعم الماهر',
      'متى رحت على مخابز صلاح الدين؟': 'رحت على مخابز صلاح الدين قبل 8 أيام',
      'وين كنت امبارح؟': 'مخبز الصفدي',
      'آخر مطعم طلبت منه': 'مطعم الماهر',
    };
    cases.forEach((question, expected) {
      test(question, () => expect(ask(question), contains(expected)));
    });

    test('أكثر من مخبز: الأحدث أولاً والباقي تحته', () {
      final text = ask('شو اسم المخبز اللي رحت عليه؟');
      // زيارة حكاها هو وفتح طريق كلاهما «رحت».
      expect(text.indexOf('الصفدي'), lessThan(text.indexOf('صلاح الدين')));
    });

    test('اسم مش بالذاكرة: يقولها وما يجاوب عن محل ثاني كأنه هو', () {
      expect(ask('متى رحت على مخبز الجسر؟'), startsWith('ما لقيت «جسر» بذاكرتي'));
    });

    test('فترة ما فيها شي: يقولها ويذكر آخر شي', () {
      expect(ask('وين رحت اليوم؟'), allOf(contains('ما عندي شي اليوم'), contains('مخبز الصفدي')));
    });

    test('نوع مش بالذاكرة', () => expect(ask('شو الصيدلية اللي رحت عليها؟'), startsWith('ما عندي صيدلية بذاكرتي')));

    test('ذاكرة فاضية تشرح كيف بتشتغل', () => expect(ask('وين رحت امبارح؟', []), contains('للحين ما عندي شي')));

    test('«رحت» ما تنقال لمكان انفتح طريقه بس', () {
      expect(ask('وين رحت امبارح؟'), isNot(contains('رحت على مخبز الصفدي')));
    });

    test('«اطلب من نفس المطعم» طلب مش سؤال اسم', () {
      final request = parseMemoryRequest('اطلب لي من نفس المطعم اللي طلبت منه امس', now: now) as RecallQuestion;
      expect(request.wantsOrder, isTrue);
    });
  });

  group('كلام مش عن الذاكرة يكمل للمصنّف', () {
    for (final text in [
      'أقرب مخبز',
      'أبي مطعم غير اللي رحت له أمس',
      'رحت على مطعم وما عجبني، وين أقرب مطعم ثاني؟',
      'الشاورما اللي طلبتها من ابو علي للحين ما وصلت',
      'طيب وين طلبي اللي طلبته أمس من مطعم ريم؟',
      'رحت على مطعم زين',
      'بدي مطعم غير اللي رحت عليه امبارح',
      'رحت على مطعم وما عجبني، وين أقرب مطعم تاني؟',
      'الشاورما اللي طلبتها من ابو علي وصلت باردة',
      'طيب وين طلبي اللي طلبته مبارح من مطعم ريم؟',
      'طلبت من كودو قبل ساعة',
      'رحت على الشغل',
      'رحت على مطعم حلو',
      'اطلب لي من مطعم الماهر ٢ شاورما',
      'شيل البيبسي',
      'مرحبا',
    ]) {
      test(text, () => expect(parseMemoryRequest(text, now: now), isNull));
    }

    test('كل جمل التقييم الحقيقية: ما ينلقط إلا السؤال الفعلي عن الماضي', () {
      if (!Directory('server/rico-backend/scripts').existsSync()) {
        markTestSkipped('مجلد الخادم غير موجود');
        return;
      }

      final caught = <String>{};
      var read = 0;
      for (final dir in ['agent-corpus', 'heldout-corpus']) {
        for (final file in Directory('server/rico-backend/scripts/$dir').listSync().whereType<File>()) {
          if (!file.path.endsWith('.jsonl')) continue;
          for (final line in file.readAsLinesSync().where((l) => l.trim().isNotEmpty)) {
            for (final value in _strings(jsonDecode(line))) {
              read++;
              if (parseMemoryRequest(value, now: now) != null) caught.add(value);
            }
          }
        }
      }
      expect(read, greaterThan(500));
      expect(caught, {'اطلب لي من نفس المطعم اللي طلبت منه امس'});
    });
  });

  group('«رحت على…» والنسيان', () {
    test('يحفظ الاسم كما كتبه، بلا يومه', () {
      final visit = parseMemoryRequest('رحت امبارح ع مخبز أبو أحمد', now: now) as VisitStatement;
      expect(visit.name, 'مخبز أبو أحمد');
      expect(visit.category.slug, 'bakery');
      expect(visit.range!.contains(ago(1)), isTrue);
    });
    test('«عالمخبز» بلا اسم', () {
      expect((parseMemoryRequest('رحت عالمخبز', now: now) as VisitStatement).name, isNull);
    });
    for (final text in ['امسح ذاكرتك', 'امسح الذاكرة', 'انسى وين رحت']) {
      test(text, () => expect(parseMemoryRequest(text), isA<ForgetEverything>()));
    }
    test('انسى مخبز الصفدي', () {
      final forget = parseMemoryRequest('انسى مخبز الصفدي') as ForgetPlace;
      expect(placesNamed(all, forget.terms), [safadi]);
    });
  });

  group('التخزين', () {
    final memory = PlaceMemoryService();
    setUp(() => SharedPreferences.setMockInitialValues({}));

    CustomerOrder order(String id, {OrderStatus status = OrderStatus.handled, DateTime? at}) => CustomerOrder(
          id: id,
          businessId: 'r1',
          businessName: 'مطعم الماهر',
          lines: const [OrderLine(itemType: 'product', label: 'شاورما', quantity: 2)],
          total: 6,
          status: status,
          createdAt: at ?? DateTime.now(),
        );

    test('يبقى بعد إعادة الفتح، وبلا «مفتوح هلأ» قديمة', () async {
      await memory.remember(card('b1', 'مخبز الصفدي', slug: 'bakery', open: true), MemoryKind.directions);
      final saved = (await PlaceMemoryService().getAll()).single;
      expect(saved.name, 'مخبز الصفدي');
      expect(saved.place!.serverOpenNow, isNull);
    });

    test('ضغطتان على الاتجاهات مشوار واحد، وكتابات متوازية ما تضيع', () async {
      await Future.wait([
        memory.remember(card('b1', 'مخبز الصفدي'), MemoryKind.directions),
        memory.remember(card('b1', 'مخبز الصفدي'), MemoryKind.directions),
        memory.remember(card('c1', 'كافيه بلو'), MemoryKind.called),
      ]);
      final places = await memory.getAll();
      expect(places.map((p) => p.id), unorderedEquals(['b1', 'c1']));
      expect(places.firstWhere((p) => p.id == 'b1').events, hasLength(1));
    });

    test('مزامنة الخادم تستبدل الطلب المحلي وما تكرره، وتعرف نوع المحل من اسمه', () async {
      await memory.rememberOrder(businessId: 'r1', businessName: 'مطعم الماهر', items: const [RememberedItem('شاورما', 2)]);
      await memory.syncOrders([order('o1')]);
      await memory.syncOrders([order('o1')]);
      final place = (await memory.getAll()).single;
      expect(place.events.single.orderId, 'o1');
      expect(place.categorySlug, 'restaurant');
    });

    test('طلب انلغى ينشال', () async {
      await memory.syncOrders([order('o1')]);
      await memory.syncOrders([order('o1', status: OrderStatus.cancelled)]);
      expect(await memory.getAll(), isEmpty);
    });

    test('بعد المسح ما ترجع الطلبات القديمة، والجديد ينحفظ', () async {
      final old = order('o1', at: DateTime.now().subtract(const Duration(days: 2)));
      await memory.syncOrders([old]);
      await memory.clear();
      await memory.syncOrders([old]);
      expect(await memory.getAll(), isEmpty);
      await memory.syncOrders([old, order('o2', at: DateTime.now().add(const Duration(seconds: 1)))]);
      expect((await memory.getAll()).single.events.single.orderId, 'o2');
    });

    test('الخروج من الحساب ينسى الطلبات ويخلي الباقي', () async {
      await memory.remember(card('b1', 'مخبز الصفدي'), MemoryKind.directions);
      await memory.syncOrders([order('o1')]);
      await memory.forgetOrders();
      expect((await memory.getAll()).map((p) => p.id), ['b1']);
    });

    test('تخزين معطوب = ذاكرة فاضية لا تعطّل', () async {
      SharedPreferences.setMockInitialValues({'place_memory': '{oops'});
      expect(await memory.getAll(), isEmpty);
    });
  });
}

Iterable<String> _strings(Object? json) sync* {
  if (json is String) yield json;
  if (json is List) yield* json.expand(_strings);
  if (json is Map) yield* json.values.expand(_strings);
}
