import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/location/geo.dart';
import '../../core/location/map_tiles.dart';
import '../../core/theme.dart';
import '../../core/widgets/glass.dart';

(Color, Color) gradeColors(AccuracyGrade g) => switch (g) {
      AccuracyGrade.excellent || AccuracyGrade.good => (AppColors.successContainer, AppColors.onSuccessContainer),
      AccuracyGrade.moderate => (AppColors.primaryContainer, AppColors.onPrimaryContainer),
      AccuracyGrade.poor => (AppColors.warningContainer, AppColors.onWarningContainer),
      AccuracyGrade.veryPoor || AccuracyGrade.unknown => (AppColors.errorContainer, AppColors.onErrorContainer),
    };

class AccuracyBadge extends StatelessWidget {
  const AccuracyBadge({super.key, required this.grade, this.accuracyM, this.dark = false});
  final AccuracyGrade grade;
  final double? accuracyM;
  final bool dark;
  @override
  Widget build(BuildContext context) {
    final (bg, fg) = gradeColors(grade);
    return Pill(
      accuracyM == null ? grade.label : '${grade.label} ±${accuracyM!.toStringAsFixed(accuracyM! < 10 ? 1 : 0)} m',
      key: const ValueKey('accuracy-badge'),
      icon: grade == AccuracyGrade.unknown ? Icons.gps_off : Icons.gps_fixed,
      bg: dark ? bg.withValues(alpha: 0.92) : bg,
      fg: fg,
    );
  }
}

(Color, Color, IconData) verificationStyle(Verification v) => switch (v) {
      Verification.nearby => (AppColors.successContainer, AppColors.onSuccessContainer, Icons.verified_outlined),
      Verification.review => (AppColors.warningContainer, AppColors.onWarningContainer, Icons.rule),
      Verification.mismatch => (AppColors.errorContainer, AppColors.onErrorContainer, Icons.wrong_location_outlined),
      Verification.noReference => (AppColors.surfaceContainer, AppColors.textMuted, Icons.location_searching),
    };

Verification verificationFromApi(String? s) => switch (s) {
      'NEARBY' => Verification.nearby,
      'REVIEW' => Verification.review,
      'MISMATCH' => Verification.mismatch,
      _ => Verification.noReference,
    };

class VerificationBadge extends StatelessWidget {
  const VerificationBadge(this.v, {super.key, this.distanceM});
  final Verification v;
  final double? distanceM;
  @override
  Widget build(BuildContext context) {
    final (bg, fg, icon) = verificationStyle(v);
    return Pill(distanceM == null ? v.label : '${v.label} · ${formatDistance(distanceM!)}', icon: icon, bg: bg, fg: fg);
  }
}

enum MapPointKind { assigned, confirmed, corrected, current, photo, imported }

class MapPoint {
  const MapPoint(this.kind, this.lat, this.lng, {this.accuracyM, this.label, this.id, this.selected = false});
  final MapPointKind kind;
  final double lat, lng;
  final double? accuracyM;
  final String? label, id;
  final bool selected;
}

const _pointStyle = {
  MapPointKind.assigned: (AppColors.primary, Icons.flag),
  MapPointKind.confirmed: (AppColors.success, Icons.where_to_vote),
  MapPointKind.corrected: (AppColors.warning, Icons.edit_location_alt),
  MapPointKind.current: (AppColors.graphite, Icons.my_location),
  MapPointKind.photo: (AppColors.charcoal, Icons.photo_camera),
  MapPointKind.imported: (Color(0xFF8C6D3F), Icons.image_search),
};

String pointKindLabel(MapPointKind k) => switch (k) {
      MapPointKind.assigned => 'Assigned',
      MapPointKind.confirmed => 'Confirmed',
      MapPointKind.corrected => 'Corrected',
      MapPointKind.current => 'You',
      MapPointKind.photo => 'Photo',
      MapPointKind.imported => 'Imported',
    };

/// Interactive map of the points that exist — no marker is drawn without stored coordinates.
class PropertyMap extends StatefulWidget {
  const PropertyMap({super.key, required this.points, required this.tiles, this.controller, this.onLongPress, this.onTapPoint, this.interactive = true, this.height, this.satellite});
  final List<MapPoint> points;
  final MapTileProvider tiles;
  final MapController? controller;
  final void Function(double lat, double lng)? onLongPress;
  final void Function(MapPoint p)? onTapPoint;
  final bool interactive;
  final double? height;
  /// Start on satellite imagery (defaults to satellite whenever it is configured).
  final bool? satellite;

  @override
  State<PropertyMap> createState() => _PropertyMapState();
}

class _PropertyMapState extends State<PropertyMap> {
  late bool _sat = widget.satellite ?? widget.tiles.hasSatellite;

