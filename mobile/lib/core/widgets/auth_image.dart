import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../providers.dart';
import '../theme.dart';

/// Fetches attachment bytes through the authenticated API (files are never
/// public) and caches them on disk for offline viewing.
final attachmentBytesProvider = FutureProvider.family<Uint8List, String>((ref, id) async {
  final dir = Directory(p.join((await getApplicationCacheDirectory()).path, 'attachments'));
  final file = File(p.join(dir.path, id));
  if (await file.exists()) return file.readAsBytes();
  final bytes = Uint8List.fromList(await ref.read(apiClientProvider).getBytes('/attachments/$id/content'));
  await dir.create(recursive: true);
  await file.writeAsBytes(bytes, flush: true);
  return bytes;
});

class AuthImage extends ConsumerWidget {
  const AuthImage(this.attachmentId, {super.key, this.fit = BoxFit.cover, this.cacheWidth});
  final String attachmentId;
  final BoxFit fit;
  /// Decode at this pixel width (thumbnails) instead of the full photo.
  final int? cacheWidth;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final bytes = ref.watch(attachmentBytesProvider(attachmentId));
    return bytes.when(
      data: (b) => Image.memory(b, fit: fit, gaplessPlayback: true, cacheWidth: cacheWidth, errorBuilder: (_, _, _) => const _Placeholder(Icons.broken_image_outlined)),
      loading: () => const _Placeholder(Icons.image_outlined),
      error: (_, _) => const _Placeholder(Icons.cloud_off),
    );
  }
}

class _Placeholder extends StatelessWidget {
  const _Placeholder(this.icon);
  final IconData icon;
  @override
  Widget build(BuildContext context) => Container(color: AppColors.sandLight, alignment: Alignment.center, child: Icon(icon, color: AppColors.textMuted));
}

/// Deletes the on-disk attachment cache.
final attachmentCacheClearer = FutureProvider.autoDispose<void>((ref) async {
  final dir = Directory(p.join((await getApplicationCacheDirectory()).path, 'attachments'));
  if (await dir.exists()) await dir.delete(recursive: true);
  ref.invalidate(attachmentBytesProvider);
});
