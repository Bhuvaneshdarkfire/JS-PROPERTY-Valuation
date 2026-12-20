import 'package:material_ui/material_ui.dart';

/// "Signal Vermilion & Matte Graphite" field design: warm neutral canvas, white cards,
/// graphite chrome and a single vermilion accent. No blue / teal / neon green.
class AppColors {
  // Core palette
  static const canvas = Color(0xFFF4F3F0); // Cool Alabaster
  static const surface = Color(0xFFFFFFFF); // cards & inputs
  static const hairline = Color(0xFFE3E0D9); // 1px borders
  static const sand = Color(0xFFE7E1D5); // pills, chips, secondary controls
  static const sandLight = Color(0xFFF1EDE5);
  static const graphite = Color(0xFF1D2024); // header chrome & bold text
  static const graphiteSoft = Color(0xFF2B2F35);
  static const charcoal = Color(0xFF5A5D62); // supporting text
  static const vermilion = Color(0xFFD03B24); // primary action / active
  static const vermilionDark = Color(0xFFA92D19);
  static const vermilionTint = Color(0xFFFBECE9);
  static const onVermilionTint = Color(0xFF8A2414);

  // Brand roles (names used across the app)
  static const primary = vermilion;
  static const primaryDark = vermilionDark;
  static const primaryContainer = vermilionTint;
  static const onPrimaryContainer = onVermilionTint;
  static const secondary = graphite;
  static const secondaryContainer = sand;
  static const onSecondaryContainer = graphite;

  // Surfaces & text
  static const ink = graphite;
  static const background = canvas;
  static const surfaceLow = Color(0xFFFAF9F7);
  static const surfaceContainer = sandLight;
  static const surfaceHigh = sand;
  static const border = hairline;
  static const outline = Color(0xFFB4AEA3);
  static const textMuted = charcoal;

  // Traffic-light statuses
  static const success = Color(0xFF2E6F40); // done / matched / ready
  static const successContainer = Color(0xFFEAF4EC);
  static const onSuccessContainer = Color(0xFF1F4D2C);
  static const warning = Color(0xFFC87D10); // waiting / office note / in progress
  static const warningContainer = Color(0xFFFEF6E7);
  static const onWarningContainer = Color(0xFF7A4A06);
  static const danger = Color(0xFFC92A2A); // missing / needs fix / urgent
  static const errorContainer = Color(0xFFFDECEC);
  static const onErrorContainer = Color(0xFF7A1A1A);
  static const info = graphite;

  // Older names mapped onto the palette.
  static const navy = graphite;
  static const navyLight = charcoal;
  static const teal = graphite;
  static const tealLight = sand;
}
