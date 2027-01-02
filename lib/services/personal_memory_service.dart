import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/personal_memory.dart';

/// كل ما حكاه العميل عن نفسه، بقراءة وحدة.
class PersonalMemory {
  final List<DietFact> diet;
  final List<PlaceNote> notes;
  final List<RememberedProfessional> professionals;

  const PersonalMemory({this.diet = const [], this.notes = const [], this.professionals = const []});

  List<PlaceNote> notesFor(String placeId) => notes.where((n) => n.placeId == placeId).toList();

  /// أصحاب المهن اللي طلبهم هالحساب، الأحدث أولاً.
  List<RememberedProfessional> professionalsOf(String? customerId) =>
      customerId == null ? const [] : professionals.where((p) => p.customerId == customerId).toList();
}

/// يحفظ [PersonalMemory] على الجهاز. فيها معلومات صحية (الحساسية)، فما
/// بتنبعت لحدا إلا لما يوافق العميل بنفسه على ملاحظة الطلب.
class PersonalMemoryService {
  static const _storageKey = 'personal_memory';
  static const _maxNotesPerPlace = 5;
  static const _maxNotes = 100;
  static const _maxProfessionals = 40;
  static const maxNoteLength = 200;

  /// «كيف كان شغله؟» بعد يوم: صاحب المهنة بيتصل أول، وبعدين بيجي.
  static const _askAfter = Duration(days: 1);
  static const _askBefore = Duration(days: 14);

  /// يتغيّر مع كل كتابة، فتتحدّث البطاقات والشاشات المفتوحة لحالها.
  static final ValueNotifier<int> revision = ValueNotifier(0);

  Future<PersonalMemory> load() async {
    final prefs = await SharedPreferences.getInstance();
    return _decode(prefs.getString(_storageKey));
  }

  static PersonalMemory _decode(String? raw) {
    if (raw == null) return const PersonalMemory();
    try {
      final json = jsonDecode(raw) as Map<String, dynamic>;
      // سجل واحد خربان ما بيضيّع الباقي.
      List<T> read<T>(String key, T? Function(Object?) parse) =>
          [for (final entry in json[key] as List? ?? const []) if (parse(entry) case final value?) value];
      return PersonalMemory(
        diet: read('diet', DietFact.tryParse),
        notes: read('notes', PlaceNote.tryParse),
        professionals: read('professionals', RememberedProfessional.tryParse),
      );
    } catch (_) {
      return const PersonalMemory();
    }
  }

  Future<void> addDiet(Iterable<DietFact> facts) => _update((m) => PersonalMemory(
        diet: {
          // نظام واحد بس: «فيجن» بعد «نباتي» بتستبدله.
          ...m.diet.where((d) => d.kind != DietKind.diet || !facts.any((f) => f.kind == DietKind.diet)),
          ...facts,
        }.toList(),
        notes: m.notes,
        professionals: m.professionals,
      ));

  /// يشيل الأصناف باسمها مهما كان نوعها: «ما عندي حساسية فستق» و«صرت آكل
  /// فستق» خبر واحد. يرجع اللي انشال فعلاً.
  Future<List<DietFact>> removeDiet(Iterable<DietFact> facts) async {
    final labels = {for (final f in facts) f.label};
    var removed = <DietFact>[];
    await _update((m) {
      removed = m.diet.where((d) => labels.contains(d.label)).toList();
      return PersonalMemory(
        diet: m.diet.where((d) => !labels.contains(d.label)).toList(),
        notes: m.notes,
        professionals: m.professionals,
      );
    });
    return removed;
  }

  Future<PlaceNote> addNote({required String placeId, required String placeName, required String text}) async {
    final trimmed = text.trim();
    final note = PlaceNote(
      placeId: placeId,
      placeName: placeName,
      text: trimmed.length <= maxNoteLength ? trimmed : trimmed.substring(0, maxNoteLength),
      at: DateTime.now(),
    );
    await _update((m) {
      final here = [note, ...m.notes.where((n) => n.placeId == placeId && n.text != note.text)];
      return PersonalMemory(
        diet: m.diet,
        notes: [...here.take(_maxNotesPerPlace), ...m.notes.where((n) => n.placeId != placeId)].take(_maxNotes).toList(),
        professionals: m.professionals,
      );
    });
    return note;
  }

  Future<void> removeNote(PlaceNote note) => _update((m) => PersonalMemory(
        diet: m.diet,
        notes: m.notes.where((n) => n.placeId != note.placeId || n.text != note.text).toList(),
        professionals: m.professionals,
      ));

  Future<void> rememberProfessional(RememberedProfessional professional) => _update((m) => PersonalMemory(
        diet: m.diet,
        notes: m.notes,
        professionals: [
          // رأيه القديم فيه بيضل معه لحد ما يحكي غيره.
          professional.liked == null ? _withOpinionOf(professional, m.professionals) : professional,
          ...m.professionals.where((p) => p.id != professional.id || p.customerId != professional.customerId),
        ].take(_maxProfessionals).toList(),
      ));

  static RememberedProfessional _withOpinionOf(RememberedProfessional now, List<RememberedProfessional> before) {
    final liked = before.where((p) => p.id == now.id && p.customerId == now.customerId).firstOrNull?.liked;
    if (liked == null) return now;
    return RememberedProfessional.tryParse({...now.toJson(), 'liked': liked}) ?? now;
  }

  Future<void> forgetProfessional(RememberedProfessional professional) => _update((m) => PersonalMemory(
        diet: m.diet,
        notes: m.notes,
        professionals:
            m.professionals.where((p) => p.id != professional.id || p.customerId != professional.customerId).toList(),
      ));

  /// صاحب مهنة صار وقت نسأل عن شغله، أو null.
  Future<RememberedProfessional?> pendingProfessional(String? customerId, {DateTime? now}) async {
    final reference = now ?? DateTime.now();
    for (final p in (await load()).professionalsOf(customerId)) {
      final age = reference.difference(p.at);
      if (!p.asked && age >= _askAfter && age <= _askBefore) return p;
    }
    return null;
  }

  Future<void> answerProfessional(RememberedProfessional professional, {bool? liked}) => _update((m) => PersonalMemory(
        diet: m.diet,
        notes: m.notes,
        professionals: [
          for (final p in m.professionals)
            p.id == professional.id && p.customerId == professional.customerId ? p.answered(liked: liked) : p,
        ],
      ));

  Future<void> clear() => _update((_) => const PersonalMemory());

  Future<void> _update(PersonalMemory Function(PersonalMemory current) change) async {
    // القراءة والتعديل والكتابة بالذاكرة ورا بعض بلا أي انتظار بينهم، فكتابتين
    // معاً ما بيضيّعوا بعض: SharedPreferences بتحدّث نسختها بالذاكرة فوراً.
    final prefs = await SharedPreferences.getInstance();
    final next = change(_decode(prefs.getString(_storageKey)));
    final saved = prefs.setString(
      _storageKey,
      jsonEncode({
        'diet': [for (final d in next.diet) d.toJson()],
        'notes': [for (final n in next.notes) n.toJson()],
        'professionals': [for (final p in next.professionals) p.toJson()],
      }),
    );
    await saved;
    revision.value++;
  }
}
