import 'package:flutter/material.dart';
import '../services/auth_service.dart' show AuthException;
import '../services/auth_store.dart';
import '../services/moderation_service.dart';
import '../theme/app_theme.dart';

/// نتيجة ورقة البلاغ، عشان الشاشة تعرف هل تشيل البطاقة من النتائج.
enum ReportOutcome {
  /// أُغلقت بلا شيء.
  none,

  /// وصل البلاغ وتبقى البطاقة ظاهرة لحد ما يراجعها موظف.
  reported,

  /// حُظر الشخص (أو أُخفيت بطاقته فوراً) — ما لازم تبقى بالنتائج.
  removed,
}

/// ورقة "أبلغ عن هذي البطاقة".
///
/// سبب + ملاحظة اختيارية + خيار حظر الشخص في نفس الورقة. الاثنان معاً عن
/// قصد: من يرى بطاقة مسيئة يريد شيئين في نفس اللحظة — أن تُراجَع، وألا
/// يراها هو مرة ثانية — وفصلهما في مكانين يجعل أحدهما لا يُستخدم.
///
/// البلاغ متاح للزائر، والحظر يحتاج حساباً (مربوط بشخص بعينه)، فالخيار
/// يظهر فقط لمن سجّل دخوله.
Future<ReportOutcome> showReportSheet(
  BuildContext context, {
  required String targetType,
  required String targetId,
  required String targetName,
}) async {
  final result = await showModalBottomSheet<ReportOutcome>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    barrierColor: RicoColors.ink.withValues(alpha: 0.42),
    builder: (_) => _ReportSheet(targetType: targetType, targetId: targetId, targetName: targetName),
  );
  return result ?? ReportOutcome.none;
}

class _ReportSheet extends StatefulWidget {
  final String targetType;
  final String targetId;
  final String targetName;

  const _ReportSheet({required this.targetType, required this.targetId, required this.targetName});

  @override
  State<_ReportSheet> createState() => _ReportSheetState();
}

class _ReportSheetState extends State<_ReportSheet> {
  final ModerationService _service = ModerationService();
  final TextEditingController _noteController = TextEditingController();

