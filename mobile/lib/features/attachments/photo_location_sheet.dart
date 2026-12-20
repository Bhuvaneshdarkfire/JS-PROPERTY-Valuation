import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart' show DateFormat;
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../../core/api/api_exception.dart';
import '../../core/catalog.dart';
import '../../core/location/geo.dart';
import '../../core/location/location_fix.dart';
import '../../core/location/photo_stamp.dart';
import '../../core/providers.dart';
import '../../core/theme.dart';
import '../../core/widgets/auth_image.dart';
import '../../core/widgets/common.dart';
import '../location/location_widgets.dart';
import 'photo_model.dart';

const _sourceLabels = {'GPS': 'Device GPS', 'EXIF': 'Imported EXIF', 'OCR': 'Read from photo text (unverified)', 'MAP': 'Map correction', 'NETWORK': 'Network', 'FUSED': 'Device (fused)'};

/// Stamp content for a photo, built only from its stored values.
StampData stampFor(PhotoItem ph, {required String company, String? ticket, String? financeCompany}) => StampData(
      company: company,
      ticket: ticket,
      financeCompany: financeCompany,
      category: Catalog.current.category(ph.category)?.label,
      latitude: ph.latitude,
      longitude: ph.longitude,
      accuracyM: ph.gpsAccuracy,
      address: addressLine(ph.address),
      place: placeTitle(ph.address),
      addressLate: ph.addressLate,
      capturedAt: DateTime.tryParse(ph.capturedAt ?? ''),
      headingDeg: ph.headingDeg,
      source: ph.locationSource,
    );

Future<void> showPhotoLocation(BuildContext context, WidgetRef ref, String caseId, PhotoItem ph) => showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => PhotoLocationSheet(caseId: caseId, photo: ph),
    );

class PhotoLocationSheet extends ConsumerWidget {
  const PhotoLocationSheet({super.key, required this.caseId, required this.photo});
  final String caseId;
  final PhotoItem photo;

