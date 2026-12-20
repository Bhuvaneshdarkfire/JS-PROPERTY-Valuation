import 'package:material_ui/material_ui.dart';

import 'app_colors.dart';

/// Font families bundled in assets/fonts (SIL Open Font License).
class AppFonts {
  static const display = 'PlusJakartaSans';
  static const body = 'Inter';
  static const mono = 'SourceCodePro';
}

/// Type scale: Plus Jakarta Sans for headings and big numbers, Inter (≥14 px body) for labels.
class AppText {
  static const headlineLg = TextStyle(fontFamily: AppFonts.display, fontSize: 26, height: 32 / 26, letterSpacing: -0.4, fontWeight: FontWeight.w800, color: AppColors.ink);
  static const headlineMd = TextStyle(fontFamily: AppFonts.display, fontSize: 21, height: 28 / 21, letterSpacing: -0.2, fontWeight: FontWeight.w700, color: AppColors.ink);
  static const titleLg = TextStyle(fontFamily: AppFonts.display, fontSize: 18, height: 24 / 18, fontWeight: FontWeight.w700, color: AppColors.ink);
  static const titleMd = TextStyle(fontFamily: AppFonts.body, fontSize: 16, height: 22 / 16, fontWeight: FontWeight.w600, color: AppColors.ink);
  static const bodyLg = TextStyle(fontFamily: AppFonts.body, fontSize: 16, height: 1.5, color: AppColors.ink);
  static const bodyMd = TextStyle(fontFamily: AppFonts.body, fontSize: 14, height: 20 / 14, color: AppColors.textMuted);
  static const labelLg = TextStyle(fontFamily: AppFonts.body, fontSize: 15, height: 20 / 15, fontWeight: FontWeight.w600, color: AppColors.ink);
  static const labelMd = TextStyle(fontFamily: AppFonts.body, fontSize: 13, height: 18 / 13, fontWeight: FontWeight.w500, color: AppColors.textMuted);
  static const mono = TextStyle(fontFamily: AppFonts.mono, fontSize: 13, height: 18 / 13, fontWeight: FontWeight.w600, color: AppColors.charcoal);
  static const statNumber = TextStyle(fontFamily: AppFonts.display, fontSize: 30, height: 34 / 30, letterSpacing: -0.4, fontWeight: FontWeight.w800);
  /// Text on graphite headers.
  static const onDarkTitle = TextStyle(fontFamily: AppFonts.display, fontSize: 20, height: 26 / 20, fontWeight: FontWeight.w700, color: Colors.white);
  static const onDarkBody = TextStyle(fontFamily: AppFonts.body, fontSize: 14, height: 20 / 14, color: Color(0xFFC9CBCE));
}
