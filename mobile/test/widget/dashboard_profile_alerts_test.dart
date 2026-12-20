import 'package:dpb_field/core/api/api_client.dart';
import 'package:dpb_field/core/db/working_case.dart';
import 'package:dpb_field/core/location/map_tiles.dart';
import 'package:dpb_field/core/notify/case_alerts.dart';
import 'package:dpb_field/core/providers.dart';
import 'package:dpb_field/features/cases/case_list_screen.dart';
import 'package:dpb_field/features/cases/case_stats.dart';
import 'package:dpb_field/features/dashboard/dashboard_screen.dart';
import 'package:dpb_field/features/notifications/notifications_screen.dart';
import 'package:dpb_field/features/profile/profile_screen.dart';
import 'package:dpb_field/features/profile/settings_screen.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'helpers.dart';

Map<String, dynamic> typed(Map<String, dynamic> c, String typeId, String name, {String? submittedAt, String? approvedAt}) => c
  ..['caseType'] = {'id': typeId, 'name': name, 'code': typeId, 'color': '#D03B24'}
  ..['submittedAt'] = submittedAt
  ..['approvedAt'] = approvedAt;

void tall(WidgetTester t) {
  t.view.physicalSize = const Size(1080, 4200);
  t.view.devicePixelRatio = 2.5;
  addTearDown(t.view.reset);
}

class _FakeApi extends ApiClient {
  _FakeApi(this.items) : super(FakeTokens());
  List<Map<String, dynamic>> items;
  @override
  Future<T> get<T>(String path, {Map<String, dynamic>? query}) async => {'data': items, 'unreadCount': items.length} as T;
}

