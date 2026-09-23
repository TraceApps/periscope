import 'package:flutter/material.dart';

/// Design tokens for Periscope.
///
/// The register is deliberately different from a media app: this is a tool
/// people keep open, so the palette is quiet, the accent carries meaning rather
/// than decoration, and anything addressable (host, IP, port, MAC, fingerprint)
/// is monospaced so it can be read and compared at a glance.
abstract final class Tk {
  // Spacing. A 4pt base, used everywhere; no arbitrary values in widgets.
  static const double s1 = 4;
  static const double s2 = 8;
  static const double s3 = 12;
  static const double s4 = 16;
  static const double s5 = 24;
  static const double s6 = 32;
  static const double s7 = 48;

  static const double radius = 10;
  static const double radiusLg = 14;

  /// Touch targets never go below this, which matters on the phone where this
  /// app is used one-handed while away from the desk.
  static const double minTap = 44;
}

/// Semantic colours. Defined per brightness so neither theme is an
/// afterthought, and resolved through [PsColors.of] rather than read directly.
@immutable
class PsColors extends ThemeExtension<PsColors> {
  const PsColors({
    required this.canvas,
    required this.surface,
    required this.surfaceRaised,
    required this.border,
    required this.borderStrong,
    required this.textPrimary,
    required this.textSecondary,
    required this.textFaint,
    required this.accent,
    required this.accentMuted,
    required this.reachable,
    required this.sleeping,
    required this.unreachable,
    required this.danger,
    required this.mono,
  });

  final Color canvas;
  final Color surface;
  final Color surfaceRaised;
  final Color border;
  final Color borderStrong;
  final Color textPrimary;
  final Color textSecondary;
  final Color textFaint;

  /// Used for focus, selection and live connections. Never for decoration.
  final Color accent;
  final Color accentMuted;

  /// Host reachability. These three carry the most information in the UI, so
  /// they are distinguishable by more than hue alone (the list also uses
  /// distinct glyphs) for anyone who cannot separate green from amber.
  final Color reachable;
  final Color sleeping;
  final Color unreachable;

  final Color danger;

  /// Background behind monospaced addresses and fingerprints.
  final Color mono;

  static const dark = PsColors(
    canvas: Color(0xFF0B0D10),
    surface: Color(0xFF12151A),
    surfaceRaised: Color(0xFF181C23),
    border: Color(0xFF232830),
    borderStrong: Color(0xFF323945),
    textPrimary: Color(0xFFE6EAF0),
    textSecondary: Color(0xFF9BA6B5),
    textFaint: Color(0xFF636E7E),
    accent: Color(0xFF4DD4C4),
    accentMuted: Color(0xFF1E4F4B),
    reachable: Color(0xFF4ADE80),
    sleeping: Color(0xFFFBBF24),
    unreachable: Color(0xFF5B6675),
    danger: Color(0xFFF87171),
    mono: Color(0xFF0E1116),
  );

  static const light = PsColors(
    canvas: Color(0xFFF7F8FA),
    surface: Color(0xFFFFFFFF),
    surfaceRaised: Color(0xFFFFFFFF),
    border: Color(0xFFE2E6EC),
    borderStrong: Color(0xFFC9D0DA),
    textPrimary: Color(0xFF11161D),
    textSecondary: Color(0xFF55606F),
    textFaint: Color(0xFF8A94A3),
    accent: Color(0xFF0E9C8B),
    accentMuted: Color(0xFFCCEEE9),
    reachable: Color(0xFF15803D),
    sleeping: Color(0xFFB45309),
    unreachable: Color(0xFF8A94A3),
    danger: Color(0xFFDC2626),
    mono: Color(0xFFF1F3F6),
  );

  static PsColors of(BuildContext context) =>
      Theme.of(context).extension<PsColors>()!;

  @override
  PsColors copyWith({
    Color? canvas,
    Color? surface,
    Color? surfaceRaised,
    Color? border,
    Color? borderStrong,
    Color? textPrimary,
    Color? textSecondary,
    Color? textFaint,
    Color? accent,
    Color? accentMuted,
    Color? reachable,
    Color? sleeping,
    Color? unreachable,
    Color? danger,
    Color? mono,
  }) {
    return PsColors(
      canvas: canvas ?? this.canvas,
      surface: surface ?? this.surface,
      surfaceRaised: surfaceRaised ?? this.surfaceRaised,
      border: border ?? this.border,
      borderStrong: borderStrong ?? this.borderStrong,
      textPrimary: textPrimary ?? this.textPrimary,
      textSecondary: textSecondary ?? this.textSecondary,
      textFaint: textFaint ?? this.textFaint,
      accent: accent ?? this.accent,
      accentMuted: accentMuted ?? this.accentMuted,
      reachable: reachable ?? this.reachable,
      sleeping: sleeping ?? this.sleeping,
      unreachable: unreachable ?? this.unreachable,
      danger: danger ?? this.danger,
      mono: mono ?? this.mono,
    );
  }

  @override
  PsColors lerp(ThemeExtension<PsColors>? other, double t) {
    if (other is! PsColors) return this;
    return PsColors(
      canvas: Color.lerp(canvas, other.canvas, t)!,
      surface: Color.lerp(surface, other.surface, t)!,
      surfaceRaised: Color.lerp(surfaceRaised, other.surfaceRaised, t)!,
      border: Color.lerp(border, other.border, t)!,
      borderStrong: Color.lerp(borderStrong, other.borderStrong, t)!,
      textPrimary: Color.lerp(textPrimary, other.textPrimary, t)!,
      textSecondary: Color.lerp(textSecondary, other.textSecondary, t)!,
      textFaint: Color.lerp(textFaint, other.textFaint, t)!,
      accent: Color.lerp(accent, other.accent, t)!,
      accentMuted: Color.lerp(accentMuted, other.accentMuted, t)!,
      reachable: Color.lerp(reachable, other.reachable, t)!,
      sleeping: Color.lerp(sleeping, other.sleeping, t)!,
      unreachable: Color.lerp(unreachable, other.unreachable, t)!,
      danger: Color.lerp(danger, other.danger, t)!,
      mono: Color.lerp(mono, other.mono, t)!,
    );
  }
}
