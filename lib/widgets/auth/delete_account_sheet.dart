import 'package:flutter/material.dart';
import '../../services/auth_service.dart';
import '../../services/auth_store.dart';
import '../../theme/app_theme.dart';

/// ورقة تأكيد حذف الحساب.
///
/// شرط App Store رقم 5.1.1(v): الحساب المنشأ داخل التطبيق لازم ينحذف من
/// داخله — لا رابط موقع ولا رسالة دعم. وهذي الورقة هي كل الاحتكاك: خطوة
/// واحدة تقول بالضبط وش ينحذف ووش يبقى، وكتابة كلمة للتأكيد.
///
/// كتابة "حذف" لا مجرد زر "متأكد؟": الحذف فوري وما له تراجع، والزر وحده
/// يُضغط بالغلط من جيب. لكنها خطوة واحدة لا سلسلة — المراجع في آبل يرفض
/// التطبيق إذا صار الحذف متاهة.
///
/// يرجّع true إذا انحذف الحساب فعلاً.
Future<bool> showDeleteAccountSheet(BuildContext context) async {
  final result = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    barrierColor: RicoColors.ink.withValues(alpha: 0.42),
    builder: (_) => const _DeleteAccountSheet(),
  );
  return result ?? false;
}

const List<String> _removed = [
  'حسابك واسمك وبريدك ورقمك وكل بيانات دخولك',
  'بطاقتك المهنية وصورتك وسيرتك الذاتية',
  'كل الطلبات المهنية اللي أرسلتها أو وصلتك',
  'كل جلساتك على كل الأجهزة',
];

const List<String> _kept = [
  'طلبات الشراء تبقى عند المحل كسجل بيع — بلا اسمك ولا رقمك ولا أي ربط فيك',
  'أي طلب لسه ما خلص ينلغي، عشان ما يبقى محل ينتظرك',
];

class _DeleteAccountSheet extends StatefulWidget {
  const _DeleteAccountSheet();

  @override
  State<_DeleteAccountSheet> createState() => _DeleteAccountSheetState();
}

class _DeleteAccountSheetState extends State<_DeleteAccountSheet> {
  static const String _confirmWord = 'حذف';

  final TextEditingController _controller = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _controller.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  bool get _confirmed => _controller.text.trim() == _confirmWord;

  Future<void> _delete() async {
    if (_busy || !_confirmed) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _busy = true;
      _error = null;
    });

    try {
      await AuthStore.instance.deleteAccount();
      if (mounted) Navigator.of(context).pop(true);
    } on AuthException catch (e) {
      // ما نغلق الورقة: الحساب ما انحذف، والمستخدم لازم يعرف ويعيد المحاولة.
      if (mounted) setState(() => _error = e.message);
    } catch (_) {
      if (mounted) setState(() => _error = 'ما قدرنا نحذف الحساب الحين، حاول مرة ثانية.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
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
                    const Icon(Icons.delete_forever_rounded, size: 22, color: RicoColors.danger),
                    const SizedBox(width: 8),
                    const Expanded(child: Text('حذف الحساب', style: RicoText.title)),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  'الحذف فوري وما له تراجع. ما فيه فترة سماح ولا إيقاف مؤقت — تسجيل دخول بعدها يعني حساباً جديداً من الصفر.',
                  style: RicoText.caption.copyWith(height: 1.6),
                ),
                const SizedBox(height: 16),

                _Block(
                  title: 'ينحذف نهائياً',
                  icon: Icons.close_rounded,
                  color: RicoColors.danger,
                  tint: RicoColors.dangerTint,
                  items: _removed,
                ),
                const SizedBox(height: 10),
                _Block(
                  title: 'يبقى',
                  icon: Icons.info_outline_rounded,
                  color: RicoColors.inkMuted,
                  tint: RicoColors.surface,
                  items: _kept,
                ),

                const SizedBox(height: 16),
                Text('اكتب «$_confirmWord» للتأكيد:', style: RicoText.body),
                const SizedBox(height: 8),
                TextField(
                  controller: _controller,
                  enabled: !_busy,
                  autocorrect: false,
                  textInputAction: TextInputAction.done,
                  onSubmitted: (_) => _delete(),
                  decoration: const InputDecoration(hintText: 'حذف'),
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
                  onPressed: _busy || !_confirmed ? null : _delete,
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
                      : const Text('احذف حسابي نهائياً'),
                ),
                TextButton(
                  onPressed: _busy ? null : () => Navigator.of(context).pop(false),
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

class _Block extends StatelessWidget {
  final String title;
  final IconData icon;
  final Color color;
  final Color tint;
  final List<String> items;

  const _Block({
    required this.title,
    required this.icon,
    required this.color,
    required this.tint,
    required this.items,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: tint,
        borderRadius: RicoRadii.cardR,
        border: Border.all(color: RicoColors.hairline),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: RicoText.bodyStrong.copyWith(color: color)),
          const SizedBox(height: 8),
          for (final item in items)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(icon, size: 15, color: color),
                  const SizedBox(width: 8),
                  Expanded(child: Text(item, style: RicoText.caption.copyWith(height: 1.6))),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
