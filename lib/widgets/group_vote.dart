import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';
import '../models/place_result.dart';
import '../services/vote_service.dart';
import '../theme/app_theme.dart';
import 'chat_pill_chip.dart';

/// أنواع بينطلع عليها مع الأصحاب. صيدلية أو محطة بنزين ما بينصوّت عليها.
const Set<String> _outings = {'restaurant', 'cafe', 'sweets', 'bakery', 'park', 'cinema', 'amusement', 'mall'};

bool canVoteOn(String? categorySlug, List<PlaceResult> places) => _outings.contains(categorySlug) && places.length > 1;

/// «خلّي أصحابي يختاروا»: رابط تصويت على أول كم محل، ينبعت بواتساب، والنتيجة
/// بتبين هون.
class GroupVoteBar extends StatefulWidget {
  final List<PlaceResult> places;
  const GroupVoteBar({super.key, required this.places});

  @override
  State<GroupVoteBar> createState() => _GroupVoteBarState();
}

class _GroupVoteBarState extends State<GroupVoteBar> {
  final VoteService _service = VoteService();
  late GroupVote? _vote = VoteService.startedFor(widget.places);
  bool _busy = false;
  String? _note;

  Future<void> _start() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _note = 'أجهّز الرابط…';
    });
    final vote = await _service.start(widget.places);
    if (!mounted) return;
    setState(() {
      _busy = false;
      _vote = vote;
      _note = vote == null ? 'ما ضبط التصويت الحين، جرّب كمان شوي.' : null;
    });
    if (vote != null) await _share();
  }

  Future<void> _share() async {
    final text = 'وين نروح؟ صوّتوا هنا 👇\n${_vote!.url}';
    var opened = false;
    try {
      opened = await launchUrl(Uri.https('wa.me', '/', {'text': text}), mode: LaunchMode.externalApplication);
    } catch (_) {
      // بلا واتساب ولا متصفح: النسخ تحت بيكفي.
    }
    if (!opened) await _copy();
  }

  Future<void> _copy() async {
    await Clipboard.setData(ClipboardData(text: _vote!.url));
    if (mounted) setState(() => _note = 'نسخت الرابط، أرسله لأصحابك.');
  }

  Future<void> _showTally() async {
    if (_busy) return;
    setState(() => _busy = true);
    final tally = await _service.tally(_vote!);
    if (!mounted) return;
    setState(() {
      _busy = false;
      _note = tally?.summary ?? 'ما قدرت أجيب النتيجة الحين. إذا مر عليه 3 أيام يكون خلص.';
    });
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: _vote == null
              ? [ChatPillChip(label: 'خلّي أصحابي يختارون', icon: Icons.how_to_vote_rounded, emphasized: true, onTap: _start)]
              : [
                  ChatPillChip(label: 'وش صار بالتصويت؟', icon: Icons.how_to_vote_rounded, emphasized: true, onTap: _showTally),
                  ChatPillChip(label: 'أرسله مرة ثانية', icon: Icons.send_rounded, onTap: _share),
                  ChatPillChip(label: 'انسخ الرابط', icon: Icons.copy_rounded, onTap: _copy),
                ],
        ),
        if (_note != null) ...[
          const SizedBox(height: 6),
          Text(_note!, style: RicoText.caption.copyWith(height: 1.5)),
        ],
      ],
    );
  }
}
