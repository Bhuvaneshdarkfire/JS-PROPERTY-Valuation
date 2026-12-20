import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:dpb_field/core/db/app_database.dart';
import 'package:dpb_field/core/db/local_store.dart';
import 'package:dpb_field/core/location/geo.dart';
import 'package:dpb_field/core/location/geocoding.dart';
import 'package:dpb_field/core/location/location_fix.dart';
import 'package:dpb_field/core/location/location_service.dart';
import 'package:dpb_field/core/location/map_tiles.dart';
import 'package:dpb_field/core/location/photo_metadata.dart';
import 'package:dpb_field/core/location/photo_stamp.dart';
import 'package:dpb_field/core/sync/sync_service.dart';
import 'package:dpb_field/features/location/capture_logic.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'sync_service_test.dart' show FakeApi;

/// Scriptable LocationService for tests.
class FakeLocation implements LocationService {
  FakeLocation({this.fix, this.failure});
  LocationFix? fix;
  LocationFailure? failure;
  int freshCalls = 0;
  @override
  Future<LocationAccess> access({bool request = true}) async => LocationAccess.precise;
  @override
  Future<LocationFix> freshFix({Duration timeout = const Duration(seconds: 25), Duration maxAge = const Duration(seconds: 30)}) async {
    freshCalls++;
    if (failure != null) throw failure!;
    return fix!;
  }

  @override
  Stream<LocationFix> watch() => fix == null ? const Stream.empty() : Stream.value(fix!);
  @override
  Future<void> openSettings() async {}
}

class FakeGeocoder implements ReverseGeocodingService {
  int calls = 0;
  bool offline = false;
  @override
  Future<GeocodeResult> reverse(double lat, double lng) async {
    calls++;
    if (offline) throw const GeocodeException(GeocodeFailure.offline, 'offline');
    return GeocodeResult({'road': 'Anna Salai', 'city': 'Chennai'}, 'test', DateTime.utc(2026, 12, 19, 5));
  }
}

class GeoApi extends FakeApi {
  final forms = <Map<String, String>>[];
  final posts = <String, List<Map<String, dynamic>>>{};
  final patches = <String, Map<String, dynamic>>{};
  int _n = 0;
  @override
  Future<Map<String, dynamic>> upload(String path, FormData form, {void Function(double)? onProgress, CancelToken? cancel}) async {
    forms.add({for (final f in form.fields) f.key: f.value});
    return {'id': 'srv-${forms.length}'};
  }

  @override
  Future<T> post<T>(String path, {Object? data}) async {
    posts.putIfAbsent(path, () => []).add(Map<String, dynamic>.from(data as Map));
    return {'id': 'loc-${++_n}'} as T;
  }

  @override
  Future<T> patch<T>(String path, {Object? data}) async {
    patches[path] = Map<String, dynamic>.from(data as Map);
    return <String, dynamic>{} as T;
  }
}

