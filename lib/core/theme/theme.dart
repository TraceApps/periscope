import 'package:flutter/cupertino.dart' show CupertinoPageTransitionsBuilder;
import 'package:flutter/material.dart';

import 'tokens.dart';

/// The interface typeface. Bundled; see pubspec.yaml.
const String uiFont = 'Inter';

/// The monospace typeface, for addresses, fingerprints and the terminal.
const String monoFont = 'JetBrains Mono';

ThemeData buildTheme(
  Brightness brightness, {
  Color? accent,
  bool amoled = false,
  bool compact = false,
}) {
  final dark = brightness == Brightness.dark;
  final ps = PsColors.resolve(
    brightness: brightness,
    accent: accent,
    amoled: amoled,
  );

  final scheme =
      ColorScheme.fromSeed(
        seedColor: ps.accent,
        brightness: brightness,
      ).copyWith(
        surface: ps.surface,
        onSurface: ps.textPrimary,
        onSurfaceVariant: ps.textSecondary,
        surfaceContainerLowest: ps.canvas,
        surfaceContainerLow: ps.surface,
        surfaceContainer: ps.surfaceRaised,
        surfaceContainerHigh: ps.surfaceHigh,
        surfaceContainerHighest: ps.surfaceHigh,
        primary: ps.accent,
        onPrimary: ps.onAccent,
        primaryContainer: ps.accentMuted,
        onPrimaryContainer: ps.accent,
        secondaryContainer: ps.accentMuted,
        onSecondaryContainer: ps.accent,
        error: ps.danger,
        errorContainer: ps.dangerMuted,
        outline: ps.borderStrong,
        outlineVariant: ps.border,
      );

  TextStyle t(double size, FontWeight w, Color c, {double? h, double ls = 0}) =>
      TextStyle(
        fontFamily: uiFont,
        fontSize: size,
        fontWeight: w,
        color: c,
        height: h,
        letterSpacing: ls,
      );

  // A tight, informational hierarchy. Display sizes exist for the few empty
  // and welcome states; everything else is dense, because this is a tool and
  // vertical space is better spent on hosts than on headings.
  final text = TextTheme(
    displaySmall: t(30, FontWeight.w700, ps.textPrimary, h: 1.15, ls: -0.8),
    headlineMedium: t(24, FontWeight.w700, ps.textPrimary, h: 1.2, ls: -0.5),
    headlineSmall: t(20, FontWeight.w600, ps.textPrimary, h: 1.25, ls: -0.3),
    titleLarge: t(17, FontWeight.w600, ps.textPrimary, h: 1.3, ls: -0.2),
    titleMedium: t(15, FontWeight.w600, ps.textPrimary, h: 1.3, ls: -0.1),
    titleSmall: t(13.5, FontWeight.w600, ps.textPrimary, h: 1.3),
    bodyLarge: t(15, FontWeight.w400, ps.textPrimary, h: 1.5),
    bodyMedium: t(13.5, FontWeight.w400, ps.textSecondary, h: 1.5),
    bodySmall: t(12, FontWeight.w400, ps.textFaint, h: 1.45),
    labelLarge: t(13.5, FontWeight.w600, ps.textPrimary, ls: 0.1),
    labelMedium: t(12, FontWeight.w500, ps.textSecondary, ls: 0.1),
    labelSmall: t(11, FontWeight.w600, ps.textFaint, ls: 0.6),
  );

  final radius = BorderRadius.circular(Tk.radius);
  final radiusLg = BorderRadius.circular(Tk.radiusLg);
  OutlineInputBorder field(Color c, [double w = 1]) => OutlineInputBorder(
    borderRadius: radius,
    borderSide: BorderSide(color: c, width: w),
  );

  return ThemeData(
    useMaterial3: true,
    brightness: brightness,
    colorScheme: scheme,
    fontFamily: uiFont,
    textTheme: text,
    primaryTextTheme: text,
    scaffoldBackgroundColor: ps.canvas,
    canvasColor: ps.canvas,
    splashFactory: InkSparkle.splashFactory,
    visualDensity: compact ? VisualDensity.compact : VisualDensity.standard,
    extensions: <ThemeExtension<dynamic>>[ps],
    pageTransitionsTheme: const PageTransitionsTheme(
      builders: <TargetPlatform, PageTransitionsBuilder>{
        TargetPlatform.android: FadeForwardsPageTransitionsBuilder(),
        TargetPlatform.linux: FadeForwardsPageTransitionsBuilder(),
        TargetPlatform.windows: FadeForwardsPageTransitionsBuilder(),
        TargetPlatform.macOS: CupertinoPageTransitionsBuilder(),
        TargetPlatform.iOS: CupertinoPageTransitionsBuilder(),
      },
    ),
    dividerTheme: DividerThemeData(color: ps.border, thickness: 1, space: 1),
    iconTheme: IconThemeData(color: ps.textSecondary, size: 20),
    appBarTheme: AppBarTheme(
      backgroundColor: ps.canvas,
      foregroundColor: ps.textPrimary,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: false,
      titleSpacing: Tk.s4,
      toolbarHeight: 60,
      titleTextStyle: t(18, FontWeight.w600, ps.textPrimary, ls: -0.3),
      iconTheme: IconThemeData(color: ps.textSecondary, size: 20),
      actionsIconTheme: IconThemeData(color: ps.textSecondary, size: 20),
    ),
    cardTheme: CardThemeData(
      color: ps.surface,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: radiusLg,
        side: BorderSide(color: ps.border),
      ),
    ),
    inputDecorationTheme: InputDecorationThemeData(
      filled: true,
      fillColor: ps.mono,
      isDense: true,
      contentPadding: const EdgeInsets.symmetric(
        horizontal: Tk.s3,
        vertical: 14,
      ),
      hintStyle: t(14, FontWeight.w400, ps.textFaint),
      labelStyle: t(13.5, FontWeight.w500, ps.textSecondary),
      // Teal only on the field being typed in; a filled field at rest is
      // not the one in focus.
      floatingLabelStyle: WidgetStateTextStyle.resolveWith(
        (s) => t(
          13,
          FontWeight.w600,
          s.contains(WidgetState.error)
              ? ps.danger
              : s.contains(WidgetState.focused)
              ? ps.accent
              : ps.textSecondary,
        ),
      ),
      helperStyle: t(12, FontWeight.w400, ps.textSecondary, h: 1.4),
      errorStyle: t(12, FontWeight.w500, ps.danger),
      prefixIconColor: ps.textFaint,
      suffixIconColor: ps.textFaint,
      border: field(ps.border),
      enabledBorder: field(ps.border),
      focusedBorder: field(ps.accent, 1.5),
      errorBorder: field(ps.danger),
      focusedErrorBorder: field(ps.danger, 1.5),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: ps.accent,
        foregroundColor: ps.onAccent,
        disabledBackgroundColor: ps.surfaceHigh,
        disabledForegroundColor: ps.textFaint,
        minimumSize: const Size(0, Tk.minTap),
        padding: const EdgeInsets.symmetric(horizontal: Tk.s5),
        shape: RoundedRectangleBorder(borderRadius: radius),
        textStyle: t(14, FontWeight.w600, ps.onAccent),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: ps.textPrimary,
        side: BorderSide(color: ps.borderStrong),
        minimumSize: const Size(0, Tk.minTap),
        padding: const EdgeInsets.symmetric(horizontal: Tk.s4),
        shape: RoundedRectangleBorder(borderRadius: radius),
        textStyle: t(14, FontWeight.w600, ps.textPrimary),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        foregroundColor: ps.accent,
        minimumSize: const Size(0, 40),
        padding: const EdgeInsets.symmetric(horizontal: Tk.s3),
        shape: RoundedRectangleBorder(borderRadius: radius),
        textStyle: t(14, FontWeight.w600, ps.accent),
      ),
    ),
    iconButtonTheme: IconButtonThemeData(
      style: IconButton.styleFrom(
        foregroundColor: ps.textSecondary,
        hoverColor: ps.surfaceHigh,
        highlightColor: ps.surfaceHigh,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(Tk.radiusSm),
        ),
      ),
    ),
    floatingActionButtonTheme: FloatingActionButtonThemeData(
      backgroundColor: ps.accent,
      foregroundColor: ps.onAccent,
      elevation: 0,
      highlightElevation: 0,
      hoverElevation: 2,
      shape: RoundedRectangleBorder(borderRadius: radiusLg),
      extendedTextStyle: t(14, FontWeight.w600, ps.onAccent),
    ),
    chipTheme: ChipThemeData(
      backgroundColor: ps.surfaceRaised,
      selectedColor: ps.accentMuted,
      side: BorderSide(color: ps.border),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(Tk.radiusSm),
      ),
      labelStyle: t(12.5, FontWeight.w500, ps.textPrimary),
      secondaryLabelStyle: t(12.5, FontWeight.w600, ps.accent),
      iconTheme: IconThemeData(color: ps.textSecondary, size: 16),
      checkmarkColor: ps.accent,
      padding: const EdgeInsets.symmetric(horizontal: Tk.s1),
      // Snug to the icon, so a phone's row of filters fits across.
      labelPadding: const EdgeInsets.only(left: 2, right: 6),
    ),
    switchTheme: SwitchThemeData(
      thumbColor: WidgetStateProperty.resolveWith(
        (s) =>
            s.contains(WidgetState.selected) ? ps.onAccent : ps.textSecondary,
      ),
      trackColor: WidgetStateProperty.resolveWith(
        (s) => s.contains(WidgetState.selected) ? ps.accent : ps.surfaceHigh,
      ),
      trackOutlineColor: WidgetStateProperty.resolveWith(
        (s) => s.contains(WidgetState.selected) ? ps.accent : ps.borderStrong,
      ),
    ),
    checkboxTheme: CheckboxThemeData(
      fillColor: WidgetStateProperty.resolveWith(
        (s) =>
            s.contains(WidgetState.selected) ? ps.accent : Colors.transparent,
      ),
      checkColor: WidgetStatePropertyAll<Color>(ps.onAccent),
      side: BorderSide(color: ps.borderStrong, width: 1.5),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4)),
    ),
    radioTheme: RadioThemeData(
      fillColor: WidgetStateProperty.resolveWith(
        (s) => s.contains(WidgetState.selected) ? ps.accent : ps.borderStrong,
      ),
    ),
    segmentedButtonTheme: SegmentedButtonThemeData(
      style: ButtonStyle(
        backgroundColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.selected) ? ps.accentMuted : ps.surface,
        ),
        foregroundColor: WidgetStateProperty.resolveWith(
          (s) =>
              s.contains(WidgetState.selected) ? ps.accent : ps.textSecondary,
        ),
        side: WidgetStatePropertyAll<BorderSide>(BorderSide(color: ps.border)),
        textStyle: WidgetStatePropertyAll<TextStyle>(
          t(13, FontWeight.w600, ps.textPrimary),
        ),
        shape: WidgetStatePropertyAll<OutlinedBorder>(
          RoundedRectangleBorder(borderRadius: radius),
        ),
        visualDensity: VisualDensity.compact,
      ),
    ),
    sliderTheme: SliderThemeData(
      activeTrackColor: ps.accent,
      inactiveTrackColor: ps.surfaceHigh,
      thumbColor: ps.accent,
      overlayColor: ps.accent.withValues(alpha: 0.12),
      valueIndicatorColor: ps.surfaceHigh,
      valueIndicatorTextStyle: t(12, FontWeight.w600, ps.textPrimary),
    ),
    progressIndicatorTheme: ProgressIndicatorThemeData(
      color: ps.accent,
      linearTrackColor: ps.surfaceHigh,
      circularTrackColor: Colors.transparent,
    ),
    snackBarTheme: SnackBarThemeData(
      backgroundColor: ps.surfaceHigh,
      contentTextStyle: t(13.5, FontWeight.w500, ps.textPrimary, h: 1.4),
      actionTextColor: ps.accent,
      behavior: SnackBarBehavior.floating,
      elevation: 0,
      insetPadding: const EdgeInsets.all(Tk.s4),
      shape: RoundedRectangleBorder(
        borderRadius: radiusLg,
        side: BorderSide(color: ps.borderStrong),
      ),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: ps.surfaceRaised,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      titleTextStyle: t(18, FontWeight.w600, ps.textPrimary, ls: -0.2),
      contentTextStyle: t(14, FontWeight.w400, ps.textSecondary, h: 1.5),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(Tk.radiusXl),
        side: BorderSide(color: ps.border),
      ),
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: ps.surfaceRaised,
      surfaceTintColor: Colors.transparent,
      dragHandleColor: ps.borderStrong,
      showDragHandle: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(Tk.radiusXl)),
      ),
    ),
    popupMenuTheme: PopupMenuThemeData(
      color: ps.surfaceRaised,
      surfaceTintColor: Colors.transparent,
      elevation: 8,
      shadowColor: Colors.black.withValues(alpha: dark ? 0.5 : 0.12),
      textStyle: t(13.5, FontWeight.w500, ps.textPrimary),
      labelTextStyle: WidgetStatePropertyAll<TextStyle>(
        t(13.5, FontWeight.w500, ps.textPrimary),
      ),
      menuPadding: const EdgeInsets.symmetric(vertical: Tk.s1),
      shape: RoundedRectangleBorder(
        borderRadius: radiusLg,
        side: BorderSide(color: ps.border),
      ),
    ),
    menuTheme: MenuThemeData(
      style: MenuStyle(
        backgroundColor: WidgetStatePropertyAll<Color>(ps.surfaceRaised),
        surfaceTintColor: const WidgetStatePropertyAll<Color>(
          Colors.transparent,
        ),
        shape: WidgetStatePropertyAll<OutlinedBorder>(
          RoundedRectangleBorder(
            borderRadius: radiusLg,
            side: BorderSide(color: ps.border),
          ),
        ),
      ),
    ),
    tooltipTheme: TooltipThemeData(
      decoration: BoxDecoration(
        color: ps.surfaceHigh,
        borderRadius: BorderRadius.circular(Tk.radiusSm),
        border: Border.all(color: ps.borderStrong),
      ),
      textStyle: t(12, FontWeight.w500, ps.textPrimary),
      padding: const EdgeInsets.symmetric(horizontal: Tk.s2, vertical: 6),
      waitDuration: const Duration(milliseconds: 500),
    ),
    listTileTheme: ListTileThemeData(
      iconColor: ps.textSecondary,
      textColor: ps.textPrimary,
      titleTextStyle: t(14.5, FontWeight.w500, ps.textPrimary),
      subtitleTextStyle: t(12.5, FontWeight.w400, ps.textFaint, h: 1.4),
      minVerticalPadding: Tk.s3,
      shape: RoundedRectangleBorder(borderRadius: radius),
    ),
    navigationRailTheme: NavigationRailThemeData(
      backgroundColor: ps.canvas,
      indicatorColor: ps.accentMuted,
      indicatorShape: RoundedRectangleBorder(borderRadius: radius),
      selectedIconTheme: IconThemeData(color: ps.accent, size: 22),
      unselectedIconTheme: IconThemeData(color: ps.textFaint, size: 22),
      selectedLabelTextStyle: t(11.5, FontWeight.w600, ps.textPrimary),
      unselectedLabelTextStyle: t(11.5, FontWeight.w500, ps.textSecondary),
      minWidth: 76,
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: ps.surface,
      surfaceTintColor: Colors.transparent,
      indicatorColor: ps.accentMuted,
      height: 66,
      elevation: 0,
      labelTextStyle: WidgetStateProperty.resolveWith(
        (s) => t(
          11.5,
          s.contains(WidgetState.selected) ? FontWeight.w600 : FontWeight.w500,
          s.contains(WidgetState.selected) ? ps.textPrimary : ps.textSecondary,
        ),
      ),
      iconTheme: WidgetStateProperty.resolveWith(
        (s) => IconThemeData(
          color: s.contains(WidgetState.selected) ? ps.accent : ps.textFaint,
          size: 22,
        ),
      ),
    ),
    tabBarTheme: TabBarThemeData(
      labelColor: ps.textPrimary,
      unselectedLabelColor: ps.textFaint,
      indicatorColor: ps.accent,
      indicatorSize: TabBarIndicatorSize.label,
      dividerColor: ps.border,
      labelStyle: t(13.5, FontWeight.w600, ps.textPrimary),
      unselectedLabelStyle: t(13.5, FontWeight.w500, ps.textFaint),
    ),
    badgeTheme: BadgeThemeData(
      backgroundColor: ps.accent,
      textColor: ps.onAccent,
      textStyle: t(10.5, FontWeight.w700, ps.onAccent),
    ),
    scrollbarTheme: ScrollbarThemeData(
      thickness: const WidgetStatePropertyAll<double>(6),
      radius: const Radius.circular(3),
      thumbColor: WidgetStatePropertyAll<Color>(ps.borderStrong),
    ),
    dropdownMenuTheme: DropdownMenuThemeData(
      textStyle: t(14, FontWeight.w500, ps.textPrimary),
      menuStyle: MenuStyle(
        backgroundColor: WidgetStatePropertyAll<Color>(ps.surfaceRaised),
        shape: WidgetStatePropertyAll<OutlinedBorder>(
          RoundedRectangleBorder(
            borderRadius: radiusLg,
            side: BorderSide(color: ps.border),
          ),
        ),
      ),
    ),
    textSelectionTheme: TextSelectionThemeData(
      cursorColor: ps.accent,
      selectionColor: ps.accent.withValues(alpha: 0.3),
      selectionHandleColor: ps.accent,
    ),
  );
}

/// Monospaced style for addresses, ports, MACs and fingerprints.
/// A filled button for something that can't be taken back (Delete, Erase,
/// Shut Down): the danger color, with text that stays readable on it in
/// either theme.
ButtonStyle dangerButtonStyle(BuildContext context) {
  final c = PsColors.of(context);
  return FilledButton.styleFrom(
    backgroundColor: c.danger,
    foregroundColor:
        ThemeData.estimateBrightnessForColor(c.danger) == Brightness.dark
        ? Colors.white
        : c.canvas,
  );
}

TextStyle monoStyle(
  BuildContext context, {
  double size = 12.5,
  FontWeight weight = FontWeight.w500,
  Color? color,
}) {
  return TextStyle(
    fontFamily: monoFont,
    fontSize: size,
    fontWeight: weight,
    height: 1.35,
    letterSpacing: 0,
    color: color ?? PsColors.of(context).textSecondary,
  );
}
