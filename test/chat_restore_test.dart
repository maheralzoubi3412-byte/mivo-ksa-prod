import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:rico_app/models/chat_message.dart';
import 'package:rico_app/models/place_result.dart';
import 'package:rico_app/models/remembered_place.dart';
import 'package:rico_app/screens/chat_screen.dart';
import 'package:rico_app/screens/memory_screen.dart';
import 'package:rico_app/services/chat_transcript.dart';
import 'package:rico_app/services/place_memory_service.dart';
import 'package:rico_app/services/session_memory_service.dart';
import 'package:rico_app/services/visit_reminders.dart';
import 'package:rico_app/theme/app_theme.dart';
import 'package:rico_app/widgets/chat_composer.dart';
import 'package:rico_app/widgets/place_result_card.dart';
import 'package:rico_app/widgets/visit_check_card.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// إغلاق التطبيق ما بيضيّع المحادثة، و«رحت على…؟» بتوصل كإشعار بعد فتح
/// الطريق أو الاتصال.
void main() {
  const maher = '64b000000000000000000002';
  late List<Map<String, dynamic>> classified;
  late List<Map<String, dynamic>> submitted;
  late List<Map<String, dynamic>> intents;

  http.Response json(Object body, [int status = 200]) => http.Response.bytes(utf8.encode(jsonEncode(body)), status);

  Future<http.Response> server(http.Request request) async {
    switch (request.url.path) {
      case '/classify':
        classified.add(jsonDecode(request.body) as Map<String, dynamic>);
        return json({'offTopic': false, 'reply': null, 'mood': 'neutral', 'intents': intents});
      case '/search':
        return json({
          'places': [
            for (final (id, name) in [('g1', 'مطعم القلعة'), ('g2', 'مطعم الساحة')])
              {'id': id, 'name': name, 'lat': 31.9, 'lng': 35.9, 'distanceMeters': 100, 'source': 'google', 'openNow': true, 'categorySlug': 'restaurant'},
          ],
        });
      case '/orders/resolve':
        return json({
          'business': {'id': maher, 'name': 'مطعم الماهر'},
          'catalog': {
            'businessId': maher,
            'businessName': 'مطعم الماهر',
            'products': [
              {'id': 'p1', 'name': 'شاورما', 'price': 3, 'finalPrice': 3},
            ],
            'deals': [],
          },
          'matched': [
            {'itemType': 'product', 'itemId': 'p1', 'label': 'شاورما', 'unitPrice': 3, 'quantity': 2, 'requestedAs': 'شاورما'}
          ],
          'unmatched': [],
          'suggestions': [],
          'shopOptions': [],
        });
      case '/requests':
        submitted.add(jsonDecode(request.body) as Map<String, dynamic>);
        return json({}, 201);
    }
    return http.Response('', 404);
  }

  setUp(() {
    classified = [];
    submitted = [];
    intents = [
      {'kind': 'place', 'category': 'restaurant', 'rank': 'nearest'}
    ];
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
    GeolocatorPlatform.instance = _FakeGeolocator();
  });

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  Future<void> open(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1200, 6000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      // مفتاح جديد = تطبيق انفتح من الصفر.
      key: UniqueKey(),
      theme: AppTheme.light(),
      locale: const Locale('ar', 'SA'),
      supportedLocales: const [Locale('ar', 'SA')],
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      home: const ChatScreen(),
    ));
    await settle(tester);
  }

  Future<void> say(WidgetTester tester, String text) async {
    await tester.enterText(find.byType(TextField).last, text);
    await tester.pump();
    await tester.tap(find.descendant(of: find.byType(ChatComposer), matching: find.byIcon(Icons.send_rounded)));
    await settle(tester);
  }

  Future<void> run(Future<void> Function() body) => http.runWithClient(body, () => MockClient(server));

  Future<List<Map<String, dynamic>>> stored() async => [
        for (final m in jsonDecode((await SharedPreferences.getInstance()).getString('conversation_transcript')!) as List)
          m as Map<String, dynamic>,
      ];

  group('المحادثة بعد إغلاق التطبيق', () {
    testWidgets('بترجع مع بطاقات المحلات، و«الثاني» للحين مفهومة', (tester) async {
      await run(() async {
        await open(tester);
        await say(tester, 'أقرب مطعم');
        final cards = tester.widgetList(find.byType(PlaceResultCard)).length;
        expect(cards, greaterThan(0));

        await open(tester);
        expect(find.text('أقرب مطعم'), findsWidgets);
        expect(find.byType(PlaceResultCard), findsNWidgets(cards));
        // «مفتوح هلأ» من البحث القديم ما بترجع.
        expect(tester.widget<PlaceResultCard>(find.byType(PlaceResultCard).first).place.serverOpenNow, isNull);

        await say(tester, 'وشو رقم الثاني؟');
      });
      expect(jsonEncode(classified.last), contains('مطعم الساحة'));
    });

    testWidgets('سلّة ما تأكّدت: بترجع بنصها وزر يكمّلها، وما بتنبعت لحالها', (tester) async {
      intents = [
        {
          'kind': 'order',
          'placeName': 'مطعم الماهر',
          'orderItems': [
            {'name': 'شاورما', 'quantity': 2}
          ],
        }
      ];
      await run(() async {
        await open(tester);
        await say(tester, 'اطلب لي من مطعم الماهر ٢ شاورما');
        await open(tester);
        expect(find.textContaining('سلّتك من مطعم الماهر: 2 شاورما'), findsOneWidget);
        await tester.tap(find.text('كمّل الطلب'));
        await settle(tester);
      });
      expect(classified.last['message'], 'اطلب لي من مطعم الماهر 2 شاورما');
      expect(submitted, isEmpty);
    });

    testWidgets('«محادثة جديدة» بتفضّيها، و«رجّع القديمة» بترجعها', (tester) async {
      await run(() async {
        await open(tester);
        expect(find.text('محادثة جديدة'), findsNothing);
        await say(tester, 'أقرب مطعم');
        expect(find.text('محادثة جديدة'), findsNothing);
        await open(tester);
        await tester.tap(find.text('محادثة جديدة'));
        await settle(tester);
        expect(find.byType(PlaceResultCard), findsNothing);
        expect(await SessionMemoryService().loadTranscript(), isEmpty);
        await tester.tap(find.text('رجّع القديمة'));
        await settle(tester);
        expect(find.byType(PlaceResultCard), findsWidgets);
        expect(await SessionMemoryService().loadTranscript(), isNotEmpty);
      });
    });

    testWidgets('النظام سكّره بالخلفية قبل ما تنقرأ المحادثة: ما بتنكتب فوقها فاضية', (tester) async {
      await SessionMemoryService().saveTranscript([ChatMessage(text: 'مرحبا', sender: MessageSender.user)]);
      await run(() => open(tester));
      const states = [AppLifecycleState.inactive, AppLifecycleState.hidden, AppLifecycleState.paused];
      states.forEach(tester.binding.handleAppLifecycleStateChanged);
      await settle(tester);
      expect(await stored(), hasLength(1));
      states.reversed.skip(1).forEach(tester.binding.handleAppLifecycleStateChanged);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    });

    test('كلام مبارح بينعرض، وكلام قبل شهر بيروح، ورسالة تالفة ما بتضيّع الباقي', () async {
      ChatMessage at(String text, int days) =>
          ChatMessage(text: text, sender: MessageSender.user, timestamp: DateTime.now().subtract(Duration(days: days)));
      final service = SessionMemoryService();
      await service.saveTranscript([at('قديم', 40), at('مبارح', 2), at('الحين', 0)]);
      expect((await service.loadTranscript()).map((m) => m.text), ['مبارح', 'الحين']);
      expect(decodeTranscript(['خربان', {'role': 'user', 'text': 'سليم', 'places': 5}, {'role': 'user', 'text': 'مرحبا'}]).map((m) => m.text), ['مرحبا']);
    });

    testWidgets('كلام مبارح ما بيروح مع رسالة اليوم للمصنّف', (tester) async {
      await SessionMemoryService().saveTranscript([
        ChatMessage(text: 'كلام مبارح', sender: MessageSender.user, timestamp: DateTime.now().subtract(const Duration(days: 2))),
      ]);
      await run(() async {
        await open(tester);
        expect(find.text('كلام مبارح'), findsOneWidget);
        await say(tester, 'أقرب مطعم');
      });
      expect(jsonEncode(classified), isNot(contains('مبارح')));
    });

    test('«…وأكّد» ما بيطلع إلها زر إعادة', () {
      Map<String, dynamic> last(String asked) => encodeTranscript([
            ChatMessage(text: asked, sender: MessageSender.user),
            ChatMessage(text: 'اختر المحل', sender: MessageSender.bot, shopOptions: const [], priceComparisons: const []),
          ]).last;
      expect(last('اطلب لي شاورما وأكّد الطلب').containsKey('again'), isFalse);
    });

    testWidgets('«امسح كل ذاكرتي» بتمسح المحادثة المفتوحة كمان', (tester) async {
      await run(() async {
        await open(tester);
        await say(tester, 'عندي حساسية فستق');
        await clearEverythingRemembered();
        await settle(tester);
      });
      expect(find.textContaining('فستق'), findsNothing);
      expect(await SessionMemoryService().loadTranscript(), isEmpty);
    });
  });

  group('إشعار «رحت على…؟»', () {
    late _FakeDevice device;
    final memory = PlaceMemoryService();
    PlaceResult card(String id, String name, {String slug = 'bakery'}) =>
        PlaceResult(osmId: id, name: name, address: '', lat: 31.9, lng: 35.9, phone: '065000000', categorySlug: slug);

    setUp(() => device = _FakeDevice());
    tearDown(() {
      PlaceMemoryService.revision.removeListener(VisitReminders.sync);
      VisitReminders.backend = null;
      VisitReminders.opened.value = null;
    });

    Future<void> enable() async {
      VisitReminders.install(device);
      expect(await VisitReminders.setEnabled(true), isTrue);
    }

    test('بعد 5 دقايق من الطريق أو الاتصال، ومستشفى ما بينسأل عنه', () async {
      await enable();
      final before = DateTime.now();
      await memory.remember(card('a', 'مخبز الصفدي'), MemoryKind.directions);
      await memory.remember(card('b', 'مخبز الجسر'), MemoryKind.called);
      await memory.remember(card('h', 'المستشفى', slug: 'hospital'), MemoryKind.called);
      await VisitReminders.sync();
      expect(device.scheduled.values.map((n) => n.title), unorderedEquals(['رحت على مخبز الصفدي؟', 'رحت على مخبز الجسر؟']));
      for (final n in device.scheduled.values) {
        final wait = n.at.difference(before).inMinutes;
        expect(wait, inInclusiveRange(4, 6));
      }
    });

    test('جاوب أو نسي المكان: إشعاره بينلغى', () async {
      await enable();
      await memory.remember(card('a', 'مخبز الصفدي'), MemoryKind.directions);
      await memory.remember(card('b', 'مخبز الجسر'), MemoryKind.directions);
      await memory.answerCheck('a', (await memory.find('a'))!.events.single, VisitAnswer.liked);
      await VisitReminders.sync();
      expect(device.scheduled.values.single.payload, 'b');
      await memory.forget('b');
      await VisitReminders.sync();
      expect(device.scheduled, isEmpty);
    });

    test('رفض الإذن أو وقّفها: ولا إشعار', () async {
      VisitReminders.install(device..allow = false);
      expect(await VisitReminders.setEnabled(true), isFalse);
      await memory.remember(card('a', 'مخبز الصفدي'), MemoryKind.directions);
      await VisitReminders.sync();
      expect(device.scheduled, isEmpty);

      device.allow = true;
      await VisitReminders.setEnabled(true);
      expect(device.scheduled, hasLength(1));
      await VisitReminders.setEnabled(false);
      expect(device.scheduled, isEmpty);
    });

    test('رقم الإشعار ثابت وموجب', () {
      expect(VisitReminders.idFor('a'), VisitReminders.idFor('a'));
      for (final id in ['a', maher, 'told:مخبز الجسر']) {
        expect(VisitReminders.idFor(id), inInclusiveRange(0, 0x7fffffff));
      }
    });

    testWidgets('السؤال قبل الإذن مرة وحدة، والرفض بينحفظ', (tester) async {
      VisitReminders.install(device);
      late BuildContext context;
      await tester.pumpWidget(MaterialApp(home: Builder(builder: (c) {
        context = c;
        return const SizedBox();
      })));
      final asked = VisitReminders.askOnce(context, card('a', 'مخبز الصفدي'));
      await settle(tester);
      expect(device.asked, 0);
      await tester.tap(find.text('لا، شكراً'));
      await settle(tester);
      await asked;
      expect(device.asked, 0);
      await VisitReminders.askOnce(context, card('a', 'مخبز الصفدي'));
      await settle(tester);
      expect(find.byType(AlertDialog), findsNothing);
    });

    testWidgets('ضغط الإشعار بيفتح المحادثة على سؤال نفس المكان', (tester) async {
      await enable();
      final ago = DateTime.now().subtract(const Duration(hours: 1));
      await memory.remember(card('a', 'مخبز الصفدي'), MemoryKind.called, at: ago);
      await memory.remember(card('b', 'مخبز الجسر'), MemoryKind.called, at: ago.add(const Duration(minutes: 5)));
      await run(() async {
        await open(tester);
        expect(find.textContaining('مخبز الجسر'), findsOneWidget);
        VisitReminders.opened.value = 'a';
        await settle(tester);
      });
      expect(tester.widget<VisitCheckCard>(find.byType(VisitCheckCard)).question, contains('رحت على مخبز الصفدي'));
    });

    testWidgets('التطبيق مفتوح لما يجي الوقت: السؤال بيطلع لحاله', (tester) async {
      await memory.remember(
        card('a', 'مخبز الصفدي'),
        MemoryKind.directions,
        at: DateTime.now().subtract(PlaceMemoryService.askAfter - const Duration(seconds: 5)),
      );
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await run(() async {
        await open(tester);
        expect(find.byType(VisitCheckCard), findsNothing);
        // الساعة الحقيقية هي اللي بتحدد الموعد، والمؤقّت على ساعة الاختبار.
        await tester.runAsync(() => Future<void>.delayed(const Duration(seconds: 5)));
        await tester.pump(const Duration(seconds: 5));
        await settle(tester);
      });
      expect(find.byType(VisitCheckCard), findsOneWidget);
    });
  });
}

