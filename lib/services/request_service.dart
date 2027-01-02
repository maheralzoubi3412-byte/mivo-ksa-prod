import 'dart:convert';
import 'package:http/http.dart' as http;
import '../models/business_catalog.dart';
import '../models/customer_order.dart';
import '../brand.dart';

class RequestException implements Exception {
  final String message;
  RequestException(this.message);
  @override
  String toString() => message;
}

/// يرسل طلباً حقيقياً (سلّة منتجات/عروض من نشاط تجاري واحد) إلى rico-backend
/// (POST /requests) — يظهر لصاحب النشاط في لوحته ليتواصل مع العميل مباشرة.
/// لا نظام دفع أو توصيل، مجرد طلب/اهتمام (lead).
class RequestService {
  static const String _baseUrl = Brand.apiBaseUrl;

  /// [token] رمز حساب العميل — الخادم يأخذ منه الاسم والرقم، فلا يُرسلان في
  /// الجسم: الرقم الذي يتصل عليه المحل يجب أن يكون رقم حساب موثّق لا حقلاً
  /// حراً يُكتب مع كل طلب.
  /// [items] أسطر السلّة كما يبنيها [Cart.toRequestItems] — معرّف وكمية فقط:
  /// الاسم والسعر يشتقّهما الخادم من المنتج الحقيقي، فلا يسعّر العميل لنفسه.
  /// [clientRef] معرّف هذي المحاولة: إعادة الإرسال بعد مهلة (والخادم يمكن
  /// حفظ الطلب الأول فعلاً) ترسل نفسه، فيرجع الخادم نفس الطلب بدل طلب ثاني
  /// يجهّزه المحل مرتين.
  /// [note] ملاحظة للمحل. يرجع true إذا الخادم أكّد إنه حفظها: نسخة خادم
  /// أقدم بتتجاهل الحقل وبترد «تم»، وملاحظة حساسية ضايعة لازم العميل يعرف فيها.
  Future<bool> submitRequest({
    required String businessId,
    required String token,
    required List<Map<String, dynamic>> items,
    String? clientRef,
    String? note,
  }) async {
    http.Response response;
    try {
      response = await http
          .post(
            Uri.parse('$_baseUrl/requests'),
            headers: {
              'Content-Type': 'application/json',
              'Authorization': 'Bearer $token',
            },
            body: jsonEncode({
              'businessId': businessId,
              'items': items,
              // يحدّد عملة كل سعر في الرد، واسم المرسل في إيميل المحل.
              'brand': Brand.slug,
              if (clientRef != null) 'clientRef': clientRef,
              if (note != null) 'note': note,
            }),
          )
          .timeout(const Duration(seconds: 8));
    } catch (_) {
      throw RequestException('ما قدرت أرسل طلبك حالياً، تحقق من اتصالك وحاول مرة ثانية.');
    }

    // رمز منتهٍ أو مُبطَل: الرسالة تقول للمستخدم ما الذي عليه فعله، ولا
    // تختلط بفشل الشبكة العام.
    if (response.statusCode == 401) {
      throw RequestException('انتهت جلستك، سجّل دخولك من جديد وأعد التأكيد.');
    }

    // المحل أوقف الطلبات مؤقتاً: نقول للعميل هذا بالذات، ومتى يرجع وكلمة
    // المحل إن كتب، بدل «حاول مرة ثانية» اللي ما راح تنفع.
    if (response.statusCode == 409) {
      final paused = ordersPausedMessage(utf8.decode(response.bodyBytes));
      if (paused != null) throw RequestException(paused);
    }

    if (response.statusCode != 200 && response.statusCode != 201) {
      throw RequestException('ما قدرت أرسل طلبك حالياً، حاول مرة ثانية.');
    }

    if (note == null) return true;
    try {
      final body = jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>;
      return body['customerNote'] == note;
    } catch (_) {
      return false;
    }
  }

  /// نص رفض «المحل موقف الطلبات» من جسم رد 409، أو null لأي رفض ثاني.
  static String? ordersPausedMessage(String body, {DateTime? now}) {
    Map<String, dynamic> data;
    try {
      data = jsonDecode(body) as Map<String, dynamic>;
    } catch (_) {
      return null;
    }
    if (data['error'] != 'orders_paused') return null;
    return ordersPausedText(
      resumesAt: DateTime.tryParse(data['resumesAt'] as String? ?? ''),
      note: data['note'] as String?,
      now: now,
    );
  }

