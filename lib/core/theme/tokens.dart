import 'dart:math' as math;

import 'package:flutter/material.dart';

part 'tokens.g.dart';

/// Design tokens for Periscope. The values come from design/tokens.json
/// (tokens.g.dart, written by tool/tokens.py), the one source for the app,
/// the web console and the browser viewer.
///
/// Above the waterline: the remote screens are the brightest thing on any
/// page, and the chrome around them is quiet graphite. Brass acts (buttons,
/// selection, focus, links); Sonar green, moonlight and an unlit gray answer
/// (online, asleep, offline), never on a button. Codes, addresses and names
/// are set to be read aloud: Atkinson Hyperlegible, monospace only where
/// text is copied character by character.
abstract final class Tk {
  // Spacing. A 4pt base, used everywhere; no arbitrary values in widgets.
  static const double s1 = _Gen.s1;
  static const double s2 = _Gen.s2;
  static const double s3 = _Gen.s3;
  static const double s4 = _Gen.s4;
  static const double s5 = _Gen.s5;
  static const double s6 = _Gen.s6;
  static const double s7 = _Gen.s7;
  static const double s8 = _Gen.s8;

  // Corner radii, three steps, nested by inset: small for tags, menu items
  // and key caps; [radius] for buttons, fields, rows, cards, previews and
  // menus; large for dialogs and sheets.
  static const double radiusSm = _Gen.radiusSm;
  static const double radius = _Gen.radius;
  static const double radiusLg = _Gen.radiusLg;

  /// Touch targets never go below this, which matters on the phone where this
  /// app is used one-handed while away from the desk.
  static const double minTap = _Gen.minTap;

  // Motion. Short, because this is a tool; eased out, because things should
  // arrive rather than depart. [reveal] is the one signature motion (a
  // preview growing into its session), [ping] a computer coming online.
  static const Duration tap = _Gen.tap;
  static const Duration quick = _Gen.quick;
  static const Duration move = _Gen.move;
  static const Duration reveal = _Gen.reveal;
  static const Duration ping = _Gen.ping;
  static const Curve ease = _Gen.ease;
  static const Curve exit = _Gen.exit;

  /// [exit] for something leaving on an animation run backwards (a route
  /// closing, an AnimatedSwitcher's outgoing child, a reverseCurve): it
  /// starts slowly and speeds away, as the web's CSS `var(--exit)` and
  /// Svelte's out transitions do. Plain [exit] there would play mirrored.
  static const Curve exitReverse = FlippedCurve(_Gen.exit);

  // Typefaces (see theme.dart's uiFont and monoFont).
  static const String uiFont = _Gen.uiFont;
  static const String monoFont = _Gen.monoFont;

  /// Elevation, three steps by height, the same as the web console's
  /// --shadow-sm/md/lg: [Elevation.sm] rests on a surface (a thumb, a
  /// badge), [Elevation.md] floats (menus, popovers, toasts),
  /// [Elevation.lg] sits above the page (dialogs, sheets, floating panels).
  /// Lighter in the light theme.
  static List<BoxShadow> shadow(BuildContext context, Elevation level) =>
      shadowFor(Theme.of(context).brightness, level);

  static List<BoxShadow> shadowFor(Brightness brightness, Elevation level) {
    final dark = brightness == Brightness.dark;
    final (y, blur, alpha) = switch (level) {
      Elevation.sm => dark ? _Gen.shadowSmDark : _Gen.shadowSmLight,
      Elevation.md => dark ? _Gen.shadowMdDark : _Gen.shadowMdLight,
      Elevation.lg => dark ? _Gen.shadowLgDark : _Gen.shadowLgLight,
    };
    return <BoxShadow>[
      BoxShadow(
        color: Colors.black.withValues(alpha: alpha),
        offset: Offset(0, y),
        blurRadius: blur,
      ),
    ];
  }
}

/// How high something sits above the page, for [Tk.shadow].
enum Elevation { sm, md, lg }

/// One step of the type scale: its size, line height (as a multiple of the
/// size), weight and tracking.
@immutable
class TypeRole {
  const TypeRole(this.size, this.height, this.weight, this.track);
  final double size;
  final double height;
  final FontWeight weight;
  final double track;

  TextStyle style(Color color, {String? family, FontWeight? weight}) =>
      TextStyle(
        fontFamily: family,
        fontSize: size,
        height: height,
        fontWeight: weight ?? this.weight,
        letterSpacing: track,
        color: color,
      );
}