/// Minimal JPEG with an EXIF APP1 segment carrying GPS tags (big-endian TIFF).
Uint8List jpegWithGps({required List<List<int>> lat, required String latRef, required List<List<int>> lng, required String lngRef, String? dateTime}) {
  final b = BytesBuilder();
  void u16(int v) => b.add([(v >> 8) & 0xff, v & 0xff]);
  void u32(int v) => b.add([(v >> 24) & 0xff, (v >> 16) & 0xff, (v >> 8) & 0xff, v & 0xff]);
  // TIFF header + IFD0 (2 entries: ExifIFD pointer unused, GPSInfo pointer) at offset 8.
  final tiff = BytesBuilder();
  final entries0 = dateTime == null ? 1 : 2;
  final ifd0Size = 2 + entries0 * 12 + 4;
  final dtOffset = 8 + ifd0Size;
  final gpsOffset = dtOffset + (dateTime == null ? 0 : 20);
  const gpsEntries = 4;
  final gpsDataOffset = gpsOffset + 2 + gpsEntries * 12 + 4;
  b.clear();
  b.add('MM'.codeUnits);
  u16(42);
  u32(8);
  u16(entries0);
  if (dateTime != null) {
    u16(0x0132); // DateTime
    u16(2);
    u32(20);
    u32(dtOffset);
  }
  u16(0x8825); // GPSInfo
  u16(4);
  u32(1);
  u32(gpsOffset);
  u32(0);
  if (dateTime != null) b.add([...dateTime.codeUnits, 0]);
  u16(gpsEntries);
  void ascii(int tag, String v) {
    u16(tag);
    u16(2);
    u32(2);
    b.add([v.codeUnitAt(0), 0, 0, 0]);
  }

  ascii(1, latRef);
  u16(2);
  u16(5);
  u32(3);
  u32(gpsDataOffset);
  ascii(3, lngRef);
  u16(4);
  u16(5);
  u32(3);
  u32(gpsDataOffset + 24);
  u32(0);
  for (final r in [...lat, ...lng]) {
    u32(r[0]);
    u32(r[1]);
  }
  tiff.add(b.takeBytes());
  final t = tiff.toBytes();
  final out = BytesBuilder()
    ..add([0xFF, 0xD8, 0xFF, 0xE1])
    ..add([((t.length + 8) >> 8) & 0xff, (t.length + 8) & 0xff])
    ..add('Exif'.codeUnits)
    ..add([0, 0])
    ..add(t)
    ..add([0xFF, 0xD9]);
  return out.toBytes();
}

