import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../../core/providers.dart';
import '../../core/theme.dart';
import '../../core/utils/format.dart';
import '../../core/widgets/auth_image.dart';
import '../../core/widgets/common.dart';
import '../cases/case_repository.dart';
import 'attachment_actions.dart';

class DocumentsScreen extends ConsumerWidget {
  const DocumentsScreen(this.caseId, {super.key});
  final String caseId;

  Future<void> _open(BuildContext context, WidgetRef ref, Map<String, dynamic> a) async {
    try {
      final bytes = await ref.read(attachmentBytesProvider(a['id']).future);
      final f = File(p.join((await getTemporaryDirectory()).path, a['originalName'] ?? '${a['id']}.pdf'));
      await f.writeAsBytes(bytes, flush: true);
      await SharePlus.instance.share(ShareParams(files: [XFile(f.path, mimeType: a['mimeType'])]));
    } catch (e) {
      if (context.mounted) showSnack(context, 'Could not open document: $e', error: true);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(caseProvider(caseId));
    final progress = ref.watch(uploadProgressProvider);
    final c = async.value;
    return Scaffold(
      appBar: AppBar(title: const Text('Documents')),
      floatingActionButton: c?.editable == true ? FloatingActionButton.extended(onPressed: () => addDocuments(context, ref, caseId), icon: const Icon(Icons.upload_file), label: const Text('Add document')) : null,
      body: async.when(
        loading: () => const SkeletonList(),
        error: (e, _) => ErrorView(e),
        data: (c) {
          if (c == null) return const EmptyState(icon: Icons.search_off, title: 'Case not found');
          final pending = c.uploads.where((u) => u.category == 'DOCUMENT').toList();
          if (c.documents.isEmpty && pending.isEmpty) {
            return const EmptyState(icon: Icons.description_outlined, title: 'No documents yet', message: 'Upload PDFs or scans of deeds, patta, EC, approved plans and tax receipts.');
          }
          return ListView(padding: const EdgeInsets.fromLTRB(16, 16, 16, 96), children: [
            for (final u in pending)
              Card(
                child: ListTile(
                  leading: Icon(u.mime == 'application/pdf' ? Icons.picture_as_pdf_outlined : Icons.image_outlined, color: AppColors.warning),
                  title: Text(u.caption ?? u.fileName, maxLines: 1, overflow: TextOverflow.ellipsis),
                  subtitle: u.state == 'uploading' && progress[u.clientId] != null
                      ? LinearProgressIndicator(value: progress[u.clientId])
                      : Text(u.state == 'failed' ? 'Failed: ${u.error ?? ''}' : 'Waiting to upload', style: TextStyle(color: u.state == 'failed' ? AppColors.danger : null)),
                  trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                    if (u.state == 'failed')
                      IconButton(
                        tooltip: 'Retry',
                        icon: const Icon(Icons.refresh),
                        onPressed: () async {
                          await ref.read(caseRepositoryProvider).retryUpload(u.clientId);
                          if (context.mounted) await uploadIfOnline(context, ref);
                        },
                      ),
                    IconButton(
                      tooltip: 'Remove',
                      icon: const Icon(Icons.close),
                      onPressed: () async {
                        if (await confirm(context, 'Remove file?', 'It will be removed from the upload queue.', ok: 'Remove', destructive: true)) {
                          await ref.read(caseRepositoryProvider).removeUpload(u.clientId);
                        }
                      },
                    ),
                  ]),
                ),
              ),
            for (final a in c.documents)
              Card(
                child: ListTile(
                  leading: Icon(a['mimeType'] == 'application/pdf' ? Icons.picture_as_pdf_outlined : Icons.image_outlined, color: AppColors.navy),
                  title: Text(a['caption'] ?? a['originalName'] ?? 'Document', maxLines: 1, overflow: TextOverflow.ellipsis),
                  subtitle: Text('${a['originalName']} · ${fmtBytes(a['sizeBytes'] ?? 0)} · ${fmtDate(a['createdAt'])}'),
                  onTap: () => _open(context, ref, a),
                  trailing: c.editable
                      ? IconButton(
                          tooltip: 'Delete',
                          icon: const Icon(Icons.delete_outline),
                          onPressed: () async {
                            if (!await confirm(context, 'Delete document?', 'It will be removed from the case on the server.', ok: 'Delete', destructive: true)) return;
                            try {
                              await ref.read(caseRepositoryProvider).deleteAttachment(a['id'], c.id);
                            } catch (e) {
                              if (context.mounted) showSnack(context, 'Delete needs a connection: $e', error: true);
                            }
                          },
                        )
                      : null,
                ),
              ),
          ]);
        },
      ),
    );
  }
}
