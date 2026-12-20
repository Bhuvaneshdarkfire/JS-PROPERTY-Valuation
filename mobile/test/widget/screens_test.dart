import 'package:dpb_field/core/db/local_store.dart';
import 'package:dpb_field/features/auth/login_screen.dart';
import 'package:dpb_field/features/cases/case_list_screen.dart';
import 'package:dpb_field/features/inspection/measurements_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'helpers.dart';

void main() {
  testWidgets('login validates input before calling the API', (tester) async {
    final (_, overrides) = await testEnv([]);
    await tester.pumpWidget(wrap(const LoginScreen(), overrides));
    await tester.tap(find.widgetWithText(FilledButton, 'Sign in'));
    await tester.pump();
    expect(find.text('Enter a valid email'), findsOneWidget);
    expect(find.text('Password is required'), findsOneWidget);
  });

  testWidgets('case list searches and filters locally (offline)', (tester) async {
    tester.view.physicalSize = const Size(1080, 4800); // tall: the home header, alert and continue strip sit above the cards
    tester.view.devicePixelRatio = 2.5;
    addTearDown(tester.view.reset);
    final (_, overrides) = await testEnv([
      sampleCase('a', 'DPB-2026-00001', 'ASSIGNED', city: 'Chennai'),
      sampleCase('b', 'DPB-2026-00002', 'IN_PROGRESS', city: 'Coimbatore'),
      sampleCase('c', 'DPB-2026-00003', 'CORRECTION_REQUIRED', city: 'Madurai'),
    ]);
    await tester.pumpWidget(wrap(const CaseListScreen(), overrides));
    await tester.pumpAndSettle();
    expect(find.text('DPB-2026-00001'), findsOneWidget);
    expect(find.text('DPB-2026-00003'), findsOneWidget);

    await tester.enterText(find.byType(TextField).first, 'coimbatore');
    await tester.pumpAndSettle();
    expect(find.text('DPB-2026-00002'), findsOneWidget);
    expect(find.text('DPB-2026-00001'), findsNothing);

    await tester.enterText(find.byType(TextField).first, '');
    final chip = find.widgetWithText(ChoiceChip, 'Fix Needed (1)');
    await tester.scrollUntilVisible(chip, 150, scrollable: find.descendant(of: find.byKey(const ValueKey('status-tabs')), matching: find.byType(Scrollable)));
    await tester.pumpAndSettle();
    await tester.tap(chip);
    await tester.pumpAndSettle();
    expect(find.text('DPB-2026-00003'), findsOneWidget);
    expect(find.text('DPB-2026-00002'), findsNothing);
  });

  testWidgets('measurement entry derives area and saves to the offline queue', (tester) async {
    final (store, overrides) = await testEnv([sampleCase('m', 'DPB-M', 'IN_PROGRESS')]);
    await tester.pumpWidget(wrap(const MeasurementsScreen('m'), overrides));
    await tester.pumpAndSettle();
    expect(find.text('No measurements yet'), findsOneWidget);

    await tester.tap(find.text('Add measurement'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextFormField, 'Label (e.g. Plot – front, Hall) *'), 'Front plot');
    await tester.enterText(find.widgetWithText(TextFormField, 'Length'), '40');
    await tester.enterText(find.widgetWithText(TextFormField, 'Width'), '60');
    await tester.pump();
    expect(find.text('2,400'), findsOneWidget); // live L × W preview

    await tester.ensureVisible(find.widgetWithText(FilledButton, 'Save'));
    await tester.tap(find.widgetWithText(FilledButton, 'Save'));
    await tester.pumpAndSettle();
    expect(find.text('Front plot'), findsOneWidget);
    expect(find.text('2,400 sq ft'), findsOneWidget);
    expect(find.text('Waiting to send'), findsOneWidget);

    final ops = await store.outbox();
    expect(ops.single.action, 'create');
    final rec = (await store.record(ops.single.localId))!;
    expect(rec.data['area'], 2400);
    expect(rec.entity, Entity.measurement);
  });

  testWidgets('locked cases are read-only', (tester) async {
    final (_, overrides) = await testEnv([sampleCase('s', 'DPB-S', 'SUBMITTED')]);
    await tester.pumpWidget(wrap(const MeasurementsScreen('s'), overrides));
    await tester.pumpAndSettle();
    expect(find.text('Add measurement'), findsNothing);
  });
}
