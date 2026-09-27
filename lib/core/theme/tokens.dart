import 'package:flutter/material.dart';

/// Design tokens for Periscope.
///
/// The register is a precision instrument rather than a media app: deep,
/// quiet surfaces, one luminous accent that means "live" (sonar teal, after
/// the name), and anything addressable (host, IP, port, MAC, fingerprint) in
/// monospace so it can be read and compared at a glance.
abstract final class Tk {
  // Spacing. A 4pt base, used everywhere; no arbitrary values in widgets.
  static const double s1 = 4;
  static const double s2 = 8;
  static const double s3 = 12;
  static const double s4 = 16;
  static const double s5 = 24;
  static const double s6 = 32;
  static const double s7 = 48;
  static const double s8 = 64;

  // Corner radii. Small for controls, larger for the surfaces that hold them.
  static const double radiusSm = 8;
  static const double radius = 10;
  static const double radiusLg = 14;
  static const double radiusXl = 20;

  /// Touch targets never go below this, which matters on the phone where this
  /// app is used one-handed while away from the desk.
  static const double minTap = 44;

  // Motion. Short, because this is a tool; eased out, because things should
  // arrive rather than depart.
  static const Duration fast = Duration(milliseconds: 120);
  static const Duration medium = Duration(milliseconds: 220);
  static const Duration slow = Duration(milliseconds: 360);
  static const Curve ease = Cubic(0.2, 0, 0, 1);

  /// Content never stretches wider than this on a desktop window: a line of
  /// host details or a settings row wider than this stops being readable.
  static const double maxContentWidth = 1120;

