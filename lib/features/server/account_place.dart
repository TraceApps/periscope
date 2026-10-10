import 'package:flutter/material.dart';

import '../../app/app_scope.dart';
import '../../app/place_back.dart';
import '../../core/widgets/adaptive.dart';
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
              appBar: AppBar(
                leading: placeBackButton(context),
                title: Text(context.l10n.manageAccount),
              ),
              body: const AdaptivePage(children: <Widget>[ServerSettings()]),
            ),
    );
  }
}
