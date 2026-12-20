import 'package:material_ui/material_ui.dart';

import '../theme.dart';
import '../utils/format.dart';
import 'glass.dart';

/// Colour-coded case status pill.
class StatusChip extends StatelessWidget {
  const StatusChip(this.status, {super.key, this.dense = false});
  final String status;
  final bool dense;

  static (Color, Color) colors(String s) => switch (s) {
        'NEW' || 'ASSIGNED' => (AppColors.vermilionTint, AppColors.onVermilionTint),
        'IN_PROGRESS' => (AppColors.warningContainer, AppColors.onWarningContainer),
        'SUBMITTED' || 'RESUBMITTED' || 'UNDER_REVIEW' => (AppColors.sand, AppColors.graphite),
        'CORRECTION_REQUIRED' => (AppColors.vermilionTint, AppColors.vermilion),
        'APPROVED' => (AppColors.successContainer, AppColors.onSuccessContainer),
        'REJECTED' || 'CANCELLED' => (AppColors.errorContainer, AppColors.onErrorContainer),
        _ => (AppColors.surfaceContainer, AppColors.textMuted),
      };

  static IconData icon(String s) => switch (s) {
        'NEW' => Icons.fiber_new_outlined,
        'ASSIGNED' => Icons.assignment_ind_outlined,
        'IN_PROGRESS' => Icons.pending_actions,
        'SUBMITTED' || 'RESUBMITTED' => Icons.outbox_outlined,
        'UNDER_REVIEW' => Icons.rate_review_outlined,
        'CORRECTION_REQUIRED' => Icons.warning_amber_rounded,
        'APPROVED' => Icons.check_circle,
        _ => Icons.block,
      };

  static String label(String s) => switch (s) {
        'CORRECTION_REQUIRED' => 'Fix needed',
        'ASSIGNED' || 'NEW' => 'To do',
        'IN_PROGRESS' => 'In progress',
        'SUBMITTED' || 'RESUBMITTED' => 'Sent to office',
        'UNDER_REVIEW' => 'Office checking',
        'APPROVED' => 'Approved',
        _ => humanize(s),
      };

  @override
  Widget build(BuildContext context) {
    final (bg, fg) = colors(status);
    return Container(
      padding: EdgeInsets.symmetric(horizontal: dense ? 9 : 11, vertical: dense ? 4 : 5),
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(999)),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        if (!dense) ...[Icon(icon(status), size: 14, color: fg), const SizedBox(width: 4)],
        Text(label(status), style: TextStyle(color: fg, fontSize: dense ? 12 : 13, fontWeight: FontWeight.w700)),
      ]),
    );
  }
}

/// Local sync state of a record or file.
class SyncStateBadge extends StatelessWidget {
  const SyncStateBadge(this.state, {super.key});
  final String? state;

  @override
  Widget build(BuildContext context) {
    final (icon, color, text) = switch (state) {
      'pending' || 'uploading' => (Icons.schedule_send_outlined, AppColors.warning, 'Waiting to send'),
      'local' => (Icons.phone_android, AppColors.graphite, 'Saved on phone'),
      'failed' => (Icons.error_outline, AppColors.danger, 'Not sent — try again'),
      'conflict' => (Icons.call_split, AppColors.danger, 'Office changed this'),
      _ => (Icons.cloud_done_outlined, AppColors.success, 'Sent ✓'),
    };
    return Row(mainAxisSize: MainAxisSize.min, children: [
      Icon(icon, size: 16, color: color),
      const SizedBox(width: 4),
      Text(text, style: TextStyle(fontSize: 13, color: color, fontWeight: FontWeight.w600)),
    ]);
  }
}

class SectionCard extends StatelessWidget {
  const SectionCard({super.key, this.title, this.trailing, required this.child, this.padding = const EdgeInsets.all(16)});
  final String? title;
  final Widget? trailing;
  final Widget child;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) => GlassCard(
        padding: padding,
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            if (title != null) ...[
              Row(children: [
                Expanded(child: Text(title!, style: AppText.titleMd)),
                ?trailing,
              ]),
              const SizedBox(height: 12),
            ],
            child,
          ]),
      );
}

class InfoRow extends StatelessWidget {
  const InfoRow(this.label, this.value, {super.key});
  final String label;
  final String? value;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 5),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          SizedBox(width: 130, child: Text(label, style: const TextStyle(color: AppColors.textMuted, fontSize: 14))),
          Expanded(child: Text(value == null || value!.isEmpty ? '—' : value!, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: AppColors.graphite))),
        ]),
      );
}

class EmptyState extends StatelessWidget {
  const EmptyState({super.key, required this.icon, required this.title, this.message, this.action});
  final IconData icon;
  final String title;
  final String? message;
  final Widget? action;

  @override
  Widget build(BuildContext context) => Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Container(
              padding: const EdgeInsets.all(18),
              decoration: const BoxDecoration(color: AppColors.sand, shape: BoxShape.circle),
              child: Icon(icon, size: 40, color: AppColors.graphite),
            ),
            const SizedBox(height: 16),
            Text(title, textAlign: TextAlign.center, style: AppText.titleLg),
            if (message != null) ...[
              const SizedBox(height: 6),
              Text(message!, textAlign: TextAlign.center, style: const TextStyle(color: AppColors.textMuted)),
            ],
            if (action != null) ...[const SizedBox(height: 16), action!],
          ]),
        ),
      );
}

