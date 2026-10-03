import 'dart:async';

import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../app/app_scope.dart';
import '../../../core/widgets/adaptive.dart';
import '../../../core/widgets/settings_widgets.dart';
import '../../../l10n/l10n.dart';
import '../periscope_server.dart';
import 'account_screen.dart';
import 'activity_screen.dart';
import 'admin_screen.dart';
import 'backups_screen.dart';
import 'computers_screen.dart';
import 'deploy_screen.dart';
import 'people_screen.dart';
import 'sessions_screen.dart';

/// Everything the signed-in account can do on its Periscope Server, in one
/// place: what an admin sees is what an admin sees on the web, and a member
/// sees their own account and computers.
class ManageServerScreen extends StatelessWidget {
  const ManageServerScreen({super.key});

  static Future<void> open(BuildContext context) => Navigator.of(
    context,
  ).push(MaterialPageRoute<void>(builder: (_) => const ManageServerScreen()));

  Future<void> _go(BuildContext context, Widget screen) =>
      Navigator.of(context)
          .push(MaterialPageRoute<void>(builder: (_) => screen));

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final PeriscopeServer? server = AppScope.of(context).server;
    if (server == null) return const SizedBox.shrink();
    return ListenableBuilder(
      listenable: server,
      builder: (context, _) {
        final admin = server.role == 'admin';
        return Scaffold(
          appBar: AppBar(title: Text(l.manageTitle)),
          body: AdaptivePage(
            intro: Padding(
              padding: const EdgeInsets.only(bottom: 16),
              child: Text(l.manageSummary(server.title)),
            ),
            children: <Widget>[
              SettingsGroup(
                children: <Widget>[
                  SettingsLink(
                    icon: Icons.account_circle_outlined,
                    title: l.manageAccount,
                    subtitle: l.manageAccountBody,
                    onTap: () => unawaited(_go(context, const AccountScreen())),
                  ),
                  SettingsLink(
                    icon: Icons.desktop_windows_outlined,
                    title: l.manageComputers,
                    subtitle: l.manageComputersBody,
                    onTap: () =>
                        unawaited(_go(context, const ComputersScreen())),
                  ),
                  SettingsLink(
                    icon: Icons.show_chart_rounded,
                    title: l.manageSessions,
                    subtitle: l.manageSessionsBody,
                    onTap: () =>
                        unawaited(_go(context, const SessionsScreen())),
                  ),
                ],
              ),
              if (admin)
                SettingsGroup(
                  children: <Widget>[
                    SettingsLink(
                      icon: Icons.people_outline_rounded,
                      title: l.managePeople,
                      subtitle: l.managePeopleBody,
                      onTap: () =>
                          unawaited(_go(context, const PeopleScreen())),
                    ),
                    SettingsLink(
                      icon: Icons.upload_rounded,
                      title: l.manageDeploy,
                      subtitle: l.manageDeployBody,
                      onTap: () =>
                          unawaited(_go(context, const DeployScreen())),
                    ),
                    SettingsLink(
                      icon: Icons.history_rounded,
                      title: l.manageActivity,
                      subtitle: l.manageActivityBody,
                      onTap: () =>
                          unawaited(_go(context, const ActivityScreen())),
                    ),
                    SettingsLink(
                      icon: Icons.backup_outlined,
                      title: l.manageBackups,
                      subtitle: l.manageBackupsBody,
                      onTap: () =>
                          unawaited(_go(context, const BackupsScreen())),
                    ),
                    SettingsLink(
                      icon: Icons.settings_outlined,
                      title: l.manageServerSettings,
                      subtitle: l.manageServerSettingsBody,
                      onTap: () =>
                          unawaited(_go(context, const ServerAdminScreen())),
                    ),
                  ],
                ),
              SettingsGroup(
                children: <Widget>[
                  SettingsLink(
                    icon: Icons.admin_panel_settings_outlined,
                    title: l.manageOpenInBrowser,
                    onTap: () => unawaited(
                      launchUrl(
                        Uri.parse(server.url!),
                        mode: LaunchMode.externalApplication,
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }
}
