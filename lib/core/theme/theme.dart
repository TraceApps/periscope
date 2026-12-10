import 'package:flutter/cupertino.dart' show CupertinoPageTransitionsBuilder;
import 'package:flutter/material.dart';
import 'package:periscope/core/theme/ps_icons.g.dart';

import 'tokens.dart';
import '../widgets/motion.dart';

/// The interface typeface, drawn so lookalikes (I, l, 1; O, 0) can't be
/// mistaken: codes and addresses get read aloud. Bundled; see pubspec.yaml.
const String uiFont = Tk.uiFont;

/// The monospace typeface, for what's copied character by character: codes,
/// commands, fingerprints, key caps.
const String monoFont = Tk.monoFont;

/// The terminal's typeface: a narrow coding font, so a phone fits its
/// columns, with the box and line glyphs terminals draw with.
const String terminalFont = 'JetBrains Mono';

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
        seedColor: ps.accentFill,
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
        // Material fills with primary (and writes onPrimary on it); where
        // it writes in primary, this theme sets the text tone itself.
        primary: ps.accentFill,
        onPrimary: ps.onAccent,
        primaryContainer: ps.accentMuted,
        onPrimaryContainer: ps.accent,
        secondaryContainer: ps.accentMuted,
        onSecondaryContainer: ps.accent,
        error: ps.danger,
        onError: ps.onDanger,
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

  TextStyle r(TypeRole role, Color c, {FontWeight? w}) =>
      role.style(c, family: uiFont, weight: w);

  // Seven roles (design/tokens.json), nothing under 12: Display for the few
  // empty and welcome states, Page for titles, Title for sections and
  // dialogs, Name for computers and people in lists, Body for everything
  // read, Meta for second lines and labels, Caption for tags and badges.
  final text = TextTheme(
    displaySmall: r(TypeRoles.display, ps.textPrimary),
    headlineMedium: r(TypeRoles.page, ps.textPrimary),
    headlineSmall: r(TypeRoles.title, ps.textPrimary),
    titleLarge: r(TypeRoles.title, ps.textPrimary, w: FontWeight.w600),
    titleMedium: r(TypeRoles.name, ps.textPrimary),
    titleSmall: r(TypeRoles.body, ps.textPrimary, w: FontWeight.w600),
    bodyLarge: r(TypeRoles.body, ps.textPrimary),
    bodyMedium: r(TypeRoles.body, ps.textSecondary),
    bodySmall: r(TypeRoles.meta, ps.textFaint),
    labelLarge: r(TypeRoles.body, ps.textPrimary, w: FontWeight.w600),
    labelMedium: r(TypeRoles.meta, ps.textSecondary, w: FontWeight.w600),
    labelSmall: r(TypeRoles.caption, ps.textFaint),
  );

  final radius = BorderRadius.circular(Tk.radius);
  // Cards, menus and rows share the controls' radius; dialogs and sheets
  // are the large step.
  final radiusLg = BorderRadius.circular(Tk.radiusLg);
  final card = radius;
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
    // A press tints the control (its words' color at 10%), with no ripple:
    // the same on the web console (:active), which can't draw one.
    splashFactory: NoSplash.splashFactory,
    visualDensity: compact ? VisualDensity.compact : VisualDensity.standard,
    extensions: <ThemeExtension<dynamic>>[ps],
    pageTransitionsTheme: const PageTransitionsTheme(
      builders: <TargetPlatform, PageTransitionsBuilder>{
        TargetPlatform.android: PsPageTransitionsBuilder(),
        TargetPlatform.linux: PsPageTransitionsBuilder(),
        TargetPlatform.windows: PsPageTransitionsBuilder(),
        TargetPlatform.macOS: PsPageTransitionsBuilder(),
        TargetPlatform.iOS: CupertinoPageTransitionsBuilder(),
      },
    ),
    // Flutter's own back, close and menu buttons draw the same icons as
    // everything else (Phosphor).
    actionIconTheme: ActionIconThemeData(
      backButtonIconBuilder: (_) => const Icon(PsIcons.arrowLeft),
      closeButtonIconBuilder: (_) => const Icon(PsIcons.x),
      drawerButtonIconBuilder: (_) => const Icon(PsIcons.list),
      endDrawerButtonIconBuilder: (_) => const Icon(PsIcons.list),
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
        borderRadius: card,
        side: BorderSide(color: ps.border),
      ),
    ),
    inputDecorationTheme: InputDecorationThemeData(
      filled: true,
      // The label stays at the top, as the web console's sits above its
      // field: what a field is for doesn't vanish into it once it's filled.
      floatingLabelBehavior: FloatingLabelBehavior.always,
      fillColor: ps.mono,
      isDense: true,
      // 44 tall with one line of body text in it, as the web console's.
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
      hintStyle: r(TypeRoles.body, ps.textFaint),
      labelStyle: r(TypeRoles.meta, ps.textSecondary, w: FontWeight.w600),
      // The accent only on the field being typed in; a filled field at rest is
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
      helperStyle: r(TypeRoles.meta, ps.textFaint),
      helperMaxLines: 4,
      errorStyle: r(TypeRoles.meta, ps.danger, w: FontWeight.w500),
      errorMaxLines: 4,
      prefixIconColor: ps.textFaint,
      suffixIconColor: ps.textFaint,
      border: field(ps.border),
      enabledBorder: field(ps.border),
      focusedBorder: field(ps.accent, 1.5),
      errorBorder: field(ps.danger),
      focusedErrorBorder: field(ps.danger, 1.5),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style:
          FilledButton.styleFrom(
            backgroundColor: ps.accentFill,
            foregroundColor: ps.onAccent,
            // Not ready yet: the same button at half strength, as the web
            // console's (.button:disabled), so it still reads as the main one.
            disabledBackgroundColor: ps.accentFill.withValues(alpha: 0.5),
            disabledForegroundColor: ps.onAccent.withValues(alpha: 0.5),
            minimumSize: const Size(0, Tk.minTap),
            padding: const EdgeInsets.symmetric(horizontal: Tk.s5),
            shape: RoundedRectangleBorder(borderRadius: radius),
            textStyle: t(14, FontWeight.w600, ps.onAccent),
            animationDuration: Tk.quick,
          ).merge(
            buttonStates(
              fill: ps.accentFill,
              fillHover: ps.accentHover,
              words: ps.onAccent,
            ),
          ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style:
          OutlinedButton.styleFrom(
            foregroundColor: ps.textPrimary,
            minimumSize: const Size(0, Tk.minTap),
            padding: const EdgeInsets.symmetric(horizontal: Tk.s4),
            shape: RoundedRectangleBorder(borderRadius: radius),
            textStyle: t(14, FontWeight.w600, ps.textPrimary),
            animationDuration: Tk.quick,
          ).merge(
            buttonStates(
              words: ps.textPrimary,
              edge: ps.borderStrong,
              edgeHover: ps.borderHover,
            ),
          ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        foregroundColor: ps.accent,
        minimumSize: const Size(0, 40),
        padding: const EdgeInsets.symmetric(horizontal: Tk.s3),
        shape: RoundedRectangleBorder(borderRadius: radius),
        textStyle: t(14, FontWeight.w600, ps.accent),
        animationDuration: Tk.quick,
      ).merge(buttonStates(words: ps.accent, hover: ps.surfaceHigh)),
    ),
    iconButtonTheme: IconButtonThemeData(
      style: IconButton.styleFrom(
        foregroundColor: ps.textSecondary,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(Tk.radiusSm),
        ),
        animationDuration: Tk.quick,
      ).merge(buttonStates(words: ps.textSecondary, hover: ps.surfaceHigh)),
    ),
    floatingActionButtonTheme: FloatingActionButtonThemeData(
      backgroundColor: ps.accentFill,
      foregroundColor: ps.onAccent,
      elevation: 0,
      highlightElevation: 0,
      hoverElevation: 2,
      shape: RoundedRectangleBorder(borderRadius: card),
      extendedTextStyle: t(14, FontWeight.w600, ps.onAccent),
    ),
    chipTheme: ChipThemeData(
      backgroundColor: ps.surfaceRaised,
      selectedColor: ps.accentMuted,
      side: BorderSide(color: ps.border),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(Tk.radiusSm),
      ),
      labelStyle: r(TypeRoles.meta, ps.textPrimary, w: FontWeight.w500),
      secondaryLabelStyle: r(TypeRoles.meta, ps.accent, w: FontWeight.w600),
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
        (s) =>
            s.contains(WidgetState.selected) ? ps.accentFill : ps.surfaceHigh,
      ),
      trackOutlineColor: WidgetStateProperty.resolveWith(
        (s) =>
            s.contains(WidgetState.selected) ? ps.accentFill : ps.borderStrong,
      ),
    ),
    checkboxTheme: CheckboxThemeData(
      fillColor: WidgetStateProperty.resolveWith(
        (s) => s.contains(WidgetState.selected)
            ? ps.accentFill
            : Colors.transparent,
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
      activeTrackColor: ps.accentFill,
      inactiveTrackColor: ps.surfaceHigh,
      thumbColor: ps.accentFill,
      overlayColor: ps.accentFill.withValues(alpha: 0.12),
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
      contentTextStyle: r(TypeRoles.meta, ps.textPrimary, w: FontWeight.w500),
      actionTextColor: ps.accent,
      // Every message can be put away, as the web console's.
      showCloseIcon: true,
      closeIconColor: ps.textSecondary,
      behavior: SnackBarBehavior.floating,
      elevation: 0,
      insetPadding: const EdgeInsets.all(Tk.s4),
      shape: RoundedRectangleBorder(
        borderRadius: card,
        side: BorderSide(color: ps.borderStrong),
      ),
    ),
    dialogTheme: DialogThemeData(
      // The web console's ::backdrop (rgb(3 5 8 / 0.7)).
      barrierColor: const Color(0xB3030508),
      backgroundColor: ps.surfaceRaised,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      titleTextStyle: r(TypeRoles.title, ps.textPrimary),
      contentTextStyle: r(TypeRoles.body, ps.textSecondary),
      // The stronger edge, as the web console's dialogs and menus.
      shape: RoundedRectangleBorder(
        borderRadius: radiusLg,
        side: BorderSide(color: ps.borderStrong),
      ),
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: ps.surfaceRaised,
      surfaceTintColor: Colors.transparent,
      dragHandleColor: ps.borderStrong,
      showDragHandle: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(Tk.radiusLg)),
      ),
    ),
    // Menus open and close at once, as the web console's and MenuAnchor's
    // (every PopupMenuButton and showMenu passes AnimationStyle.noAnimation;
    // the theme can't).
    popupMenuTheme: PopupMenuThemeData(
      color: ps.surfaceRaised,
      surfaceTintColor: Colors.transparent,
      elevation: 8,
      shadowColor: Colors.black.withValues(alpha: dark ? 0.5 : 0.12),
      textStyle: r(TypeRoles.body, ps.textPrimary, w: FontWeight.w500),
      labelTextStyle: WidgetStatePropertyAll<TextStyle>(
        r(TypeRoles.body, ps.textPrimary, w: FontWeight.w500),
      ),
      menuPadding: const EdgeInsets.symmetric(vertical: Tk.s1),
      shape: RoundedRectangleBorder(
        borderRadius: card,
        side: BorderSide(color: ps.borderStrong),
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
            borderRadius: card,
            side: BorderSide(color: ps.borderStrong),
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
      // A row's name, then its details, from the type roles (name 16/600,
      // meta 13), as the web console's rows.
      titleTextStyle: r(TypeRoles.name, ps.textPrimary),
      subtitleTextStyle: r(TypeRoles.meta, ps.textSecondary),
      minVerticalPadding: Tk.s3,
      shape: RoundedRectangleBorder(borderRadius: radius),
    ),
    navigationRailTheme: NavigationRailThemeData(
      backgroundColor: ps.surface,
      indicatorColor: ps.accentMuted,
      indicatorShape: RoundedRectangleBorder(borderRadius: radius),
      selectedIconTheme: IconThemeData(color: ps.accent, size: 22),
      unselectedIconTheme: IconThemeData(color: ps.textFaint, size: 22),
      selectedLabelTextStyle: t(12, FontWeight.w600, ps.textPrimary),
      unselectedLabelTextStyle: t(12, FontWeight.w500, ps.textSecondary),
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
          12,
          s.contains(WidgetState.selected) ? FontWeight.w600 : FontWeight.w500,
          s.contains(WidgetState.selected) ? ps.accent : ps.textSecondary,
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
      labelStyle: r(TypeRoles.body, ps.textPrimary, w: FontWeight.w600),
      unselectedLabelStyle: r(TypeRoles.body, ps.textFaint, w: FontWeight.w500),
    ),
    badgeTheme: BadgeThemeData(
      backgroundColor: ps.accentFill,
      textColor: ps.onAccent,
      textStyle: t(12, FontWeight.w700, ps.onAccent),
      largeSize: 18,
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
            borderRadius: card,
            side: BorderSide(color: ps.border),
          ),
        ),
      ),
    ),
    textSelectionTheme: TextSelectionThemeData(
      cursorColor: ps.accent,
      selectionColor: ps.accentFill.withValues(alpha: 0.35),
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
  return FilledButton.styleFrom(foregroundColor: c.onDanger).merge(
    buttonStates(
      fill: c.danger,
      // .button.danger:hover: 14% of the way to the words' color.
      fillHover: Color.lerp(c.danger, c.textPrimary, 0.14),
      words: c.onDanger,
    ),
  );
}