class ErrorView extends StatelessWidget {
  const ErrorView(this.error, {super.key, this.onRetry});
  final Object error;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) => EmptyState(
        icon: Icons.error_outline,
        title: 'Something went wrong',
        message: error.toString(),
        action: onRetry == null ? null : OutlinedButton.icon(onPressed: onRetry, icon: const Icon(Icons.refresh), label: const Text('Try again')),
      );
}

/// Shimmer-free skeleton placeholders (cheap and readable on low-end devices).
class SkeletonList extends StatelessWidget {
  const SkeletonList({super.key, this.count = 5, this.height = 92});
  final int count;
  final double height;

  @override
  Widget build(BuildContext context) => ListView.separated(
        padding: const EdgeInsets.all(16),
        itemCount: count,
        separatorBuilder: (_, _) => const SizedBox(height: 12),
        itemBuilder: (_, _) => Container(
          height: height,
          decoration: BoxDecoration(color: AppColors.surface, borderRadius: BorderRadius.circular(16), border: Border.all(color: AppColors.hairline)),
        ),
      );
}

void showSnack(BuildContext context, String message, {bool error = false}) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(message), backgroundColor: error ? AppColors.danger : AppColors.graphite, behavior: SnackBarBehavior.floating));
}

Future<bool> confirm(BuildContext context, String title, String message, {String ok = 'Confirm', bool destructive = false}) async =>
    await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(title),
        content: Text(message),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
          FilledButton(
            style: destructive ? FilledButton.styleFrom(backgroundColor: AppColors.danger, minimumSize: const Size(64, 44)) : FilledButton.styleFrom(minimumSize: const Size(64, 44)),
            onPressed: () => Navigator.pop(c, true),
            child: Text(ok),
          ),
        ],
      ),
    ) ??
    false;

/// Banner shown when the device is offline.
class OfflineBanner extends StatelessWidget {
  const OfflineBanner({super.key});
  @override
  Widget build(BuildContext context) => Container(
        width: double.infinity,
        color: AppColors.warningContainer,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        child: const Row(children: [
          Icon(Icons.wifi_off, size: 20, color: AppColors.warning),
          SizedBox(width: 10),
          Expanded(child: Text('No internet · Saved on phone. Will send when internet returns.', style: TextStyle(color: AppColors.onWarningContainer, fontSize: 14, fontWeight: FontWeight.w600))),
        ]),
      );
}

/// Tinted message strip: office notes, warnings, tips. [tone] picks the colours.
enum Tone { info, warning, danger, success, accent }

(Color, Color, Color) toneColors(Tone t) => switch (t) {
      Tone.info => (AppColors.sand, AppColors.graphite, AppColors.graphite),
      Tone.warning => (AppColors.warningContainer, AppColors.warning, AppColors.onWarningContainer),
      Tone.danger => (AppColors.errorContainer, AppColors.danger, AppColors.onErrorContainer),
      Tone.success => (AppColors.successContainer, AppColors.success, AppColors.onSuccessContainer),
      Tone.accent => (AppColors.vermilionTint, AppColors.vermilion, AppColors.onVermilionTint),
    };

class AlertBanner extends StatelessWidget {
  const AlertBanner({super.key, required this.icon, required this.text, this.title, this.tone = Tone.info, this.action, this.accentBar = false});
  final IconData icon;
  final String? title;
  final String text;
  final Tone tone;
  final Widget? action;

  /// Thick left accent bar (office notes).
  final bool accentBar;

  @override
  Widget build(BuildContext context) {
    final (bg, iconColor, fg) = toneColors(tone);
    return Container(
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(14),
        border: accentBar ? Border(left: BorderSide(color: tone == Tone.info ? AppColors.vermilion : iconColor, width: 5)) : null,
      ),
      padding: const EdgeInsets.fromLTRB(14, 12, 12, 12),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Icon(icon, color: tone == Tone.info ? AppColors.vermilion : iconColor, size: 22),
        const SizedBox(width: 10),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            if (title != null) Text(title!, style: AppText.labelLg.copyWith(color: fg, fontWeight: FontWeight.w700)),
            Text(text, style: TextStyle(fontSize: 14, height: 1.35, color: fg)),
          ]),
        ),
        if (action != null) ...[const SizedBox(width: 8), action!],
      ]),
    );
  }
}

/// White bottom bar holding the screen's main action, above the system inset.
class StickyActionBar extends StatelessWidget {
  const StickyActionBar({super.key, required this.child, this.note});
  final Widget child;
  final Widget? note;

  @override
  Widget build(BuildContext context) => GlassBar(
        top: true,
        child: SafeArea(
          top: false,
          minimum: const EdgeInsets.fromLTRB(16, 10, 16, 12),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            if (note != null) ...[note!, const SizedBox(height: 8)],
            child,
          ]),
        ),
      );
}

/// Round icon on a warm sand circle (section tiles, list rows).
class IconCircle extends StatelessWidget {
  const IconCircle(this.icon, {super.key, this.size = 48, this.bg = AppColors.sand, this.fg = AppColors.graphite});
  final IconData icon;
  final double size;
  final Color bg, fg;
  @override
  Widget build(BuildContext context) => Container(
        width: size,
        height: size,
        decoration: BoxDecoration(color: bg, shape: BoxShape.circle),
        child: Icon(icon, color: fg, size: size * 0.5),
      );
}

/// Section heading in small caps-like style used between card groups.
class SectionLabel extends StatelessWidget {
  const SectionLabel(this.text, {super.key, this.trailing});
  final String text;
  final Widget? trailing;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(4, 4, 4, 8),
        child: Row(children: [
          Expanded(child: Text(text, style: AppText.titleLg)),
          ?trailing,
        ]),
      );
}