  @override
  Widget build(BuildContext context) {
    final points = widget.points, tiles = widget.tiles, controller = widget.controller, onLongPress = widget.onLongPress, onTapPoint = widget.onTapPoint, interactive = widget.interactive, height = widget.height;
    final sat = _sat && tiles.hasSatellite;
    final ll = [for (final p in points) LatLng(p.lat, p.lng)];
    final attribution = tiles.attributionFor(satellite: sat);
    final map = FlutterMap(
      mapController: controller,
      options: MapOptions(
        initialCenter: ll.isEmpty ? const LatLng(20.5937, 78.9629) : ll.first,
        initialZoom: ll.isEmpty ? 4 : 18,
        maxZoom: 21,
        backgroundColor: AppColors.sandLight,
        initialCameraFit: ll.length > 1 ? CameraFit.coordinates(coordinates: ll, padding: const EdgeInsets.all(48), maxZoom: 19) : null,
        interactionOptions: InteractionOptions(flags: interactive ? InteractiveFlag.all & ~InteractiveFlag.rotate : InteractiveFlag.none),
        onLongPress: onLongPress == null ? null : (_, p) => onLongPress(p.latitude, p.longitude),
      ),
      children: [
        ...tiles.layers(satellite: sat),
        CircleLayer(circles: [
          for (final p in points)
            if (p.accuracyM != null && p.accuracyM! > 0)
              CircleMarker(point: LatLng(p.lat, p.lng), radius: p.accuracyM!, useRadiusInMeter: true, color: _pointStyle[p.kind]!.$1.withValues(alpha: 0.12), borderColor: _pointStyle[p.kind]!.$1.withValues(alpha: 0.5), borderStrokeWidth: 1),
        ]),
        MarkerLayer(markers: [
          for (final p in points)
            Marker(
              point: LatLng(p.lat, p.lng),
              width: p.selected ? 44 : 36,
              height: p.selected ? 44 : 36,
              child: GestureDetector(
                key: ValueKey('marker-${p.kind.name}-${p.id ?? ''}'),
                onTap: onTapPoint == null ? null : () => onTapPoint(p),
                child: Tooltip(
                  message: p.label ?? pointKindLabel(p.kind),
                  child: Container(
                    decoration: BoxDecoration(color: _pointStyle[p.kind]!.$1, shape: BoxShape.circle, border: Border.all(color: Colors.white, width: p.selected ? 3 : 2), boxShadow: const [BoxShadow(color: Color(0x33000000), blurRadius: 4)]),
                    child: Icon(_pointStyle[p.kind]!.$2, color: Colors.white, size: p.selected ? 22 : 18),
                  ),
                ),
              ),
            ),
        ]),
        if (tiles.available && attribution.isNotEmpty)
          Align(
            alignment: Alignment.bottomRight,
            child: Container(color: const Color(0xCCFFFFFF), padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1), child: Text(attribution, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 9, color: AppColors.ink))),
          ),
        if (interactive && tiles.hasSatellite && tiles.layers().isNotEmpty && tiles.layers(satellite: true).isNotEmpty)
          Align(
            alignment: Alignment.topRight,
            child: Padding(
              padding: const EdgeInsets.all(6),
              child: Material(
                color: const Color(0xF2FFFFFF),
                shape: const StadiumBorder(),
                elevation: 1,
                child: InkWell(
                  key: const ValueKey('map-layer-toggle'),
                  customBorder: const StadiumBorder(),
                  onTap: () => setState(() => _sat = !_sat),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                    child: Row(mainAxisSize: MainAxisSize.min, children: [
                      Icon(sat ? Icons.map_outlined : Icons.satellite_alt_outlined, size: 16, color: AppColors.ink),
                      const SizedBox(width: 4),
                      Text(sat ? 'Map' : 'Satellite', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: AppColors.ink)),
                    ]),
                  ),
                ),
              ),
            ),
          ),
        if (!tiles.available)
          const Align(
            alignment: Alignment.topLeft,
            child: Padding(padding: EdgeInsets.all(6), child: Pill('Map tiles not configured — positions only', icon: Icons.layers_clear, bg: Color(0xE6FFFFFF), fg: AppColors.textMuted)),
          ),
      ],
    );
    return height == null ? map : SizedBox(height: height, child: map);
  }
}

class MapLegend extends StatelessWidget {
  const MapLegend(this.kinds, {super.key});
  final Iterable<MapPointKind> kinds;
  @override
  Widget build(BuildContext context) => Wrap(spacing: 10, runSpacing: 4, children: [
        for (final k in kinds)
          Row(mainAxisSize: MainAxisSize.min, children: [
            Icon(_pointStyle[k]!.$2, size: 14, color: _pointStyle[k]!.$1),
            const SizedBox(width: 3),
            Text(pointKindLabel(k), style: AppText.labelMd),
          ]),
      ]);
}

/// Label/value rows for coordinates; display precision is stated, accuracy shown separately.
class CoordRows extends StatelessWidget {
  const CoordRows({super.key, required this.rows});
  final List<(String, String?)> rows;
  @override
  Widget build(BuildContext context) => Column(children: [
        for (final (k, v) in rows)
          if (v != null)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 2),
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                SizedBox(width: 120, child: Text(k, style: AppText.labelMd)),
                Expanded(child: SelectableText(v, style: AppText.bodyMd.copyWith(color: AppColors.ink, fontFamily: k.contains('itude') ? AppFonts.mono : null))),
              ]),
            ),
      ]);
}
