import 'package:flutter/material.dart';
import '../models/personal_memory.dart';
import '../models/remembered_place.dart';
import '../services/auth_store.dart';
import '../services/chat_inbox.dart';
import '../services/diet.dart';
import '../services/location_service.dart';
import '../services/memory_recall.dart';
import '../services/personal_memory_service.dart';
import '../services/personal_requests.dart';
import '../services/place_memory_service.dart';
import '../services/session_memory_service.dart';
import '../services/visit_reminders.dart';
import '../theme/app_theme.dart';
import '../widgets/chat_pill_chip.dart';
import '../widgets/rico_surfaces.dart';

/// يمسح كل ما يتذكره التطبيق عن العميل، والمحادثة معه (فيها نفس الكلام) —
/// من الشاشة ومن «امسح ذاكرتك».
Future<void> clearEverythingRemembered() async {
  await PlaceMemoryService().clear();
  await PersonalMemoryService().clear();
  for (final spot in SavedSpot.values) {
    await SessionMemoryService().clearSpot(spot);
  }
  await SessionMemoryService().clearTranscript();
}

/// «ذاكرتي»: كل اللي حافظه التطبيق عن العميل، وكل سطر بينمسح لحاله.
class MemoryScreen extends StatefulWidget {
  const MemoryScreen({super.key});

  @override
  State<MemoryScreen> createState() => _MemoryScreenState();
}

class _MemoryScreenState extends State<MemoryScreen> {
  final PlaceMemoryService _placeService = PlaceMemoryService();
  final PersonalMemoryService _personalService = PersonalMemoryService();
  final SessionMemoryService _session = SessionMemoryService();

  /// قائمة طويلة من أول فتحة بتخبّي الأقسام اللي تحتها.
  static const _placesPreview = 6;
  bool _allPlaces = false;

  List<RememberedPlace>? _places;
  PersonalMemory _personal = const PersonalMemory();
  Map<SavedSpot, SavedSpotPlace> _spots = const {};
  bool _reminders = false;

  @override
  void initState() {
    super.initState();
    PlaceMemoryService.revision.addListener(_load);
    PersonalMemoryService.revision.addListener(_load);
    _load();
  }

  @override
  void dispose() {
    PlaceMemoryService.revision.removeListener(_load);
    PersonalMemoryService.revision.removeListener(_load);
    super.dispose();
  }

  Future<void> _load() async {
    final places = await _placeService.getAll();
    final personal = await _personalService.load();
    final spots = <SavedSpot, SavedSpotPlace>{};
    for (final spot in SavedSpot.values) {
      if (await _session.getSpot(spot) case final saved?) spots[spot] = saved;
    }
    final reminders = await VisitReminders.enabled();
    if (!mounted) return;
    setState(() {
      _reminders = reminders;
      _places = places;
      _personal = personal;
      _spots = spots;
    });
  }