  /// يلغي العميل طلبه ما دام المحل ما رد عليه (POST /requests/:id/cancel).
  Future<void> cancelOrder({required String token, required String orderId}) async {
    http.Response response;
    try {
      response = await http.post(
        Uri.parse('$_baseUrl/requests/$orderId/cancel'),
        headers: {'Authorization': 'Bearer $token'},
      ).timeout(const Duration(seconds: 8));
    } catch (_) {
      throw RequestException('ما قدرت ألغي الطلب، تأكد من اتصالك وحاول مرة ثانية.');
    }
    if (response.statusCode == 401) throw RequestException('انتهت جلستك، سجّل دخولك من جديد.');
    // المحل سبقه وأكّد الطلب: الإلغاء صار كلام معهم مباشرة.
    if (response.statusCode == 409) {
      throw RequestException('المحل أكّد طلبك وبدأ يجهّزه — كلّمهم على رقمهم إذا تبي تلغيه.');
    }
    if (response.statusCode != 200) throw RequestException('ما قدرت ألغي الطلب الحين، حاول مرة ثانية.');
  }

  /// تقييم العميل لطلب تعامل معه المحل (POST /requests/:id/rate).
  Future<void> rateOrder({required String token, required String orderId, required int stars, String? comment}) async {
    http.Response response;
    try {
      response = await http
          .post(
            Uri.parse('$_baseUrl/requests/$orderId/rate'),
            headers: {'Content-Type': 'application/json', 'Authorization': 'Bearer $token'},
            body: jsonEncode({'stars': stars, if (comment != null && comment.trim().isNotEmpty) 'comment': comment.trim()}),
          )
          .timeout(const Duration(seconds: 8));
    } catch (_) {
      throw RequestException('ما قدرت أرسل تقييمك، تأكد من اتصالك وحاول مرة ثانية.');
    }
    if (response.statusCode == 401) throw RequestException('انتهت جلستك، سجّل دخولك من جديد.');
    // 400 هنا يعني أن الخادم رفض نص التعليق (لغة مسيئة أو رقم تواصل)، وهو
    // رفض يُصلحه المستخدم بتعديل كلامه — فرسالة "حاول مرة ثانية" العامة
    // تجعله يعيد نفس التعليق للأبد. نعرض سبب الخادم كما هو.
    if (response.statusCode == 400) {
      throw RequestException(_serverMessage(response) ?? 'ما قدرت أرسل تقييمك، راجع نص تعليقك.');
    }
    if (response.statusCode != 200) throw RequestException('ما قدرت أرسل تقييمك الحين، حاول مرة ثانية.');
  }

  /// الرسالة العربية الجاهزة التي يرسلها الخادم مع رفضه، إن وُجدت.
  String? _serverMessage(http.Response response) {
    if (response.body.isEmpty) return null;
    try {
      final decoded = jsonDecode(utf8.decode(response.bodyBytes));
      if (decoded is Map<String, dynamic>) {
        final message = decoded['message'];
        if (message is String && message.trim().isNotEmpty) return message;
        // ValidationPipe يرد بمصفوفة رسائل حين يرفض الحقل نفسه.
        if (message is List && message.isNotEmpty) return message.first.toString();
      }
    } catch (_) {
      // رد غير JSON — نرجع للرسالة العامة.
    }
    return null;
  }

  /// سجلّ طلبات العميل (GET /requests/mine) — الأحدث أولاً.
  Future<List<CustomerOrder>> fetchMyOrders(String token) async {
    http.Response response;
    try {
      response = await http.get(
        Uri.parse('$_baseUrl/requests/mine'),
        headers: {'Authorization': 'Bearer $token'},
      ).timeout(const Duration(seconds: 8));
    } catch (_) {
      throw RequestException('ما قدرت أجيب طلباتك، تأكد من اتصالك وحاول مرة ثانية.');
    }

    if (response.statusCode == 401) {
      throw RequestException('انتهت جلستك، سجّل دخولك من جديد.');
    }
    if (response.statusCode != 200) {
      throw RequestException('ما قدرت أجيب طلباتك الحين، حاول مرة ثانية.');
    }

    try {
      final data = jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>;
      return ((data['orders'] as List?) ?? [])
          .map((o) => CustomerOrder.fromJson(o as Map<String, dynamic>, baseUrl: _baseUrl))
          .toList();
    } catch (_) {
      throw RequestException('ما قدرت أقرأ بيانات طلباتك حالياً.');
    }
  }
}
