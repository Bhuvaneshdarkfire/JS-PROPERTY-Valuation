import 'dart:io';

import 'package:dpb_field/core/db/local_store.dart';
import 'package:dpb_field/features/attachments/photo_capture_screen.dart';
import 'package:dpb_field/features/attachments/photos_screen.dart';
import 'package:dpb_field/features/cases/case_card.dart';
import 'package:dpb_field/core/db/working_case.dart';
import 'package:dpb_field/features/drawing/drawing_editor_screen.dart';
import 'package:dpb_field/core/location/location_fix.dart';
import 'package:dpb_field/core/providers.dart';
import 'package:dpb_field/features/location/property_location_screen.dart';
import '../gps_location_test.dart' show FakeLocation;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../helpers/catalog.dart';
import 'helpers.dart';

/// Stands in for the system camera / gallery.
class FakePicker extends ImagePicker {
  FakePicker(this.files);
  final List<String> files;
  int cameraCalls = 0;
  @override
  Future<XFile?> pickImage({required ImageSource source, double? maxWidth, double? maxHeight, int? imageQuality, CameraDevice preferredCameraDevice = CameraDevice.rear, bool requestFullMetadata = true}) async {
    cameraCalls++;
    return cameraCalls <= files.length ? XFile(files[cameraCalls - 1]) : null;
  }

  @override
  Future<List<XFile>> pickMultiImage({double? maxWidth, double? maxHeight, int? imageQuality, int? limit, bool requestFullMetadata = true}) async => [for (final f in files) XFile(f)];
}

Map<String, dynamic> financeCase(String id, {List<Map<String, dynamic>> attachments = const []}) => {
      ...sampleCase(id, 'BA-RAMESH-000001', 'IN_PROGRESS'),
      'financeCompany': {'id': 'f1', 'name': 'Bajaj Finance', 'ticketPrefix': 'BA'},
      'applicantName': 'Ramesh Kumar',
      'attachments': attachments,
      'photoRequirements': [{'categoryId': 'ROAD_ACCESS', 'minCount': 1}],
    };

