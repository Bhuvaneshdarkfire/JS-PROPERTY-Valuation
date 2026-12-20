import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/db/local_store.dart';
import '../../core/db/working_case.dart';
import '../../core/providers.dart';
import '../../core/theme.dart';
import '../../core/utils/format.dart';
import '../../core/widgets/common.dart';

/// Offline drafts and pending synchronization, per case, with retry and
/// manual conflict resolution.
class SyncScreen extends ConsumerWidget {
  const SyncScreen({super.key});

  static String entityLabel(Entity e) => switch (e) {
        Entity.property => 'Property / owner details',
        Entity.inspection => 'Site inspection',
        Entity.valuation => 'Valuation details',
        Entity.measurement => 'Measurement',
        Entity.drawing => 'Drawing',
      };

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final sync = ref.watch(syncControllerProvider);
    final cases = ref.watch(caseListProvider);
    final online = ref.watch(isOnlineProvider).value ?? true;
    return Scaffold(
      appBar: AppBar(title: const Text('Uploads')),
      body: Column(children: [
        if (!online) const OfflineBanner(),
        Container(
          color: Colors.white,
          padding: const EdgeInsets.all(16),
          child: Row(children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(sync.running ? (sync.stage ?? 'Sending…') : 'Last sent: ${sync.lastSyncAt == null ? 'never' : fmtDateTime(sync.lastSyncAt!.toIso8601String())}', style: const TextStyle(fontWeight: FontWeight.w600)),
                if (sync.lastReport != null) Text(sync.lastReport!.summary(), style: TextStyle(color: sync.lastReport!.ok ? AppColors.textMuted : AppColors.danger, fontSize: 13)),
              ]),
            ),
            FilledButton.icon(
              style: FilledButton.styleFrom(minimumSize: const Size(0, 48)),
              onPressed: sync.running || !online
                  ? null
                  : () async {
                      await ref.read(localStoreProvider).retryFailed();
                      final r = await ref.read(syncControllerProvider.notifier).sync();
                      if (context.mounted) showSnack(context, r.summary(), error: !r.ok);
                    },
              icon: sync.running ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white)) : const Icon(Icons.sync),
              label: const Text('Send now'),
            ),
          ]),
        ),
        const Divider(),
        Expanded(
          child: cases.when(
            loading: () => const SkeletonList(),
            error: (e, _) => ErrorView(e),
            data: (list) {
              final withWork = list.where((c) => c.hasUnsynced).toList();
              if (withWork.isEmpty) {
                return const EmptyState(icon: Icons.cloud_done_outlined, title: 'Everything sent', message: 'Work saved on the phone shows here until it reaches the office.');
              }
              return ListView(padding: const EdgeInsets.all(16), children: [for (final c in withWork) _CaseSync(c)]);
            },
          ),
        ),
      ]),
    );
  }
}

class _CaseSync extends ConsumerWidget {
  const _CaseSync(this.c);
  final WorkingCase c;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final recs = c.records.where((r) => r.state != SyncState.synced).toList();
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: SectionCard(
        title: '${c.referenceNo} · ${c.title}',
        trailing: IconButton(tooltip: 'Open case', icon: const Icon(Icons.open_in_new), onPressed: () => context.push('/case/${c.id}')),
        padding: const EdgeInsets.fromLTRB(16, 12, 8, 8),
        child: Column(children: [
          for (final r in recs)
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text('${SyncScreen.entityLabel(r.entity)}${r.deleted ? ' (deleted)' : ''}${r.data['label'] != null ? ' — ${r.data['label']}' : r.data['name'] != null ? ' — ${r.data['name']}' : ''}'),
              subtitle: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                SyncStateBadge(r.state.name),
                if (r.error != null) Text(r.error!, style: const TextStyle(color: AppColors.danger, fontSize: 12)),
                Text('Edited ${fmtDateTime(r.updatedAt.toIso8601String())}', style: const TextStyle(fontSize: 12)),
              ]),
              trailing: r.state == SyncState.conflict
                  ? FilledButton(style: FilledButton.styleFrom(backgroundColor: AppColors.danger, minimumSize: const Size(0, 40)), onPressed: () => context.push('/sync/conflict/${Uri.encodeComponent(r.localId)}'), child: const Text('Choose'))
                  : null,
            ),
          for (final u in c.uploads)
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Icon(u.mime.startsWith('image/') ? Icons.image_outlined : Icons.picture_as_pdf_outlined),
              title: Text(u.caption ?? u.fileName, maxLines: 1, overflow: TextOverflow.ellipsis),
              subtitle: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                SyncStateBadge(u.state),
                if (u.error != null) Text(u.error!, style: const TextStyle(color: AppColors.danger, fontSize: 12)),
              ]),
            ),
        ]),
      ),
    );
  }
}