  Future<void> _shareStamped(BuildContext context, WidgetRef ref, StampData data) async {
    try {
      Uint8List bytes;
      if (photo.isPending) {
        bytes = await ref.read(photoStampProvider).render(await File(photo.upload!.filePath).readAsBytes(), data);
      } else {
        // Server derivative: rendered from the original and the same stored location record.
        bytes = Uint8List.fromList(await ref.read(apiClientProvider).getBytes('/attachments/${photo.serverId}/stamped'));
      }
      final dir = Directory(p.join((await getTemporaryDirectory()).path, 'stamped'));
      await dir.create(recursive: true);
      final f = File(p.join(dir.path, 'stamped_${DateTime.now().millisecondsSinceEpoch}.jpg'));
      await f.writeAsBytes(bytes, flush: true);
      await SharePlus.instance.share(ShareParams(files: [XFile(f.path, mimeType: 'image/jpeg')]));
    } on ApiException catch (e) {
      if (context.mounted) showSnack(context, e.isNetwork ? 'Stamped copies of uploaded photos need a connection' : e.message, error: true);
    } catch (e) {
      if (context.mounted) showSnack(context, 'Could not create the stamped photo: $e', error: true);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = ref.watch(caseProvider(caseId)).value;
    final tiles = ref.watch(mapTilesProvider);
    final rules = ref.watch(locationRulesProvider);
    final data = stampFor(photo, company: c?.financeCompanyName ?? '', ticket: c?.referenceNo);
    final has = photo.latitude != null && photo.longitude != null;
    final v = has && c != null ? LocationVerificationService(rules).verify(lat: photo.latitude!, lng: photo.longitude!, accuracyM: photo.gpsAccuracy, assignedLat: c.assignedLat, assignedLng: c.assignedLng) : null;
    final fixAt = DateTime.tryParse(photo.locationAt ?? '');
    final taken = DateTime.tryParse(photo.capturedAt ?? '');
    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.85,
      builder: (_, scroll) => ListView(controller: scroll, padding: const EdgeInsets.fromLTRB(16, 0, 16, 24), children: [
        const Text('Photo location', style: AppText.titleLg),
        const SizedBox(height: 8),
        ClipRRect(
          borderRadius: BorderRadius.circular(12),
          child: AspectRatio(
            aspectRatio: 4 / 3,
            child: Stack(fit: StackFit.expand, children: [
              ColoredBox(color: Colors.black, child: photo.isPending ? Image.file(File(photo.upload!.filePath), fit: BoxFit.contain, cacheWidth: 1000) : AuthImage(photo.serverId!, fit: BoxFit.contain)),
              Align(alignment: Alignment.bottomCenter, child: StampPanel(data, scale: 0.8)),
            ]),
          ),
        ),
        const Text('Stamp preview — the original photo is kept unchanged.', style: AppText.labelMd),
        const SizedBox(height: 12),
        if (!has)
          Text(photo.captureSource == 'GALLERY' ? 'GPS metadata unavailable — this imported photo had no EXIF location.' : 'No GPS location was available when this photo was taken.', key: const ValueKey('no-photo-gps'), style: const TextStyle(color: AppColors.warning, fontWeight: FontWeight.w600))
        else ...[
          ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: PropertyMap(
              height: 200,
              tiles: tiles,
              points: [
                if (c?.assignedLat != null) MapPoint(MapPointKind.assigned, c!.assignedLat!, c.assignedLng!),
                MapPoint(photo.locationSource == 'EXIF' ? MapPointKind.imported : MapPointKind.photo, photo.latitude!, photo.longitude!, accuracyM: photo.gpsAccuracy, selected: true),
              ],
            ),
          ),
          const SizedBox(height: 8),
          if (v != null) Align(alignment: Alignment.centerLeft, child: VerificationBadge(v.result, distanceM: v.distanceM)),
          const SizedBox(height: 8),
          CoordRows(rows: [
            ('Latitude', formatCoord(photo.latitude)),
            ('Longitude', formatCoord(photo.longitude)),
            ('Accuracy', photo.gpsAccuracy == null ? 'Not reported' : '±${photo.gpsAccuracy!.toStringAsFixed(1)} m (${rules.grade(photo.gpsAccuracy).label})'),
            ('Altitude', photo.altitudeM == null ? null : '${photo.altitudeM!.toStringAsFixed(1)} m'),
            ('Direction', compassPoint(photo.headingDeg)),
            ('GPS fix time', fixAt == null ? null : DateFormat('dd MMM yyyy, HH:mm:ss').format(fixAt.toLocal())),
            ('Source', _sourceLabels[photo.locationSource] ?? photo.locationSource),
            if (photo.isMock == true) ('Device note', 'Mock-location provider reported (indicator only)'),
          ]),
        ],
        CoordRows(rows: [
          ('Captured', taken == null ? 'Capture time not recorded' : DateFormat('dd MMM yyyy, HH:mm:ss').format(taken.toLocal())),
          ('Address', addressLine(photo.address) ?? (has ? addressStateLabels[photo.addressState ?? 'PENDING'] : null)),
          if (photo.addressLate) ('', 'Address looked up after capture'),
        ]),
        const SizedBox(height: 12),
        Wrap(spacing: 8, runSpacing: 8, children: [
          FilledButton.icon(key: const ValueKey('share-stamped'), onPressed: () => _shareStamped(context, ref, data), icon: const Icon(Icons.ios_share), label: const Text('Share stamped photo')),
          if (has)
            OutlinedButton.icon(
              onPressed: () async {
                await Clipboard.setData(ClipboardData(text: formatLatLng(photo.latitude, photo.longitude)));
                if (context.mounted) showSnack(context, 'Coordinates copied');
              },
              icon: const Icon(Icons.copy),
              label: const Text('Copy coordinates'),
            ),
        ]),
      ]),
    );
  }
}
