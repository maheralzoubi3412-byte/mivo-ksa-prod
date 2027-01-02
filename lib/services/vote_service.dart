import 'dart:convert';
import 'package:http/http.dart' as http;
import '../brand.dart';
import '../models/place_result.dart';

/// تصويت شغّال بين الأصحاب على كم مكان.
class GroupVote {
  final String code;
  const GroupVote(this.code);

  String get url => '${Brand.apiBaseUrl}/vote/$code';
}

class VoteTally {
  final List<({String name, int votes})> options;
  const VoteTally(this.options);

  int get total => options.fold(0, (sum, o) => sum + o.votes);

  static String _count(int n) => switch (n) { 1 => 'صوت واحد', 2 => 'صوتين', <= 10 => '$n أصوات', _ => '$n صوت' };

  /// «سابق هاشم بـ3 أصوات» أو تعادل أو لسا ما حدا صوّت.
  String get summary {
    if (total == 0) return 'للحين ما صوّت أحد.';
    final top = options.map((o) => o.votes).reduce((a, b) => a > b ? a : b);
    final leaders = [for (final o in options) if (o.votes == top) o.name];
    return leaders.length == 1
        ? 'للحين متقدّم ${leaders.single}: ${_count(top)} من $total.'
        : 'للحين تعادل بين ${leaders.join(' و')}.';
  }
}

/// «وين نروح؟» — الخادم بيعمل صفحة تصويت، والأصحاب بيفتحوها بلا التطبيق.
/// بينبعت عن المحلات اسمها وعنوانها ومكانها بس، ولا إشي عن صاحب الطلب.
class VoteService {
  static const int maxOptions = 3;
  static const Duration _timeout = Duration(seconds: 12);

  /// تصويتات بلّشت بهالجلسة، حسب المحلات اللي فيها: الفقاعة بتنبني من جديد
  /// كل ما طلعت من الشاشة ورجعت.
  static final Map<String, GroupVote> _started = {};

  static List<PlaceResult> _options(List<PlaceResult> places) => places.take(maxOptions).toList();
  static String _key(List<PlaceResult> places) => _options(places).map((p) => p.osmId).join('|');

  static GroupVote? startedFor(List<PlaceResult> places) => _started[_key(places)];

  /// null إذا ما زبط.
  Future<GroupVote?> start(List<PlaceResult> places) async {
    try {
      final response = await http
          .post(
            Uri.parse('${Brand.apiBaseUrl}/vote'),
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode({
              'options': [
                for (final p in _options(places))
                  {
                    'name': _clip(p.name, 80),
                    if (p.address.trim().isNotEmpty) 'address': _clip(p.address, 160),
                    'lat': p.lat,
                    'lng': p.lng,
                    if (p.rating != null) 'rating': p.rating,
                  },
              ],
            }),
          )
          .timeout(_timeout);
      if (response.statusCode != 201) return null;
      final code = (jsonDecode(response.body) as Map<String, dynamic>)['code'] as String;
      return _started[_key(places)] = GroupVote(code);
    } catch (_) {
      return null;
    }
  }

  Future<VoteTally?> tally(GroupVote vote) async {
    try {
      final response = await http.get(Uri.parse('${vote.url}/results')).timeout(_timeout);
      if (response.statusCode != 200) return null;
      final data = jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>;
      return VoteTally([
        for (final o in data['options'] as List)
          (name: (o as Map<String, dynamic>)['name'] as String, votes: o['votes'] as int),
      ]);
    } catch (_) {
      return null;
    }
  }

  static String _clip(String text, int max) => String.fromCharCodes(text.trim().runes.take(max));
}
