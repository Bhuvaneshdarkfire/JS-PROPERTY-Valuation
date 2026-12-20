import '../api/api_client.dart';
import '../api/api_exception.dart';
import 'geo.dart';
import 'location_fix.dart';

class GeocodeResult {
  const GeocodeResult(this.address, this.provider, this.at);
  final Address? address; // null = provider found no address here
  final String provider;
  final DateTime at;
}

enum GeocodeFailure { notConfigured, offline, failed }

class GeocodeException implements Exception {
  const GeocodeException(this.kind, this.message);
  final GeocodeFailure kind;
  final String message;
}

/// ReverseGeocodingService: only coordinates leave the device, and only to our server,
/// which forwards them to the configured provider.
abstract class ReverseGeocodingService {
  Future<GeocodeResult> reverse(double lat, double lng);
}

class ServerReverseGeocoder implements ReverseGeocodingService {
  ServerReverseGeocoder(this.api);
  final ApiClient api;

  @override
  Future<GeocodeResult> reverse(double lat, double lng) async {
    try {
      final r = await api.post<Map<String, dynamic>>('/geo/reverse', data: {'latitude': lat, 'longitude': lng});
      return GeocodeResult(cleanAddress(r['address']), r['provider'] as String? ?? 'server', DateTime.now());
    } on ApiException catch (e) {
      if (e.isNetwork) throw const GeocodeException(GeocodeFailure.offline, 'Offline — address lookup will run after sync');
      if (e.code == 'GEOCODER_NOT_CONFIGURED') throw const GeocodeException(GeocodeFailure.notConfigured, 'Address lookup is not configured');
      throw GeocodeException(GeocodeFailure.failed, e.message);
    }
  }
}

/// Reuses an address already looked up close by (same property), so a burst of photos
/// does not cause one provider request each. Memory only.
class ReusingGeocoder implements ReverseGeocodingService {
  ReusingGeocoder(this.inner, {this.radiusM = 25});
  final ReverseGeocodingService inner;
  final double radiusM;
  final _recent = <(double, double, GeocodeResult)>[];

  GeocodeResult? nearby(double lat, double lng) {
    for (final (la, ln, r) in _recent.reversed) {
      if (haversineM(la, ln, lat, lng) <= radiusM) return r;
    }
    return null;
  }

  @override
  Future<GeocodeResult> reverse(double lat, double lng) async {
    final hit = nearby(lat, lng);
    if (hit != null) return hit;
    final r = await inner.reverse(lat, lng);
    _recent.add((lat, lng, r));
    if (_recent.length > 50) _recent.removeAt(0);
    return r;
  }
}
