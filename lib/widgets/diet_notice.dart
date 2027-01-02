import 'package:flutter/material.dart';
import '../models/personal_memory.dart';
import '../services/diet.dart';
import '../services/personal_memory_service.dart';
import '../theme/app_theme.dart';

/// سطر من ذاكرة العميل: تنبيه حساسية، أو ملاحظته على المحل.
class PersonalNoteBox extends StatelessWidget {
  final String text;
  final IconData icon;

  /// تعارض حقيقي مع صنف بالسلّة، مش تذكير عام.
  final bool warning;

  const PersonalNoteBox({super.key, required this.text, this.icon = Icons.info_outline_rounded, this.warning = false});

  @override
  Widget build(BuildContext context) {
    final color = warning ? RicoColors.danger : RicoColors.goldInk;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: warning ? RicoColors.dangerTint : RicoColors.goldTint,
        borderRadius: RicoRadii.controlR,
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(padding: const EdgeInsets.only(top: 3), child: Icon(icon, size: 15, color: color)),
          const SizedBox(width: 8),
          Expanded(child: Text(text, style: RicoText.caption.copyWith(color: color, height: 1.6))),
        ],
      ),
    );
  }
}

/// فوق زر «أكّد الطلب»: أصناف بتتعارض مع أكل العميل، وملاحظاته على المحل،
/// وخيار يبعت للمحل شو ما بياكل.
///
/// الإرسال مطفي لحد ما يشغّله هو: الحساسية معلومة صحية، وما بتطلع من تلفونه
/// بلا موافقته.
class OrderPersonalNotes extends StatefulWidget {
  final String businessId;
  final List<String> items;

  /// الملاحظة المختارة للإرسال، أو null.
  final String? note;

  /// null = مقفول (الطلب بينرسل هلأ).
  final void Function(String? note)? onNoteChanged;

  const OrderPersonalNotes({
    super.key,
    required this.businessId,
    required this.items,
    required this.note,
    required this.onNoteChanged,
  });

  @override
  State<OrderPersonalNotes> createState() => _OrderPersonalNotesState();
}

class _OrderPersonalNotesState extends State<OrderPersonalNotes> {
  PersonalMemory _memory = const PersonalMemory();

  @override
  void initState() {
    super.initState();
    PersonalMemoryService.revision.addListener(_load);
    _load();
  }

  @override
  void dispose() {
    PersonalMemoryService.revision.removeListener(_load);
    super.dispose();
  }

  Future<void> _load() async {
    final memory = await PersonalMemoryService().load();
    if (!mounted) return;
    setState(() => _memory = memory);
    // غيّر «ما باكل…» بعد ما اختار الإرسال: اللي بينبعت لازم يضل اللي قدامه.
    final current = dietNoteForShop(memory.diet);
    if (widget.note != null && widget.note != current) widget.onNoteChanged?.call(current);
  }

  @override
  Widget build(BuildContext context) {
    final diet = _memory.diet;
    final conflicts = dietConflicts(diet, widget.items);
    final notes = _memory.notesFor(widget.businessId);
    final shopNote = dietNoteForShop(diet);
    final allergies = diet.where((d) => d.kind == DietKind.allergy).map((d) => d.label).toList();

    final boxes = [
      for (final conflict in conflicts)
        PersonalNoteBox(text: conflict.text, icon: Icons.warning_amber_rounded, warning: conflict.fact.kind == DietKind.allergy),
      if (allergies.isNotEmpty)
        PersonalNoteBox(text: 'عندك حساسية ${allergies.join(' و')}. ما أعرف مكونات الأصناف، فتأكد من المحل قبل ما تاكل.'),
      for (final note in notes) PersonalNoteBox(text: 'ملاحظتك: ${note.text}', icon: Icons.sticky_note_2_outlined),
    ];
    if (boxes.isEmpty && shopNote == null) return const SizedBox.shrink();

    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final box in boxes) Padding(padding: const EdgeInsets.only(bottom: 6), child: box),
          if (shopNote != null)
            CheckboxListTile(
              value: widget.note != null,
              onChanged: widget.onNoteChanged == null
                  ? null
                  : (checked) => widget.onNoteChanged!(checked == true ? shopNote : null),
              contentPadding: EdgeInsets.zero,
              dense: true,
              controlAffinity: ListTileControlAffinity.leading,
              title: Text('أرسل للمحل: «$shopNote»', style: RicoText.label),
            ),
        ],
      ),
    );
  }
}
