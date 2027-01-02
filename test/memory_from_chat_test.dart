import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:rico_app/models/customer.dart';
import 'package:rico_app/models/place_result.dart';
import 'package:rico_app/models/remembered_place.dart';
import 'package:rico_app/screens/chat_screen.dart';
import 'package:rico_app/services/auth_service.dart';
import 'package:rico_app/services/auth_store.dart';
import 'package:rico_app/services/place_memory_service.dart';
import 'package:rico_app/theme/app_theme.dart';
import 'package:rico_app/widgets/chat_composer.dart';
import 'package:rico_app/widgets/place_result_card.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// الذاكرة من شاشة المحادثة نفسها: السؤال يتجاوب من الجهاز بلا مصنّف، والطلب
/// اللي تأكّد ينحفظ لحاله.
void main() {
  const maher = '64b000000000000000000002';
  final memory = PlaceMemoryService();
  late List<String> classified;
  late List<Map<String, dynamic>> serverOrders;
  List<Map<String, dynamic>>? intents;
  late List<Map<String, dynamic>> searchResults;

  http.Response json(Object body, [int status = 200]) => http.Response.bytes(utf8.encode(jsonEncode(body)), status);

  Future<http.Response> server(http.Request request) async {
    switch (request.url.path) {
      case '/classify':
        classified.add((jsonDecode(request.body) as Map<String, dynamic>)['message'] as String);
        return json({
          'offTopic': false,
          'reply': null,
          'mood': 'neutral',
          'intents': intents ?? [
            {
              'kind': 'order',
              'placeName': 'مطعم الماهر',
              'orderItems': [
                {'name': 'شاورما', 'quantity': 2}
              ],
            }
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
      case '/search':
        return json({'places': searchResults});
      case '/requests/mine':
        return json({'orders': serverOrders});
      case '/requests':
        return http.Response('{}', 201);
    }
    return http.Response('', 404);
  }

  Future<void> signIn() => AuthStore.instance.adopt(const AuthSession(
        token: 'token',
        customer: Customer(id: 'c1', name: 'ماهر', email: 'm@example.com', phone: '0790000000'),
      ));

  setUp(() async {
    classified = [];
    serverOrders = [];
    intents = null;
    searchResults = [];
    SharedPreferences.setMockInitialValues({});
    // بلا بديل بالذاكرة، الدخول من جوّا الاختبار ينتظر مخزن مفاتيح مش موجود.
    FlutterSecureStorage.setMockInitialValues({});
    GeolocatorPlatform.instance = _FakeGeolocator();
    await http.runWithClient(AuthStore.instance.signOut, () => MockClient(server));
  });

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  Future<void> pumpChat(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1200, 6000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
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
    await tester.pump();
  }

  Future<void> say(WidgetTester tester, String text) async {
    await tester.enterText(find.byType(TextField), text);
    await tester.pump();
    await tester.tap(find.descendant(of: find.byType(ChatComposer), matching: find.byIcon(Icons.send_rounded)));
    await settle(tester);
  }

  Future<void> run(Future<void> Function() body) => http.runWithClient(body, () => MockClient(server));

  final safadi = PlaceResult(
    osmId: 'g1',
    name: 'مخبز الصفدي',
    address: 'جبل الحسين',
    lat: 31.9,
    lng: 35.9,
    categorySlug: 'bakery',
  );

  testWidgets('سؤال عن مخبز سابق: الاسم والبطاقة، بلا نداء للمصنّف', (tester) async {
    await memory.remember(safadi, MemoryKind.directions, at: DateTime.now().subtract(const Duration(days: 1)));
    await run(() async {
      await pumpChat(tester);
      await say(tester, 'وش اسم المخبز اللي رحت عليه؟');
    });
    expect(classified, isEmpty);
    expect(find.textContaining('فتحت الطريق على مخبز الصفدي أمس'), findsOneWidget);
    expect(find.byType(PlaceResultCard), findsOneWidget);
    expect(find.text('فتحت طريقه أمس'), findsOneWidget); // وسم البطاقة
  });

  testWidgets('طلب تأكّد ينحفظ، و«وش طلبت آخر مرة» تعرفه، وإعادته بضغطة', (tester) async {
    await signIn();
    await run(() async {
      await pumpChat(tester);
      await say(tester, 'اطلب لي من مطعم الماهر ٢ شاورما');
      await say(tester, 'أكّد الطلب');
      await say(tester, 'وش طلبت آخر مرة؟');
      expect(find.textContaining('طلبت من مطعم الماهر اليوم'), findsOneWidget);
      expect(find.textContaining('وكان طلبك: 2 شاورما'), findsOneWidget);
      expect(classified, hasLength(1));

      await tester.tap(find.text('اطلب نفسه مرة ثانية'));
      await settle(tester);
    });
    expect(classified.last, 'اطلب لي من مطعم الماهر 2 شاورما');
  });

  testWidgets('جهاز جديد: الطلبات ترجع من الحساب، وتختفي بعد الخروج', (tester) async {
    await signIn();
    serverOrders = [
      {
        'id': 'o1',
        'businessId': maher,
        'businessName': 'مطعم الماهر',
        'items': [
          {'itemType': 'product', 'label': 'شاورما', 'quantity': 2}
        ],
        'total': 6,
        'stage': 'completed',
        'createdAt': DateTime.now().subtract(const Duration(days: 2)).toUtc().toIso8601String(),
      }
    ];
    await run(() async {
      await pumpChat(tester);
      await say(tester, 'من وين طلبت آخر مرة؟');
      expect(find.textContaining('طلبت من مطعم الماهر قبل يومين'), findsOneWidget);
      await AuthStore.instance.signOut();
    });
    expect(await memory.getAll(), isEmpty);
  });

  testWidgets('«رحت على مخبز…» تنحفظ، و«لا، انساه» تتراجع', (tester) async {
    await run(() async {
      await pumpChat(tester);
      await say(tester, 'رحت على مخبز الجسر');
      expect(find.textContaining('أتذكر إنك رحت على مخبز الجسر'), findsOneWidget);
      expect((await memory.getAll()).single.name, 'مخبز الجسر');
      await tester.tap(find.text('لا، انساه'));
      await settle(tester);
    });
    expect(classified, isEmpty);
    expect(await memory.getAll(), isEmpty);
  });

  testWidgets('«امسح ذاكرتك» ما تمسح إلا بعد التأكيد', (tester) async {
    await memory.remember(safadi, MemoryKind.called);
    await run(() async {
      await pumpChat(tester);
      await say(tester, 'امسح ذاكرتك');
      expect(await memory.getAll(), hasLength(1));
      await tester.tap(find.text('إيه، امسحها'));
      await settle(tester);
    });
    expect(await memory.getAll(), isEmpty);
  });

  testWidgets('ما فيه مخبز بالذاكرة: يقولها ويعرض يدوّر', (tester) async {
    await memory.remember(
      PlaceResult(osmId: 'g2', name: 'كافيه بلو', address: '', lat: 31.9, lng: 35.9, categorySlug: 'cafe'),
      MemoryKind.directions,
    );
    await run(() async {
      await pumpChat(tester);
      await say(tester, 'وش المخبز اللي رحت عليه؟');
    });
    expect(find.textContaining('ما عندي مخبز بذاكرتي'), findsOneWidget);
    expect(find.text('دوّر لي على أقرب مخبز'), findsOneWidget);
  });

  testWidgets('«كيف كان؟» فوق حقل الكتابة: ضغطة تحفظ الرأي وتخفي السؤال', (tester) async {
    await memory.remember(safadi, MemoryKind.directions, at: DateTime.now().subtract(const Duration(hours: 3)));
    await run(() async {
      await pumpChat(tester);
      await settle(tester);
      expect(find.textContaining('رحت على مخبز الصفدي'), findsOneWidget);
      await tester.tap(find.text('عجبني'));
      await settle(tester);
    });
    expect(find.textContaining('رحت على مخبز الصفدي'), findsNothing);
    expect((await memory.find('g1'))!.opinion, PlaceOpinion.liked);
  });

  testWidgets('جواب مكتوب يُحسب، وما يروح للمصنّف', (tester) async {
    await memory.remember(safadi, MemoryKind.directions, at: DateTime.now().subtract(const Duration(hours: 3)));
    await run(() async {
      await pumpChat(tester);
      await settle(tester);
      await say(tester, 'ما عجبني');
    });
    expect(classified, isEmpty);
    expect((await memory.find('g1'))!.opinion, PlaceOpinion.disliked);
  });

  testWidgets('«أقرب مخبز»: اللي عجبه أول مع السبب، والأقرب تحته', (tester) async {
    intents = [
      {'kind': 'place', 'category': 'bakery', 'rank': 'nearest'}
    ];
    searchResults = [
      {'id': 'near', 'name': 'مخبز القريب', 'lat': 31.9, 'lng': 35.9, 'distanceMeters': 100, 'source': 'google', 'categorySlug': 'bakery'},
      {'id': 'g1', 'name': 'مخبز الصفدي', 'lat': 31.9, 'lng': 35.9, 'distanceMeters': 700, 'source': 'google', 'categorySlug': 'bakery'},
    ];
    await memory.remember(safadi, MemoryKind.visited, at: DateTime.now().subtract(const Duration(days: 5)));
    final event = (await memory.find('g1'))!.events.single;
    await memory.answerCheck('g1', event, VisitAnswer.liked);
    await run(() async {
      await pumpChat(tester);
      await say(tester, 'أقرب مخبز');
    });
    expect(find.textContaining('حطيت لك مخبز الصفدي أول لأنك رحت عليه وعجبك'), findsOneWidget);
    final cards = tester.widgetList<PlaceResultCard>(find.byType(PlaceResultCard)).toList();
    expect(cards.map((c) => c.place.osmId), ['g1', 'near']);
    expect(find.text('عجبك · رحت عليه قبل 5 أيام'), findsOneWidget);
  });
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
