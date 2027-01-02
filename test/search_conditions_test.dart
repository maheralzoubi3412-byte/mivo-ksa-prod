import 'package:flutter_test/flutter_test.dart';
import 'package:rico_app/models/place_result.dart';
import 'package:rico_app/models/remembered_place.dart';
import 'package:rico_app/models/search_conditions.dart';
import 'package:rico_app/services/intent_service.dart';
import 'package:rico_app/services/llm_intent_service.dart';
import 'package:rico_app/services/place_preference.dart';
import 'package:rico_app/services/place_reasons.dart';

void main() {
  PlaceResult place(String id, {double? meters, double? rating, int? count, int? price, bool? open, bool? fits}) => PlaceResult(
        osmId: id,
        name: id,
        address: '',
        lat: 0,
        lng: 0,
        distanceMeters: meters,
        rating: rating,
        ratingCount: count,
        priceLevel: price,
        serverOpenNow: open,
        fitsBudget: fits,
      );
  QueryIntent intent({RankMode rank = RankMode.nearest, SearchConditions conditions = const SearchConditions()}) =>
      QueryIntent(label: 'مطعم', slug: 'restaurant', rank: rank, conditions: conditions);

  group('شروط البحث', () {
    const all = SearchConditions(openNow: true, minRating: 4.5, maxPrice: 5, maxDistanceMeters: 1500);

    test('من المصنّف للخادم بلا نقصان', () {
      final read = SearchConditions.fromJson({'openNow': true, 'minRating': 4.5, 'maxPrice': 5, 'maxDistance': 1500});
      expect(read.toQuery(), {'openNow': 'true', 'minRating': '4.5', 'maxPrice': '5.0', 'maxDistance': '1500.0'});
      expect(SearchConditions.fromJson({'rank': 'nearest'}).toQuery(), isEmpty);
    });

    test('تنقرأ جملة', () => expect('$all', 'فاتح الحين وسعره لحد 5 ر.س وتقييمه 4.5 وفوق وضمن 1.5 كم'));

    test('«رخيص وفاتح»: ترتيب بالسعر وشرط الفتح، والاتنين بيوصلوا', () {
      final both = ResolvedIntent(
        kind: 'place',
        category: 'restaurant',
        rank: 'open_now',
        sortBy: 'cheapest',
        conditions: const SearchConditions(openNow: true),
      ).toQueryIntent()!;
      expect(both.rank, RankMode.cheapest);
      expect(both.wantsOpenNow, isTrue);
      final plain = ResolvedIntent(kind: 'place', category: 'restaurant', rank: 'open_now').toQueryIntent()!;
      expect(plain.rank, RankMode.openNow);
    });

    test('تبقى مع النية لما تتغير منطقتها', () {
      expect(intent(conditions: all).withArea('عبدون').conditions, same(all));
    });
  });

  group('ليش هاد؟', () {
    test('«الأقرب» بس لمن هو الأقرب فعلاً', () {
      final near = place('قريب', meters: 200, open: false);
      final far = place('بعيد', meters: 900, open: true);
      expect(whyFirst(near, intent(), [near, far]), 'الأقرب لك ضمن مطعم');
      expect(whyFirst(far, intent(), [far, near]), contains('اللي أقرب منه مسكّر'));
      expect(whyFirst(far, intent(), [far, place('ثالث', meters: 300)]), 'من الأقرب لك ضمن مطعم');
    });

    test('«الأعلى تقييماً» ما بتنقال وفي أعلى منه', () {
      final trusted = place('أ', rating: 4.6, count: 320);
      expect(whyFirst(trusted, intent(rank: RankMode.bestRated), [trusted, place('ب', rating: 5, count: 2)]), contains('أضمن'));
      expect(whyFirst(trusted, intent(rank: RankMode.bestRated), [trusted]), contains('الأعلى تقييماً'));
    });

    test('بيعترف باللي ما تأكد منه', () {
      final conditions = const SearchConditions(openNow: true, maxPrice: 5, minRating: 4);
      final unknown = place('أ', meters: 100);
      final reason = whyFirst(unknown, intent(conditions: conditions), [unknown]);
      expect(reason, allOf(contains('أتأكد من دوامه'), contains('أتأكد من سعره'), contains('ما له تقييم')));
      final known = place('ب', meters: 100, open: true, fits: true, rating: 4.4, count: 50);
      expect(whyFirst(known, intent(rank: RankMode.cheapest, conditions: conditions), [known]),
          'سعره ضمن اللي قلته، فاتح الحين، تقييمه 4.4 من 50 تقييم');
    });

    test('ميزة وحدة لكل محل، وبلا ميزة إذا في تعادل', () {
      final reasons = standouts([
        place('أ', meters: 100, price: 2, rating: 4, count: 100),
        place('ب', meters: 300, price: 1, rating: 5, count: 3),
        place('ج', meters: 500, price: 2, rating: 4.7, count: 90),
      ]);
      expect(reasons, {'أ': 'الأقرب لك بينهم', 'ج': 'الأعلى تقييماً بينهم: 4.7 من 90 تقييم', 'ب': 'الأوفر بينهم'});
      expect(standouts([place('أ', meters: 100), place('ب', meters: 100)]), isEmpty);
    });
  });

  test('محل عجبه بس مسكّر ما بيتقدّم على الفاتح', () {
    RememberedPlace liked(PlaceResult p) => RememberedPlace(id: p.osmId, name: p.name, place: p, opinion: PlaceOpinion.liked);
    final open = place('فاتح', meters: 100, open: true);
    final shut = place('مسكّر', meters: 200, open: false);
    expect(rankByExperience([open, shut], [liked(shut)], intent: intent()).places.first, open);
  });
}
