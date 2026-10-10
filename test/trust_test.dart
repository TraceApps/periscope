import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:periscope/core/theme/theme.dart';
import 'package:periscope/l10n/l10n.dart';
import 'package:periscope/core/widgets/trust_dialog.dart';
import 'package:periscope/features/terminal/known_hosts.dart';

void main() {
  group('formatFingerprint', () {
    test('pairs, upper case, split over two lines for SHA-256', () {
      final hex = List<String>.generate(
        32,
        (i) => i.toRadixString(16).padLeft(2, '0'),
      ).join();
      final lines = formatFingerprint(hex).split('\n');
      expect(lines, hasLength(2));
      expect(lines.first, startsWith('00:01:02'));
      expect(lines.last, endsWith('1E:1F'));
    });

    test('accepts the colon form back unchanged', () {
      expect(formatFingerprint('ab:cd'), 'AB:CD');
    });

    test('an SSH key in groups of four, as the web console shows it', () {
      expect(
        formatFingerprint('SHA256:nThbg6kXUpJWGl7E1IGOCspRomTxdCARLviKw6E5SY8'),
        'SHA256: nThb g6kX UpJW Gl7E 1IGO CspR omTx dCAR LviK w6E5 SY8',
      );
      // Anything else, as it is.
      expect(formatFingerprint('ssh-ed25519 AAAA'), 'ssh-ed25519 AAAA');
    });
  });

  test('certificates are kept apart from SSH host keys', () async {
    final dir = Directory.systemTemp.createTempSync('periscope-trust');
    addTearDown(() => dir.deleteSync(recursive: true));
    final keys = KnownHosts(directoryOverride: dir);
    final certs = KnownHosts.certificates(directoryOverride: dir);
    await keys.load();
    await certs.load();
    await certs.trust('198.51.100.159:3389', 'abcd');

    final reloadedKeys = KnownHosts(directoryOverride: dir);
    await reloadedKeys.load();
    expect(reloadedKeys.fingerprintFor('198.51.100.159:3389'), isNull);

    final reloadedCerts = KnownHosts.certificates(directoryOverride: dir);
    await reloadedCerts.load();
    expect(reloadedCerts.fingerprintFor('198.51.100.159:3389'), 'abcd');
  });

  Future<bool?> open(WidgetTester tester, {required bool danger}) async {
    bool? result;
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        theme: buildTheme(Brightness.dark),
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () async => result = await showTrustDialog(
              context,
              title: danger ? 'Certificate Changed' : 'Verify Certificate',
              body: 'Check it.',
              details: const <(String, String)>[('Fingerprint', 'AB:CD')],
              acceptLabel: danger
                  ? 'Trust New Certificate'
                  : 'Trust and Connect',
              danger: danger,
            ),
            child: const Text('Go'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Go'));
    await tester.pumpAndSettle();
    return result;
  }

  testWidgets('accepting resolves true', (tester) async {
    await open(tester, danger: false);
    expect(find.text('AB:CD'), findsOneWidget);
    await tester.tap(find.text('Trust and Connect'));
    await tester.pumpAndSettle();
    expect(find.text('Verify Certificate'), findsNothing);
  });

  testWidgets('a changed identity makes disconnecting the primary action', (
    tester,
  ) async {
    await open(tester, danger: true);
    final primary = find.widgetWithText(FilledButton, 'Disconnect');
    expect(primary, findsOneWidget);
    expect(
      find.widgetWithText(FilledButton, 'Trust New Certificate'),
      findsNothing,
    );
    await tester.tap(primary);
    await tester.pumpAndSettle();
  });
}
