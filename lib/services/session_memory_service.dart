import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/chat_message.dart';
import 'chat_transcript.dart';
import 'personal_requests.dart';

/// موقع محفوظ محلياً (مثل "بيتي")
class SavedLocation {
  final double lat;
  final double lng;
  SavedLocation(this.lat, this.lng);
}

/// بيت العميل أو شغله: يا نقطة GPS حفظها وهو هناك، يا اسم منطقة حكاه
/// («شغلي بالعليا») وهو بعيد.
class SavedSpotPlace {
  final SavedLocation? point;
  final String? area;
  const SavedSpotPlace({this.point, this.area});
}

/// يحفظ تفضيلات خفيفة عبر الجلسات محلياً على الجهاز (بدون خادم أو حساب):
/// موقع "بيتي" وآخر فئة بحث ناجحة ونص المحادثة الأخيرة، لدعم طلبات مثل
/// "قريب من بيتي" أو استكمال طلب سابق بدون كلمة فئة صريحة، أو استعادة
/// المحادثة بعد إغلاق التطبيق.
class SessionMemoryService {
  static const _lastCategoryKey = 'last_category_slug';
  static const _transcriptKey = 'conversation_transcript';
  static const _maxTranscriptEntries = 40; // ~20 تبادل رسائل

  /// أطول من هيك المحادثة أرشيف ما حدا بيرجعله، وعدد الرسائل محدود أصلاً.
  static const _transcriptTtl = Duration(days: 30);

  /// انمسحت المحادثة من مكان ثاني («امسح كل ذاكرتي»): الشاشة المفتوحة لازم
  /// تفضى كمان، وإلا بترجع تحفظها.
  static final ValueNotifier<int> transcriptCleared = ValueNotifier(0);

  Future<SavedSpotPlace?> getSpot(SavedSpot spot) async {
    final prefs = await SharedPreferences.getInstance();
    final lat = prefs.getDouble('${spot.name}_lat');
    final lng = prefs.getDouble('${spot.name}_lng');
    if (lat != null && lng != null) return SavedSpotPlace(point: SavedLocation(lat, lng));
    final area = prefs.getString('${spot.name}_area');
    return area == null ? null : SavedSpotPlace(area: area);
  }

  /// آخر شي حكاه هو الصح: النقطة بتلغي المنطقة، والمنطقة بتلغي النقطة.
  Future<void> saveSpot(SavedSpot spot, {double? lat, double? lng, String? area}) async {
    await clearSpot(spot);
    final prefs = await SharedPreferences.getInstance();
    if (area != null) {
      await prefs.setString('${spot.name}_area', area);
    } else if (lat != null && lng != null) {
      await prefs.setDouble('${spot.name}_lat', lat);
      await prefs.setDouble('${spot.name}_lng', lng);
    }
  }

  Future<void> clearSpot(SavedSpot spot) async {
    final prefs = await SharedPreferences.getInstance();
    for (final part in const ['lat', 'lng', 'area']) {
      await prefs.remove('${spot.name}_$part');
    }
  }

  Future<String?> getLastCategorySlug() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(_lastCategoryKey);
  }

  Future<void> saveLastCategorySlug(String slug) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_lastCategoryKey, slug);
  }

  /// يحفظ المحادثة على الجهاز، محدودة بعدد أقصى من الرسائل. شو بيرجع منها
  /// وكيف: [encodeTranscript].
  Future<void> saveTranscript(List<ChatMessage> messages) async {
    final capped = messages.length > _maxTranscriptEntries
        ? messages.sublist(messages.length - _maxTranscriptEntries)
        : messages;
    final encoded = jsonEncode(encodeTranscript(capped));
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_transcriptKey, encoded);
  }

  Future<void> clearTranscript() async {
    await (await SharedPreferences.getInstance()).remove(_transcriptKey);
    transcriptCleared.value++;
  }

  /// يستعيد المحادثة المحفوظة، أو قائمة فارغة لعرض شاشة الترحيب.
  Future<List<ChatMessage>> loadTranscript() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_transcriptKey);
    if (raw == null) return [];
    try {
      final cutoff = DateTime.now().subtract(_transcriptTtl);
      return decodeTranscript(jsonDecode(raw) as List).where((m) => m.timestamp.isAfter(cutoff)).toList();
    } catch (_) {
      return [];
    }
  }
}