  List<ReportReason> _reasons = const [];
  String? _selected;
  bool _alsoBlock = false;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _loadReasons();
  }

  @override
  void dispose() {
    _noteController.dispose();
    super.dispose();
  }

  Future<void> _loadReasons() async {
    final reasons = await _service.reasons();
    if (mounted) setState(() => _reasons = reasons);
  }

  Future<void> _submit() async {
    final reason = _selected;
    if (_busy || reason == null) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _busy = true;
      _error = null;
    });

    try {
      final token = AuthStore.instance.token;
      final hidden = await _service.report(
        targetType: widget.targetType,
        targetId: widget.targetId,
        reason: reason,
        note: _noteController.text,
        token: token,
      );

      // الحظر بعد البلاغ لا قبله: لو فشل الحظر يبقى البلاغ واصلاً، وهو
      // الأهم — البلاغ يحمي بقية الناس والحظر يحمي شخصاً واحداً.
      var blocked = false;
      if (_alsoBlock && token != null && widget.targetType == 'professional') {
        try {
          await _service.block(token: token, customerId: widget.targetId);
          blocked = true;
        } catch (_) {
          // نُكمل: البلاغ نجح، والحظر يقدر يعيده من ورقة الحساب.
        }
      }

      if (!mounted) return;
      Navigator.of(context).pop(hidden || blocked ? ReportOutcome.removed : ReportOutcome.reported);
    } on AuthException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } catch (_) {
      if (mounted) setState(() => _error = 'ما قدرنا نرسل البلاغ، حاول مرة ثانية.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final signedIn = AuthStore.instance.isSignedIn;

    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: Container(
        decoration: const BoxDecoration(
          color: RicoColors.canvas,
          borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
        ),
        child: SafeArea(
          top: false,
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 10, 20, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Center(
                  child: Container(
                    width: 42,
                    height: 4,
                    decoration: BoxDecoration(
                      color: RicoColors.hairlineStrong,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
                const SizedBox(height: 18),
                Row(
                  children: [
                    const Icon(Icons.flag_outlined, size: 20, color: RicoColors.danger),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text('أبلغ عن ${widget.targetName}', style: RicoText.title),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  'نراجع كل بلاغ خلال ٢٤ ساعة. البطاقة اللي يبلّغ عنها أكثر من شخص تختفي من النتائج فوراً.',
                  style: RicoText.caption.copyWith(height: 1.6),
                ),
                const SizedBox(height: 16),

                if (_reasons.isEmpty)
                  const Center(child: Padding(padding: EdgeInsets.all(12), child: CircularProgressIndicator()))
                else
                  for (final reason in _reasons)
                    _ReasonTile(
                      reason: reason,
                      selected: _selected == reason.slug,
                      onTap: _busy ? null : () => setState(() => _selected = reason.slug),
                    ),

                const SizedBox(height: 12),
                TextField(
                  controller: _noteController,
                  enabled: !_busy,
                  maxLines: 3,
                  maxLength: 500,
                  textInputAction: TextInputAction.newline,
                  decoration: const InputDecoration(
                    labelText: 'تفاصيل (اختياري)',
                    hintText: 'وش اللي صار بالضبط؟',
                    alignLabelWithHint: true,
                  ),
                ),

                if (signedIn && widget.targetType == 'professional')
                  CheckboxListTile(
                    value: _alsoBlock,
                    onChanged: _busy ? null : (v) => setState(() => _alsoBlock = v ?? false),
                    contentPadding: EdgeInsets.zero,
                    controlAffinity: ListTileControlAffinity.leading,
                    activeColor: RicoColors.danger,
                    title: const Text('احظره كمان', style: RicoText.body),
                    subtitle: Text(
                      'ما يظهر لك بالنتائج، وما توصله طلباتك.',
                      style: RicoText.caption,
                    ),
                  ),

                if (_error != null) ...[
                  const SizedBox(height: 10),
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: const BoxDecoration(
                      color: RicoColors.dangerTint,
                      borderRadius: RicoRadii.controlR,
                    ),
                    child: Row(
                      children: [
                        const Icon(Icons.error_outline_rounded, size: 17, color: RicoColors.danger),
                        const SizedBox(width: 9),
                        Expanded(
                          child: Text(
                            _error!,
                            style: RicoText.caption.copyWith(color: RicoColors.danger, height: 1.55),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],

                const SizedBox(height: 14),
                FilledButton(
                  onPressed: _busy || _selected == null ? null : _submit,
                  style: FilledButton.styleFrom(
                    backgroundColor: RicoColors.danger,
                    minimumSize: const Size(0, 50),
                  ),
                  child: _busy
                      ? const SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(strokeWidth: 2.2, color: Colors.white),
                        )
                      : const Text('أرسل البلاغ'),
                ),
                TextButton(
                  onPressed: _busy ? null : () => Navigator.of(context).pop(ReportOutcome.none),
                  child: const Text('رجوع'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ReasonTile extends StatelessWidget {
  final ReportReason reason;
  final bool selected;
  final VoidCallback? onTap;

  const _ReasonTile({required this.reason, required this.selected, this.onTap});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: selected ? RicoColors.dangerTint : RicoColors.surface,
        borderRadius: RicoRadii.controlR,
        child: InkWell(
          onTap: onTap,
          borderRadius: RicoRadii.controlR,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
            decoration: BoxDecoration(
              borderRadius: RicoRadii.controlR,
              border: Border.all(
                color: selected ? RicoColors.danger : RicoColors.hairline,
                width: selected ? 1.4 : 1,
              ),
            ),
            child: Row(
              children: [
                Icon(
                  selected ? Icons.radio_button_checked_rounded : Icons.radio_button_unchecked_rounded,
                  size: 19,
                  color: selected ? RicoColors.danger : RicoColors.inkMuted,
                ),
                const SizedBox(width: 10),
                Expanded(child: Text(reason.label, style: RicoText.body)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
