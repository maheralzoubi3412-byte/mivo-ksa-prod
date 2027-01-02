import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/customer_order.dart';
import '../models/place_result.dart';
import '../models/remembered_place.dart';
import 'arabic_normalizer.dart';
import 'intent_service.dart';
import 'place_preference.dart';

/// ذاكرة الأماكن: وين راح العميل ومن وين طلب، عشان «شو اسم المخبز اللي رحت
/// عليه؟» يكون لها جواب.
///
/// محفوظة على الجهاز وحده مثل المفضّلة — سجل تنقّلات إنسان ما يستاهل ينتقل
/// لخادم بلا سبب. الطلبات وحدها أصلها الخادم ([syncOrders])، فترجع لصاحبها
/// بعد تغيير الجهاز، وتنمسح من هون مع الخروج من الحساب ([forgetOrders]).
class PlaceMemoryService {
  static const _storageKey = 'place_memory';

  /// متى انطلب نسيان مكان (أو `*` للكل). الطلبات أصلها عند الخادم، فبلا هذا
  /// ترجع بأول مزامنة بعد ما قلنا للعميل «مسحتها».
  static const _forgottenKey = 'place_memory_forgotten';
  static const _maxPlaces = 150;
  static const _maxEventsPerPlace = 20;

  /// ضغطتان على «الاتجاهات» لنفس المشوار مرة وحدة، مش زيارتين.
  static const _sameTrip = Duration(hours: 1);

  /// «كيف كان؟» قريب من المشوار، وقبل ما ينساه. نصوص [VisitReminders]
  /// و«ذاكرتي» بتذكر المدة، فبتتغيّر معها.
  static const askAfter = Duration(minutes: 5);
  static const _askBefore = Duration(days: 3);

  /// حكى رأيه بالمكان قريب: ما نرجع نسأله بكل زيارة.
  static const _opinionFresh = Duration(days: 30);

  /// الفرق المقبول بين ساعة الجهاز لحظة الإرسال وساعة الخادم لنفس الطلب.
  static const _sameOrder = Duration(minutes: 15);

  /// يتغيّر مع كل كتابة، فتتحدّث البطاقات المعروضة بلا إعادة بحث.
  static final ValueNotifier<int> revision = ValueNotifier(0);

  /// الكتابات وراء بعضها: قراءة ثم كتابة من مكانين معاً (مزامنة الطلبات
  /// وضغطة اتجاهات) كانت تضيّع وحدة منهما.
  static Future<void>? _lastWrite;

