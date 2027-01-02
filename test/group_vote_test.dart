import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:rico_app/models/place_result.dart';
import 'package:rico_app/services/vote_service.dart';
import 'package:rico_app/widgets/group_vote.dart';

void main() {
  PlaceResult place(String id) =>
      PlaceResult(osmId: id, name: 'مطعم $id', address: 'الرياض', lat: 31.9, lng: 35.9, rating: 4.5, phone: '0790000000');

  test('بينصوّت على الطلعات بس، ومن محلين وفوق', () {
    expect(canVoteOn('restaurant', [place('أ'), place('ب')]), isTrue);
    expect(canVoteOn('restaurant', [place('أ')]), isFalse);
    expect(canVoteOn('pharmacy', [place('أ'), place('ب')]), isFalse);
  });

  test('النتيجة جملة', () {
    expect(const VoteTally([(name: 'أ', votes: 0), (name: 'ب', votes: 0)]).summary, 'للحين ما صوّت أحد.');
    expect(const VoteTally([(name: 'أ', votes: 3), (name: 'ب', votes: 1)]).summary, 'للحين متقدّم أ: 3 أصوات من 4.');
    expect(const VoteTally([(name: 'أ', votes: 2), (name: 'ب', votes: 2)]).summary, 'للحين تعادل بين أ وب.');
  });

  testWidgets('رابط، ثم النتيجة، وبلا واتساب بينسخ الرابط', (tester) async {
    final sent = <Map<String, dynamic>>[];
    String? copied;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') copied = (call.arguments as Map)['text'] as String;
      return null;
    });
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/url_launcher'),
      (call) async => false,
    );
    http.Response json(Object body, int status) => http.Response.bytes(utf8.encode(jsonEncode(body)), status);
    Future<http.Response> server(http.Request request) async {
      if (request.method == 'POST') {
        sent.add(jsonDecode(request.body) as Map<String, dynamic>);
        return json({'code': 'abc', 'path': '/vote/abc'}, 201);
      }
      expect(request.url.path, '/vote/abc/results');
      return json({'total': 1, 'options': [{'name': 'مطعم أ', 'votes': 1}, {'name': 'مطعم ب', 'votes': 0}]}, 200);
    }

    await http.runWithClient(() async {
      final places = [place('أ'), place('ب'), place('ج'), place('د')];
      Widget bar() => MaterialApp(home: Scaffold(body: GroupVoteBar(places: places)));
      await tester.pumpWidget(bar());
      await tester.tap(find.text('خلّي أصحابي يختارون'));
      await tester.pumpAndSettle();
      expect(sent.single['options'], hasLength(3));
      expect((sent.single['options'] as List).first.keys, unorderedEquals(['name', 'address', 'lat', 'lng', 'rating']));
      expect(copied, endsWith('/vote/abc'));

      // طلعت الفقاعة من الشاشة ورجعت: التصويت نفسه لسا موجود.
      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(bar());
      await tester.tap(find.text('وش صار بالتصويت؟'));
      await tester.pumpAndSettle();
      expect(find.text('للحين متقدّم مطعم أ: صوت واحد من 1.'), findsOneWidget);
      expect(sent, hasLength(1));
    }, () => MockClient(server));
  });
}
