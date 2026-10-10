import 'package:periscope/core/theme/ps_icons.g.dart';
import 'package:flutter/material.dart';

import '../core/theme/tokens.dart';
import '../core/widgets/adaptive.dart';
import '../core/widgets/settings_widgets.dart';
import '../features/server/server_settings.dart';
import '../l10n/l10n.dart';
import 'app_scope.dart';

/// You, the phone's fourth tab, as the web console's: your account (or
/// signing in to a server) and this device's settings, and for an admin the
/// server's places, which a phone's four tabs leave out.
class YouScreen extends StatelessWidget {
  const YouScreen({
    required this.admin,
    required this.onAccount,
    required this.onSettings,
    super.key,
  });

  /// The admin places, by name, icon and how to go there.
  final List<(String, IconData, VoidCallback)> admin;
  final VoidCallback onAccount;
  final VoidCallback onSettings;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final c = PsColors.of(context);
    final t = Theme.of(context).textTheme;
    final server = AppScope.of(context).server;
    final signedIn = server?.signedIn ?? false;
    final name = signedIn
        ? (server!.accountName ?? server.username ?? '')
        : l.navYou;
    return Scaffold(
      appBar: AppBar(title: Text(l.navYou)),
      body: AdaptivePage(
        children: <Widget>[
          if (signedIn)
            Padding(
              padding: const EdgeInsets.fromLTRB(Tk.s1, 0, Tk.s1, Tk.s4),
              child: Row(
                children: <Widget>[
                  CircleAvatar(
                    radius: 24,
                    backgroundColor: c.surfaceHigh,
                    child: Text(
                      name.isEmpty ? '?' : name.characters.first.toUpperCase(),
                      style: t.titleLarge?.copyWith(color: c.accent),
                    ),
                  ),
                  const SizedBox(width: Tk.s3),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(name, style: t.titleLarge),
                        Text(
                          server!.title,
                          style: t.bodyMedium?.copyWith(color: c.textSecondary),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          SettingsGroup(
            children: <Widget>[
              SettingsLink(
                icon: signedIn ? PsIcons.user : PsIcons.signIn,
                title: signedIn ? l.manageAccount : l.navSignIn,
                onTap: onAccount,
              ),
              SettingsLink(
                icon: PsIcons.gear,
                title: l.navSettings,
                onTap: onSettings,
              ),
            ],
          ),
          if (admin.isNotEmpty)
            SettingsGroup(
              title: l.navAdmin,
              children: <Widget>[
                for (final (label, icon, go) in admin)
                  SettingsLink(icon: icon, title: label, onTap: go),
              ],
            ),
          if (signedIn) serverSignOutGroup(context, server!),
        ],
      ),
    );
  }
}
