import 'package:flutter/material.dart';

import 'tokens.dart';

/// Monospace stack. Platform defaults rather than a bundled webfont, so the
/// app ships small and renders natively on each OS.
const List<String> _monoFallback = <String>[
  'JetBrains Mono',
  'SF Mono',
  'Cascadia Mono',
  'DejaVu Sans Mono',
  'Liberation Mono',
  'monospace',
];

ThemeData buildTheme(Brightness brightness) {
  final ps = brightness == Brightness.dark ? PsColors.dark : PsColors.light;

  final scheme =
      ColorScheme.fromSeed(
        seedColor: ps.accent,
        brightness: brightness,
      ).copyWith(
        surface: ps.surface,
        onSurface: ps.textPrimary,
        primary: ps.accent,
        onPrimary: brightness == Brightness.dark
            ? const Color(0xFF05201D)
            : Colors.white,
        error: ps.danger,
        outline: ps.border,
      );

  final base = ThemeData(
    useMaterial3: true,
    brightness: brightness,
    colorScheme: scheme,
    scaffoldBackgroundColor: ps.canvas,
    canvasColor: ps.canvas,
    splashFactory: InkSparkle.splashFactory,
  );

  TextStyle t(double size, FontWeight w, Color c, {double? h, double? ls}) =>
      TextStyle(
        fontSize: size,
        fontWeight: w,
        color: c,
        height: h,
        letterSpacing: ls,
      );

  return base.copyWith(
    extensions: <ThemeExtension<dynamic>>[ps],
    textTheme: base.textTheme.copyWith(
      // Tight, informational hierarchy. No oversized display type: this is a
      // tool, and vertical space is better spent on hosts than on headings.
      headlineSmall: t(22, FontWeight.w600, ps.textPrimary, h: 1.25, ls: -0.3),
      titleLarge: t(17, FontWeight.w600, ps.textPrimary, h: 1.3, ls: -0.2),
      titleMedium: t(15, FontWeight.w600, ps.textPrimary, h: 1.3),
      bodyLarge: t(15, FontWeight.w400, ps.textPrimary, h: 1.45),
      bodyMedium: t(13.5, FontWeight.w400, ps.textSecondary, h: 1.45),
      bodySmall: t(12, FontWeight.w400, ps.textFaint, h: 1.4),
      labelLarge: t(13.5, FontWeight.w600, ps.textPrimary, ls: 0.1),
      labelSmall: t(11, FontWeight.w600, ps.textFaint, ls: 0.6),
    ),
    dividerTheme: DividerThemeData(color: ps.border, thickness: 1, space: 1),
    appBarTheme: AppBarTheme(
      backgroundColor: ps.canvas,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: false,
      titleTextStyle: t(17, FontWeight.w600, ps.textPrimary, ls: -0.2),
      iconTheme: IconThemeData(color: ps.textSecondary, size: 20),
    ),
    cardTheme: CardThemeData(
      color: ps.surface,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(Tk.radius),
        side: BorderSide(color: ps.border),
      ),
    ),
    inputDecorationTheme: InputDecorationThemeData(
      filled: true,
      fillColor: ps.mono,
      isDense: true,
      contentPadding: const EdgeInsets.symmetric(
        horizontal: Tk.s3,
        vertical: Tk.s3,
      ),
      hintStyle: t(14, FontWeight.w400, ps.textFaint),
      labelStyle: t(13, FontWeight.w500, ps.textSecondary),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(Tk.radius),
        borderSide: BorderSide(color: ps.border),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(Tk.radius),
        borderSide: BorderSide(color: ps.border),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(Tk.radius),
        borderSide: BorderSide(color: ps.accent, width: 1.5),
      ),
      errorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(Tk.radius),
        borderSide: BorderSide(color: ps.danger),
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: const Size(0, Tk.minTap),
        padding: const EdgeInsets.symmetric(horizontal: Tk.s4),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(Tk.radius),
        ),
        textStyle: t(14, FontWeight.w600, ps.textPrimary),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(0, Tk.minTap),
        foregroundColor: ps.textPrimary,
        side: BorderSide(color: ps.borderStrong),
        padding: const EdgeInsets.symmetric(horizontal: Tk.s4),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(Tk.radius),
        ),
        textStyle: t(14, FontWeight.w600, ps.textPrimary),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        foregroundColor: ps.accent,
        minimumSize: const Size(0, Tk.minTap),
        textStyle: t(14, FontWeight.w600, ps.accent),
      ),
    ),
    snackBarTheme: SnackBarThemeData(
      backgroundColor: ps.surfaceRaised,
      contentTextStyle: t(13.5, FontWeight.w400, ps.textPrimary),
      behavior: SnackBarBehavior.floating,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(Tk.radius),
        side: BorderSide(color: ps.border),
      ),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: ps.surface,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(Tk.radiusLg),
        side: BorderSide(color: ps.border),
      ),
    ),
    listTileTheme: ListTileThemeData(
      iconColor: ps.textSecondary,
      textColor: ps.textPrimary,
      minVerticalPadding: Tk.s3,
    ),
  );
}

/// Monospaced style for addresses, ports, MACs and fingerprints.
TextStyle monoStyle(
  BuildContext context, {
  double size = 12.5,
  FontWeight weight = FontWeight.w500,
  Color? color,
}) {
  return TextStyle(
    fontFamily: _monoFallback.first,
    fontFamilyFallback: _monoFallback.sublist(1),
    fontSize: size,
    fontWeight: weight,
    height: 1.3,
    letterSpacing: 0,
    color: color ?? PsColors.of(context).textSecondary,
  );
}
