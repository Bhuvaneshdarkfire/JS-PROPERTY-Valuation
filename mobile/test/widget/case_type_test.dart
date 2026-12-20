import 'package:dpb_field/core/db/local_store.dart';
import 'package:dpb_field/core/db/working_case.dart';
import 'package:dpb_field/features/cases/case_card.dart';
import 'package:dpb_field/features/cases/case_progress.dart';
import 'package:dpb_field/features/inspection/site_inspection_screen.dart';
import 'package:dpb_field/core/theme.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import 'helpers.dart';

const stageType = {
  'id': 't2',
  'name': 'Stage Case',
  'code': 'STAGE',
  'color': '#D97706',
  'stages': ['Foundation', 'Plinth level', 'Roof slab'],
  'requireStage': true,
};

Map<String, dynamic> stageCase({Map<String, dynamic>? inspection}) =>
    {...sampleCase('s1', 'BA-2026-000009', 'IN_PROGRESS'), 'caseType': stageType, 'inspection': inspection};

WorkingCase wc(Map<String, dynamic> s) => mergeCase(s, const [], const []);

void main() {
  group('case type model', () {
    test('parses the server payload and tolerates bad colours', () {
      final t = wc(stageCase()).caseType!;
      expect(t.name, 'Stage Case');
      expect(t.tracksStages, isTrue);
      expect(t.requireStage, isTrue);
      expect(t.colorValue, 0xFFD97706);
      expect(CaseTypeInfo.fromJson({'name': 'X', 'color': 'orange'}).colorValue, 0xFF2563EB);
      expect(wc(sampleCase('n', 'R', 'ASSIGNED')).caseType, isNull); // cases from before case types existed
    });

    test('a required stage keeps the inspection section incomplete until recorded', () {
      final base = {'id': 'i1', 'version': 1, 'inspectedAt': '2026-12-19T05:00:00Z', 'buildingCondition': 'Under Construction'};
      expect(CaseProgress(wc(stageCase(inspection: base))).inspection, isFalse);
      expect(CaseProgress(wc(stageCase(inspection: {...base, 'constructionStage': 'Roof slab'}))).inspection, isTrue);
      final normal = {...sampleCase('n', 'R', 'IN_PROGRESS'), 'caseType': {...stageType, 'stages': [], 'requireStage': false}, 'inspection': base};
      expect(CaseProgress(wc(normal)).inspection, isTrue);
    });
  });

  testWidgets('case card shows the case type chip', (tester) async {
    final (_, overrides) = await testEnv([]);
    await tester.pumpWidget(wrap(Scaffold(body: ListView(children: [CaseCard(wc(stageCase()))])), overrides));
    await tester.pump();
    expect(find.byKey(const ValueKey('case-type-STAGE')), findsOneWidget);
    expect(find.text('Stage Case'), findsOneWidget);
  });

  testWidgets('site inspection records the construction stage for stage cases', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.6;
    addTearDown(tester.view.reset);
    final (store, overrides) = await testEnv([stageCase(inspection: {'id': 'i1', 'version': 1, 'inspectedAt': '2026-12-19T05:00:00Z', 'buildingCondition': 'Under Construction'})]);
    final router = GoRouter(routes: [
      GoRoute(path: '/', builder: (_, _) => const Scaffold(body: Text('HOME'))),
      GoRoute(path: '/i', builder: (_, _) => const SiteInspectionScreen('s1')),
    ]);
    await tester.pumpWidget(ProviderScope(overrides: overrides, retry: (_, _) => null, child: MaterialApp.router(theme: buildTheme(), routerConfig: router)));
    router.push('/i');
    await tester.pumpAndSettle();

    final section = find.byKey(const ValueKey('stage-section'));
    await tester.scrollUntilVisible(section, 300, scrollable: find.byType(Scrollable).first);
    expect(find.textContaining('Required before submission'), findsOneWidget);
    final tile = find.descendant(of: section, matching: find.text('Plinth level'));
    await tester.ensureVisible(tile);
    await tester.pumpAndSettle();
    await tester.tap(tile);
    await tester.pumpAndSettle();
    await tester.pumpAndSettle();
    final pct = find.descendant(of: section, matching: find.byType(TextFormField)).last;
    await tester.ensureVisible(pct);
    await tester.pumpAndSettle();
    await tester.enterText(pct, '40');

    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();

    expect(find.text('HOME'), findsOneWidget); // saved and closed
    final recs = await store.records('s1', Entity.inspection);
    expect(recs.single.data['constructionStage'], 'Plinth level');
    expect(recs.single.data['stageProgress'], 40);
  });

  testWidgets('normal cases do not show the stage section', (tester) async {
    final (_, overrides) = await testEnv([{...sampleCase('n1', 'R1', 'IN_PROGRESS'), 'caseType': {...stageType, 'code': 'NORMAL', 'name': 'Normal Case', 'stages': [], 'requireStage': false}}]);
    await tester.pumpWidget(wrap(const SiteInspectionScreen('n1'), overrides));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('stage-section')), findsNothing);
  });
}
