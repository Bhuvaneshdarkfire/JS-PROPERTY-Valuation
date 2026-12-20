import 'dart:io';

import 'package:dpb_field/core/db/local_store.dart';
import 'package:dpb_field/core/permissions.dart';
import 'package:dpb_field/features/attachments/photo_capture_screen.dart';
import 'package:dpb_field/features/attachments/photos_screen.dart';
import 'package:dpb_field/features/auth/permissions_screen.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'feature_screens_test.dart' show FakePicker, financeCase;
import '../helpers/catalog.dart';
import 'helpers.dart';

class FakePermissions implements AppPermissions {
  FakePermissions(this.state, {this.gps = true});
  final Map<AppPermission, PermState> state;
  bool gps;
  final requests = <AppPermission>[];
  @override
  Future<PermState> status(AppPermission p) async => state[p] ?? PermState.denied;
  @override
  Future<PermState> request(AppPermission p) async {
    requests.add(p);
    return state[p] = PermState.granted;
  }

  @override
  Future<bool> locationServiceOn() async => gps;
  @override
  Future<void> openAppSettings() async {}
  @override
  Future<void> openLocationSettings() async {}
}

/// Small phone (320×640 dp) with large system text: the upload screens must not overflow.
void smallPhone(WidgetTester tester) {
  tester.view.physicalSize = const Size(640, 1280);
  tester.view.devicePixelRatio = 2;
  tester.platformDispatcher.textScaleFactorTestValue = 1.3;
  addTearDown(tester.view.reset);
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
}

void main() {
  setUpAll(loadTestCatalog);
  late Directory tmp;
  setUp(() {
    tmp = Directory.systemTemp.createTempSync('small');
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(const MethodChannel('plugins.flutter.io/path_provider'), (_) async => tmp.path);
    messenger.setMockMethodCallHandler(const MethodChannel('flutter_image_compress'), (_) async => null);
    messenger.setMockMethodCallHandler(const MethodChannel('flutter.baseflow.com/geolocator'), (call) async => call.method == 'isLocationServiceEnabled' ? false : null);
  });
  String jpg(String name) => (File('${tmp.path}/$name')..writeAsBytesSync(List.filled(64, 7))).path;

  testWidgets('photos screen with queued uploads in progress fits a small phone', (tester) async {
    smallPhone(tester);
    final (store, overrides) = await testEnv([financeCase('s1')]);
    await tester.runAsync(() async {
      for (final n in ['a', 'b', 'c']) {
        await store.queueUpload(caseId: 's1', filePath: jpg('$n.jpg'), fileName: '$n.jpg', mime: 'image/jpeg', category: 'EXTERIOR_PHOTO', tag: const PhotoTag(category: 'FRONT_EXTERIOR'));
      }
    });
    await tester.pumpWidget(wrap(const PhotosScreen('s1'), overrides));
    await tester.pumpAndSettle();
    await tester.tap(find.text('All Photos'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('capture screen and gallery import sheet fit a small phone', (tester) async {
    smallPhone(tester);
    final (_, overrides) = await testEnv([financeCase('s2')]);
    await tester.pumpWidget(wrap(PhotoCaptureScreen(caseId: 's2', categoryId: 'FRONT_EXTERIOR', picker: FakePicker([jpg('g1.jpg'), jpg('g2.jpg'), jpg('g3.jpg')])), overrides));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await tester.runAsync(() async {
      await tester.tap(find.text('Gallery'));
      await Future<void>.delayed(const Duration(milliseconds: 300));
    });
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('import-confirm')), findsOneWidget);
    expect(tester.getBottomLeft(find.byKey(const ValueKey('import-confirm'))).dy, lessThanOrEqualTo(640));
    expect(tester.takeException(), isNull);
  });

  testWidgets('permissions screen asks one permission at a time and fits a small phone', (tester) async {
    smallPhone(tester);
    final perms = FakePermissions({AppPermission.location: PermState.denied, AppPermission.camera: PermState.denied, AppPermission.mediaLocation: PermState.denied, AppPermission.notifications: PermState.denied});
    final (_, overrides) = await testEnv([]);
    await tester.pumpWidget(wrap(const PermissionsScreen(), [...overrides, appPermissionsProvider.overrideWithValue(perms)]));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text('Not allowed'), findsWidgets);
    await tester.tap(find.byKey(const ValueKey('perm-allow-all')));
    await tester.pumpAndSettle();
    expect(perms.requests, [AppPermission.location, AppPermission.camera, AppPermission.mediaLocation, AppPermission.notifications]);
    expect(find.text('Not allowed'), findsNothing);
    expect(find.byKey(const ValueKey('perm-continue')), findsOneWidget);
  });

  test('camera and location are requested sequentially, camera first', () async {
    final perms = FakePermissions({AppPermission.location: PermState.denied, AppPermission.camera: PermState.denied});
    final r = await ensureCameraAndLocation(perms);
    expect(perms.requests, [AppPermission.camera, AppPermission.location]);
    expect(r.camera.ok && r.location.ok, isTrue);
  });
}