/// Semantic colors. Defined per brightness so neither theme is an
/// afterthought, and resolved through [PsColors.of] rather than read directly.
@immutable
class PsColors extends ThemeExtension<PsColors> {
  const PsColors({
    required this.canvas,
    required this.surface,
    required this.surfaceRaised,
    required this.surfaceHigh,
    required this.border,
    required this.borderStrong,
    required this.borderHover,
    required this.textPrimary,
    required this.textSecondary,
    required this.textFaint,
    required this.accent,
    required this.accentFill,
    required this.accentHover,
    required this.accentMuted,
    required this.accentAlt,
    required this.onAccent,
    required this.reachable,
    required this.sleeping,
    required this.unreachable,
    required this.danger,
    required this.dangerMuted,
    required this.onDanger,
    required this.mono,
    required this.surround,
  });

  /// The window background.
  final Color canvas;

  /// Cards and panels.
  final Color surface;

  /// Things on cards: menus, dialogs, a selected tab.
  final Color surfaceRaised;

  /// Hover and pressed states on raised things; toasts and tooltips.
  final Color surfaceHigh;

  final Color border;
  final Color borderStrong;
  final Color borderHover;
  final Color textPrimary;
  final Color textSecondary;
  final Color textFaint;

  /// The accent as text, icons, focus rings and links: legible on every
  /// surface. Used for what you act on and what's selected, never for a
  /// status.
  final Color accent;

  /// The accent as a fill behind [onAccent]: primary buttons, switches,
  /// checkboxes, sliders.
  final Color accentFill;

  /// [accentFill] under the pointer.
  final Color accentHover;

  /// A tinted background behind accent text or icons (a selected nav item).
  final Color accentMuted;

  /// The far end of the brand gradient (brass to copper). Only in the mark
  /// and the connecting motion.
  final Color accentAlt;

  /// Text and icons on an [accentFill].
  final Color onAccent;

  /// Host status, by light: lit, dimmed, dark. These carry the most
  /// information in the UI, so they are told apart by more than hue alone
  /// (a disc, a crescent and a hollow ring) for anyone who can't separate
  /// the colors. Never on a button.
  final Color reachable;
  final Color sleeping;
  final Color unreachable;

  final Color danger;
  final Color dangerMuted;

  /// Text on a [danger] fill.
  final Color onDanger;

  /// Behind what's typed: text fields, codes, monospaced addresses.
  final Color mono;

  /// Around a remote screen: true black, so the picture reads true.
  final Color surround;

  /// The brand gradient: brass to copper.
  LinearGradient get brand => LinearGradient(
    colors: <Color>[accentFill, accentAlt],
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
  );

  static const PsColors dark = _dark;
  static const PsColors light = _light;

  /// The palette for [brightness] built around [accent] (null: Brass).
  /// [amoled] makes the canvas true black, which saves power on OLED
  /// screens; surfaces keep lifted steps so cards and menus still show.
  static PsColors resolve({
    required Brightness brightness,
    Color? accent,
    bool amoled = false,
  }) {
    final dark = brightness == Brightness.dark;
    var base = dark ? PsColors.dark : PsColors.light;
    if (accent != null) base = base.withAccent(accent, dark: dark);
    if (dark && amoled) {
      base = base.copyWith(
        canvas: _pureBlack['canvas'],
        surface: _pureBlack['surface'],
        surfaceRaised: _pureBlack['surfaceRaised'],
        surfaceHigh: _pureBlack['surfaceHigh'],
        border: _pureBlack['border'],
        mono: _pureBlack['mono'],
      );
    }
    return base;
  }

  /// This palette with a person's own accent, worked out as the web console
  /// does it (web/src/lib/appearance.svelte.js accentColors): the color
  /// itself on dark; on light, a fill of the same hue and a deeper tone of it
  /// for text, so both stay legible.
  PsColors withAccent(Color picked, {required bool dark}) {
    final hsl = HSLColor.fromColor(picked);
    Color at(double l, [double? s]) => HSLColor.fromAHSL(
      1,
      hsl.hue,
      (s ?? hsl.saturation).clamp(0, 1),
      l.clamp(0, 1),
    ).toColor();
    double contrast(Color a, Color b) {
      final la = a.computeLuminance(), lb = b.computeLuminance();
      return (la > lb ? la + 0.05 : lb + 0.05) /
          (la > lb ? lb + 0.05 : la + 0.05);
    }

    // On the fill: near-black or white, whichever reads better; a mid tone
    // that reads poorly with either moves away from the one that suits it.
    final darkText = at(0.08, 0.6);
    Color label(double l) =>
        contrast(darkText, at(l)) >= contrast(Colors.white, at(l))
        ? darkText
        : Colors.white;
    var fillL = dark ? hsl.lightness : hsl.lightness.clamp(0.42, 0.56);
    for (var i = 0; i < 20 && contrast(label(fillL), at(fillL)) < 4.5; i++) {
      fillL += label(fillL) == darkText ? 0.02 : -0.02;
    }
    final muted = dark
        ? at(0.16, hsl.saturation * 0.45)
        : at(0.91, hsl.saturation * 0.6);
    // Text in the accent: a first guess, then lighter (dark) or deeper
    // (light) until it reads on the hardest surface and on its own tint.
    var inkL = dark
        ? (hsl.lightness >= 0.6 ? hsl.lightness : 0.65)
        : (hsl.lightness * 0.45).clamp(0.2, 0.3);
    for (
      var i = 0;
      i < 40 &&
          math.min(contrast(at(inkL), surfaceHigh), contrast(at(inkL), muted)) <
              4.5;
      i++
    ) {
      inkL += dark ? 0.02 : -0.02;
    }
    final fill = at(fillL);
    return copyWith(
      accent: at(inkL),
      accentFill: fill,
      accentHover: at(fillL + (dark ? 0.08 : -0.05)),
      accentMuted: muted,
      accentAlt: HSLColor.fromAHSL(
        1,
        (hsl.hue + 342) % 360,
        HSLColor.fromColor(fill).saturation,
        fillL.clamp(0, 1),
      ).toColor(),
      onAccent: label(fillL),
    );
  }

