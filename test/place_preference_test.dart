import 'package:flutter_test/flutter_test.dart';
import 'package:rico_app/models/customer_order.dart';
import 'package:rico_app/models/place_result.dart';
import 'package:rico_app/models/remembered_place.dart';
import 'package:rico_app/services/intent_service.dart';
import 'package:rico_app/services/place_memory_service.dart';
import 'package:rico_app/services/place_preference.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// «كيف كان؟» والترشيح حسب تجربة العميل.
void main() {
  final now = DateTime.now();

  PlaceResult card(String id, double distance, {String slug = 'restaurant'}) => PlaceResult(
        osmId: id,
        name: 'مطعم $id',
        address: '',
        lat: 31.9,
        lng: 35.9,
        distanceMeters: distance,
        categorySlug: slug,
      );

  RememberedPlace known(String id, {PlaceOpinion? opinion, int orders = 1, DateTime? at}) => RememberedPlace(
        id: id,
        name: 'مطعم $id',
        categorySlug: 'restaurant',
        opinion: opinion,
        events: [
          for (var i = 0; i < orders; i++)
            MemoryEvent(kind: MemoryKind.ordered, at: at ?? now.subtract(Duration(days: i + 1)), orderId: '$id$i'),
        ],
      );

  QueryIntent intent([RankMode rank = RankMode.nearest]) => IntentService.byCategorySlug('restaurant', rank: rank)!;
  List<String> ids(PersonalRanking r) => [for (final p in r.places) p.osmId];

  final results = [card('a', 100), card('b', 400), card('c', 900)];

  group('الترتيب', () {
    test('اللي عجبه يطلع أول ومعه السبب', () {
      final r = rankByExperience(results, [known('c', opinion: PlaceOpinion.liked, orders: 3)], intent: intent());
      expect(ids(r), ['c', 'a', 'b']);
      expect(r.pickReason, 'طلبت منه 3 مرات وعجبك');
      expect(r.note, contains('مطعم c أول لأنك طلبت منه 3 مرات وعجبك'));
    });
    test('اللي ما عجبه ينزل لآخر القائمة ونقول ليش', () {
      final r = rankByExperience(results, [known('a', opinion: PlaceOpinion.disliked, orders: 5)], intent: intent());
      expect(ids(r), ['b', 'c', 'a']);
      expect(r.note, contains('ما عجبك'));
      expect(r.pickReason, isNull);
    });
    test('محل بيطلب منه كثير بلا رأي محسوب مفضّل، ومرة وحدة لا', () {
      expect(ids(rankByExperience(results, [known('b', orders: 3)], intent: intent())).first, 'b');
      expect(ids(rankByExperience(results, [known('b')], intent: intent())).first, 'a');
    });
    test('مفضّل أبعد بكثير ما يسبق القريب', () {
      final r = rankByExperience([...results, card('far', 2900)], [known('far', opinion: PlaceOpinion.liked)], intent: intent());
      expect(ids(r).first, 'a');
      expect(r.note, isNull);
    });
    for (final rank in [RankMode.cheapest, RankMode.bestRated]) {
      test('ترتيب ${rank.name} ما بينلمس', () {
        final r = rankByExperience(results, [known('c', opinion: PlaceOpinion.liked), known('a', opinion: PlaceOpinion.disliked)],
            intent: intent(rank));
        expect(ids(r), ['a', 'b', 'c']);
      });
    }
    test('المستعجل: بلا تقديم', () {
      final r = rankByExperience(results, [known('c', opinion: PlaceOpinion.liked)], intent: intent(), promote: false);
      expect(ids(r).first, 'a');
    });
    test('كلها ما عجبته: يضل الترتيب', () {
      final r = rankByExperience(results, [for (final p in results) known(p.osmId, opinion: PlaceOpinion.disliked)], intent: intent());
      expect(ids(r), ['a', 'b', 'c']);
      expect(r.note, isNull);
    });
  });

  group('الاستثناء', () {
    final memory = [
      known('a', at: DateTime(now.year, now.month, now.day - 1, 14)),
      known('b', at: now.subtract(const Duration(days: 9))),
    ];
    test('ما جربته = كل اللي بالذاكرة', () {
      for (final text in ['أبي مطعم ما جربته', 'مطعم مو مجربه', 'أبغى مطعم جديد', 'بدي مطعم ما جربته', 'مطعم مش مجربه', 'بدي مطعم جديد']) {
        expect(excludedByRequest(text, memory), {'a', 'b'}, reason: text);
      }
    });
    test('غير اللي رحت عليه امبارح = امبارح بس', () {
      expect(excludedByRequest('أبي مطعم غير اللي رحت له أمس', memory), {'a'});
      expect(excludedByRequest('بدي مطعم غير اللي رحت عليه امبارح', memory), {'a'});
    });
    for (final text in ['أقرب مطعم', 'أبي جوال جديد', 'ورّني غيرها', 'بدي موبايل جديد', 'فرجيني غيرها', 'محل لبس جديد']) {
      test('«$text» مش استثناء', () => expect(excludedByRequest(text, memory), isNull));
    }
  });

  group('جواب مكتوب', () {
    const cases = {
      'عجبني': VisitAnswer.liked,
      'كان لذيذ مرة': VisitAnswer.liked,
      'مو زين': VisitAnswer.disliked,
      'شين': VisitAnswer.disliked,
      'أبي شي لذيذ': null,
      'كان زاكي كتير': VisitAnswer.liked,
      'ما عجبني': VisitAnswer.disliked,
      'مش منيح': VisitAnswer.disliked,
      'زفت': VisitAnswer.disliked,
      'لا ما رحت': VisitAnswer.didNotGo,
      'أقرب مطعم': null,
      'تمام': null,
      'بدي إشي زاكي': null,
      'مرحبا': null,
    };
    cases.forEach((text, answer) => test(text, () => expect(parseVisitAnswer(text), answer)));
  });

  group('متى نسأل', () {
    final memory = PlaceMemoryService();
    setUp(() => SharedPreferences.setMockInitialValues({}));
    DateTime ago(Duration d) => now.subtract(d);

    test('بعد 5 دقايق من فتح الطريق، ولحد ٣ أيام', () async {
      await memory.remember(card('a', 1), MemoryKind.directions, at: now);
      expect(await memory.pendingCheck(now: now.add(const Duration(minutes: 4))), isNull);
      expect((await memory.pendingCheck(now: now.add(const Duration(hours: 1))))?.place.id, 'a');
      expect(await memory.pendingCheck(now: now.add(const Duration(days: 4))), isNull);
    });

    test('مستشفى: ما نسأل، لا بعد الطريق ولا بعد مكالمة', () async {
      await memory.remember(card('h', 1, slug: 'hospital'), MemoryKind.directions, at: ago(const Duration(hours: 2)));
      await memory.remember(card('i', 1, slug: 'hospital'), MemoryKind.called, at: ago(const Duration(hours: 2)));
      expect(await memory.pendingCheck(), isNull);
      expect(await memory.upcomingChecks(now: ago(const Duration(hours: 2))), isEmpty);
    });

    test('مكالمة: بنسأل بعدها. «ما رحت» بتخلّي الاتصال محفوظ وما بترجع تسأل', () async {
      await memory.remember(card('a', 1), MemoryKind.called, at: ago(const Duration(hours: 2)));
      final check = (await memory.pendingCheck())!;
      await memory.answerCheck('a', check.event, VisitAnswer.didNotGo);
      expect((await memory.find('a'))!.events.single.kind, MemoryKind.called);
      expect(await memory.pendingCheck(), isNull);
    });

    test('اتصل وبعدها فتح الطريق: سؤال واحد للاثنين', () async {
      await memory.remember(card('a', 1), MemoryKind.called, at: ago(const Duration(hours: 3)));
      await memory.remember(card('a', 1), MemoryKind.directions, at: ago(const Duration(hours: 2)));
      final check = (await memory.pendingCheck())!;
      expect(check.event.kind, MemoryKind.directions);
      await memory.answerCheck('a', check.event, VisitAnswer.didNotGo);
      expect(await memory.pendingCheck(), isNull);
    });

    test('ضغط على إشعار مكان: سؤاله هو أول', () async {
      await memory.remember(card('a', 1), MemoryKind.called, at: ago(const Duration(hours: 3)));
      await memory.remember(card('b', 1), MemoryKind.called, at: ago(const Duration(hours: 2)));
      expect((await memory.pendingCheck())!.place.id, 'b');
      expect((await memory.pendingCheck(prefer: 'a'))!.place.id, 'a');
    });

    test('عجبني: يصير «رحت»، وما ينسأل مرة ثانية ولا لزيارة قريبة بعدها', () async {
      await memory.remember(card('a', 1), MemoryKind.directions, at: ago(const Duration(hours: 30)));
      final check = (await memory.pendingCheck())!;
      await memory.answerCheck('a', check.event, VisitAnswer.liked);
      final place = (await memory.find('a'))!;
      expect(place.opinion, PlaceOpinion.liked);
      expect(place.events.single.kind, MemoryKind.visited);
      await memory.remember(card('a', 1), MemoryKind.directions, at: ago(const Duration(hours: 2)));
      expect(await memory.pendingCheck(), isNull);
      expect((await memory.find('a'))!.opinion, PlaceOpinion.liked);
    });

    test('ما رحت: المشوار ينشال. تسكير: يضل بلا رأي وما ينسأل ثانية', () async {
      for (final id in ['a', 'b']) {
        await memory.remember(card(id, 1), MemoryKind.directions, at: ago(const Duration(hours: 2)));
      }
      await memory.answerCheck('a', (await memory.find('a'))!.events.single, VisitAnswer.didNotGo);
      await memory.answerCheck('b', (await memory.find('b'))!.events.single, VisitAnswer.dismissed);
      expect(await memory.find('a'), isNull);
      expect((await memory.find('b'))!.events.single.kind, MemoryKind.directions);
      expect(await memory.pendingCheck(), isNull);
    });

    CustomerOrder order(OrderStatus status, {int? stars}) => CustomerOrder(
          id: 'o1',
          businessId: 'r1',
          businessName: 'مطعم الماهر',
          lines: const [OrderLine(itemType: 'product', label: 'شاورما')],
          total: 3,
          status: status,
          createdAt: ago(const Duration(hours: 3)),
          ratingStars: stars,
        );

    test('طلب: بعد ما يكتمل بس، والتسكير يصمد بعد مزامنة جديدة', () async {
      await memory.syncOrders([order(OrderStatus.handled)]);
      expect(await memory.pendingCheck(), isNull);
      await memory.syncOrders([order(OrderStatus.completed)]);
      final check = (await memory.pendingCheck())!;
      await memory.answerCheck('r1', check.event, VisitAnswer.dismissed);
      await memory.syncOrders([order(OrderStatus.completed)]);
      expect(await memory.pendingCheck(), isNull);
    });

    test('قيّم طلبه بالنجوم: هو رأيه، وما نسأله', () async {
      await memory.syncOrders([order(OrderStatus.completed, stars: 5)]);
      expect((await memory.find('r1'))!.opinion, PlaceOpinion.liked);
      expect(await memory.pendingCheck(), isNull);
    });
  });
}
