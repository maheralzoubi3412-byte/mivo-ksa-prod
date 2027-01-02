import 'dart:convert';
import 'package:http/http.dart' as http;
import '../brand.dart';
import 'auth_service.dart' show AuthException;

/// سبب البلاغ كما يعرضه الخادم. القائمة تجي منه لا من التطبيق، فإضافة سبب
/// جديد ما تحتاج إصدار تطبيق.
class ReportReason {
  final String slug;
  final String label;

  const ReportReason({required this.slug, required this.label});

  factory ReportReason.fromJson(Map<String, dynamic> json) => ReportReason(
        slug: json['reason'] as String,
        label: json['label'] as String,
      );
}

/// شخص محظور، كما يظهر في قائمة "المحظورون".
class BlockedPerson {
  final String customerId;
  final String name;

  const BlockedPerson({required this.customerId, required this.name});

  factory BlockedPerson.fromJson(Map<String, dynamic> json) => BlockedPerson(
        customerId: json['customerId'] as String,
        name: json['name'] as String? ?? 'حساب محذوف',
      );
}

/// الإبلاغ عن محتوى وحظر الأشخاص — شرط App Store رقم 1.2 لأي تطبيق فيه
/// محتوى ينشره المستخدمون.
///
/// الإبلاغ يشتغل بلا تسجيل دخول عن قصد: أكثر من يصادف بطاقة مسيئة شخص
/// يتصفّح بلا حساب، ولو طلبنا منه يسجّل أولاً لبقي المحتوى منشوراً. الحظر
/// يحتاج حساباً لأنه مرتبط بشخص بعينه.
class ModerationService {
  static const String _baseUrl = '${Brand.apiBaseUrl}/moderation';
  static const Duration _timeout = Duration(seconds: 10);

  /// الأسباب المعروضة في ورقة البلاغ. عند أي عطل نرجّع قائمة محلية بدل أن
  /// تصير الورقة فارغة — البلاغ أهم من أن يُمنع بسبب نداء إضافي.
  Future<List<ReportReason>> reasons() async {
    try {
      final response = await http.get(Uri.parse('$_baseUrl/reasons')).timeout(_timeout);
      if (response.statusCode != 200) return _fallbackReasons;
      final decoded = jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>;
      final list = (decoded['reasons'] as List)
          .map((e) => ReportReason.fromJson(e as Map<String, dynamic>))
          .toList();
      return list.isEmpty ? _fallbackReasons : list;
    } catch (_) {
      return _fallbackReasons;
    }
  }

  static const List<ReportReason> _fallbackReasons = [
    ReportReason(slug: 'offensive', label: 'لغة مسيئة'),
    ReportReason(slug: 'spam', label: 'إعلانات أو نصب'),
    ReportReason(slug: 'fake', label: 'بطاقة منتحلة'),
    ReportReason(slug: 'illegal', label: 'محتوى مخالف'),
    ReportReason(slug: 'other', label: 'سبب آخر'),
  ];

  /// يرسل بلاغاً. [token] اختياري — بلاغ الزائر مقبول.
  ///
  /// يرجّع true إذا أُخفيت البطاقة فوراً (تجاوزت عدد المُبلِّغين)، فتقدر
  /// الواجهة تقول للمستخدم إنها اختفت فعلاً بدل "وصلنا بلاغك" فقط.
  Future<bool> report({
    required String targetType,
    required String targetId,
    required String reason,
    String? note,
    String? token,
  }) async {
    final body = await _send(
      () => http.post(
        Uri.parse('$_baseUrl/reports'),
        headers: _headers(token),
        body: jsonEncode({
          'targetType': targetType,
          'targetId': targetId,
          'reason': reason,
          if (note != null && note.trim().isNotEmpty) 'note': note.trim(),
        }),
      ),
    );
    return body['hidden'] == true;
  }

  Future<void> block({required String token, required String customerId}) async {
    await _send(() => http.post(Uri.parse('$_baseUrl/blocks/$customerId'), headers: _headers(token)));
  }

  Future<void> unblock({required String token, required String customerId}) async {
    await _send(() => http.delete(Uri.parse('$_baseUrl/blocks/$customerId'), headers: _headers(token)));
  }

  Future<List<BlockedPerson>> listBlocks(String token) async {
    final body = await _send(() => http.get(Uri.parse('$_baseUrl/blocks'), headers: _headers(token)));
    final list = body['blocked'] as List? ?? const [];
    return list.map((e) => BlockedPerson.fromJson(e as Map<String, dynamic>)).toList();
  }

  // ─── الداخل ─────────────────────────────────────────────────────────────

  Map<String, String> _headers([String? token]) => {
        'Content-Type': 'application/json',
        if (token != null) 'Authorization': 'Bearer $token',
      };

  /// نفس شكل [AuthService] في التعامل مع الرد: رمز آلي ورسالة عربية جاهزة.
  /// نرمي [AuthException] لا نوعاً جديداً، فالشاشات تلتقط نوعاً واحداً.
  Future<Map<String, dynamic>> _send(Future<http.Response> Function() call) async {
    http.Response response;
    try {
      response = await call().timeout(_timeout);
    } catch (_) {
      throw AuthException('network', 'ما قدرنا نوصل للخادم، تأكد من الإنترنت.');
    }

    Map<String, dynamic> body = const {};
    if (response.body.isNotEmpty) {
      try {
        final decoded = jsonDecode(utf8.decode(response.bodyBytes));
        if (decoded is Map<String, dynamic>) body = decoded;
      } catch (_) {
        // رد غير JSON — يُعالَج كخطأ عام أدناه.
      }
    }

    if (response.statusCode >= 200 && response.statusCode < 300) return body;

    final code = body['error'] as String? ?? 'unknown';
    throw AuthException(code, _messages[code] ?? 'صار خطأ غير متوقع، حاول مرة ثانية.');
  }

  static const Map<String, String> _messages = {
    'report_already_filed': 'بلّغت عن هذا من قبل، وبلاغك قيد المراجعة.',
    'cannot_report_self': 'ما تقدر تبلّغ عن بطاقتك.',
    'cannot_block_self': 'ما تقدر تحظر نفسك.',
    'customer_not_found': 'هذا الحساب ما عاد موجوداً.',
    'unauthorized': 'انتهت جلستك، سجّل دخولك من جديد.',
    'unknown': 'صار خطأ غير متوقع، حاول مرة ثانية.',
  };
}
