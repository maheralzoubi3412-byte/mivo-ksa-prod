import 'dart:async';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/place_result.dart';
import '../models/remembered_place.dart';
import 'place_memory_service.dart';
import 'place_preference.dart';

/// اللي بنحتاجه من إشعارات الجهاز. منفصل عن الإضافة نفسها عشان المتصفح
/// والاختبارات يشتغلوا بلاها ([VisitReminders.backend] بيضل null).
abstract class ReminderBackend {
  Future<bool> requestPermission();
  Future<bool> isAllowed();
  Future<void> schedule({required int id, required String title, required String body, required DateTime at, required String payload});
  Future<Set<int>> scheduledIds();
  Future<void> cancel(int id);
  Future<void> cancelAll();
}

/// «رحت على مخبز الصفدي؟» كإشعار من الجهاز نفسه، بعد شوي من فتح الطريق أو
/// الاتصال. ما في خادم ولا بيانات بتطلع: الجهاز بيجدوله وبيعرضه.
///
/// المصدر [PlaceMemoryService.upcomingChecks]: جاوب العميل أو مسح المكان،
/// بينلغى إشعاره لحاله.
class VisitReminders {
  VisitReminders._();

  static ReminderBackend? backend;

  /// معرّف المكان من إشعار انضغط، لحد ما المحادثة تعرض سؤاله.
  static final ValueNotifier<String?> opened = ValueNotifier(null);

  static const _enabledKey = 'visit_reminders';

  /// آيفون بيحفظ 64 إشعار مجدول بس، وهدول أكثر من كافي.
  static const _maxScheduled = 20;

  static bool get available => backend != null;

  static void install(ReminderBackend value) {
    backend = value;
    _last = Future.value();
    PlaceMemoryService.revision.addListener(sync);
    unawaited(sync());
  }

  /// null = لسا ما سألناه.
  static Future<bool?> choice() async => (await SharedPreferences.getInstance()).getBool(_enabledKey);

  /// مفعّلة عندنا وبإعدادات الجهاز سوا.
  static Future<bool> enabled() async => await choice() == true && (await backend?.isAllowed() ?? false);

  /// يرجع false إذا الجهاز رفض: التفعيل بلا إذن وعد ما بنقدر عليه.
  static Future<bool> setEnabled(bool on) async {
    final allowed = on && (await backend?.requestPermission() ?? false);
    await (await SharedPreferences.getInstance()).setBool(_enabledKey, allowed);
    await sync();
    return allowed;
  }

  /// أول مرة بيفتح طريق أو بيتصل: بنسأله قبل ما يطلع من التطبيق، لأنه بعدها
  /// ممكن ما يرجع اليوم. مرة وحدة بالعمر، وبعدها من «ذاكرتي».
  static Future<void> askOnce(BuildContext context, PlaceResult place) async {
    if (!available || !reviewableCategories.contains(place.categorySlug) || await choice() != null) return;
    if (!context.mounted) return;
    final yes = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('أسألك بعدها كيف كان؟'),
        content: Text(
          'بعد 5 دقايق أرسل لك إشعار أسألك إذا رحت على ${place.name} وكيف كان، عشان أتذكر رأيك. '
          'وتقدر توقفه متى ما تبي من «ذاكرتي».',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(context).pop(false), child: const Text('لا، شكراً')),
          TextButton(onPressed: () => Navigator.of(context).pop(true), child: const Text('إيه، اسألني')),
        ],
      ),
    );
    // سكّر النافذة بلا جواب: ما نعتبرها رفض.
    if (yes != null) await setEnabled(yes);
  }

  static Future<void> _last = Future.value();

  /// يطابق الإشعارات المجدولة مع الذاكرة. الكتابات المتتالية بتنتظر بعضها.
  static Future<void> sync() => _last = _last.then((_) => _sync()).catchError((Object e) {
        debugPrint('[reminders] $e');
      });

  static Future<void> _sync() async {
    final device = backend;
    if (device == null) return;
    if (await choice() != true) return device.cancelAll();

    final memory = PlaceMemoryService();
    final upcoming = (await memory.upcomingChecks()).take(_maxScheduled).toList();
    // ما ضل إشي ينسأل عنه (جاوب، أو مسح ذاكرته): حتى الإشعار الظاهر بيختفي.
    if (upcoming.isEmpty && await memory.pendingCheck() == null) return device.cancelAll();

    final wanted = {for (final c in upcoming) idFor(c.place.id): c};
    for (final id in await device.scheduledIds()) {
      if (!wanted.containsKey(id)) await device.cancel(id);
    }
    for (final MapEntry(key: id, value: check) in wanted.entries) {
      await device.schedule(
        id: id,
        title: 'رحت على ${check.place.name}؟',
        body: check.event.kind == MemoryKind.called
            ? 'اتصلت عليه قبل شوي. قل لي كيف كان، وأتذكرها للمرة الجاية.'
            : 'قل لي كيف كان، وأتذكرها للمرة الجاية.',
        at: check.due,
        payload: check.place.id,
      );
    }
  }

  /// السؤال صار قدامه بالتطبيق أو جاوبه: الإشعار زيادة.
  static Future<void> dismiss(String placeId) async {
    try {
      await backend?.cancel(idFor(placeId));
    } catch (e) {
      debugPrint('[reminders] $e');
    }
  }

  /// رقم ثابت لكل مكان بين تشغيل وتشغيل ([String.hashCode] مش مضمون)، ضمن
  /// 31 بت لأن أندرويد بيطلب int موجب.
  @visibleForTesting
  static int idFor(String placeId) {
    var hash = 0x811c9dc5;
    for (final unit in placeId.codeUnits) {
      hash = ((hash ^ unit) * 0x01000193) & 0x7fffffff;
    }
    return hash;
  }
}
