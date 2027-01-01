import 'package:flutter/material.dart';
import '../models/personal_memory.dart';
import '../models/remembered_place.dart';
import '../services/memory_recall.dart';
import '../theme/app_theme.dart';
import 'chat_pill_chip.dart';

/// «رحت على مخبز الصفدي؟ كيف كان؟» فوق حقل الكتابة.
///
/// بطاقة لا فقاعة: السؤال مش جزء من المحادثة، فما يخفي شاشة الترحيب، وما
/// ينحفظ مع الكلام بلا أزراره.
class VisitCheckCard extends StatelessWidget {
  final String question;

  /// «ما رحت» أو «ما إجا»، و null لإشي أكيد صار.
  final String? didNotLabel;
  final void Function(VisitAnswer answer) onAnswer;

  const VisitCheckCard({super.key, required this.question, required this.onAnswer, this.didNotLabel});

  factory VisitCheckCard.place({
    required RememberedPlace place,
    required MemoryEvent event,
    required void Function(VisitAnswer answer) onAnswer,
  }) {
    // فتح الطريق والاتصال مش دليل وصول، فنسأل عن الاثنين. غيرهم أكيد صار.
    final unsure = event.kind == MemoryKind.directions || event.kind == MemoryKind.called;
    return VisitCheckCard(
      question: unsure
          ? 'رحت على ${place.name} ${memoryWhen(event.at)}؟ كيف كان؟'
          : event.kind == MemoryKind.ordered
              ? 'كيف كان طلبك من ${place.name}؟'
              : 'كيف كان ${place.name}؟',
      didNotLabel: unsure ? 'ما رحت' : null,
      onAnswer: onAnswer,
    );
  }

  /// بعتناله طلب بس، وما بنعرف إذا إجا فعلاً.
  factory VisitCheckCard.professional({
    required RememberedProfessional professional,
    required void Function(VisitAnswer answer) onAnswer,
  }) =>
      VisitCheckCard(
        question: 'كيف كان شغل ${professional.name} (${professional.professionLabel})؟',
        didNotLabel: 'ما جا',
        onAnswer: onAnswer,
      );

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsetsDirectional.fromSTEB(14, 6, 6, 12),
      decoration: const BoxDecoration(
        color: RicoColors.surface,
        border: Border(top: BorderSide(color: RicoColors.hairline)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Expanded(child: Text(question, style: RicoText.labelStrong)),
              IconButton(
                onPressed: () => onAnswer(VisitAnswer.dismissed),
                icon: const Icon(Icons.close_rounded, size: 18),
                tooltip: 'إغلاق',
                style: IconButton.styleFrom(foregroundColor: RicoColors.inkMuted),
              ),
            ],
          ),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              ChatPillChip(
                label: 'عجبني',
                icon: Icons.thumb_up_alt_rounded,
                emphasized: true,
                onTap: () => onAnswer(VisitAnswer.liked),
              ),
              ChatPillChip(
                label: 'ما عجبني',
                icon: Icons.thumb_down_alt_rounded,
                onTap: () => onAnswer(VisitAnswer.disliked),
              ),
              if (didNotLabel != null) ChatPillChip(label: didNotLabel!, onTap: () => onAnswer(VisitAnswer.didNotGo)),
            ],
          ),
        ],
      ),
    );
  }
}
