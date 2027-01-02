import 'package:flutter/material.dart';
import '../services/auth_service.dart' show AuthException;
import '../services/auth_store.dart';
import '../services/moderation_service.dart';
import '../theme/app_theme.dart';

/// قائمة من حظرتهم، مع فكّ الحظر.
///
/// شرط App Store رقم 1.2 يطلب وسيلة حظر، وآبل تتحقق من الوسيلة المعاكسة
/// كمان: حظر بلا طريقة لفكّه ليس خياراً بل فخّاً.
class BlockedPeopleScreen extends StatefulWidget {
  const BlockedPeopleScreen({super.key});

  @override
  State<BlockedPeopleScreen> createState() => _BlockedPeopleScreenState();
}

class _BlockedPeopleScreenState extends State<BlockedPeopleScreen> {
  final ModerationService _service = ModerationService();

  List<BlockedPerson>? _people;
  String? _error;
  final Set<String> _busyIds = {};

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final token = AuthStore.instance.token;
    if (token == null) {
      setState(() => _error = 'انتهت جلستك، سجّل دخولك من جديد.');
      return;
    }

    setState(() => _error = null);
    try {
      final people = await _service.listBlocks(token);
      if (mounted) setState(() => _people = people);
    } on AuthException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } catch (_) {
      if (mounted) setState(() => _error = 'ما قدرنا نجيب القائمة، حاول مرة ثانية.');
    }
  }

  Future<void> _unblock(BlockedPerson person) async {
    final token = AuthStore.instance.token;
    if (token == null || _busyIds.contains(person.customerId)) return;

    setState(() => _busyIds.add(person.customerId));
    try {
      await _service.unblock(token: token, customerId: person.customerId);
      if (mounted) {
        setState(() => _people = _people?.where((p) => p.customerId != person.customerId).toList());
      }
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('ما قدرنا نفكّ الحظر، حاول مرة ثانية.')),
      );
    } finally {
      if (mounted) setState(() => _busyIds.remove(person.customerId));
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: RicoColors.canvas,
      appBar: AppBar(title: const Text('المحظورون')),
      body: RefreshIndicator(onRefresh: _load, child: _buildBody()),
    );
  }

  Widget _buildBody() {
    if (_error != null) {
      return ListView(
        padding: const EdgeInsets.all(20),
        children: [
          Text(_error!, style: RicoText.body.copyWith(color: RicoColors.danger)),
          const SizedBox(height: 12),
          FilledButton(onPressed: _load, child: const Text('أعد المحاولة')),
        ],
      );
    }

    final people = _people;
    if (people == null) return const Center(child: CircularProgressIndicator());

    if (people.isEmpty) {
      return ListView(
        padding: const EdgeInsets.fromLTRB(20, 60, 20, 20),
        children: [
          const Icon(Icons.block_rounded, size: 44, color: RicoColors.inkMuted),
          const SizedBox(height: 14),
          Text('ما حظرت أحداً', style: RicoText.title, textAlign: TextAlign.center),
          const SizedBox(height: 8),
          Text(
            'تقدر تحظر أي شخص من بطاقته: زر الإبلاغ ← «احظره كمان».',
            style: RicoText.caption.copyWith(height: 1.6),
            textAlign: TextAlign.center,
          ),
        ],
      );
    }

    return ListView.separated(
      padding: const EdgeInsets.all(16),
      itemCount: people.length,
      separatorBuilder: (_, __) => const SizedBox(height: 10),
      itemBuilder: (context, index) {
        final person = people[index];
        final busy = _busyIds.contains(person.customerId);

        return Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          decoration: BoxDecoration(
            color: RicoColors.surface,
            borderRadius: RicoRadii.cardR,
            border: Border.all(color: RicoColors.hairline),
          ),
          child: Row(
            children: [
              const Icon(Icons.person_off_outlined, size: 20, color: RicoColors.inkMuted),
              const SizedBox(width: 10),
              Expanded(child: Text(person.name, style: RicoText.body)),
              TextButton(
                onPressed: busy ? null : () => _unblock(person),
                child: busy
                    ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                    : const Text('فكّ الحظر'),
              ),
            ],
          ),
        );
      },
    );
  }
}
