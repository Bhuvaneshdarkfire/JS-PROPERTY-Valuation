import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/providers.dart';
import '../../core/theme.dart';
import '../../core/utils/format.dart';
import '../../core/widgets/common.dart';

/// Look of each alert type: colour, icon and short tag.
(Color, IconData, String) alertStyle(String? type) => switch (type) {
      'CASE_ASSIGNED' => (AppColors.vermilion, Icons.assignment_add, 'New case'),
      'CORRECTION_REQUESTED' => (AppColors.warning, Icons.build_circle_outlined, 'Fix needed'),
      'CASE_APPROVED' => (AppColors.success, Icons.verified_rounded, 'Approved'),
      'CASE_REJECTED' => (AppColors.danger, Icons.cancel_outlined, 'Rejected'),
      'CASE_SUBMITTED' => (AppColors.charcoal, Icons.outbox_rounded, 'Sent'),
      _ => (AppColors.graphite, Icons.campaign_outlined, 'Notice'),
    };

class NotificationsScreen extends ConsumerStatefulWidget {
  const NotificationsScreen({super.key});

  @override
  ConsumerState<NotificationsScreen> createState() => _NotificationsScreenState();
}

class _NotificationsScreenState extends ConsumerState<NotificationsScreen> {
  static const _filters = {'all': 'All', 'new': 'New', 'CASE_ASSIGNED': 'New cases', 'CORRECTION_REQUESTED': 'Fix needed', 'CASE_APPROVED': 'Approved'};
  String _filter = 'all';

  Future<void> _markAll() async {
    try {
      await ref.read(apiClientProvider).post('/notifications/read-all');
      ref.invalidate(notificationsProvider);
    } catch (e) {
      if (mounted) showSnack(context, e.toString(), error: true);
    }
  }

  Future<void> _open(Map<String, dynamic> n) async {
    if (n['readAt'] == null) {
      try {
        await ref.read(apiClientProvider).post('/notifications/${n['id']}/read');
      } catch (_) {}
      ref.invalidate(notificationsProvider);
    }
    if (n['caseId'] != null && mounted) {
      // Make sure the latest case state is on the device first.
      ref.read(syncControllerProvider.notifier).sync();
      context.push('/case/${n['caseId']}');
    }
  }

  static String _day(DateTime d) {
    final today = DateUtils.dateOnly(DateTime.now());
    final day = DateUtils.dateOnly(d);
    if (day == today) return 'Today';
    if (day == today.subtract(const Duration(days: 1))) return 'Yesterday';
    if (today.difference(day).inDays < 7) return 'This week';
    return 'Earlier';
  }

