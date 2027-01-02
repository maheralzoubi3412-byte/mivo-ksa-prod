import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:rico_app/models/customer.dart';
import 'package:rico_app/models/personal_memory.dart';
import 'package:rico_app/models/place_result.dart';
import 'package:rico_app/models/remembered_place.dart';
import 'package:rico_app/screens/chat_screen.dart';
import 'package:rico_app/screens/memory_screen.dart';
import 'package:rico_app/services/auth_service.dart';
import 'package:rico_app/services/auth_store.dart';
import 'package:rico_app/services/personal_memory_service.dart';
import 'package:rico_app/services/personal_requests.dart';
import 'package:rico_app/services/place_memory_service.dart';
import 'package:rico_app/services/session_memory_service.dart';
import 'package:rico_app/theme/app_theme.dart';
import 'package:rico_app/widgets/chat_composer.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// «ما باكل…»، «المعتاد»، الملاحظات، البيت والشغل، أصحاب المهن، و«ذاكرتي» —
/// من شاشة المحادثة نفسها.
void main() {
  const maher = '64b000000000000000000002';
  final memory = PersonalMemoryService();
  final places = PlaceMemoryService();
  late List<Map<String, dynamic>> classified;
  late List<Map<String, dynamic>> submitted;
  late List<Map<String, dynamic>> proRequests;
  late List<Map<String, dynamic>> searches;
  late List<Map<String, dynamic>> serverOrders;
  late List<Map<String, dynamic>> intents;
  late List<Map<String, dynamic>> searchResults;
  late List<Map<String, dynamic>> professionals;

  /// خادم قديم ما بيعرف حقل الملاحظة، فما بيرجّعها.
  late bool serverKnowsNote;

  http.Response json(Object body, [int status = 200]) => http.Response.bytes(utf8.encode(jsonEncode(body)), status);

  Future<http.Response> server(http.Request request) async {
    Map<String, dynamic> body() => jsonDecode(request.body) as Map<String, dynamic>;
    switch (request.url.path) {
      case '/classify':
        classified.add(body());
        return json({'offTopic': false, 'reply': null, 'mood': 'neutral', 'intents': intents});
      case '/orders/resolve':
        return json({
          'business': {'id': maher, 'name': 'مطعم الماهر'},
          'catalog': {
            'businessId': maher,
            'businessName': 'مطعم الماهر',
            'products': [
              {'id': 'p1', 'name': 'كنافة بالفستق', 'price': 3, 'finalPrice': 3},
            ],
            'deals': [],
          },
          'matched': [
            {'itemType': 'product', 'itemId': 'p1', 'label': 'كنافة بالفستق', 'unitPrice': 3, 'quantity': 2, 'requestedAs': 'كنافة'}
          ],
          'unmatched': [],
          'suggestions': [],
          'shopOptions': [],
        });
      case '/search':
        searches.add(request.method == 'GET' ? {...request.url.queryParameters} : body());
        return json({'places': searchResults});
      case '/requests/mine':
        return json({'orders': serverOrders});
      case '/requests':
        submitted.add(body());
        return json({if (serverKnowsNote) 'customerNote': submitted.last['note']}, 201);
      case '/professionals':
        return json({'professionals': professionals});
      case '/professionals/requests':
        proRequests.add(body());
        return json({}, 201);
    }
    return http.Response('', 404);
  }

  Map<String, dynamic> order(String id, int daysAgo) => {
        'id': id,
        'businessId': maher,
        'businessName': 'مطعم الماهر',
        'items': [
          {'itemType': 'product', 'label': 'كنافة بالفستق', 'quantity': 2}
        ],
        'total': 6,
        'stage': 'completed',
        'createdAt': DateTime.now().subtract(Duration(days: daysAgo)).toUtc().toIso8601String(),
      };

  setUp(() async {
    classified = [];
    submitted = [];
    proRequests = [];
    searches = [];
    serverOrders = [];
    searchResults = [
      {'id': 'g1', 'name': 'مطعم القلعة', 'lat': 31.9, 'lng': 35.9, 'distanceMeters': 100, 'source': 'google', 'categorySlug': 'restaurant'},
    ];
    intents = [
      {'kind': 'place', 'category': 'restaurant', 'rank': 'nearest'}
    ];
    professionals = [
      {'id': 'pro1', 'name': 'أبو أحمد', 'profession': 'plumber', 'professionLabel': 'سبّاك', 'distanceMeters': 900, 'serviceRadiusMeters': 9000},
    ];
    serverKnowsNote = true;
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
    GeolocatorPlatform.instance = _FakeGeolocator();
    await http.runWithClient(AuthStore.instance.signOut, () => MockClient(server));
  });

  Future<void> signIn() => AuthStore.instance.adopt(const AuthSession(
        token: 'token',
        customer: Customer(id: 'c1', name: 'ماهر', email: 'm@example.com', phone: '0790000000'),
      ));

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  Future<void> pump(WidgetTester tester, Widget home) async {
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
      home: home,
    ));
    await tester.pump();
  }

  Future<void> say(WidgetTester tester, String text) async {
    await tester.enterText(find.byType(TextField).last, text);
    await tester.pump();
    await tester.tap(find.descendant(of: find.byType(ChatComposer), matching: find.byIcon(Icons.send_rounded)));
    await settle(tester);
  }

  Future<void> tap(WidgetTester tester, String text) async {
    await tester.tap(find.text(text).last);
    await settle(tester);
  }

  Future<void> chat(WidgetTester tester, Future<void> Function() body) => http.runWithClient(() async {
        await pump(tester, const ChatScreen());
        await settle(tester);
        await body();
      }, () => MockClient(server));

  group('وش ما بياكل', () {
    testWidgets('بتنحفظ على الجهاز، وما بتوصل المصنّف لا رسالة ولا تاريخ، والتذكير تحت النتائج', (tester) async {
      await chat(tester, () async {
        await say(tester, 'عندي حساسية فستق');
        expect(find.textContaining('أتذكر إن عندك حساسية فستق'), findsOneWidget);
        expect(classified, isEmpty);
        await say(tester, 'أقرب مطعم');
        await say(tester, 'أقرب مطعم مشاوي');
      });
      expect(classified, hasLength(2));
      expect(jsonEncode(classified), isNot(contains('فستق')));
      expect(jsonEncode(classified), isNot(contains('حساسية')));
      expect(find.textContaining('اسأل المحل عن المكونات'), findsWidgets);
    });

    testWidgets('«نباتي»: يعرض يدوّر على مطعم نباتي، وما بيضيفها لحاله', (tester) async {
      await memory.addDiet(const [DietFact(DietKind.diet, 'نباتي')]);
      await chat(tester, () async {
        await say(tester, 'أقرب مطعم');
        expect(jsonEncode(classified), isNot(contains('نباتي')));
        await tap(tester, 'دوّر لي على مطعم نباتي');
      });
      expect(classified.last['message'], 'أقرب مطعم نباتي');
    });

    testWidgets('«وأكّد» ما بتبعت صنف فيه حساسيته لحالها', (tester) async {
      await signIn();
      await memory.addDiet(const [DietFact(DietKind.allergy, 'فستق')]);
      serverOrders = [order('o1', 9), order('o2', 3)];
      await chat(tester, () async {
        await say(tester, 'اطلب لي المعتاد وأكّد الطلب');
      });
      expect(submitted, isEmpty);
      expect(find.textContaining('ما أكّدت الطلب للحين'), findsOneWidget);
    });
  });

  group('المعتاد', () {
    testWidgets('سلّة جاهزة من الطلب المتكرر، بلا مصنّف، وتأكيد واحد بيبعتها', (tester) async {
      await signIn();
      serverOrders = [order('o1', 9), order('o2', 3)];
      await chat(tester, () async {
        await say(tester, 'اطلب لي المعتاد');
        expect(find.textContaining('طلبك المعتاد من مطعم الماهر، طلبته مرتين'), findsOneWidget);
        expect(submitted, isEmpty);
        await say(tester, 'أكّد الطلب');
      });
      expect(classified, isEmpty);
      expect(submitted.single['note'], isNull);
      expect((submitted.single['items'] as List).single['quantity'], 2);
    });

    testWidgets('مرة وحدة مو عادة، وبلا طلبات يقولها', (tester) async {
      await signIn();
      await chat(tester, () async {
        await say(tester, 'اطلب لي المعتاد');
        expect(find.textContaining('للحين ما عندي طلب سابق'), findsOneWidget);
        serverOrders = [order('o1', 3)];
        await say(tester, 'اطلب لي المعتاد');
        expect(find.textContaining('فهذا آخر طلب لك من مطعم الماهر'), findsOneWidget);
      });
    });
  });

  group('ملاحظة الأكل مع الطلب', () {
    for (final knows in [true, false]) {
      testWidgets(knows ? 'بموافقته بتوصل المحل' : 'خادم قديم: بنقوله إنها ما وصلت', (tester) async {
        serverKnowsNote = knows;
        await signIn();
        await memory.addDiet(const [DietFact(DietKind.avoid, 'بصل')]);
        serverOrders = [order('o1', 9), order('o2', 3)];
        await chat(tester, () async {
          await say(tester, 'اطلب لي المعتاد');
          final box = find.byType(CheckboxListTile);
          expect(tester.widget<CheckboxListTile>(box).value, isFalse);
          await tester.tap(box);
          await settle(tester);
          await say(tester, 'أكّد الطلب');
        });
        expect(submitted.single['note'], 'بدون بصل');
        expect(find.textContaining('ملاحظتك ما وصلتهم'), knows ? findsNothing : findsOneWidget);
      });
    }
  });

  group('البيت والشغل', () {
    testWidgets('ما بيعرف الشغل: يسأل، وبعد «شغلي بالعليا» يدوّر هناك', (tester) async {
      await chat(tester, () async {
        await say(tester, 'مطعم قريب من الشغل');
        expect(find.textContaining('للحين ما أعرف وين شغلك'), findsOneWidget);
        expect(classified, isEmpty);
        await say(tester, 'شغلي بالعليا');
        await say(tester, 'مطعم قريب من الشغل');
      });
      expect((await SessionMemoryService().getSpot(SavedSpot.work))!.area, 'العليا');
      expect(jsonEncode(searches.last), contains('العليا'));
    });

    testWidgets('زر «أنا بالشغل الحين» يحفظ ويكمّل البحث من النقطة', (tester) async {
      intents = [
        {'kind': 'place', 'category': 'restaurant', 'rank': 'nearest', 'area': 'الشغل'}
      ];
      await chat(tester, () async {
        await say(tester, 'مطعم قريب من الشغل');
        await tap(tester, 'أنا بالشغل الحين، احفظه');
      });
      expect((await SessionMemoryService().getSpot(SavedSpot.work))!.point, isNotNull);
      expect(searches, hasLength(1));
      expect(jsonEncode(searches.single), isNot(contains('الشغل')));
    });
  });

  group('أصحاب المهن', () {
    Future<void> remember(String id) => memory.rememberProfessional(RememberedProfessional(
          customerId: 'c1',
          id: id,
          name: 'أبو أحمد',
          profession: 'plumber',
          professionLabel: 'سبّاك',
          at: DateTime.now().subtract(const Duration(hours: 3)),
        ));

    testWidgets('يعرف مين كان، ويجهّز نفس الشخص للتأكيد بلا ما يبعت', (tester) async {
      await signIn();
      await remember('pro1');
      await chat(tester, () async {
        await say(tester, 'مين السباك اللي طلبته؟');
        expect(find.textContaining('أرسلت طلب لأبو أحمد'), findsOneWidget);
        await tap(tester, 'اطلب أبو أحمد مرة ثانية');
      });
      expect(classified, isEmpty);
      expect(proRequests, isEmpty);
      expect(find.textContaining('هذا أبو أحمد'), findsOneWidget);
    });

    testWidgets('طلب انبعت بينحفظ لحاله، ومع وش الشغلة', (tester) async {
      await signIn();
      intents = [
        {'kind': 'professional', 'profession': 'plumber'}
      ];
      await chat(tester, () async {
        await say(tester, 'أبي سباك');
        await tap(tester, 'أرسل له طلب');
        await tester.enterText(find.byType(TextField).first, 'الحنفية بتسرّب');
        await tester.tap(find.byIcon(Icons.send_rounded).first);
        await settle(tester);
      });
      expect(proRequests, hasLength(1));
      final saved = (await memory.load()).professionalsOf('c1').single;
      expect((saved.name, saved.job), ('أبو أحمد', 'الحنفية بتسرّب'));
    });

    testWidgets('مو متاح: يقولها ويعرض غيره', (tester) async {
      await signIn();
      await remember('gone');
      await chat(tester, () => say(tester, 'أبي نفس السباك'));
      expect(find.textContaining('أبو أحمد مو متاح قريب منك الحين'), findsOneWidget);
    });

    testWidgets('«كيف كان شغله؟» بعد يوم، والجواب المكتوب بينحفظ', (tester) async {
      await signIn();
      await memory.rememberProfessional(RememberedProfessional(
        customerId: 'c1',
        id: 'pro1',
        name: 'أبو أحمد',
        profession: 'plumber',
        professionLabel: 'سبّاك',
        at: DateTime.now().subtract(const Duration(days: 2)),
      ));
      await chat(tester, () async {
        expect(find.textContaining('كيف كان شغل أبو أحمد'), findsOneWidget);
        await say(tester, 'عجبني');
      });
      expect(classified, isEmpty);
      expect((await memory.load()).professionalsOf('c1').single.liked, isTrue);
    });
  });

  group('الملاحظات', () {
    testWidgets('«هنا» = المحل الوحيد قدامه، وبتبين لما يطلع مرة ثانية', (tester) async {
      await chat(tester, () async {
        await say(tester, 'أقرب مطعم');
        await say(tester, 'تذكر إن الشاورما هنا مالحة');
        expect((await memory.load()).notesFor('g1').single.text, 'الشاورما هنا مالحة');
        await tap(tester, 'امسحها');
      });
      expect((await memory.load()).notes, isEmpty);
      expect(classified, hasLength(1));
    });

    testWidgets('ما فيه محل قدامه: يسأل بدل ما يخمّن', (tester) async {
      await chat(tester, () => say(tester, 'تذكر إن الشاورما هنا مالحة'));
      expect(find.textContaining('عن أي محل؟'), findsOneWidget);
      expect((await memory.load()).notes, isEmpty);
    });
  });

  group('ذاكرتي', () {
    Future<void> fill() async {
      await memory.addDiet(const [DietFact(DietKind.allergy, 'فستق')]);
      await memory.addNote(placeId: 'x', placeName: 'مطعم البعيد', text: 'اطلب بدون مخلل');
      await SessionMemoryService().saveSpot(SavedSpot.work, area: 'العليا');
      await places.remember(
        PlaceResult(osmId: 'g9', name: 'مخبز الصفدي', address: '', lat: 31.9, lng: 35.9, categorySlug: 'bakery'),
        MemoryKind.called,
      );
    }

    testWidgets('من المحادثة، وكل سطر بينمسح لحاله', (tester) async {
      await fill();
      await chat(tester, () async {
        await say(tester, 'وش تعرف عني؟');
        await tap(tester, 'افتح ذاكرتي');
        expect(find.byType(MemoryScreen), findsOneWidget);
        for (final text in ['عندي حساسية فستق', 'مطعم البعيد', 'اطلب بدون مخلل', 'العليا', 'مخبز الصفدي']) {
          expect(find.text(text), findsOneWidget);
        }
        await tester.tap(find.byTooltip('امسح مخبز الصفدي'));
        await settle(tester);
      });
      expect(find.text('مخبز الصفدي'), findsNothing);
      expect((await memory.load()).diet, hasLength(1));
    });

    testWidgets('إضافة حساسية وملاحظة من الشاشة', (tester) async {
      await fill();
      await pump(tester, const MemoryScreen());
      await settle(tester);
      await tap(tester, 'أضف');
      await tap(tester, 'نظامي');
      await tap(tester, 'نباتي');
      await tester.tap(find.byTooltip('أضف ملاحظة'));
      await settle(tester);
      await tester.enterText(find.byType(TextField), 'الخبز بيخلص بكير');
      await tap(tester, 'احفظ');
      final saved = await memory.load();
      expect(saved.diet, contains(const DietFact(DietKind.diet, 'نباتي')));
      expect(saved.notesFor('g9').single.text, 'الخبز بيخلص بكير');
      expect(find.text('الخبز بيخلص بكير'), findsOneWidget);
    });

    testWidgets('«امسح كل ذاكرتي» بعد التأكيد بتمسح كل شي', (tester) async {
      await fill();
      await pump(tester, const MemoryScreen());
      await settle(tester);
      await tap(tester, 'امسح كل ذاكرتي');
      expect((await memory.load()).diet, isNotEmpty);
      await tap(tester, 'إيه، امسحها');
      final left = await memory.load();
      expect(left.diet, isEmpty);
      expect(left.notes, isEmpty);
      expect(await places.getAll(), isEmpty);
      expect(await SessionMemoryService().getSpot(SavedSpot.work), isNull);
    });

    testWidgets('شاشة ضيقة وخط كبير: بلا فيضان', (tester) async {
      await signIn();
      await fill();
      await pump(tester, const MediaQuery(data: MediaQueryData(size: Size(320, 640), textScaler: TextScaler.linear(1.4)), child: MemoryScreen()));
      tester.view.physicalSize = const Size(320, 3000);
      await settle(tester);
      expect(tester.takeException(), isNull);
    });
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