void main() {
  setUpAll(loadTestCatalog);
  late Directory tmp;

  setUp(() async {
    tmp = await Directory.systemTemp.createTemp('wt');
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(const MethodChannel('plugins.flutter.io/path_provider'), (_) async => tmp.path);
    messenger.setMockMethodCallHandler(const MethodChannel('flutter_image_compress'), (_) async => null);
    messenger.setMockMethodCallHandler(const MethodChannel('flutter.baseflow.com/geolocator'), (call) async => call.method == 'isLocationServiceEnabled' ? false : null);
  });

  String jpg(String name) => (File('${tmp.path}/$name')..writeAsBytesSync(List.filled(64, 7))).path;

  testWidgets('case card shows ticket, finance company, applicant and owner', (tester) async {
    final (store, _) = await testEnv([financeCase('c1')]);
    final c = mergeCase((await store.caseSnapshot('c1'))!, const [], const []);
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: SingleChildScrollView(child: CaseCard(c)))));
    expect(find.text('BA-RAMESH-000001'), findsOneWidget);
    expect(find.text('Bajaj Finance'), findsOneWidget);
    expect(find.text('Ramesh Kumar'), findsOneWidget); // applicant is the card headline
    expect(find.text('Owner: Owner BA-RAMESH-000001'), findsOneWidget);
  });

  testWidgets('photos: category view, requirements, all-photos view and offline bulk move', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.5;
    addTearDown(tester.view.reset);
    final (store, overrides) = await testEnv([financeCase('p1')]);
    await store.queueUpload(caseId: 'p1', filePath: jpg('a.jpg'), fileName: 'a.jpg', mime: 'image/jpeg', category: 'EXTERIOR_PHOTO', tag: const PhotoTag(category: 'FRONT_EXTERIOR'));
    await store.queueUpload(caseId: 'p1', filePath: jpg('b.jpg'), fileName: 'b.jpg', mime: 'image/jpeg', category: 'EXTERIOR_PHOTO', tag: const PhotoTag(category: 'FRONT_EXTERIOR'));
    await tester.pumpWidget(wrap(const PhotosScreen('p1'), overrides));
    await tester.pumpAndSettle();

    expect(find.text('Front Exterior'), findsOneWidget);
    expect(find.text('Road & Access Way 0/1'), findsOneWidget); // missing requirement pill
    expect(find.text('0 of 1 required'), findsOneWidget);
    expect(find.text('2'), findsWidgets); // total photos

    await tester.tap(find.text('All Photos'));
    await tester.pumpAndSettle();
    expect(find.text('All (2)'), findsOneWidget);

    // Long-press to select both, then move them to Road & Access Way (queued photos: works offline).
    final thumbs = find.byWidgetPredicate((w) => w.key is ValueKey && (w.key as ValueKey).value.toString().startsWith('thumb-'));
    expect(thumbs, findsNWidgets(2));
    await tester.longPress(thumbs.first);
    await tester.pump();
    await tester.tap(thumbs.last);
    await tester.pump();
    expect(find.text('2 selected'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('bulk-move')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('tag-ROAD_ACCESS')));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const ValueKey('tag-apply')));
    await tester.pumpAndSettle();
    await tester.runAsync(() async {
      await tester.tap(find.byKey(const ValueKey('tag-apply')));
      await Future<void>.delayed(const Duration(milliseconds: 300));
    });
    await tester.pumpAndSettle();
    final ups = (await tester.runAsync(() => store.uploads(caseId: 'p1')))!;
    expect(ups.map((u) => '${u.photoCategory}/${u.category}').toList(), ['ROAD_ACCESS/SITE_PHOTO', 'ROAD_ACCESS/SITE_PHOTO']);
    expect(ups.every((u) => u.photoCategory == 'ROAD_ACCESS' && u.category == 'SITE_PHOTO'), isTrue);
    expect(find.text('Road & Access Way 0/1'), findsNothing);
  });

  testWidgets('capture: camera with Save & Next keeps the category; no fabricated GPS', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.5;
    addTearDown(tester.view.reset);
    final (store, overrides) = await testEnv([financeCase('k1')]);
    final picker = FakePicker([jpg('c1.jpg'), jpg('c2.jpg')]);
    await tester.pumpWidget(wrap(PhotoCaptureScreen(caseId: 'k1', categoryId: 'INTERIORS', picker: picker), overrides));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Kitchen'));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('take-photo')));
    await tester.pumpAndSettle();
    expect(find.textContaining('No location'), findsOneWidget); // location services off → none recorded
    await tester.runAsync(() async {
      await tester.tap(find.byKey(const ValueKey('save-next')));
      await Future<void>.delayed(const Duration(milliseconds: 300));
    });
    await tester.pumpAndSettle();
    expect(picker.cameraCalls, 2); // camera reopened for the next photo
    expect(find.text('1 saved'), findsOneWidget);
    final ups = await store.uploads(caseId: 'k1');
    expect(ups, hasLength(1));
    expect(ups.single.photoCategory, 'INTERIORS');
    expect(ups.single.photoSubcategory, 'KITCHEN');
    expect(ups.single.captureSource, 'CAMERA');
    expect(ups.single.latitude, isNull);
    expect(ups.single.capturedAt, isNotNull);
  });

  testWidgets('capture: gallery photos carry no capture time or location', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.5;
    addTearDown(tester.view.reset);
    final (store, overrides) = await testEnv([financeCase('g1')]);
    await tester.pumpWidget(wrap(PhotoCaptureScreen(caseId: 'g1', categoryId: 'BOUNDARY', picker: FakePicker([jpg('g1.jpg'), jpg('g2.jpg')])), overrides));
    await tester.pumpAndSettle();
    await tester.runAsync(() async {
      await tester.tap(find.text('Gallery'));
      await Future<void>.delayed(const Duration(milliseconds: 300));
    });
    await tester.pumpAndSettle();
    // Review sheet: no EXIF GPS in these files, so none is shown or invented.
    expect(find.byKey(const ValueKey('no-exif-gps')), findsNWidgets(2));
    await tester.runAsync(() async {
      await tester.tap(find.byKey(const ValueKey('import-confirm')));
      await Future<void>.delayed(const Duration(milliseconds: 300));
    });
    await tester.pumpAndSettle();
    final ups = (await tester.runAsync(() => store.uploads(caseId: 'g1')))!;
    expect(ups, hasLength(2));
    expect(ups.every((u) => u.captureSource == 'GALLERY' && u.capturedAt == null && u.latitude == null && u.photoCategory == 'BOUNDARY'), isTrue);
  });

  testWidgets('drawing editor: toolbar, texture picker and save as schema v2', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.5;
    addTearDown(tester.view.reset);
    final (store, overrides) = await testEnv([financeCase('d1')]);
    await tester.pumpWidget(wrap(const DrawingEditorScreen('d1', 'new'), overrides));
    await tester.pumpAndSettle();
    for (final t in ['Select', 'Point', 'Line', 'Boundary', 'Room', 'Texture', 'Measure', 'Symbols', 'Text', 'Eraser', 'More']) {
      expect(find.byKey(ValueKey('tool-$t')), findsOneWidget, reason: t);
    }
    await tester.tap(find.byKey(const ValueKey('tool-Boundary')));
    await tester.pump();
    final canvas = find.byKey(const ValueKey('drawing-canvas'));
    final origin = tester.getTopLeft(canvas);
    for (final p in const [Offset(100, 100), Offset(300, 100), Offset(300, 300), Offset(100, 300)]) {
      await tester.tapAt(origin + p);
      await tester.pump();
    }
    expect(find.byKey(const ValueKey('close-shape')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('close-shape')));
    await tester.pumpAndSettle();
    expect(find.text('Boundary'), findsWidgets);
    await tester.tap(find.byKey(const ValueKey('shape-texture')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('material-grass')));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Save'));
    await tester.pumpAndSettle();
    final recs = await store.records('d1', Entity.drawing);
    final data = recs.single.data['data'] as Map;
    expect(data['schemaVersion'], 2);
    expect((data['shapes'] as List).single['material'], 'grass');
    expect((data['shapes'] as List).single['kind'], 'boundary');
  });

  testWidgets('property location: fresh fix, mismatch needs an explanation, saved offline', (tester) async {
    tester.view.physicalSize = const Size(1080, 2600);
    tester.view.devicePixelRatio = 2.5;
    addTearDown(tester.view.reset);
    final snap = financeCase('L1')..['property'] = {'id': 'p', 'version': 1, 'latitude': '13.0828', 'longitude': '80.270718', 'addressLine1': '12 Anna Salai', 'city': 'Chennai'};
    final (store, overrides) = await testEnv([snap]);
    final fake = FakeLocation(fix: LocationFix(latitude: 13.0845, longitude: 80.2707, accuracyM: 4.2, altitudeM: 9, fixTime: DateTime.now()));
    await tester.pumpWidget(wrap(const PropertyLocationScreen('L1'), [
      ...overrides,
      locationServiceProvider.overrideWithValue(fake),
      compassProvider.overrideWithValue(null),
    ]));
    await tester.pumpAndSettle();
    expect(find.textContaining('Live fix'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('capture-location')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('captured-card')), findsOneWidget);
    expect(find.text('13.0845000'), findsOneWidget);
    expect(find.text('±4.2 m'), findsOneWidget);
    expect(find.textContaining('Potential location mismatch'), findsOneWidget); // ≈190 m from the assigned pin
    expect(find.textContaining('Address lookup is not configured'), findsOneWidget);
    await tester.scrollUntilVisible(find.byKey(const ValueKey('confirm-location')), 300, scrollable: find.byType(Scrollable).first);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('confirm-location')));
    await tester.pumpAndSettle();
    expect(find.textContaining('Add an explanation'), findsOneWidget);
    expect((await tester.runAsync(() => store.locations(caseId: 'L1')))!, isEmpty);
    await tester.enterText(find.byKey(const ValueKey('location-remarks')), 'Assigned pin is on the main road');
    await tester.runAsync(() async {
      await tester.tap(find.byKey(const ValueKey('confirm-location')));
      await Future<void>.delayed(const Duration(milliseconds: 300));
    });
    await tester.pumpAndSettle();
    final saved = (await tester.runAsync(() => store.locations(caseId: 'L1')))!;
    expect(saved.single.type, 'ENGINEER_CONFIRMED');
    expect([saved.single.latitude, saved.single.longitude, saved.single.accuracy], [13.0845, 80.2707, 4.2]);
    expect(saved.single.remarks, 'Assigned pin is on the main road');
    expect(saved.single.state, 'pending');
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.textContaining('Waiting to send'), 300, scrollable: find.byType(Scrollable).first);
    expect(find.textContaining('Engineer confirmed'), findsWidgets);
  });
}
