import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:periscope/core/theme/theme.dart';
import 'package:periscope/features/server/manage/install_command.dart';
import 'package:periscope/l10n/l10n.dart';

void main() {
  const url = 'https://p.example/join/ABC';

  test('each platform and choice has its command, as on the web', () {
    expect(
      installCommand(url, InstallPlatform.windows, InstallFor.computer),
      'irm $url/install.ps1 | iex',
    );
    expect(
      installCommand(url, InstallPlatform.windows, InstallFor.me),
      'irm $url/install-user.ps1 | iex',
    );
    expect(
      installCommand(url, InstallPlatform.linux, InstallFor.me),
      'curl -fsSL $url/install.sh | sh',
    );
    expect(
      installCommand(url, InstallPlatform.linux, InstallFor.computer),
      'curl -fsSL $url/install-service.sh | sh',
    );
    expect(defaultFor(InstallPlatform.windows), InstallFor.computer);
    expect(defaultFor(InstallPlatform.linux), InstallFor.me);
  });

  testWidgets('picking a platform and who it is for shows that command', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        theme: buildTheme(Brightness.dark),
        home: const Scaffold(
          body: InstallCommandPicker(
            url: url,
            platform: InstallPlatform.windows,
          ),
        ),
      ),
    );
    expect(find.text('irm $url/install.ps1 | iex'), findsOneWidget);
    expect(find.textContaining('Recommended. From startup'), findsOneWidget);
    await tester.tap(find.text('Just Me'));
    await tester.pumpAndSettle();
    expect(find.text('irm $url/install-user.ps1 | iex'), findsOneWidget);
    expect(find.textContaining('Recommended.'), findsNothing);
    // Another platform starts on its own recommended choice.
    await tester.tap(find.text('Linux'));
    await tester.pumpAndSettle();
    expect(find.text('curl -fsSL $url/install.sh | sh'), findsOneWidget);
    expect(
      find.textContaining('Recommended. Starts with your desktop'),
      findsOneWidget,
    );
  });
}
