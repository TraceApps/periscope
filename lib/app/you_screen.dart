import 'package:periscope/core/theme/ps_icons.g.dart';
import 'package:flutter/material.dart';

import 'dart:async';

import '../core/platform/help_device.dart';
import '../features/help/get_help_screen.dart';

import '../core/theme/tokens.dart';
import '../core/widgets/adaptive.dart';
import '../core/widgets/page_parts.dart';
import '../core/widgets/settings_widgets.dart';
import '../features/server/server_settings.dart';
import '../l10n/l10n.dart';
import 'app_scope.dart';
import '../core/widgets/person_avatar.dart';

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
    final server = AppScope.of(context).server;
    final signedIn = server?.signedIn ?? false;
    final name = signedIn
        ? (server!.accountName ?? server.username ?? '')
        : l.navYou;
    // Who you are, as the web console's You: your photo, your name as the
    // page's title and your role under it.
    final header = signedIn
        ? Padding(
            padding: const EdgeInsets.only(bottom: Tk.s5),
            child: Row(
              children: <Widget>[
                PersonAvatar(
                  name: name,
                  id: server?.accountId,
                  picture: server?.accountPicture,
                  radius: 28,
                ),
                const SizedBox(width: Tk.s4),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(name, style: TypeRoles.page.style(c.textPrimary)),
                      Text(
                        server!.role == 'admin'
                            ? l.peopleRoleAdmin
                            : l.peopleRoleMember,
                        style: TypeRoles.body.style(c.textSecondary),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          )
        : PageHeader(title: l.navYou);
    return Scaffold(
      body: AdaptivePage(
        header: header,
        children: <Widget>[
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
          // This phone shared with someone helping (the other side of
          // Help Someone): only Android shares its screen this way.
          if (HelpDevice.supported)
            SettingsGroup(
              children: <Widget>[
                SettingsLink(
                  icon: PsIcons.headset,
                  title: l.helpGetHelpTitle,
                  subtitle: l.getHelpEntryBody,
                  onTap: () => unawaited(showGetHelp(context)),
                ),
              ],
            ),
          if (signedIn) serverSignOutGroup(context, server!),
        ],
      ),
    );
  }
}
