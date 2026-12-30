import 'package:flutter/material.dart';

import '../../core/theme/theme.dart';
import '../../core/widgets/dialog_motion.dart';
import '../../l10n/l10n.dart';

/// Files screens that are open, each saying whether files are on their way,
/// so that closing the session they belong to asks first (its tab's close
/// button, Disconnect), as Back does. Added as a screen opens and removed as
/// it goes.
class TransfersGoing {
  TransfersGoing._();

  static final Map<Object, ({String hostId, bool overSession, bool Function() going})>
  _screens = {};

  static void add(
    Object screen, {
    required String hostId,
    required bool overSession,
    required bool Function() going,
  }) => _screens[screen] = (
    hostId: hostId,
    overSession: overSession,
    going: going,
  );

  static void remove(Object screen) => _screens.remove(screen);

  /// Whether ending [hostId]'s session would stop files: its Files tab's, or
  /// ([overSession]) those going over its desktop session.
  static bool on(String hostId, {required bool overSession}) =>
      _screens.values.any(
        (s) =>
            s.hostId == hostId && s.overSession == overSession && s.going(),
      );
}

/// Leaving with transfers going stops them: asked first, as the web console
/// and the browser viewer ask.
Future<bool> confirmStopTransfers(BuildContext context) async =>
    await showPsDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(ctx.l10n.filesLeaveTitle),
        content: Text(ctx.l10n.filesLeaveBody),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(ctx.l10n.commonCancel),
          ),
          FilledButton(
            style: dangerButtonStyle(ctx),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(ctx.l10n.filesLeave),
          ),
        ],
      ),
    ) ==
    true;