void main() {
  sqfliteFfiInit();

  group('geo', () {
    const rules = LocationRules();
    test('accuracy bands and verification match the server rules', () {
      expect(rules.grade(3), AccuracyGrade.excellent);
      expect(rules.grade(8), AccuracyGrade.good);
      expect(rules.grade(15), AccuracyGrade.moderate);
      expect(rules.grade(40), AccuracyGrade.poor);
      expect(rules.grade(80), AccuracyGrade.veryPoor);
      expect(rules.grade(null), AccuracyGrade.unknown);
      expect(rules.classify(null, 5), Verification.noReference);
      expect(rules.classify(10, 4), Verification.nearby);
      expect(rules.classify(30, 4), Verification.review);
      expect(rules.classify(30, 15), Verification.nearby);
      expect(rules.classify(80, 5), Verification.mismatch);
      expect(rules.classify(5, 120), Verification.review);
      final custom = LocationRules.fromJson({'accuracyBands': [{'maxM': 3}, {'maxM': 6}, {'maxM': 12}, {'maxM': 30}], 'maxFixAgeSeconds': 10, 'nearbyM': 15, 'reviewM': 40});
      expect(custom.grade(5), AccuracyGrade.good);
      expect(custom.maxFixAge, const Duration(seconds: 10));
    });

    test('haversine and formatting', () {
      expect(haversineM(13, 80, 13.001, 80), closeTo(111.2, 0.2));
      expect(formatCoord(13.08269812), '13.0826981');
      expect(compassPoint(225), 'SW 225°');
      expect(formatDistance(1520), '1.52 km');
      final f = LocationFix(latitude: 13.082698123456, longitude: 80.270718339, fixTime: DateTime.now());
      expect(f.latitude, 13.08269812);
      expect(f.longitude, 80.27071834);
    });

    test('compass heading from gravity and magnetic field', () {
      // Phone flat, top edge pointing at magnetic north (field has +y and downward components).
      expect(CompassService.headingFrom([0, 0, 9.8], [0, 22, -40]), closeTo(0, 0.5));
      // Rotated so the top points east: north lies along -x... field along +x means top points west.
      expect(CompassService.headingFrom([0, 0, 9.8], [-22, 0, -40]), closeTo(90, 0.5));
      expect(CompassService.headingFrom([0, 0, 9.8], [22, 0, -40]), closeTo(270, 0.5));
      expect(CompassService.headingFrom([0, 0, 9.8], [0, 0, 0]), isNull);
    });
  });

  group('map tiles', () {
    test('satellite imagery with place-name overlay, street map and none', () {
      final both = tileProviderFromConfig({'tileUrl': 'https://t/{z}/{x}/{y}.png', 'attribution': 'OSM', 'satelliteUrl': 'https://s/{z}/{y}/{x}', 'satelliteAttribution': 'Esri', 'labelsUrl': 'https://l/{z}/{y}/{x}'});
      expect(both.available && both.hasSatellite, isTrue);
      expect(both.layers(satellite: true), hasLength(2)); // imagery + labels
      expect(both.layers(), hasLength(1));
      expect(both.attributionFor(satellite: true), 'Esri');
      expect(both.attributionFor(), 'OSM');
      final satOnly = tileProviderFromConfig({'satelliteUrl': 'https://s/{z}/{y}/{x}', 'satelliteAttribution': 'Esri'});
      expect(satOnly.available, isTrue);
      expect(satOnly.layers(), hasLength(1));
      expect(tileProviderFromConfig({'tileUrl': ''}).available, isFalse);
    });
  });

  group('shutter-time location', () {
    const rules = LocationRules();
    test('uses a fresh live fix, refreshes a stale one, and never invents one', () async {
      final live = LocationFix(latitude: 13.1, longitude: 80.2, accuracyM: 4, fixTime: DateTime.now());
      final svc = FakeLocation(fix: LocationFix(latitude: 13.2, longitude: 80.3, accuracyM: 6, fixTime: DateTime.now()));
      expect((await fixAtShutter(live: live, rules: rules, service: svc, heading: 92))!.headingDeg, 92);
      expect(svc.freshCalls, 0);
      final stale = LocationFix(latitude: 1, longitude: 1, fixTime: DateTime.now().subtract(const Duration(minutes: 5)));
      expect((await fixAtShutter(live: stale, rules: rules, service: svc))!.latitude, 13.2);
      expect(svc.freshCalls, 1);
      svc.failure = const LocationFailure(LocationFailureKind.timeout, 'no fix');
      expect(await fixAtShutter(live: stale, rules: rules, service: svc), isNull);
    });
  });

  group('EXIF import', () {
    test('reads GPS coordinates and capture time from the photo itself', () async {
      final bytes = jpegWithGps(lat: [[13, 1], [4, 1], [5714, 100]], latRef: 'N', lng: [[80, 1], [16, 1], [1458, 100]], lngRef: 'E', dateTime: '2026:12:18 10:15:00');
      final m = await const ExifPhotoMetadataService().read(bytes);
      expect(m.hasLocation, isTrue);
      expect(m.latitude, closeTo(13.0825389, 1e-6));
      expect(m.longitude, closeTo(80.2707167, 1e-6));
      expect(m.capturedAt, DateTime(2026, 12, 18, 10, 15));
      final west = await const ExifPhotoMetadataService().read(jpegWithGps(lat: [[33, 1], [0, 1], [0, 1]], latRef: 'S', lng: [[70, 1], [30, 1], [0, 1]], lngRef: 'W'));
      expect([west.latitude, west.longitude], [-33.0, -70.5]);
    });

    test('missing or invalid EXIF yields no location (not the phone position)', () async {
      final none = await const ExifPhotoMetadataService().read(Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xD9]));
      expect(none.hasLocation, isFalse);
      final zero = await const ExifPhotoMetadataService().read(jpegWithGps(lat: [[0, 1], [0, 1], [0, 1]], latRef: 'N', lng: [[0, 1], [0, 1], [0, 1]], lngRef: 'E'));
      expect(zero.hasLocation, isFalse); // "null island" rejected
    });
  });

  group('stamp', () {
    test('lines come from the stored values', () {
      final l = stampLines(StampData(company: 'Bajaj Finance', ticket: 'BA-RAMESH-000001', category: 'Front Exterior', latitude: 13.08269812, longitude: 80.27071834, accuracyM: 4.6, capturedAt: DateTime.utc(2026, 12, 19, 4, 30), headingDeg: 92));
      expect(l[0], 'Lat 13.0826981°  Long 80.2707183°  ±5 m');
      expect(l[1], 'Sat, 19 Dec 2026  10:00:00 AM IST (GMT+05:30)  ·  E 92°');
      expect(l[2], 'Bajaj Finance  ·  BA-RAMESH-000001');
      final named = stampLines(const StampData(company: 'X', address: '12, Anna Salai, Chennai, Tamil Nadu 600002, India', place: 'Chennai, Tamil Nadu, India'));
      expect(named.take(2), ['Chennai, Tamil Nadu, India', '12, Anna Salai, Chennai, Tamil Nadu 600002, India']);
      final a = {'doorNumber': '12', 'road': 'Anna Salai', 'neighbourhood': 'Teynampet', 'city': 'Chennai', 'district': 'Chennai', 'state': 'Tamil Nadu', 'postcode': '600018', 'country': 'India', 'formatted': 'raw'};
      expect(addressLine(a), '12, Anna Salai, Teynampet, Chennai, Tamil Nadu 600018, India'); // same as the server
      expect(placeTitle(a), 'Chennai, Tamil Nadu, India');
      final none = stampLines(const StampData(company: 'X', address: 'Anna Salai', addressLate: true));
      expect(none, contains('GPS location not available'));
      expect(none, contains('Anna Salai (address looked up after capture)'));
      expect(none, contains('Capture time not recorded'));
    });
  });

  group('offline storage and sync', () {
    late LocalStore store;
    late GeoApi api;
    late FakeGeocoder geo;
    late File photo;
    setUp(() async {
      store = LocalStore(await AppDatabase.open(path: inMemoryDatabasePath, factory: databaseFactoryFfi, singleInstance: false));
      api = GeoApi();
      geo = FakeGeocoder();
      photo = File('${(await Directory.systemTemp.createTemp('gps')).path}/p.jpg')..writeAsBytesSync([1, 2, 3]);
      await store.saveCaseSnapshot({'id': 'c1', 'referenceNo': 'BA-RAMESH-000001', 'status': 'IN_PROGRESS', 'attachments': [], 'property': {'latitude': '13.0828', 'longitude': '80.270718'}});
    });

    test('coordinate consistency: capture → SQLite → upload form use one value', () async {
      final fix = LocationFix(latitude: 13.082698123, longitude: 80.270718339, accuracyM: 4.6, altitudeM: 7.2, headingDeg: 92, fixTime: DateTime.utc(2026, 12, 19, 4, 29, 58), isMock: false);
      await store.queueUpload(caseId: 'c1', filePath: photo.path, fileName: 'p.jpg', mime: 'image/jpeg', category: 'EXTERIOR_PHOTO', tag: const PhotoTag(category: 'FRONT_EXTERIOR'), capturedAt: DateTime.utc(2026, 12, 19, 4, 30), captureSource: 'CAMERA', fix: fix);
      final u = (await store.uploads()).single;
      expect([u.latitude, u.longitude], [13.08269812, 80.27071834]); // SQLite keeps the canonical value
      expect(u.addressState, 'PENDING');
      geo.offline = true; // capture and upload while the geocoder is unreachable
      await store.putJson('form_definitions', {'maps': {'geocoderConfigured': true}});
      await SyncService(api, store, geocoder: geo).uploadAll(SyncReport());
      final f = api.forms.single;
      expect([f['latitude'], f['longitude']], ['13.08269812', '80.27071834']); // the server stores exactly this
      expect(f, containsPair('accuracyM', '4.60'));
      expect(f, containsPair('altitudeM', '7.20'));
      expect(f, containsPair('headingDeg', '92.0'));
      expect(f, containsPair('locationAt', '2026-12-19T04:29:58.000Z'));
      expect(f, containsPair('locationSource', 'GPS'));
      expect(f, containsPair('isMock', 'false'));
      expect(f.keys, isNot(contains('detectedAddress'))); // no address yet; resolved later, never invented
    });

    test('a queued photo gets its address looked up before upload when online', () async {
      final fix = LocationFix(latitude: 13.0827, longitude: 80.2707, fixTime: DateTime.now());
      await store.queueUpload(caseId: 'c1', filePath: photo.path, fileName: 'p.jpg', mime: 'image/jpeg', category: 'EXTERIOR_PHOTO', captureSource: 'CAMERA', fix: fix);
      await store.putJson('form_definitions', {'maps': {'geocoderConfigured': true}});
      await SyncService(api, store, geocoder: geo).uploadAll(SyncReport());
      expect(api.forms.single['detectedAddress'], '{"road":"Anna Salai","city":"Chennai"}');
      expect(api.forms.single['geocodedAt'], '2026-12-19T05:00:00.000Z');
      expect(api.forms.single['latitude'], '13.08270000'); // address lookup never changes coordinates
    });

    test('confirmed location and its correction sync in order and idempotently', () async {
      await store.putJson('form_definitions', {'maps': {'geocoderConfigured': false}});
      final fix = LocationFix(latitude: 13.0835, longitude: 80.2707, accuracyM: 6.2, fixTime: DateTime.now());
      final confirmed = await store.addLocation(caseId: 'c1', type: 'ENGINEER_CONFIRMED', latitude: fix.latitude, longitude: fix.longitude, source: 'GPS', fix: fix, remarks: 'Plot is inside the lane');
      await store.addLocation(caseId: 'c1', type: 'MANUAL_CORRECTION', latitude: 13.0829, longitude: 80.2707, source: 'MAP', correctsId: confirmed, remarks: 'Gate position');
      final svc = SyncService(api, store, geocoder: geo);
      await svc.pushLocations(SyncReport());
      final sent = api.posts['/cases/c1/locations']!;
      expect(sent, hasLength(2));
      expect(sent[0], containsPair('clientId', confirmed));
      expect(sent[0], containsPair('engineerRemarks', 'Plot is inside the lane'));
      expect(sent[1], containsPair('correctsId', 'loc-1')); // server id of the confirmation
      expect(sent[1], containsPair('type', 'MANUAL_CORRECTION'));
      await svc.pushLocations(SyncReport());
      expect(api.posts['/cases/c1/locations'], hasLength(2)); // synced records are not re-sent
      expect((await store.locations(caseId: 'c1')).every((l) => l.state == 'synced'), isTrue);
    });

    test('deferred address lookup patches pending server records only', () async {
      await store.putJson('form_definitions', {'maps': {'geocoderConfigured': true}});
      await store.saveCaseSnapshot({
        'id': 'c2', 'referenceNo': 'R2', 'status': 'IN_PROGRESS',
        'attachments': [
          {'id': 'a1', 'category': 'EXTERIOR_PHOTO', 'locations': [{'id': 'L1', 'latitude': '13.08', 'longitude': '80.27', 'addressState': 'PENDING'}]},
          {'id': 'a2', 'category': 'EXTERIOR_PHOTO', 'locations': [{'id': 'L2', 'latitude': '13.08', 'longitude': '80.27', 'addressState': 'CONFIRMED'}]},
        ],
      });
      final n = await SyncService(api, store, geocoder: geo).resolvePendingAddresses();
      expect(n, 1);
      expect(api.patches.keys, ['/locations/L1/detected-address']);
      expect(api.patches['/locations/L1/detected-address'], containsPair('addressState', 'DETECTED'));
    });
  });
}