  /// كل الأماكن، الأحدث تعاملاً أولاً.
  Future<List<RememberedPlace>> getAll() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_storageKey);
    if (raw == null) return [];
    try {
      return [
        for (final entry in jsonDecode(raw) as List)
          if (RememberedPlace.tryParse(entry) case final place?) place,
      ];
    } catch (_) {
      return [];
    }
  }

  Future<RememberedPlace?> find(String id) async {
    for (final place in await getAll()) {
      if (place.id == id) return place;
    }
    return null;
  }

  /// يحفظ تعاملاً مع مكان ظهر بالنتائج.
  Future<void> remember(PlaceResult place, MemoryKind kind, {DateTime? at}) => _update((all) => _add(
        all,
        id: place.osmId,
        name: place.name,
        place: place,
        categorySlug: place.categorySlug,
        event: MemoryEvent(kind: kind, at: at ?? DateTime.now()),
      ));

  /// طلب انرسل للمحل للتو. [syncOrders] يستبدله بنسخة الخادم لما توصل.
  Future<void> rememberOrder({
    required String businessId,
    required String businessName,
    required List<RememberedItem> items,
    PlaceResult? place,
  }) =>
      _update((all) => _add(
            all,
            id: businessId,
            name: businessName,
            place: place,
            categorySlug: place?.categorySlug,
            event: MemoryEvent(kind: MemoryKind.ordered, at: DateTime.now(), items: items),
          ));

  /// «رحت على مخبز الصفدي» — زيارة حكاها العميل. مكان ما نعرفه يُحفظ باسمه،
  /// ومعرّفه من اسمه عشان المرة الجاية تنضم لنفس المكان.
  Future<String> rememberVisit(String name, {String? knownId, String? categorySlug, DateTime? at}) async {
    final id = knownId ?? 'told:${normalizeArabic(name)}';
    final when = at ?? DateTime.now();
    await _update((all) {
      _add(
        all,
        id: id,
        name: name,
        categorySlug: categorySlug,
        event: MemoryEvent(kind: MemoryKind.visited, at: when),
      );
      // فتح الطريق بنفس اليوم هو نفس المشوار، وهسا تأكد إنه وصل.
      final index = all.indexWhere((p) => p.id == id);
      bool sameDay(DateTime t) => t.year == when.year && t.month == when.month && t.day == when.day;
      all[index] = all[index].copyWith(
        events: all[index].events.where((e) => e.kind != MemoryKind.directions || !sameDay(e.at)).toList(),
      );
    });
    return id;
  }

  /// آخر مرة تستاهل نسأل عنها «كيف كان؟»، أو null. [prefer] مكان ضغط العميل
  /// على إشعاره: سؤاله أول.
  Future<({RememberedPlace place, MemoryEvent event})?> pendingCheck({DateTime? now, String? prefer}) async {
    final reference = now ?? DateTime.now();
    final ready = (await _checks(reference)).where((c) => !c.due.isAfter(reference)).toList();
    final check = ready.where((c) => c.place.id == prefer).firstOrNull ?? ready.firstOrNull;
    return check == null ? null : (place: check.place, event: check.event);
  }

  /// الأسئلة اللي لسا ما إجا وقتها، الأقرب أول — منها الإشعارات المجدولة.
  Future<List<({RememberedPlace place, MemoryEvent event, DateTime due})>> upcomingChecks({DateTime? now}) async {
    final reference = now ?? DateTime.now();
    return (await _checks(reference)).where((c) => c.due.isAfter(reference)).toList()
      ..sort((a, b) => a.due.compareTo(b.due));
  }

  Future<List<({RememberedPlace place, MemoryEvent event, DateTime due})>> _checks(DateTime reference) async => [
        for (final place in await getAll())
          if (_check(place, reference) case final check?) check,
      ];

  static ({RememberedPlace place, MemoryEvent event, DateTime due})? _check(RememberedPlace place, DateTime reference) {
    if (!reviewableCategories.contains(place.categorySlug)) return null;
    final since = place.opinionAt;
    if (since != null && reference.difference(since) < _opinionFresh) return null;
    // آخر مرة بس: السؤال عن مشوار قبلها كلام قديم.
    final event = place.events.firstOrNull;
    if (event == null || event.asked || reference.difference(event.at) > _askBefore) return null;
    // الطلب بينسأل عنه لما يكتمل، والمحل هو اللي بيحدد متى.
    if (event.kind == MemoryKind.ordered) return event.completed ? (place: place, event: event, due: event.at) : null;
    return (place: place, event: event, due: event.at.add(askAfter));
  }

  Future<void> answerCheck(String placeId, MemoryEvent event, VisitAnswer answer) => _update((all) {
        final index = all.indexWhere((p) => p.id == placeId);
        if (index == -1) return;
        final opinion = switch (answer) {
          VisitAnswer.liked => PlaceOpinion.liked,
          VisitAnswer.disliked => PlaceOpinion.disliked,
          _ => null,
        };
        bool same(MemoryEvent e) =>
            e.kind == event.kind && (event.orderId != null ? e.orderId == event.orderId : e.at.isAtSameMomentAs(event.at));
        // اتصل وبعدها فتح الطريق: مشوار واحد وسؤال واحد، فالجواب بيسكّر الاثنين.
        bool sameOuting(MemoryEvent e) =>
            (e.kind == MemoryKind.called || e.kind == MemoryKind.directions) && !e.at.isAfter(event.at);
        const unsure = {MemoryKind.called, MemoryKind.directions};
        all[index] = all[index].copyWith(
          events: [
            for (final e in all[index].events)
              if (!same(e))
                sameOuting(e) ? e.copyWith(asked: true) : e
              // «ما رحت» بتلغي المشوار، بس الاتصال صار فعلاً.
              else if (answer != VisitAnswer.didNotGo || e.kind == MemoryKind.called)
                // حكى رأيه، يعني وصل: «فتحت الطريق» صارت «رحت».
                e.copyWith(
                  asked: true,
                  kind: opinion != null && unsure.contains(e.kind) ? MemoryKind.visited : null,
                ),
          ],
          opinion: opinion,
          opinionAt: opinion == null ? null : DateTime.now(),
        );
      });

  /// يطابق الذاكرة مع سجل الطلبات عند الخادم: يضيف الناقص، ويشيل الملغي —
  /// طلب ما تم ما يُقال عنه «طلبت من عندهم».
  Future<void> syncOrders(List<CustomerOrder> orders) async {
    final mine = orders.where((o) => o.businessId != null).toList();
    if (mine.isEmpty) return;
    await _update((all) async {
      final forgotten = await _forgotten();
      bool isForgotten(CustomerOrder o) =>
          [forgotten['*'], forgotten[o.businessId]].any((at) => at != null && o.createdAt.isBefore(at));

      for (final order in mine.where((o) => !isForgotten(o))) {
        final id = order.businessId!;
        final index = all.indexWhere((p) => p.id == id);
        var asked = false;
        if (index != -1) {
          asked = all[index].events.any((e) => e.orderId == order.id && e.asked);
          all[index] = all[index].copyWith(
            events: all[index].events.where((e) {
              if (e.kind != MemoryKind.ordered) return true;
              if (e.orderId != null) return e.orderId != order.id;
              return e.at.difference(order.createdAt).abs() > _sameOrder;
            }).toList(),
          );
        }
        if (order.status == OrderStatus.cancelled) continue;
        _add(
          all,
          id: id,
          name: order.businessName,
          event: MemoryEvent(
            kind: MemoryKind.ordered,
            at: order.createdAt,
            orderId: order.id,
            asked: asked,
            completed: order.status == OrderStatus.completed,
            items: [
              for (final l in order.lines)
                if (l.label.trim().isNotEmpty) RememberedItem(l.label, l.quantity),
            ],
          ),
        );
        // قيّم طلبه من «طلباتي»: رأيه معروف، وما نسأله مرتين.
        final opinion = switch (order.ratingStars) {
          null || 3 => null,
          >= 4 => PlaceOpinion.liked,
          _ => PlaceOpinion.disliked,
        };
        final at = all.indexWhere((p) => p.id == id);
        final since = all[at].opinionAt;
        if (opinion != null && (since == null || since.isBefore(order.createdAt))) {
          all[at] = all[at].copyWith(opinion: opinion, opinionAt: order.createdAt);
        }
      }
    });
  }

  Future<void> forget(String id) => _update((all) async {
        await _markForgotten(id);
        all.removeWhere((p) => p.id == id);
      });

  /// يتراجع عن آخر زيارة محفوظة لمكان، وما يمسّ باقي سجلّه.
  Future<void> forgetLastVisit(String id) => _update((all) {
        final index = all.indexWhere((p) => p.id == id);
        if (index == -1) return;
        final events = [...all[index].events];
        final at = events.indexWhere((e) => e.kind == MemoryKind.visited);
        if (at != -1) events.removeAt(at);
        all[index] = all[index].copyWith(events: events);
      });

  /// الطلبات تخص الحساب لا الجهاز: اللي بيدخل بعده ما لازم يشوفها.
  Future<void> forgetOrders() => _update((all) {
        for (var i = 0; i < all.length; i++) {
          all[i] = all[i].copyWith(events: all[i].events.where((e) => e.kind != MemoryKind.ordered).toList());
        }
      });

  Future<void> clear() => _update((all) async {
        await _markForgotten('*');
        all.clear();
      });

  Future<Map<String, DateTime>> _forgotten() async {
    final prefs = await SharedPreferences.getInstance();
    try {
      final raw = jsonDecode(prefs.getString(_forgottenKey) ?? '{}') as Map<String, dynamic>;
      return raw.map((id, at) => MapEntry(id, DateTime.parse(at as String)));
    } catch (_) {
      return {};
    }
  }

  Future<void> _markForgotten(String id) async {
    // مسح الكل يغطي كل اللي قبله، فما في داعي نحتفظ بأسماء اللي نسيناه.
    final marks = id == '*' ? <String, DateTime>{} : await _forgotten();
    marks[id] = DateTime.now();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_forgottenKey, jsonEncode(marks.map((k, v) => MapEntry(k, v.toIso8601String()))));
  }

  static void _add(
    List<RememberedPlace> all, {
    required String id,
    required String name,
    required MemoryEvent event,
    PlaceResult? place,
    String? categorySlug,
  }) {
    final index = all.indexWhere((p) => p.id == id);
    final known = index == -1 ? null : all.removeAt(index);
    final events = [
      event,
      for (final e in known?.events ?? const <MemoryEvent>[])
        if (e.kind == MemoryKind.ordered || e.kind != event.kind || e.at.difference(event.at).abs() > _sameTrip) e,
    ]..sort((a, b) => b.at.compareTo(a.at));
    all.add(RememberedPlace(
      id: id,
      name: name,
      // الطلب يوصل من الخادم بلا فئة، والاسم غالباً يقولها («مخبز الصفدي»).
      categorySlug: categorySlug ?? known?.categorySlug ?? IntentService.placeCategoryIn(name)?.slug,
      place: place ?? known?.place,
      events: events.take(_maxEventsPerPlace).toList(),
      opinion: known?.opinion,
      opinionAt: known?.opinionAt,
    ));
  }

  Future<void> _update(FutureOr<void> Function(List<RememberedPlace> all) change) {
    final previous = _lastWrite;
    final turn = Completer<void>();
    _lastWrite = turn.future;
    return _write(change, after: previous).whenComplete(() {
      // الطابور فضي: ما نترك وراءنا مستقبلاً منتهياً يتعلّق فيه اللي بعده.
      if (identical(_lastWrite, turn.future)) _lastWrite = null;
      turn.complete();
    });
  }

  Future<void> _write(FutureOr<void> Function(List<RememberedPlace> all) change, {Future<void>? after}) async {
    if (after != null) await after;
    final all = await getAll();
    await change(all);
    final kept = all.where((p) => p.events.isNotEmpty).toList()
      ..sort((a, b) => b.events.first.at.compareTo(a.events.first.at));
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_storageKey, jsonEncode([for (final p in kept.take(_maxPlaces)) p.toJson()]));
    revision.value++;
  }
}