class _FakeDevice implements ReminderBackend {
  bool allow = true;
  int asked = 0;
  final Map<int, ({String title, String payload, DateTime at})> scheduled = {};

  @override
  Future<bool> requestPermission() async {
    asked++;
    return allow;
  }

  @override
  Future<bool> isAllowed() async => allow;

  @override
  Future<void> schedule({
    required int id,
    required String title,
    required String body,
    required DateTime at,
    required String payload,
  }) async =>
      scheduled[id] = (title: title, payload: payload, at: at);

  @override
  Future<Set<int>> scheduledIds() async => scheduled.keys.toSet();

  @override
  Future<void> cancel(int id) async => scheduled.remove(id);

  @override
  Future<void> cancelAll() async => scheduled.clear();
}

class _FakeGeolocator extends GeolocatorPlatform {
  @override
  Future<bool> isLocationServiceEnabled() async => true;

  @override
  Future<LocationPermission> checkPermission() async => LocationPermission.whileInUse;

  @override
  Future<LocationPermission> requestPermission() async => LocationPermission.whileInUse;

  @override
  Future<Position> getCurrentPosition({LocationSettings? locationSettings}) async => Position(
        latitude: 31.95,
        longitude: 35.91,
        timestamp: DateTime(2026),
        accuracy: 5,
        altitude: 0,
        altitudeAccuracy: 0,
        heading: 0,
        headingAccuracy: 0,
        speed: 0,
        speedAccuracy: 0,
      );

  @override
  double distanceBetween(double startLatitude, double startLongitude, double endLatitude, double endLongitude) => 0;
}
