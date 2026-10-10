import 'package:periscope/core/theme/ps_icons.g.dart';

import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/theme/tokens.dart';
import '../../l10n/l10n.dart';
import 'periscope_server.dart';
import 'server_settings.dart';

/// On the host list, only when something is wrong with the server: this
/// device was signed out, or the server can't be reached. Otherwise nothing,
/// so a working server adds no clutter.
class ServerStatusBanner extends StatelessWidget {
  const ServerStatusBanner(this.server, {super.key});
  final PeriscopeServer server;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: server,
      builder: (context, _) {
        final error = server.error;
        if (!server.signedIn || error == null || !server.loaded) {
          return const SizedBox.shrink();
        }
        final l = context.l10n;
        final c = PsColors.of(context);
        final scheme = Theme.of(context).colorScheme;
        final signedOut = server.needsSignIn;
        return Container(
          margin: const EdgeInsets.only(bottom: Tk.s3),
          padding: const EdgeInsets.fromLTRB(Tk.s3, Tk.s2, Tk.s2, Tk.s2),
          decoration: BoxDecoration(
            color: scheme.errorContainer.withValues(alpha: 0.35),
            borderRadius: BorderRadius.circular(Tk.radius),
            border: Border.all(color: scheme.error.withValues(alpha: 0.5)),
          ),
          child: Row(
            children: <Widget>[
              Icon(
                signedOut ? PsIcons.clockCountdown : PsIcons.cloudSlash,
                size: 20,
                color: scheme.error,
              ),
              const SizedBox(width: Tk.s3),
              Expanded(
                child: Text(
                  signedOut
                      ? l.serverBannerSignedOut(server.title)
                      : l.serverBannerOffline(server.title),
                  style: Theme.of(context).textTheme.bodyMedium
                      ?.copyWith(color: c.textPrimary),
                ),
              ),
              TextButton(
                onPressed: () => unawaited(
                  signedOut
                      ? showServerSignIn(context, server)
                      : server.refresh(),
                ),
                child: Text(signedOut ? l.serverSignInAgain : l.manageTryAgain),
              ),
            ],
          ),
        );
      },
    );
  }
}
