import 'package:dpb_field/core/api/api_exception.dart';
import 'package:dpb_field/core/db/working_case.dart';
import 'package:dpb_field/core/providers.dart';
import 'package:dpb_field/core/utils/format.dart';
import 'package:dpb_field/features/auth/login_screen.dart';
import 'package:dpb_field/features/cases/case_detail_screen.dart';
import 'package:dpb_field/features/cases/case_progress.dart';
import 'package:dpb_field/features/cases/case_list_screen.dart';
import 'package:dpb_field/features/drawing/drawing_controller.dart';
import 'package:dpb_field/features/drawing/drawing_model.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'widget/helpers.dart';

WorkingCase wc(Map<String, dynamic> snapshot) => mergeCase(snapshot, const [], const []);

void main() {
  group('Close Shape tool', () {
    test('needs at least three points, then closes the outline into a shape', () {
      final ctl = DrawingController(DrawingDoc.fromJson(null))..mode = EditorMode.line;
      ctl.tap(0, 0);
      ctl.tap(100, 0);
      expect(ctl.canClose, isFalse);
      expect(ctl.closeChain(), isNull);
      ctl.tap(100, 100);
      expect(ctl.canClose, isTrue);
      final id = ctl.closeChain();
      expect(id, isNotNull);
      expect(ctl.doc.shapes.single.pointIds, hasLength(3));
      expect(ctl.doc.segments, hasLength(3)); // closing wall added
      expect(ctl.doc.shapes.single.kind, ShapeKind.boundary);
      expect(ctl.chain, isEmpty);
      expect(ctl.selection?.id, id);
      // No physical area is invented from screen coordinates.
      expect(ctl.doc.totalBoundaryArea, isNull);
      ctl.undo();
      expect(ctl.doc.shapes, isEmpty);
    });
  });

  group('login error banners', () {
    test('map server errors to the right state', () {
      expect(loginIssueOf(ApiException('Invalid email or password', statusCode: 401)), LoginIssue.invalid);
      expect(loginIssueOf(ApiException('Account disabled', statusCode: 401)), LoginIssue.deactivated);
      expect(loginIssueOf(ApiException('Too many', statusCode: 429, code: 'ACCOUNT_LOCKED')), LoginIssue.locked);
      expect(loginIssueOf(ApiException('No connection')), LoginIssue.offline);
      expect(loginIssueOf(ApiException('Admins', code: 'NOT_ENGINEER')), LoginIssue.notEngineer);
      expect(loginIssueOf(ApiException('Server error (500)', statusCode: 500)), LoginIssue.other);
      expect(loginIssueOf(Exception('x')), LoginIssue.other);
    });
  });

  group('inspection checklist', () {
    test('flags missing required sections and points at the first one', () {
      final s = caseSections(wc(sampleCase('a', 'R1', 'IN_PROGRESS')));
      expect(s, hasLength(10)); // includes the optional Property Location section
      expect(s[0].state, SectionState.next); // property type missing
      expect(s[1].state, SectionState.done); // owner name present
      expect(s[2].state, SectionState.required);
      expect(s[3].state, SectionState.optional); // valuation is optional
      expect(s[8].state, SectionState.optional); // property location (recommended)
      expect(s[9].state, SectionState.locked);
      expect(completedSections(s), 1);
      expect(nextSection(s)?.key, 'property');
    });

    test('reviewer comments highlight their section on corrections', () {
      final snap = sampleCase('b', 'R2', 'CORRECTION_REQUIRED')
        ..['reviewComments'] = [
          {'id': 'r1', 'section': 'photos', 'comment': 'Add front elevation', 'resolvedAt': null},
        ];
      final s = caseSections(wc(snap));
      expect(s.firstWhere((x) => x.key == 'photos').state, SectionState.reviewer);
      expect(nextSection(s)?.key, 'photos');
      expect(s.last.title, 'Review & Resubmit');
    });

    test('submitted cases mark review done and suggest nothing to edit', () {
      final s = caseSections(wc(sampleCase('c', 'R3', 'APPROVED')));
      expect(s.last.state, SectionState.done);
      expect(nextSection(s), isNull);
    });
  });

  test('timeAgo', () {
    final now = DateTime(2026, 12, 19, 12);
    expect(timeAgo(now.subtract(const Duration(seconds: 20)), now: now), 'just now');
    expect(timeAgo(now.subtract(const Duration(minutes: 12)), now: now), '12 mins ago');
    expect(timeAgo(now.subtract(const Duration(hours: 1)), now: now), '1 hr ago');
    expect(timeAgo(now.subtract(const Duration(days: 2)), now: now), '2 days ago');
  });

  testWidgets('case overview shows progress, checklist and the next step', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.5;
    addTearDown(tester.view.reset);
    final (_, overrides) = await testEnv([sampleCase('a', 'DPB-1', 'IN_PROGRESS', title: 'Lakshmi Villa')]);
    await tester.pumpWidget(wrap(const CaseDetailScreen('a'), overrides));
    await tester.pumpAndSettle();
    expect(find.text('Lakshmi Villa'), findsWidgets);
    expect(find.text('1 of 10 Done'), findsOneWidget);
    expect(find.text('1. Property'), findsOneWidget);
    expect(find.text('Continue Property Information'), findsOneWidget);
  });

  testWidgets('cases home shows real counts, correction alert and continue strip', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.5;
    addTearDown(tester.view.reset);
    final corr = sampleCase('c', 'DPB-3', 'CORRECTION_REQUIRED')
      ..['reviewComments'] = [
        {'id': 'r1', 'section': null, 'comment': 'Retake photos', 'resolvedAt': null},
      ];
    final (_, overrides) = await testEnv([sampleCase('a', 'DPB-1', 'IN_PROGRESS'), sampleCase('b', 'DPB-2', 'SUBMITTED'), corr]);
    await tester.pumpWidget(wrap(const CaseListScreen(), [
      ...overrides,
      notificationsProvider.overrideWith((ref) async => {'data': [], 'unreadCount': 4}),
    ]));
    await tester.pumpAndSettle();
    expect(find.text('1 case needs correction'), findsOneWidget);
    expect(find.text('DPB-3: Retake photos'), findsOneWidget);
    expect(find.text('All (3)'), findsOneWidget); // real case count
    expect(find.text('Continue inspection'), findsOneWidget);
  });
}