void main() {
  test('case stats count by status, this month and case type from real data only', () {
    final now = DateTime(2026, 12, 20);
    WorkingCase wc(Map<String, dynamic> s) => WorkingCase(snapshot: s, property: const {}, inspection: const {}, valuation: const {}, measurements: const [], drawings: const [], attachments: const [], uploads: const [], records: const []);
    final cases = [
      wc(typed(sampleCase('a', 'A', 'APPROVED'), 'n', 'Normal Case', submittedAt: '2026-12-05T10:00:00Z', approvedAt: '2026-12-06T10:00:00Z')),
      wc(typed(sampleCase('b', 'B', 'SUBMITTED'), 's', 'Stage Case', submittedAt: '2026-11-25T10:00:00Z')),
      wc(typed(sampleCase('c', 'C', 'IN_PROGRESS'), 's', 'Stage Case')),
      wc(sampleCase('d', 'D', 'CORRECTION_REQUIRED')),
    ];
    final s = CaseStats(cases, now);
    expect([s.total, s.toDo, s.working, s.fixNeeded, s.sent, s.approved], [4, 0, 1, 1, 1, 1]);
    expect(s.sentThisMonth, 1); // B was sent in November
    expect(s.approvedThisMonth, 1);
    final types = s.byType();
    expect(types.first.name, 'Stage Case');
    expect(types.first.total, 2);
    expect(types.first.done, 1);
    expect(types.first.doneThisMonth, 0);
    expect(types.map((t) => t.name), containsAll(['Normal Case', 'No case type']));
  });

  testWidgets('dashboard shows real counts, quick actions and uploads', (tester) async {
    tall(tester);
    final (_, o) = await testEnv([sampleCase('a', 'DPB-1', 'IN_PROGRESS'), sampleCase('b', 'DPB-2', 'SUBMITTED'), sampleCase('c', 'DPB-3', 'CORRECTION_REQUIRED')]);
    await tester.pumpWidget(wrap(const DashboardScreen(), o));
    await tester.pumpAndSettle();
    expect(find.text('1/3'), findsOneWidget); // sent out of all
    expect(find.text('3 total'), findsOneWidget);
    expect(find.text('Quick actions'), findsOneWidget);
    expect(find.byKey(const ValueKey('qa-uploads')), findsOneWidget);
    expect(find.text('Everything is sent'), findsOneWidget);
    expect(find.text('1 case needs correction'), findsOneWidget);
  });

  testWidgets('profile shows this month and case types; settings sit behind the menu; no About', (tester) async {
    tall(tester);
    final now = DateTime.now().toUtc().toIso8601String();
    final (_, o) = await testEnv([
      typed(sampleCase('a', 'A', 'SUBMITTED'), 's', 'Stage Case', submittedAt: now),
      typed(sampleCase('b', 'B', 'IN_PROGRESS'), 'n', 'Normal Case'),
      typed(sampleCase('c', 'C', 'ASSIGNED'), 'n', 'Normal Case'),
    ]);
    await tester.pumpWidget(wrap(const ProfileScreen(), o));
    await tester.pumpAndSettle();
    expect(find.text('Cases completed this month'), findsOneWidget);
    expect(find.text('Normal Case'), findsOneWidget);
    expect(find.text('Stage Case'), findsOneWidget);
    expect(find.text('1 completed · 1 this month'), findsOneWidget);
    expect(find.text('About'), findsNothing);
    expect(find.text('Clear cached photos'), findsNothing);
    await tester.tap(find.byKey(const ValueKey('profile-menu')));
    await tester.pumpAndSettle();
    expect(find.text('Settings'), findsOneWidget);
    expect(find.text('Sign out'), findsOneWidget);
  });

  testWidgets('settings keeps the account and app options', (tester) async {
    final (_, o) = await testEnv([]);
    await tester.pumpWidget(wrap(const SettingsScreen(), o));
    await tester.pumpAndSettle();
    for (final t in ['Edit name & phone', 'Change password', 'App permissions', 'Uploads', 'Clear cached photos', 'Sign out']) {
      expect(find.text(t), findsOneWidget, reason: t);
    }
  });

  testWidgets('alerts show type tags, new count and filter', (tester) async {
    final (_, o) = await testEnv([]);
    final now = DateTime.now().toUtc().toIso8601String();
    await tester.pumpWidget(wrap(const NotificationsScreen(), [
      ...o,
      notificationsProvider.overrideWith((ref) async => {
            'data': [
              {'id': '1', 'type': 'CASE_ASSIGNED', 'title': 'New case assigned', 'body': 'Case X-1 has been assigned to you.', 'caseId': 'c1', 'readAt': null, 'createdAt': now},
              {'id': '2', 'type': 'CASE_APPROVED', 'title': 'Case approved', 'body': 'X-0 approved', 'caseId': null, 'readAt': now, 'createdAt': now},
            ],
            'unreadCount': 1,
          }),
    ]));
    await tester.pumpAndSettle();
    expect(find.text('1 new'), findsOneWidget);
    expect(find.text('TODAY'), findsOneWidget);
    expect(find.text('New case'), findsOneWidget);
    expect(find.text('Approved'), findsNWidgets(2)); // filter chip + tag
    await tester.tap(find.text('New cases'));
    await tester.pumpAndSettle();
    expect(find.text('Case approved'), findsNothing);
    expect(find.text('New case assigned'), findsOneWidget);
  });

  testWidgets('cases map view shows only real pins', (tester) async {
    tall(tester);
    final pinned = sampleCase('a', 'DPB-1', 'IN_PROGRESS');
    (pinned['property'] as Map)['latitude'] = 11.66;
    (pinned['property'] as Map)['longitude'] = 78.14;
    final (_, o) = await testEnv([pinned, sampleCase('b', 'DPB-2', 'ASSIGNED')]);
    await tester.pumpWidget(wrap(const CaseListScreen(), [...o, mapTilesProvider.overrideWithValue(const NoTileProvider())]));
    await tester.pumpAndSettle();
    await tester.tap(find.descendant(of: find.byKey(const ValueKey('case-view')), matching: find.text('Map')));
    await tester.pumpAndSettle();
    expect(find.text('1 on map · 1 without pin'), findsOneWidget);
    expect(find.text('Tap a pin to see the case'), findsOneWidget);
  });

  test('new alerts: first check sets a starting point, later checks return only newer unread ones', () async {
    FlutterSecureStorage.setMockInitialValues({});
    final api = _FakeApi([
      {'id': '1', 'type': 'CASE_ASSIGNED', 'createdAt': '2026-12-20T08:00:00.000Z', 'readAt': null},
    ]);
    expect(await CaseAlerts.fetchNew(api), isEmpty);
    api.items = [
      {'id': '2', 'type': 'CASE_ASSIGNED', 'createdAt': '2026-12-20T09:00:00.000Z', 'readAt': null},
      {'id': '1', 'type': 'CASE_ASSIGNED', 'createdAt': '2026-12-20T08:00:00.000Z', 'readAt': null},
    ];
    final news = await CaseAlerts.fetchNew(api);
    expect(news.map((n) => n['id']), ['2']);
    expect(await CaseAlerts.fetchNew(api), isEmpty); // not announced twice
  });
}
