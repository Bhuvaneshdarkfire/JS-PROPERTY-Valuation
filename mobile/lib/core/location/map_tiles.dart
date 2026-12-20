import 'package:flutter_map/flutter_map.dart';
import 'package:material_ui/material_ui.dart';

/// MapTileProvider: where map imagery comes from. The server config chooses an XYZ provider
/// (self-hosted or commercial OpenStreetMap-based tiles). No public tile server is used unless
/// configured. A Google Maps implementation would be another class behind this interface.
abstract class MapTileProvider {
  const MapTileProvider();
  bool get available;
  /// A satellite imagery layer is configured.
  bool get hasSatellite => false;
  /// Attribution for the layer in use.
  String attributionFor({bool satellite = false}) => attribution;
  /// Tile layers for the chosen base map (satellite adds the place-name overlay when configured).
  List<Widget> layers({bool satellite = false}) => [?tileLayer()];
  String get attribution;
  /// Provider terms allow map images inside stamps/reports.
  bool get allowEmbed;
  int get maxZoom;
  Widget? tileLayer();
}

class XyzTileProvider extends MapTileProvider {
  XyzTileProvider({this.urlTemplate, required this.attribution, this.maxZoom = 19, this.subdomains = const [], this.allowEmbed = false, this.satelliteUrl, this.satelliteAttribution = '', this.satelliteMaxZoom = 19, this.labelsUrl});
  final String? urlTemplate;
  final String? satelliteUrl, labelsUrl;
  final String satelliteAttribution;
  final int satelliteMaxZoom;
  @override
  final String attribution;
  @override
  final int maxZoom;
  final List<String> subdomains;
  @override
  final bool allowEmbed;
  @override
  bool get available => urlTemplate != null || satelliteUrl != null;
  @override
  bool get hasSatellite => satelliteUrl != null;

  @override
  String attributionFor({bool satellite = false}) => satellite && hasSatellite ? satelliteAttribution : (urlTemplate != null ? attribution : satelliteAttribution);

  @override
  Widget? tileLayer() => urlTemplate == null ? _sat() : TileLayer(urlTemplate: urlTemplate, subdomains: subdomains, maxNativeZoom: maxZoom, userAgentPackageName: 'com.jsvaluation.field');

  Widget? _sat() => satelliteUrl == null ? null : TileLayer(urlTemplate: satelliteUrl, maxNativeZoom: satelliteMaxZoom, userAgentPackageName: 'com.jsvaluation.field');

  @override
  List<Widget> layers({bool satellite = false}) {
    if (!(satellite && hasSatellite) && urlTemplate != null) return [tileLayer()!];
    return [
      ?_sat(),
      if (labelsUrl != null) TileLayer(urlTemplate: labelsUrl, maxNativeZoom: satelliteMaxZoom, userAgentPackageName: 'com.jsvaluation.field'),
    ];
  }
}

class NoTileProvider extends MapTileProvider {
  const NoTileProvider();
  @override
  bool get available => false;
  @override
  String get attribution => '';
  @override
  bool get allowEmbed => false;
  @override
  int get maxZoom => 19;
  @override
  Widget? tileLayer() => null;
}

MapTileProvider tileProviderFromConfig(Map? maps) {
  String? s(String k) => (maps?[k] as String?)?.trim().isNotEmpty == true ? (maps![k] as String).trim() : null;
  final url = s('tileUrl'), sat = s('satelliteUrl');
  if (url == null && sat == null) return const NoTileProvider();
  return XyzTileProvider(
    urlTemplate: url,
    satelliteUrl: sat,
    satelliteAttribution: s('satelliteAttribution') ?? '',
    satelliteMaxZoom: (maps?['satelliteMaxZoom'] as num?)?.toInt() ?? 19,
    labelsUrl: sat == null ? null : s('labelsUrl'),
    attribution: maps?['attribution'] as String? ?? '',
    maxZoom: (maps?['maxZoom'] as num?)?.toInt() ?? 19,
    subdomains: [for (final s in (maps?['subdomains'] as List? ?? const [])) s as String],
    allowEmbed: maps?['allowEmbed'] == true,
  );
}