  /// Accent choices offered in settings, by name. The first is Periscope's
  /// own. Each sits well away from the status colors, so a dot never looks
  /// like a button.
  static const List<(String, Color)> accentPresetNames = _accentPresets;
  static final List<Color> accentPresets = <Color>[
    for (final (_, c) in _accentPresets) c,
  ];

  static PsColors of(BuildContext context) =>
      Theme.of(context).extension<PsColors>()!;

  @override
  PsColors copyWith({
    Color? canvas,
    Color? surface,
    Color? surfaceRaised,
    Color? surfaceHigh,
    Color? border,
    Color? borderStrong,
    Color? borderHover,
    Color? textPrimary,
    Color? textSecondary,
    Color? textFaint,
    Color? accent,
    Color? accentFill,
    Color? accentHover,
    Color? accentMuted,
    Color? accentAlt,
    Color? onAccent,
    Color? reachable,
    Color? sleeping,
    Color? unreachable,
    Color? danger,
    Color? dangerMuted,
    Color? onDanger,
    Color? mono,
    Color? surround,
  }) {
    return PsColors(
      canvas: canvas ?? this.canvas,
      surface: surface ?? this.surface,
      surfaceRaised: surfaceRaised ?? this.surfaceRaised,
      surfaceHigh: surfaceHigh ?? this.surfaceHigh,
      border: border ?? this.border,
      borderStrong: borderStrong ?? this.borderStrong,
      borderHover: borderHover ?? this.borderHover,
      textPrimary: textPrimary ?? this.textPrimary,
      textSecondary: textSecondary ?? this.textSecondary,
      textFaint: textFaint ?? this.textFaint,
      accent: accent ?? this.accent,
      accentFill: accentFill ?? this.accentFill,
      accentHover: accentHover ?? this.accentHover,
      accentMuted: accentMuted ?? this.accentMuted,
      accentAlt: accentAlt ?? this.accentAlt,
      onAccent: onAccent ?? this.onAccent,
      reachable: reachable ?? this.reachable,
      sleeping: sleeping ?? this.sleeping,
      unreachable: unreachable ?? this.unreachable,
      danger: danger ?? this.danger,
      dangerMuted: dangerMuted ?? this.dangerMuted,
      onDanger: onDanger ?? this.onDanger,
      mono: mono ?? this.mono,
      surround: surround ?? this.surround,
    );
  }

  @override
  PsColors lerp(ThemeExtension<PsColors>? other, double t) {
    if (other is! PsColors) return this;
    Color l(Color a, Color b) => Color.lerp(a, b, t)!;
    return PsColors(
      canvas: l(canvas, other.canvas),
      surface: l(surface, other.surface),
      surfaceRaised: l(surfaceRaised, other.surfaceRaised),
      surfaceHigh: l(surfaceHigh, other.surfaceHigh),
      border: l(border, other.border),
      borderStrong: l(borderStrong, other.borderStrong),
      borderHover: l(borderHover, other.borderHover),
      textPrimary: l(textPrimary, other.textPrimary),
      textSecondary: l(textSecondary, other.textSecondary),
      textFaint: l(textFaint, other.textFaint),
      accent: l(accent, other.accent),
      accentFill: l(accentFill, other.accentFill),
      accentHover: l(accentHover, other.accentHover),
      accentMuted: l(accentMuted, other.accentMuted),
      accentAlt: l(accentAlt, other.accentAlt),
      onAccent: l(onAccent, other.onAccent),
      reachable: l(reachable, other.reachable),
      sleeping: l(sleeping, other.sleeping),
      unreachable: l(unreachable, other.unreachable),
      danger: l(danger, other.danger),
      dangerMuted: l(dangerMuted, other.dangerMuted),
      onDanger: l(onDanger, other.onDanger),
      mono: l(mono, other.mono),
      surround: l(surround, other.surround),
    );
  }
}
