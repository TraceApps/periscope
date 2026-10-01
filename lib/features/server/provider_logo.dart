import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';

/// The logo of a known sign-in provider, or null for one without a logo.
/// The names match the files in assets/sso, which the server picks from.
Widget? providerLogo(Object? logo, {double size = 18}) {
  if (logo is! String || !RegExp(r'^[a-z0-9-]+$').hasMatch(logo)) return null;
  return SvgPicture.asset(
    'assets/sso/$logo.svg',
    width: size,
    height: size,
    excludeFromSemantics: true,
    // A file this build does not carry yet: the generic icon shows instead.
    errorBuilder: (_, _, _) => SizedBox(width: size, height: size),
  );
}