  void _say(String text) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));

  Future<void> _addDiet() async {
    final fact = await showModalBottomSheet<DietFact>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => const _AddDietSheet(),
    );
    if (fact != null) await _personalService.addDiet([fact]);
  }

  Future<void> _saveSpot(SavedSpot spot) async {
    try {
      final position = await LocationService().getCurrentLocation();
      await _session.saveSpot(spot, lat: position.latitude, lng: position.longitude);
      await _load();
      if (mounted) _say('حفظت موقع ${spot.yours} ✅');
    } on LocationException catch (e) {
      if (mounted) _say(e.message);
    } catch (_) {
      if (mounted) _say('ما قدرت أحدد موقعك الحين، حاول مرة ثانية.');
    }
  }

  Future<void> _setReminders(bool on) async {
    final done = await VisitReminders.setEnabled(on);
    await _load();
    if (on && !done && mounted) _say('الإشعارات مقفولة لـ«MIVO». افتحها من إعدادات جوالك، وجرّب مرة ثانية.');
  }

  Future<void> _addNote(String placeId, String placeName) async {
    final text = await showDialog<String>(context: context, builder: (_) => _NoteDialog(placeName: placeName));
    if (text != null && text.trim().isNotEmpty) {
      await _personalService.addNote(placeId: placeId, placeName: placeName, text: text);
    }
  }

  Future<void> _clearAll() async {
    final sure = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('أمسح كل شي؟'),
        content: const Text('أنسى كل اللي بهالشاشة وأمسح محادثتنا، وما أقدر أرجّعهم بعدين. طلباتك تبقى بـ«طلباتي».'),
        actions: [
          TextButton(onPressed: () => Navigator.of(context).pop(false), child: const Text('لا، خليها')),
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            style: TextButton.styleFrom(foregroundColor: RicoColors.danger),
            child: const Text('إيه، امسحها'),
          ),
        ],
      ),
    );
    if (sure != true) return;
    await clearEverythingRemembered();
    await _load();
    if (mounted) _say('مسحتها كلها ✅');
  }

  /// المحادثة تحت كل الشاشات: نرجع إلها وهي بتبعت الرسالة.
  void _orderUsual(UsualOrder usual) {
    Navigator.of(context).popUntil((route) => route.isFirst);
    ChatInbox.send('اطلب لي المعتاد');
  }

  @override
  Widget build(BuildContext context) {
    final places = _places;
    return Scaffold(
      backgroundColor: RicoColors.canvas,
      appBar: AppBar(
        title: const Text('ذاكرتي'),
        shape: const Border(bottom: BorderSide(color: RicoColors.hairline)),
      ),
      body: places == null ? const Center(child: CircularProgressIndicator()) : _content(places),
    );
  }

  Widget _content(List<RememberedPlace> places) {
    final usual = usualOrder(places);
    final professionals = _personal.professionalsOf(AuthStore.instance.customer?.id);
    final shown = _allPlaces ? places : places.take(_placesPreview).toList();
    // ملاحظة على محل ما راح عليه ولا طلب منه: مش بقائمة المحلات، بس لازم تبين.
    final placeIds = {for (final p in places) p.id};
    final looseNotes = _personal.notes.where((n) => !placeIds.contains(n.placeId)).toList();

    return ListView(
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 28),
      children: [
        Text(
          'هذا كل اللي أتذكره عنك، ومحفوظ على جوالك. المحلات ما يوصلها منه إلا الملاحظة اللي توافق على إرسالها مع طلبك.',
          style: RicoText.caption.copyWith(height: 1.6),
        ),
        const SizedBox(height: 16),
        _Section(
          title: 'وش ما تاكل',
          icon: Icons.restaurant_rounded,
          children: [
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final fact in _personal.diet)
                  InputChip(
                    label: Text(fact.phrase),
                    deleteButtonTooltipMessage: 'امسح',
                    onDeleted: () => _personalService.removeDiet([fact]),
                  ),
                ChatPillChip(label: 'أضف', icon: Icons.add_rounded, emphasized: true, onTap: _addDiet),
              ],
            ),
          ],
        ),
        if (usual != null && usual.isHabit)
          _Section(
            title: 'طلبك المعتاد',
            icon: Icons.repeat_rounded,
            children: [
              _MemoryRow(
                title: usual.place.name,
                subtitle: usual.itemsText,
                action: TextButton(onPressed: () => _orderUsual(usual), child: const Text('اطلبه')),
              ),
            ],
          ),
        _Section(
          title: 'بيتك وشغلك',
          icon: Icons.place_rounded,
          children: [
            for (final spot in SavedSpot.values)
              _MemoryRow(
                title: spot.mine,
                subtitle: switch (_spots[spot]) {
                  null => 'مو محفوظ',
                  SavedSpotPlace(:final area?) => area,
                  _ => 'محفوظ',
                },
                onDelete: _spots[spot] == null
                    ? null
                    : () async {
                        await _session.clearSpot(spot);
                        await _load();
                      },
                action: _spots[spot] != null
                    ? null
                    : TextButton(onPressed: () => _saveSpot(spot), child: const Text('أنا هناك الحين، احفظه', textAlign: TextAlign.center)),
              ),
          ],
        ),
        _Section(
          title: 'محلاتك',
          icon: Icons.storefront_rounded,
          children: [
            if (places.isEmpty && looseNotes.isEmpty)
              Text('أي محل تطلب منه أو تفتح طريقه يبين هنا.', style: RicoText.caption.copyWith(height: 1.6)),
            for (final place in shown)
              _MemoryRow(
                title: place.name,
                subtitle: memoryChipLabel(place.events.first, opinion: place.opinion),
                notes: _personal.notesFor(place.id),
                onDeleteNote: _personalService.removeNote,
                onDelete: () => _placeService.forget(place.id),
                action: IconButton(
                  onPressed: () => _addNote(place.id, place.name),
                  icon: const Icon(Icons.edit_note_rounded, size: 21),
                  tooltip: 'أضف ملاحظة',
                ),
              ),
            if (places.length > shown.length)
              TextButton(
                onPressed: () => setState(() => _allPlaces = true),
                child: Text('عرض الكل (${places.length})'),
              ),
            for (final note in looseNotes)
              _MemoryRow(title: note.placeName, notes: [note], onDeleteNote: _personalService.removeNote),
          ],
        ),
        if (professionals.isNotEmpty)
          _Section(
            title: 'أصحاب المهن',
            icon: Icons.handyman_rounded,
            children: [
              for (final p in professionals)
                _MemoryRow(
                  title: p.name,
                  subtitle: professionalPhrase(p),
                  onDelete: () => _personalService.forgetProfessional(p),
                ),
            ],
          ),
        if (VisitReminders.available)
          _Section(
            title: 'الإشعارات',
            icon: Icons.notifications_none_rounded,
            children: [
              SwitchListTile(
                value: _reminders,
                onChanged: _setReminders,
                contentPadding: EdgeInsets.zero,
                dense: true,
                title: const Text('اسألني كيف كان المكان', style: RicoText.labelStrong),
                subtitle: Text('إشعار بعد 5 دقايق من ما تفتح طريقه أو تتصل عليه', style: RicoText.caption),
              ),
            ],
          ),
        const SizedBox(height: 6),
        TextButton.icon(
          onPressed: _clearAll,
          icon: const Icon(Icons.delete_outline_rounded, size: 18),
          label: const Text('امسح كل ذاكرتي'),
          style: TextButton.styleFrom(foregroundColor: RicoColors.danger),
        ),
      ],
    );
  }
}

