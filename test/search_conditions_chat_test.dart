import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:rico_app/screens/chat_screen.dart';
import 'package:rico_app/services/auth_store.dart';
import 'package:rico_app/theme/app_theme.dart';
import 'package:rico_app/widgets/chat_composer.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// شروط البحث من شاشة المحادثة نفسها: بتوصل للخادم، والرد بيحكي شو صار فيها.
void main() {
  const maher = '64b000000000000000000002';
  late List<String> classified;
  late List<dynamic> histories;
  late List<Uri> searches;
  late List<Map<String, dynamic>> serverOrders;
  List<Map<String, dynamic>>? intents;
  late List<Map<String, dynamic>> searchResults;

  http.Response json(Object body, [int status = 200]) => http.Response.bytes(utf8.encode(jsonEncode(body)), status);

  Future<http.Response> server(http.Request request) async {
    switch (request.url.path) {
      case '/classify':
        histories.add((jsonDecode(request.body) as Map<String, dynamic>)['history']);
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
        searches.add(request.url);
        return json({'places': searchResults});
      case '/requests/mine':
        return json({'orders': serverOrders});
      case '/requests':
        return http.Response('{}', 201);
    }
    return http.Response('', 404);
  }

  setUp(() async {
    classified = [];
    histories = [];
    searches = [];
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

  Map<String, dynamic> found(String name, double meters, {bool? open}) => {
        'id': name,
        'name': name,
        'lat': 31.9,
        'lng': 35.9,
        'distanceMeters': meters,
        'openNow': open,
        'source': 'google',
      };
  const asked = {
    'kind': 'place',
    'category': 'restaurant',
    'rank': 'open_now',
    'sortBy': 'cheapest',
    'openNow': true,
    'maxPrice': 5,
    'keyword': 'مندي',
  };

  testWidgets('كل الشروط بتوصل للخادم، وكل بطاقة بتحكي ليش', (tester) async {
    intents = [asked];
    searchResults = [found('مطعم أ', 400, open: true), found('مطعم ب', 900, open: true)];
    await run(() async {
      await pumpChat(tester);
      await say(tester, 'مطعم مندي رخيص وفاتح تحت ٥ دنانير');
    });
    final query = searches.single.queryParameters;
    expect(query, containsPair('rank', 'cheapest'));
    expect(query, containsPair('openNow', 'true'));
    expect(query, containsPair('maxPrice', '5.0'));
    expect(query, containsPair('keyword', 'مندي'));
    expect(find.textContaining('ما قدرت أتأكد من سعره'), findsOneWidget);
    expect(find.textContaining('وسّعت البحث'), findsNothing);
  });

  testWidgets('اللي لقاه بعيد: بيحكي إنه وسّع البحث وعلى كم', (tester) async {
    intents = [{'kind': 'place', 'category': 'restaurant', 'rank': 'nearest'}];
    searchResults = [found('مطعم أ', 6200)];
    await run(() async {
      await pumpChat(tester);
      await say(tester, 'اقرب مطعم');
    });
    expect(find.textContaining('أقرب شي على 6.2 كم'), findsOneWidget);
  });

  testWidgets('ما لقى شي: بيسمّي الشروط', (tester) async {
    intents = [asked];
    await run(() async {
      await pumpChat(tester);
      await say(tester, 'مطعم مندي رخيص وفاتح تحت ٥ دنانير');
    });
    expect(find.textContaining('فاتح الحين وسعره لحد 5 ر.س'), findsOneWidget);
  });

  testWidgets('«مو كذا قصدي» بتوصل للمصنّف ومعها الرسالة الأولى', (tester) async {
    intents = [{'kind': 'place', 'category': 'restaurant', 'rank': 'nearest'}];
    searchResults = [found('مطعم أ', 400), found('مطعم ب', 900)];
    await run(() async {
      await pumpChat(tester);
      await say(tester, 'اقرب مطعم');
      await tester.tap(find.text('مو كذا قصدي'));
      await settle(tester);
    });
    expect(classified, ['اقرب مطعم', 'مو كذا قصدي']);
    expect((histories.last as List).where((h) => h['role'] == 'user').last['content'], 'اقرب مطعم');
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
