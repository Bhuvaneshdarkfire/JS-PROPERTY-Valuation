import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter_image_compress/flutter_image_compress.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:uuid/uuid.dart';

import '../../core/config.dart';
import '../../core/providers.dart';
import '../../core/utils/format.dart';
import '../../core/widgets/common.dart';
import '../cases/case_repository.dart';

/// Copies picked/captured files into app storage (so they survive until uploaded).
Future<Directory> _uploadDir() async {
  final d = Directory(p.join((await getApplicationDocumentsDirectory()).path, 'pending_uploads'));
  await d.create(recursive: true);
  return d;
}

/// Compressed copy of a picked/captured image in app storage, with what was done to it.
class PreparedImage {
  const PreparedImage(this.path, this.originalSize, this.compression);
  final String path;
  final int? originalSize;
  final String compression;
}

Future<PreparedImage> prepareImage(XFile x) async {
  final dir = await _uploadDir();
  final out = p.join(dir.path, '${const Uuid().v4()}.jpg');
  int? original;
  try {
    original = await x.length();
  } catch (_) {}
  XFile? res;
  try {
    res = await FlutterImageCompress.compressAndGetFile(
      x.path, out,
      quality: AppConfig.jpegQuality,
      minWidth: AppConfig.maxImageDimension,
      minHeight: AppConfig.maxImageDimension,
      format: CompressFormat.jpeg,
      keepExif: false,
    );
  } catch (_) {
    res = null; // keep the original rather than lose the photo
  }
  if (res != null) return PreparedImage(res.path, original, 'jpeg q${AppConfig.jpegQuality} max ${AppConfig.maxImageDimension}px');
  return PreparedImage((await File(x.path).copy(out)).path, original, 'original');
}

/// Pick PDF/image documents and queue them.
Future<void> addDocuments(BuildContext context, WidgetRef ref, String caseId) async {
  final files = await FilePicker.pickFiles(type: FileType.custom, allowedExtensions: const ['pdf', 'jpg', 'jpeg', 'png']);
  if (files.isEmpty || !context.mounted) return;
  final maxBytes = ref.read(formDefsProvider).value?.maxUploadBytes ?? 15 * 1024 * 1024;
  final caption = await _askCaption(context);
  if (caption == null) return;
  final dir = await _uploadDir();
  var skipped = 0;
  for (final f in files) {
    // Read through XFile so Android content:// URIs work as well as file paths.
    final size = await f.xFile.length();
    if (size > maxBytes) {
      skipped++;
      continue;
    }
    final ext = p.extension(f.name).toLowerCase();
    final mime = ext == '.pdf' ? 'application/pdf' : ext == '.png' ? 'image/png' : 'image/jpeg';
    final dest = p.join(dir.path, '${const Uuid().v4()}$ext');
    await f.xFile.saveTo(dest);
    await ref.read(caseRepositoryProvider).queueUpload(caseId: caseId, filePath: dest, fileName: f.name, mime: mime, category: 'DOCUMENT', caption: caption.isEmpty ? null : caption);
  }
  if (!context.mounted) return;
  if (skipped > 0) showSnack(context, '$skipped file(s) skipped: larger than ${fmtBytes(maxBytes)} or unreadable', error: true);
  await uploadIfOnline(context, ref);
}

Future<String?> _askCaption(BuildContext context) {
  final t = TextEditingController();
  return showDialog<String>(
    context: context,
    builder: (c) => AlertDialog(
      title: const Text('Description'),
      content: TextField(controller: t, maxLength: 300, decoration: const InputDecoration(hintText: 'e.g. Sale deed copy (optional)')),
      actions: [TextButton(onPressed: () => Navigator.pop(c), child: const Text('Cancel')), FilledButton(onPressed: () => Navigator.pop(c, t.text.trim()), child: const Text('Add'))],
    ),
  );
}

/// Starts a sync (which uploads queued files) when a connection is available.
Future<void> uploadIfOnline(BuildContext context, WidgetRef ref) async {
  if (ref.read(isOnlineProvider).value == false) {
    showSnack(context, 'Saved on phone. Photos will send when internet returns.');
    return;
  }
  final r = await ref.read(syncControllerProvider.notifier).sync();
  if (context.mounted && !r.ok) showSnack(context, r.summary(), error: true);
}
