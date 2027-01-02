import 'package:flutter/material.dart';
import '../models/personal_memory.dart';
import '../models/remembered_place.dart';
import '../services/memory_recall.dart';
import '../services/personal_memory_service.dart';
import '../services/place_memory_service.dart';
import '../theme/app_theme.dart';
import 'diet_notice.dart';
import 'rico_surfaces.dart';

/// صف وسوم بطاقة المكان، وأوله «طلبت منه امبارح» إذا كان بالذاكرة — فيعرف
/// العميل محله بين النتائج بلا ما يسأل. يتحدّث لحاله مع أي تعامل جديد.
class RememberedMetaRow extends StatefulWidget {
  final String placeId;
  final List<Widget> chips;

  const RememberedMetaRow({super.key, required this.placeId, required this.chips});

  @override
  State<RememberedMetaRow> createState() => _RememberedMetaRowState();
}

class _RememberedMetaRowState extends State<RememberedMetaRow> {
  RememberedPlace? _known;
  List<PlaceNote> _notes = const [];

  @override
  void initState() {
    super.initState();
    PlaceMemoryService.revision.addListener(_load);
    PersonalMemoryService.revision.addListener(_load);
    _load();
  }

  @override
  void didUpdateWidget(RememberedMetaRow old) {
    super.didUpdateWidget(old);
    if (old.placeId != widget.placeId) _load();
  }

  @override
  void dispose() {
    PlaceMemoryService.revision.removeListener(_load);
    PersonalMemoryService.revision.removeListener(_load);
    super.dispose();
  }

  Future<void> _load() async {
    final id = widget.placeId;
    final known = await PlaceMemoryService().find(id);
    final notes = (await PersonalMemoryService().load()).notesFor(id);
    if (!mounted || id != widget.placeId) return;
    setState(() {
      _known = known;
      _notes = notes;
    });
  }

  @override
  Widget build(BuildContext context) {
    final known = _known;
    final row = Wrap(
      spacing: 6,
      runSpacing: 6,
      children: [
        if (known != null)
          MetaChip(
            icon: switch (known.opinion) {
              PlaceOpinion.liked => Icons.thumb_up_alt_rounded,
              PlaceOpinion.disliked => Icons.thumb_down_alt_rounded,
              null => Icons.history_rounded,
            },
            label: memoryChipLabel(known.events.first, opinion: known.opinion),
            tone: known.opinion == PlaceOpinion.disliked ? RicoColors.danger : RicoColors.primaryDeep,
          ),
        ...widget.chips,
      ],
    );
    if (_notes.isEmpty) return row;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        row,
        for (final note in _notes)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: PersonalNoteBox(text: 'ملاحظتك: ${note.text}', icon: Icons.sticky_note_2_outlined),
          ),
      ],
    );
  }
}
