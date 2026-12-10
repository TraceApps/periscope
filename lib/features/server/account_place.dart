import 'package:flutter/material.dart';

import '../../app/app_scope.dart';
import '../../core/widgets/adaptive.dart';
import '../../core/widgets/page_parts.dart';
import '../../l10n/l10n.dart';
import 'manage/account_screen.dart';
import 'server_settings.dart';

/// Account, as a place: you on the server you're signed in to (your profile,
/// sign-in, synced connections, the server's addresses, Sign Out), or,
/// signed in to none, signing in to one.
class AccountPlace extends StatelessWidget {
  const AccountPlace({super.key});

  @override
  Widget build(BuildContext context) {
    final server = AppScope.of(context).server;
    if (server == null) return const SizedBox.shrink();
    return ListenableBuilder(
      listenable: server,
      builder: (context, _) => server.signedIn
          ? const AccountScreen()
          : Scaffold(
              body: AdaptivePage(
                header: PageHeader(title: context.l10n.manageAccount),
                children: const <Widget>[ServerSettings()],
              ),
            ),
    );
  }
}
