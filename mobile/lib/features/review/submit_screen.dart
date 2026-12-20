import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/api/api_exception.dart';
import '../../core/providers.dart';
import '../../core/theme.dart';
import '../../core/widgets/common.dart';
import '../cases/case_repository.dart';

class SubmitScreen extends ConsumerStatefulWidget {
  const SubmitScreen(this.caseId, {super.key});
  final String caseId;
  @override
  ConsumerState<SubmitScreen> createState() => _SubmitScreenState();
}

class _SubmitScreenState extends ConsumerState<SubmitScreen> {
  final _comment = TextEditingController();
  bool _confirmed = false, _busy = false;
  List<String> _problems = const [];
  String? _error;

  Future<void> _submit() async {
    final c = ref.read(caseProvider(widget.caseId)).value;
    if (c == null) return;
    setState(() {
      _busy = true;
      _error = null;
      _problems = const [];
    });
    try {
      await ref.read(caseRepositoryProvider).submit(c, comment: _comment.text);
      if (!mounted) return;
      showSnack(context, 'Case submitted for review');
      context.go('/case/${c.id}');
    } on ApiException catch (e) {
      setState(() {
        _error = e.message;
        _problems = e.detailMessages;
      });
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = ref.watch(caseProvider(widget.caseId)).value;
    final online = ref.watch(isOnlineProvider).value ?? true;
    final resubmit = c?.status == 'CORRECTION_REQUIRED';
    final sync = ref.watch(syncControllerProvider);
    return Scaffold(
      appBar: AppBar(title: Text(resubmit ? 'Resubmit case' : 'Submit case')),
      body: c == null
          ? const SkeletonList()
          : ListView(padding: const EdgeInsets.all(16), children: [
              if (!online) const Padding(padding: EdgeInsets.only(bottom: 12), child: OfflineBanner()),
              SectionCard(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(c.referenceNo, style: AppText.mono.copyWith(color: AppColors.graphite)),
                const SizedBox(height: 4),
                Text(c.title, style: AppText.titleLg),
                const SizedBox(height: 12),
                Text(
                  resubmit
                      ? 'Your fixes will go to the office. Say briefly what you changed.'
                      : 'After sending, the case is locked until the office approves it or asks for a fix.',
                  style: const TextStyle(color: AppColors.textMuted),
                ),
              ])),
              const SizedBox(height: 12),
              TextField(
                controller: _comment,
                maxLines: 4,
                maxLength: 2000,
                decoration: InputDecoration(labelText: resubmit ? 'Notes on corrections' : 'Note to reviewer (optional)'),
              ),
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                value: _confirmed,
                onChanged: (v) => setState(() => _confirmed = v ?? false),
                title: const Text('I confirm that this inspection was carried out by me and the information is accurate to the best of my knowledge.'),
              ),
              if (_error != null) ...[
                const SizedBox(height: 8),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(color: AppColors.errorContainer, borderRadius: BorderRadius.circular(14)),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(_error!, style: const TextStyle(color: AppColors.danger, fontWeight: FontWeight.w600)),
                    for (final p in _problems) Text('• $p', style: const TextStyle(color: AppColors.danger)),
                  ]),
                ),
              ],
              const SizedBox(height: 16),
              if (_busy && sync.running) Padding(padding: const EdgeInsets.only(bottom: 8), child: Text(sync.stage ?? 'Syncing…', style: const TextStyle(color: AppColors.textMuted))),
              FilledButton.icon(
                onPressed: _busy || !_confirmed || !online ? null : _submit,
                icon: _busy ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white)) : const Icon(Icons.send),
                label: Text(resubmit ? 'Send fixes to office ✓' : 'Submit Case ✓'),
              ),
              if (!online) const Padding(padding: EdgeInsets.only(top: 8), child: Text('Submission needs an internet connection. Your work stays saved on the phone.', textAlign: TextAlign.center, style: TextStyle(color: AppColors.textMuted))),
            ]),
    );
  }
}