/// A button's hover and press, as the web console's .button: hovered, a
/// filled one turns [fillHover], an outlined one's edge [edgeHover], a
/// quiet one gets a [hover] backdrop (none of Material's 8% tint); pressed,
/// its [words]' color at 10% over it (.button:active). Changes over
/// Tk.quick, as the web's transition. Keyboard focus keeps Material's tint.
ButtonStyle buttonStates({
  required Color words,
  Color? fill,
  Color? fillHover,
  Color? edge,
  Color? edgeHover,
  Color? hover,
}) {
  bool on(Set<WidgetState> s, WidgetState w) =>
      s.contains(w) && !s.contains(WidgetState.disabled);
  return ButtonStyle(
    backgroundColor: fill == null
        ? null
        : WidgetStateProperty.resolveWith(
            (s) => s.contains(WidgetState.disabled)
                ? fill.withValues(alpha: 0.5)
                : on(s, WidgetState.hovered) && fillHover != null
                ? fillHover
                : fill,
          ),
    side: edge == null
        ? null
        : WidgetStateProperty.resolveWith(
            (s) => BorderSide(
              color: on(s, WidgetState.hovered) && edgeHover != null
                  ? edgeHover
                  : edge,
            ),
          ),
    overlayColor: WidgetStateProperty.resolveWith(
      (s) => on(s, WidgetState.pressed)
          ? Color.alphaBlend(
              words.withValues(alpha: 0.1),
              hover ?? Colors.transparent,
            )
          : on(s, WidgetState.hovered)
          ? (hover ?? Colors.transparent)
          : on(s, WidgetState.focused)
          ? words.withValues(alpha: 0.1)
          : null,
    ),
  );
}

TextStyle monoStyle(
  BuildContext context, {
  double size = 13,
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
