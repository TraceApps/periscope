import 'package:periscope/core/theme/ps_icons.g.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../app/app_scope.dart';
import '../../core/theme/tokens.dart';
import '../../l10n/l10n.dart';
import 'server_addresses.dart';

/// The top of Settings: who is signed in to which server, which address is
/// in use and how syncing is going, or an invitation to sign in. Everything
/// about the account and the server sits behind it.
class AccountCard extends StatelessWidget {
  const AccountCard({required this.onTap, this.selected = false, super.key});

  final VoidCallback onTap;

  /// Shown as the open section, on a wide window.
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final scope = AppScope.of(context);
    final server = scope.server;
    if (server == null) return const SizedBox.shrink();
    final sync = scope.sync;
    return ListenableBuilder(
      listenable: Listenable.merge(<Listenable>[server, scope.settings, ?sync]),
      builder: (context, _) {
        final c = PsColors.of(context);
        final t = Theme.of(context).textTheme;
        final l = context.l10n;
        final error = Theme.of(context).colorScheme.error;

        final String title;
        final String subtitle;
        String? status;
        var problem = false;
        var off = false;
        if (!server.signedIn) {
          title = l.accountCardSignIn;
          subtitle = l.accountCardSignInBody;
        } else {
          title = server.accountName?.isNotEmpty == true
              ? server.accountName!
              : server.username ?? '';
          subtitle = l.serverAccountOn(server.username ?? '', server.title);
          if (server.needsSignIn) {
            status = l.accountStatusSignedOut;
            problem = true;
          } else if (server.error != null) {
            status = l.accountStatusOffline;
            problem = true;
          } else if (sync != null && sync.conflicts.isNotEmpty) {
            status = l.syncConflicts(sync.conflicts.length);
          } else if (!scope.settings.syncAuto) {
            status = l.accountStatusSyncOff;
            off = true;
          } else if (sync == null) {
            status = null;
          } else if (sync.busy) {
            status = l.syncStatusBusy;
          } else if (sync.error != null) {
            status = l.accountStatusSyncProblem;
            problem = true;
          } else if (sync.lastSynced != null) {
            status = l.syncStatusAt(DateFormat.jm().format(sync.lastSynced!));
          } else {
            status = l.accountStatusSyncOn;
          }
        }

        final initial = server.signedIn && title.isNotEmpty
            ? title.characters.first.toUpperCase()
            : null;
        return Padding(
          padding: const EdgeInsets.only(bottom: Tk.s3),
          child: Material(
            color: selected ? c.accentMuted : c.surface,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(Tk.radius),
              side: BorderSide(color: selected ? c.accent : c.border),
            ),
            child: InkWell(
              borderRadius: BorderRadius.circular(Tk.radius),
              onTap: onTap,
              child: Padding(
                padding: const EdgeInsets.all(Tk.s3),
                child: Row(
                  children: <Widget>[
                    Container(
                      width: 48,
                      height: 48,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: c.accentMuted,
                        shape: BoxShape.circle,
                      ),
                      child: initial == null
                          ? Icon(PsIcons.hardDrives, color: c.accent)
                          : Text(
                              initial,
                              style: t.titleLarge?.copyWith(color: c.accent),
                            ),
                    ),
                    const SizedBox(width: Tk.s3),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Text(
                            title,
                            style: t.titleMedium,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          Text(
                            subtitle,
                            style: t.bodySmall?.copyWith(
                              color: c.textSecondary,
                            ),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                          if (status != null)
                            Padding(
                              padding: const EdgeInsets.only(top: 4),
                              child: Row(
                                children: <Widget>[
                                  Icon(
                                    problem
                                        ? PsIcons.warningCircle
                                        : off
                                        ? PsIcons.prohibit
                                        : PsIcons.checkCircle,
                                    size: 14,
                                    color: problem ? error : c.textFaint,
                                  ),
                                  const SizedBox(width: 4),
                                  Flexible(
                                    child: Text(
                                      status,
                                      style: t.labelMedium?.copyWith(
                                        color: problem
                                            ? error
                                            : c.textSecondary,
                                      ),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                        ],
                      ),
                    ),
                    if (server.signedIn) ...<Widget>[
                      ServerAddressPill(server),
                      const SizedBox(width: Tk.s1),
                    ],
                    Icon(PsIcons.caretRight, color: c.textFaint),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