  /// Cards are the exception: a grid fills the window with more columns
  /// rather than leaving it empty at the sides, up to an ultrawide screen.
  static const double maxGridWidth = 2560;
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
    required this.textPrimary,
    required this.textSecondary,
    required this.textFaint,
    required this.accent,
    required this.accentMuted,
    required this.accentAlt,
    required this.onAccent,
    required this.reachable,
    required this.sleeping,
    required this.unreachable,
    required this.danger,
    required this.dangerMuted,
    required this.mono,
  });

  /// The window background.
  final Color canvas;

  /// Cards and panels.
  final Color surface;

  /// Things on cards: menus, dialogs, a selected tab.
  final Color surfaceRaised;

  /// Hover and pressed states on raised things.
  final Color surfaceHigh;

  final Color border;
  final Color borderStrong;
  final Color textPrimary;
  final Color textSecondary;
  final Color textFaint;

  /// Used for focus, selection and live connections. Never for decoration.
  final Color accent;

  /// A tinted background behind accent text or icons.
  final Color accentMuted;

  /// The far end of the brand gradient (teal to azure). Only in the mark and
  /// the connecting animation.
  final Color accentAlt;

  /// Text and icons on an accent fill.
  final Color onAccent;

  /// Host reachability. These three carry the most information in the UI, so
  /// they are distinguishable by more than hue alone (the list also uses
  /// distinct glyphs) for anyone who cannot separate green from amber.
  final Color reachable;
  final Color sleeping;
  final Color unreachable;

  final Color danger;
  final Color dangerMuted;

  /// Background behind monospaced addresses and fingerprints.
  final Color mono;

  /// The brand gradient: sonar teal to azure.
  LinearGradient get brand => LinearGradient(
    colors: <Color>[accent, accentAlt],
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
  );

  static const dark = PsColors(
    canvas: Color(0xFF090C11),
    surface: Color(0xFF0F141B),
    surfaceRaised: Color(0xFF151B24),
    surfaceHigh: Color(0xFF1C2430),
    border: Color(0xFF1F2732),
    borderStrong: Color(0xFF2D3745),
    textPrimary: Color(0xFFE8EDF3),
    textSecondary: Color(0xFF9AA6B6),
    textFaint: Color(0xFF5F6B7B),
    accent: Color(0xFF45D6C6),
    accentMuted: Color(0xFF10302E),
    accentAlt: Color(0xFF3B9BFF),
    onAccent: Color(0xFF03201D),
    reachable: Color(0xFF3DDC84),
    sleeping: Color(0xFFF5B84B),
    unreachable: Color(0xFF4F5968),
    danger: Color(0xFFFF6B6B),
    dangerMuted: Color(0xFF3A1719),
    mono: Color(0xFF0B0F15),
  );

  static const light = PsColors(
    canvas: Color(0xFFF5F7FA),
    surface: Color(0xFFFFFFFF),
    surfaceRaised: Color(0xFFFFFFFF),
    surfaceHigh: Color(0xFFEEF2F6),
    border: Color(0xFFE1E6ED),
    borderStrong: Color(0xFFC7CFDA),
    textPrimary: Color(0xFF0F151D),
    textSecondary: Color(0xFF526071),
    textFaint: Color(0xFF8A95A5),
    accent: Color(0xFF0B9484),
    accentMuted: Color(0xFFD5F3EF),
    accentAlt: Color(0xFF1D6FE0),
    onAccent: Color(0xFFFFFFFF),
    reachable: Color(0xFF16803C),
    sleeping: Color(0xFFB45309),
    unreachable: Color(0xFF8A95A5),
    danger: Color(0xFFD92D2D),
    dangerMuted: Color(0xFFFDE4E4),
    mono: Color(0xFFF0F3F7),
  );

  /// The palette for [brightness] built around [accent]. [amoled] makes dark
  /// surfaces true black, which saves power on OLED screens and suits a
  /// remote desktop viewed in the dark.
  static PsColors resolve({
    required Brightness brightness,
    Color? accent,
    bool amoled = false,
  }) {
    final dark = brightness == Brightness.dark;
    var base = dark ? PsColors.dark : PsColors.light;
    if (accent != null) {
      final hsl = HSLColor.fromColor(accent);
      // Light backgrounds need a deeper tone of the same hue to stay legible.
      final tone = dark
          ? hsl
          : hsl.withLightness((hsl.lightness * 0.72).clamp(0.22, 0.42));
      final a = tone.toColor();
      final alt = tone.withHue((tone.hue + 42) % 360).toColor();
      final muted = dark
          ? HSLColor.fromAHSL(
              1,
              hsl.hue,
              (hsl.saturation * 0.55).clamp(0, 1),
              0.13,
            ).toColor()
          : HSLColor.fromAHSL(
              1,
              hsl.hue,
              (hsl.saturation * 0.6).clamp(0, 1),
              0.9,
            ).toColor();
      // Dark text on a light accent, white on a dark one, by contrast.
      final onAccent = a.computeLuminance() > 0.35
          ? HSLColor.fromAHSL(1, hsl.hue, 0.6, 0.08).toColor()
          : Colors.white;
      base = base.copyWith(
        accent: a,
        accentAlt: alt,
        accentMuted: muted,
        onAccent: onAccent,
      );
    }
    if (dark && amoled) {
      base = base.copyWith(
        canvas: const Color(0xFF000000),
        surface: const Color(0xFF07090C),
        surfaceRaised: const Color(0xFF0E1217),
        surfaceHigh: const Color(0xFF161B22),
        border: const Color(0xFF191F27),
        mono: const Color(0xFF040507),
      );
    }
    return base;
  }

  /// Accent choices offered in settings. The first is Periscope's own.
  static const List<Color> accentPresets = <Color>[
    Color(0xFF45D6C6), // sonar teal
    Color(0xFF3B9BFF), // azure
    Color(0xFF6C8CFF), // indigo
    Color(0xFF9B7BFF), // violet
    Color(0xFFE879F9), // orchid
    Color(0xFFFF6B8B), // coral
    Color(0xFFFF9F43), // amber
    Color(0xFFF5D547), // sun
    Color(0xFF7BD66A), // moss
    Color(0xFFB6C2D1), // graphite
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
    Color? textPrimary,
    Color? textSecondary,
    Color? textFaint,
    Color? accent,
    Color? accentMuted,
    Color? accentAlt,
    Color? onAccent,
    Color? reachable,
    Color? sleeping,
    Color? unreachable,
    Color? danger,
    Color? dangerMuted,
    Color? mono,
  }) {
    return PsColors(
      canvas: canvas ?? this.canvas,
      surface: surface ?? this.surface,
      surfaceRaised: surfaceRaised ?? this.surfaceRaised,
      surfaceHigh: surfaceHigh ?? this.surfaceHigh,
      border: border ?? this.border,
      borderStrong: borderStrong ?? this.borderStrong,
      textPrimary: textPrimary ?? this.textPrimary,
      textSecondary: textSecondary ?? this.textSecondary,
      textFaint: textFaint ?? this.textFaint,
      accent: accent ?? this.accent,
      accentMuted: accentMuted ?? this.accentMuted,
      accentAlt: accentAlt ?? this.accentAlt,
      onAccent: onAccent ?? this.onAccent,
      reachable: reachable ?? this.reachable,
      sleeping: sleeping ?? this.sleeping,
      unreachable: unreachable ?? this.unreachable,
      danger: danger ?? this.danger,
      dangerMuted: dangerMuted ?? this.dangerMuted,
      mono: mono ?? this.mono,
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
      textPrimary: l(textPrimary, other.textPrimary),
      textSecondary: l(textSecondary, other.textSecondary),
      textFaint: l(textFaint, other.textFaint),
      accent: l(accent, other.accent),
      accentMuted: l(accentMuted, other.accentMuted),
      accentAlt: l(accentAlt, other.accentAlt),
      onAccent: l(onAccent, other.onAccent),
      reachable: l(reachable, other.reachable),
      sleeping: l(sleeping, other.sleeping),
      unreachable: l(unreachable, other.unreachable),
      danger: l(danger, other.danger),
      dangerMuted: l(dangerMuted, other.dangerMuted),
      mono: l(mono, other.mono),
    );
  }
}
