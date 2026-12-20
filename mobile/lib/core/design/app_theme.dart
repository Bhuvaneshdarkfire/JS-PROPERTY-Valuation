import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoPageTransitionsBuilder;
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../widgets/glass.dart';
import 'app_colors.dart';
import 'app_typography.dart';

/// Pages are transparent and each pushed page paints the canvas itself, so
/// transitions stay opaque.
class _CanvasPageTransitionsBuilder extends PageTransitionsBuilder {
  const _CanvasPageTransitionsBuilder();
  static const _inner = CupertinoPageTransitionsBuilder();

  @override
  Widget buildTransitions<T>(PageRoute<T> route, BuildContext context, Animation<double> animation, Animation<double> secondaryAnimation, Widget child) =>
      _inner.buildTransitions(route, context, animation, secondaryAnimation, GlassBackdrop(child: child));
}

/// Minimum touch height for primary controls (outdoor, gloved / thumb use).
const kTapHeight = 52.0;

ThemeData buildTheme() {
  final scheme = ColorScheme.fromSeed(
    seedColor: AppColors.vermilion,
    primary: AppColors.vermilion,
    onPrimary: Colors.white,
    primaryContainer: AppColors.vermilionTint,
    onPrimaryContainer: AppColors.onVermilionTint,
    secondary: AppColors.graphite,
    onSecondary: Colors.white,
    secondaryContainer: AppColors.sand,
    onSecondaryContainer: AppColors.graphite,
    tertiary: AppColors.success,
    surface: AppColors.surface,
    onSurface: AppColors.ink,
    onSurfaceVariant: AppColors.charcoal,
    surfaceContainerHighest: AppColors.sand,
    outline: AppColors.outline,
    outlineVariant: AppColors.hairline,
    error: AppColors.danger,
    brightness: Brightness.light,
  );
  const radius = BorderRadius.all(Radius.circular(14));
  const transitions = _CanvasPageTransitionsBuilder();
  const btnText = TextStyle(fontFamily: AppFonts.body, fontSize: 16, fontWeight: FontWeight.w700, letterSpacing: 0.1);
  return ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    fontFamily: AppFonts.body,
    scaffoldBackgroundColor: Colors.transparent,
    canvasColor: AppColors.canvas,
    splashFactory: InkSparkle.splashFactory,
    pageTransitionsTheme: const PageTransitionsTheme(builders: {
      TargetPlatform.android: transitions,
      TargetPlatform.iOS: transitions,
      TargetPlatform.linux: transitions,
      TargetPlatform.macOS: transitions,
      TargetPlatform.windows: transitions,
      TargetPlatform.fuchsia: transitions,
    }),
    // Matte graphite header chrome on every screen.
    appBarTheme: const AppBarTheme(
      backgroundColor: AppColors.graphite,
      surfaceTintColor: Colors.transparent,
      foregroundColor: Colors.white,
      iconTheme: IconThemeData(color: Colors.white),
      actionsIconTheme: IconThemeData(color: Colors.white),
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: false,
      toolbarHeight: 60,
      titleTextStyle: AppText.onDarkTitle,
      systemOverlayStyle: SystemUiOverlayStyle(statusBarColor: Colors.transparent, statusBarIconBrightness: Brightness.light, statusBarBrightness: Brightness.dark),
    ),
    cardTheme: const CardThemeData(
      color: AppColors.surface,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.all(Radius.circular(16)), side: BorderSide(color: AppColors.hairline)),
    ),
    inputDecorationTheme: const InputDecorationTheme(
      filled: true,
      fillColor: AppColors.surface,
      border: OutlineInputBorder(borderRadius: radius, borderSide: BorderSide(color: AppColors.hairline)),
      enabledBorder: OutlineInputBorder(borderRadius: radius, borderSide: BorderSide(color: AppColors.hairline)),
      focusedBorder: OutlineInputBorder(borderRadius: radius, borderSide: BorderSide(color: AppColors.vermilion, width: 2)),
      errorBorder: OutlineInputBorder(borderRadius: radius, borderSide: BorderSide(color: AppColors.danger)),
      contentPadding: EdgeInsets.symmetric(horizontal: 16, vertical: 16),
      labelStyle: TextStyle(fontFamily: AppFonts.body, fontSize: 15, color: AppColors.charcoal),
      floatingLabelStyle: TextStyle(fontFamily: AppFonts.body, fontWeight: FontWeight.w600, color: AppColors.graphite),
      hintStyle: TextStyle(color: AppColors.charcoal),
      prefixIconColor: AppColors.charcoal,
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: AppColors.vermilion,
        foregroundColor: Colors.white,
        disabledBackgroundColor: AppColors.sand,
        disabledForegroundColor: AppColors.charcoal,
        minimumSize: const Size(64, kTapHeight),
        shape: const RoundedRectangleBorder(borderRadius: radius),
        textStyle: btnText,
      ),
    ),
    elevatedButtonTheme: ElevatedButtonThemeData(
      style: ElevatedButton.styleFrom(backgroundColor: AppColors.sand, foregroundColor: AppColors.graphite, elevation: 0, minimumSize: const Size(64, kTapHeight), shape: const RoundedRectangleBorder(borderRadius: radius), textStyle: btnText),
    ),
    // Secondary actions: warm sand surface, graphite text.
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: AppColors.graphite,
        backgroundColor: AppColors.sand,
        minimumSize: const Size(64, kTapHeight),
        side: BorderSide.none,
        shape: const RoundedRectangleBorder(borderRadius: radius),
        textStyle: btnText,
      ),
    ),
    textButtonTheme: TextButtonThemeData(style: TextButton.styleFrom(foregroundColor: AppColors.vermilion, minimumSize: const Size(48, 44), textStyle: const TextStyle(fontFamily: AppFonts.body, fontSize: 15, fontWeight: FontWeight.w700))),
    iconButtonTheme: IconButtonThemeData(style: IconButton.styleFrom(minimumSize: const Size(48, 48))),
    listTileTheme: const ListTileThemeData(minVerticalPadding: 12, iconColor: AppColors.graphite, titleTextStyle: AppText.titleMd, subtitleTextStyle: AppText.bodyMd),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: AppColors.surface,
      surfaceTintColor: Colors.transparent,
      indicatorColor: AppColors.vermilionTint,
      height: 72,
      elevation: 0,
      iconTheme: WidgetStateProperty.resolveWith((s) => IconThemeData(size: 26, color: s.contains(WidgetState.selected) ? AppColors.vermilion : AppColors.charcoal)),
      labelTextStyle: WidgetStateProperty.resolveWith((s) => TextStyle(
            fontFamily: AppFonts.body,
            fontSize: 13,
            fontWeight: s.contains(WidgetState.selected) ? FontWeight.w700 : FontWeight.w600,
            color: s.contains(WidgetState.selected) ? AppColors.vermilion : AppColors.charcoal,
          )),
    ),
    chipTheme: const ChipThemeData(
      side: BorderSide(color: AppColors.hairline),
      backgroundColor: AppColors.surface,
      selectedColor: AppColors.vermilion,
      secondarySelectedColor: AppColors.vermilion,
      shape: StadiumBorder(),
      padding: EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      labelStyle: TextStyle(fontFamily: AppFonts.body, fontSize: 14, fontWeight: FontWeight.w600, color: AppColors.graphite),
      secondaryLabelStyle: TextStyle(fontFamily: AppFonts.body, fontSize: 14, fontWeight: FontWeight.w600, color: Colors.white),
      checkmarkColor: Colors.white,
    ),
    segmentedButtonTheme: SegmentedButtonThemeData(
      style: ButtonStyle(
        backgroundColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? AppColors.graphite : AppColors.surface),
        foregroundColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? Colors.white : AppColors.graphite),
        side: const WidgetStatePropertyAll(BorderSide(color: AppColors.hairline)),
        textStyle: const WidgetStatePropertyAll(TextStyle(fontFamily: AppFonts.body, fontSize: 14, fontWeight: FontWeight.w600)),
      ),
    ),
    switchTheme: SwitchThemeData(
      thumbColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? Colors.white : AppColors.outline),
      trackColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? AppColors.vermilion : AppColors.sand),
      trackOutlineColor: const WidgetStatePropertyAll(Colors.transparent),
    ),
    checkboxTheme: CheckboxThemeData(fillColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? AppColors.vermilion : null)),
    radioTheme: RadioThemeData(fillColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? AppColors.vermilion : AppColors.charcoal)),
    sliderTheme: const SliderThemeData(activeTrackColor: AppColors.vermilion, inactiveTrackColor: AppColors.sand, thumbColor: AppColors.vermilion, trackHeight: 8, overlayColor: Color(0x29D03B24)),
    bottomSheetTheme: const BottomSheetThemeData(
      backgroundColor: AppColors.surface,
      surfaceTintColor: Colors.transparent,
      dragHandleColor: AppColors.outline,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
    ),
    dialogTheme: const DialogThemeData(backgroundColor: AppColors.surface, surfaceTintColor: Colors.transparent, shape: RoundedRectangleBorder(borderRadius: BorderRadius.all(Radius.circular(20))), titleTextStyle: AppText.titleLg),
    popupMenuTheme: const PopupMenuThemeData(color: AppColors.surface, surfaceTintColor: Colors.transparent, shape: RoundedRectangleBorder(borderRadius: radius)),
    snackBarTheme: const SnackBarThemeData(
      backgroundColor: AppColors.graphite,
      contentTextStyle: TextStyle(fontFamily: AppFonts.body, fontSize: 15, color: Colors.white),
      behavior: SnackBarBehavior.floating,
      shape: RoundedRectangleBorder(borderRadius: radius),
    ),
    progressIndicatorTheme: const ProgressIndicatorThemeData(color: AppColors.vermilion, linearTrackColor: AppColors.sand, circularTrackColor: AppColors.sand),
    dividerTheme: const DividerThemeData(color: AppColors.hairline, space: 1),
    floatingActionButtonTheme: const FloatingActionButtonThemeData(backgroundColor: AppColors.vermilion, foregroundColor: Colors.white, elevation: 3, focusElevation: 3, hoverElevation: 4, highlightElevation: 5, shape: RoundedRectangleBorder(borderRadius: BorderRadius.all(Radius.circular(18)))),
    tabBarTheme: const TabBarThemeData(labelColor: Colors.white, unselectedLabelColor: Color(0xFFB9BBBE), indicatorColor: AppColors.vermilion, dividerColor: Colors.transparent),
  );
}
