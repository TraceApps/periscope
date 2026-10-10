import 'package:periscope/core/theme/ps_icons.g.dart';
import 'package:flutter/material.dart';

import '../l10n/l10n.dart';

/// The app's own Scaffold on a phone, which holds the navigation drawer.
final GlobalKey<ScaffoldState> shellScaffoldKey = GlobalKey<ScaffoldState>();

/// Whether that drawer is there to open (a phone, outside a session); the
/// shell keeps it current.
final ValueNotifier<bool> shellHasDrawer = ValueNotifier<bool>(false);

/// The ☰ at the top of a main screen on a phone, as in Fathom: opens the
/// sidebar as a drawer. Nothing where the sidebar is already on screen.
class ShellMenuButton extends StatelessWidget {
  const ShellMenuButton({this.compact = false, super.key});

  /// Sized for a slim bar (a session's tab strip).
  final bool compact;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<bool>(
    valueListenable: shellHasDrawer,
    builder: (context, has, _) => has
        ? IconButton(
            tooltip: context.l10n.navOpen,
            visualDensity: compact ? VisualDensity.compact : null,
            icon: Icon(PsIcons.list, size: compact ? 20 : null),
            onPressed: () => shellScaffoldKey.currentState?.openDrawer(),
          )
        : const SizedBox.shrink(),
  );
}
