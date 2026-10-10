import 'package:periscope/core/theme/ps_icons.g.dart';
import 'package:flutter/material.dart';

import '../../l10n/l10n.dart';
import 'full_screen.dart';

/// Enters or leaves full screen. Renders nothing where there is no window to
/// fill, such as on a phone.
class FullScreenButton extends StatelessWidget {
  const FullScreenButton({super.key});

  @override
  Widget build(BuildContext context) {
    if (!FullScreen.supported) return const SizedBox.shrink();
    return ValueListenableBuilder<bool>(
      valueListenable: FullScreen.instance,
      builder: (context, on, _) => IconButton(
        tooltip: on
            ? context.l10n.fullScreenExit
            : context.l10n.fullScreenEnter,
        icon: Icon(on ? PsIcons.cornersIn : PsIcons.cornersOut),
        onPressed: FullScreen.instance.toggle,
      ),
    );
  }
}
