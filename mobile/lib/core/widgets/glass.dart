import 'package:material_ui/material_ui.dart';

import '../theme.dart';

/// Flat Cool-Alabaster canvas painted behind every page (see the page
/// transitions in app_theme.dart). Kept under its old name so screens are untouched.
class GlassBackdrop extends StatelessWidget {
  const GlassBackdrop({super.key, required this.child, this.grid = true});
  final Widget child;
  final bool grid;

  @override
  Widget build(BuildContext context) => ColoredBox(color: AppColors.canvas, child: child);
}

/// Solid white card with a 1px hairline and a soft shadow (16px radius).
class GlassCard extends StatelessWidget {
  const GlassCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(16),
    this.radius = 16,
    this.tint,
    this.borderColor,
    this.onTap,
    this.blur = 0,
    this.shadow = true,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final double radius;

  /// Background colour; defaults to white.
  final Color? tint;
  final Color? borderColor;
  final VoidCallback? onTap;

  /// Unused (kept for call-site compatibility).
  final double blur;
  final bool shadow;

  @override
  Widget build(BuildContext context) {
    final r = BorderRadius.circular(radius);
    Widget content = Padding(padding: padding, child: child);
    if (onTap != null) {
      content = InkWell(borderRadius: r, onTap: onTap, child: content);
    }
    return Material(
      color: tint ?? AppColors.surface,
      borderRadius: r,
      clipBehavior: Clip.antiAlias,
      shadowColor: Colors.transparent,
      child: DecoratedBox(
        position: DecorationPosition.foreground,
        decoration: BoxDecoration(borderRadius: r, border: Border.all(color: borderColor ?? AppColors.hairline)),
        child: content,
      ),
    ).withShadow(shadow, r);
  }
}

extension on Widget {
  Widget withShadow(bool on, BorderRadius r) => on
      ? DecoratedBox(decoration: BoxDecoration(borderRadius: r, boxShadow: const [BoxShadow(color: Color(0x0F1D2024), blurRadius: 12, offset: Offset(0, 3))]), child: this)
      : this;
}

/// A full-width solid bar (bottom action bars, sticky footers).
class GlassBar extends StatelessWidget {
  const GlassBar({super.key, required this.child, this.padding = EdgeInsets.zero, this.top = false, this.bottom = false});
  final Widget child;
  final EdgeInsetsGeometry padding;

  /// Draw a hairline at the top (bottom bars) or bottom (headers) edge.
  final bool top, bottom;

  @override
  Widget build(BuildContext context) {
    const line = BorderSide(color: AppColors.hairline);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: AppColors.surface,
        border: Border(top: top ? line : BorderSide.none, bottom: bottom ? line : BorderSide.none),
        boxShadow: top ? const [BoxShadow(color: Color(0x141D2024), blurRadius: 16, offset: Offset(0, -4))] : null,
      ),
      child: Padding(padding: padding, child: child),
    );
  }
}

/// Rounded progress track used on case cards and the case overview.
class ProgressTrack extends StatelessWidget {
  const ProgressTrack(this.value, {super.key, this.height = 8, this.color = AppColors.primary, this.radius, this.background = AppColors.sand});
  final double value;
  final double height;
  final Color color;
  /// Corner radius; defaults to fully rounded. Use 0 for an edge-to-edge strip.
  final double? radius;
  final Color background;

  @override
  Widget build(BuildContext context) => ClipRRect(
        borderRadius: BorderRadius.circular(radius ?? height),
        child: SizedBox(
          height: height,
          child: Stack(fit: StackFit.expand, children: [
            ColoredBox(color: background),
            FractionallySizedBox(
              alignment: Alignment.centerLeft,
              widthFactor: value.clamp(0, 1).toDouble(),
              child: DecoratedBox(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(radius ?? height),
                  color: color,
                ),
              ),
            ),
          ]),
        ),
      );
}

/// Small rounded label: status pills, counters, "pending" tags.
class Pill extends StatelessWidget {
  const Pill(this.text, {super.key, this.icon, this.bg = AppColors.sand, this.fg = AppColors.graphite, this.mono = false, this.square = false});
  final String text;
  final IconData? icon;
  final Color bg, fg;
  final bool mono, square;

  @override
  Widget build(BuildContext context) => Container(
        padding: EdgeInsets.symmetric(horizontal: square ? 8 : 10, vertical: square ? 3 : 5),
        decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(square ? 8 : 999)),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          if (icon != null) ...[Icon(icon, size: 14, color: fg), const SizedBox(width: 4)],
          Flexible(child: Text(text, maxLines: 1, overflow: TextOverflow.ellipsis, style: (mono ? AppText.mono : AppText.labelMd).copyWith(color: fg, fontWeight: FontWeight.w700))),
        ]),
      );
}

/// Rounded square holding an icon (checklist rows, list leading icons).
class IconTile extends StatelessWidget {
  const IconTile(this.icon, {super.key, this.bg = AppColors.sand, this.fg = AppColors.graphite, this.size = 40});
  final IconData icon;
  final Color bg, fg;
  final double size;

  @override
  Widget build(BuildContext context) => Container(
        width: size,
        height: size,
        decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(size * 0.32)),
        child: Icon(icon, color: fg, size: size * 0.55),
      );
}

/// The JS brand mark (house + engineer in a hard hat). [onDark] picks the white
/// version for graphite backgrounds; otherwise the graphite version.
class BrandMark extends StatelessWidget {
  const BrandMark({super.key, this.size = 56, this.onDark = true});
  final double size;
  final bool onDark;
  @override
  Widget build(BuildContext context) => Image.asset(
        onDark ? 'assets/brand/mark_white.png' : 'assets/brand/mark_dark.png',
        height: size,
        fit: BoxFit.contain,
        semanticLabel: 'JS Property Valuation',
        filterQuality: FilterQuality.medium,
      );
}

/// Full logo with the "JS" letters, for the splash and sign-in screens.
class BrandLogo extends StatelessWidget {
  const BrandLogo({super.key, this.height = 160, this.onDark = true});
  final double height;
  final bool onDark;
  @override
  Widget build(BuildContext context) => Image.asset(
        onDark ? 'assets/brand/logo_white.png' : 'assets/brand/logo_dark.png',
        height: height,
        fit: BoxFit.contain,
        semanticLabel: 'JS Property Valuation',
        filterQuality: FilterQuality.medium,
      );
}