  @override
  Widget build(BuildContext context) {
    final async = ref.watch(notificationsProvider);
    final unread = async.value?['unreadCount'] as int? ?? 0;
    return Scaffold(
      body: Column(children: [
        Container(
          color: AppColors.graphite,
          child: SafeArea(
            bottom: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 10, 8, 14),
              child: Row(children: [
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    const Text('Alerts', style: TextStyle(fontFamily: AppFonts.display, fontSize: 24, fontWeight: FontWeight.w800, color: Colors.white)),
                    const SizedBox(height: 4),
                    Row(children: [
                      if (unread > 0)
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
                          decoration: BoxDecoration(color: AppColors.vermilion, borderRadius: BorderRadius.circular(999)),
                          child: Text('$unread new', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 13)),
                        )
                      else
                        const Text('You are all caught up', style: AppText.onDarkBody),
                    ]),
                  ]),
                ),
                if (unread > 0)
                  TextButton.icon(
                    style: TextButton.styleFrom(foregroundColor: Colors.white),
                    onPressed: _markAll,
                    icon: const Icon(Icons.done_all, size: 20),
                    label: const Text('Mark all read'),
                  ),
              ]),
            ),
          ),
        ),
        SizedBox(
          height: 56,
          child: ListView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 4),
            children: [
              for (final e in _filters.entries)
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: ChoiceChip(
                    label: Text(e.value),
                    selected: _filter == e.key,
                    showCheckmark: false,
                    onSelected: (_) => setState(() => _filter = e.key),
                  ),
                ),
            ],
          ),
        ),
        Expanded(
          child: RefreshIndicator(
            onRefresh: () => ref.refresh(notificationsProvider.future),
            child: async.when(
              loading: () => const SkeletonList(height: 84),
              error: (e, _) => ListView(children: [const SizedBox(height: 60), ErrorView(e, onRetry: () => ref.invalidate(notificationsProvider))]),
              data: (res) {
                final all = (res['data'] as List).cast<Map<String, dynamic>>();
                final items = all.where((n) => _filter == 'all' || (_filter == 'new' ? n['readAt'] == null : n['type'] == _filter)).toList();
                if (items.isEmpty) {
                  return ListView(children: [
                    const SizedBox(height: 50),
                    EmptyState(
                      icon: Icons.notifications_off_outlined,
                      title: all.isEmpty ? 'No alerts yet' : 'Nothing here',
                      message: all.isEmpty ? 'New cases and office updates will appear here.' : 'No alerts match this filter.',
                    ),
                  ]);
                }
                final rows = <Widget>[];
                String? lastDay;
                for (final n in items) {
                  final d = parseDate(n['createdAt']);
                  final day = d == null ? 'Earlier' : _day(d);
                  if (day != lastDay) {
                    rows.add(Padding(padding: const EdgeInsets.fromLTRB(4, 14, 4, 8), child: Text(day.toUpperCase(), style: AppText.labelMd.copyWith(letterSpacing: 1.2, fontWeight: FontWeight.w800))));
                    lastDay = day;
                  }
                  rows.add(Padding(padding: const EdgeInsets.only(bottom: 10), child: _AlertCard(n, onTap: () => _open(n))));
                }
                return ListView(padding: const EdgeInsets.fromLTRB(16, 0, 16, 24), children: rows);
              },
            ),
          ),
        ),
      ]),
    );
  }
}

class _AlertCard extends StatelessWidget {
  const _AlertCard(this.n, {required this.onTap});
  final Map<String, dynamic> n;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final unread = n['readAt'] == null;
    final (color, icon, tag) = alertStyle(n['type'] as String?);
    final when = parseDate(n['createdAt']);
    return Material(
      color: unread ? Colors.white : AppColors.sandLight,
      borderRadius: BorderRadius.circular(18),
      elevation: unread ? 2 : 0,
      shadowColor: const Color(0x22000000),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: IntrinsicHeight(
          child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Container(width: 5, color: unread ? color : Colors.transparent),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
                child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Container(
                    width: 46,
                    height: 46,
                    decoration: BoxDecoration(
                      gradient: unread ? LinearGradient(colors: [color, Color.lerp(color, Colors.black, 0.25)!], begin: Alignment.topLeft, end: Alignment.bottomRight) : null,
                      color: unread ? null : color.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Icon(icon, color: unread ? Colors.white : color, size: 24),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Row(children: [
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                          decoration: BoxDecoration(color: color.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(999)),
                          child: Text(tag, style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, color: color)),
                        ),
                        const Spacer(),
                        if (when != null) Text(timeAgo(when), style: AppText.labelMd),
                        if (unread) ...[
                          const SizedBox(width: 6),
                          Container(width: 9, height: 9, decoration: const BoxDecoration(color: AppColors.vermilion, shape: BoxShape.circle)),
                        ],
                      ]),
                      const SizedBox(height: 6),
                      Text('${n['title'] ?? ''}', style: AppText.titleMd.copyWith(fontWeight: unread ? FontWeight.w800 : FontWeight.w600)),
                      const SizedBox(height: 2),
                      Text('${n['body'] ?? ''}', style: AppText.bodyMd),
                      if (n['caseId'] != null) ...[
                        const SizedBox(height: 8),
                        Row(children: [
                          Text('Open case', style: AppText.labelMd.copyWith(color: color, fontWeight: FontWeight.w800)),
                          Icon(Icons.chevron_right_rounded, size: 18, color: color),
                        ]),
                      ],
                    ]),
                  ),
                ]),
              ),
            ),
          ]),
        ),
      ),
    );
  }
}