class _Section extends StatelessWidget {
  final String title;
  final IconData icon;
  final List<Widget> children;

  const _Section({required this.title, required this.icon, required this.children});

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: RicoCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [RicoSectionLabel(label: title, icon: icon), ...children],
          ),
        ),
      );
}

class _MemoryRow extends StatelessWidget {
  final String title;
  final String? subtitle;
  final List<PlaceNote> notes;
  final void Function(PlaceNote note)? onDeleteNote;
  final VoidCallback? onDelete;
  final Widget? action;

  const _MemoryRow({
    required this.title,
    this.subtitle,
    this.notes = const [],
    this.onDeleteNote,
    this.onDelete,
    this.action,
  });

  Widget _delete(String what, VoidCallback onPressed) => IconButton(
        onPressed: onPressed,
        icon: const Icon(Icons.close_rounded, size: 18),
        tooltip: 'امسح $what',
        style: IconButton.styleFrom(foregroundColor: RicoColors.inkMuted),
      );

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(title, style: RicoText.labelStrong),
                      if (subtitle != null) Text(subtitle!, style: RicoText.caption.copyWith(height: 1.6)),
                    ],
                  ),
                ),
                // زر نصّه طويل بيلتف بدل ما يفيض عن شاشة ضيقة.
                if (action != null) ConstrainedBox(constraints: const BoxConstraints(maxWidth: 160), child: action!),
                if (onDelete != null) _delete(title, onDelete!),
              ],
            ),
            for (final note in notes)
              Row(
                children: [
                  const Icon(Icons.sticky_note_2_outlined, size: 14, color: RicoColors.goldInk),
                  const SizedBox(width: 6),
                  Expanded(child: Text(note.text, style: RicoText.caption.copyWith(color: RicoColors.goldInk))),
                  if (onDeleteNote != null) _delete('الملاحظة', () => onDeleteNote!(note)),
                ],
              ),
          ],
        ),
      );
}

class _NoteDialog extends StatefulWidget {
  final String placeName;
  const _NoteDialog({required this.placeName});

  @override
  State<_NoteDialog> createState() => _NoteDialogState();
}

class _NoteDialogState extends State<_NoteDialog> {
  final TextEditingController _text = TextEditingController();

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: Text('ملاحظة على ${widget.placeName}'),
        content: TextField(
          controller: _text,
          autofocus: true,
          maxLines: 3,
          minLines: 1,
          maxLength: PersonalMemoryService.maxNoteLength,
          decoration: const InputDecoration(hintText: 'مثال: الشاورما مالحة، اطلب بدون بصل'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('إلغاء')),
          TextButton(onPressed: () => Navigator.of(context).pop(_text.text), child: const Text('احفظ')),
        ],
      );
}

/// «عندي حساسية / ما باكل / نظامي»، باختيار جاهز أو بالكتابة.
class _AddDietSheet extends StatefulWidget {
  const _AddDietSheet();

  @override
  State<_AddDietSheet> createState() => _AddDietSheetState();
}

class _AddDietSheetState extends State<_AddDietSheet> {
  final TextEditingController _text = TextEditingController();
  DietKind _kind = DietKind.allergy;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  void _pick(String label) => Navigator.of(context).pop(DietFact(_kind, label));

  @override
  Widget build(BuildContext context) {
    final ready = switch (_kind) {
      DietKind.allergy => commonAllergies,
      DietKind.diet => diets,
      DietKind.avoid => const ['بصل', 'ثوم', 'لحم', 'دجاج', 'سمك', 'مخلل', 'مايونيز', 'شطة'],
    };
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(18, 0, 18, 18 + MediaQuery.viewInsetsOf(context).bottom),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final (kind, label) in const [
                  (DietKind.allergy, 'عندي حساسية'),
                  (DietKind.avoid, 'ما آكل'),
                  (DietKind.diet, 'نظامي'),
                ])
                  ChoiceChip(
                    label: Text(label),
                    selected: _kind == kind,
                    onSelected: (_) => setState(() => _kind = kind),
                  ),
              ],
            ),
            const SizedBox(height: 14),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [for (final label in ready) ChatPillChip(label: label, onTap: () => _pick(label))],
            ),
            if (_kind != DietKind.diet) ...[
              const SizedBox(height: 14),
              TextField(
                controller: _text,
                maxLength: 30,
                textInputAction: TextInputAction.done,
                decoration: const InputDecoration(labelText: 'أو اكتب غيره', counterText: ''),
                onSubmitted: (value) {
                  if (value.trim().isNotEmpty) _pick(value.trim());
                },
              ),
            ],
          ],
        ),
      ),
    );
  }
}