/// Shows the device copy next to the server copy; the engineer chooses which to keep.
class ConflictScreen extends ConsumerWidget {
  const ConflictScreen(this.localId, {super.key});
  final String localId;

  static const _hidden = {'id', 'caseId', 'organizationId', 'engineerId', 'createdAt', 'updatedAt', 'version', 'clientId', 'clientUpdatedAt', 'previewFileId', 'baseVersion'};

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final store = ref.read(localStoreProvider);
    return FutureBuilder<LocalRecord?>(
      future: store.record(localId),
      builder: (context, snap) {
        if (!snap.hasData) return Scaffold(appBar: AppBar(title: const Text('Office changed this')), body: const SkeletonList());
        final r = snap.data!;
        final server = r.conflict ?? const <String, dynamic>{};
        final keys = {...r.data.keys, ...server.keys}.where((k) => !_hidden.contains(k)).toList()..sort();
        String show(Object? v) => v == null ? '—' : v is List || v is Map ? (v is List ? '${v.length} item(s)' : 'Edited') : v.toString();
        final differing = keys.where((k) => r.data.containsKey(k) && show(r.data[k]) != show(server[k])).toList();
        return Scaffold(
          appBar: AppBar(title: const Text('Office changed this')),
          body: ListView(padding: const EdgeInsets.all(16), children: [
            Text(SyncScreen.entityLabel(r.entity), style: AppText.headlineMd),
            const SizedBox(height: 6),
            Text(
              server.isEmpty ? 'The office removed or changed this after it came to your phone. Your work is safe — choose which copy to keep.' : 'The office changed this (version ${server['version']}) after you edited it on your phone. Your work is safe — choose which copy to keep.',
              style: const TextStyle(color: AppColors.textMuted),
            ),
            const SizedBox(height: 16),
            Table(
              border: TableBorder.all(color: AppColors.border),
              columnWidths: const {0: FlexColumnWidth(2), 1: FlexColumnWidth(3), 2: FlexColumnWidth(3)},
              children: [
                const TableRow(decoration: BoxDecoration(color: AppColors.background), children: [
                  Padding(padding: EdgeInsets.all(8), child: Text('Field', style: TextStyle(fontWeight: FontWeight.w700))),
                  Padding(padding: EdgeInsets.all(8), child: Text('On my phone', style: TextStyle(fontWeight: FontWeight.w700))),
                  Padding(padding: EdgeInsets.all(8), child: Text('Office copy', style: TextStyle(fontWeight: FontWeight.w700))),
                ]),
                for (final k in (differing.isEmpty ? keys : differing))
                  TableRow(children: [
                    Padding(padding: const EdgeInsets.all(8), child: Text(humanize(k.replaceAllMapped(RegExp(r'([a-z])([A-Z])'), (m) => '${m[1]}_${m[2]}')))),
                    Padding(padding: const EdgeInsets.all(8), child: Text(show(r.data[k]), style: const TextStyle(color: AppColors.info))),
                    Padding(padding: const EdgeInsets.all(8), child: Text(show(server[k]), style: const TextStyle(color: AppColors.warning))),
                  ]),
              ],
            ),
            const SizedBox(height: 24),
            FilledButton.icon(
              onPressed: () async {
                await store.resolveKeepMine(localId);
                ref.read(dataRevisionProvider.notifier).bump();
                if (context.mounted) {
                  showSnack(context, 'Your copy will replace the office copy when it is sent');
                  Navigator.pop(context);
                }
              },
              icon: const Icon(Icons.phone_android),
              label: const Text('Keep mine'),
            ),
            const SizedBox(height: 10),
            OutlinedButton.icon(
              onPressed: () async {
                if (!await confirm(context, 'Use office copy?', 'Your changes to this item on this phone will be lost.', ok: 'Use office copy', destructive: true)) return;
                await store.resolveUseServer(localId);
                ref.read(dataRevisionProvider.notifier).bump();
                if (context.mounted) Navigator.pop(context);
              },
              icon: const Icon(Icons.cloud_outlined),
              label: const Text('Use office copy'),
            ),
          ]),
        );
      },
    );
  }
}
