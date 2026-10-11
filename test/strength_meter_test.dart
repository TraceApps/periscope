import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:periscope/core/settings/settings_store.dart';
import 'package:periscope/core/theme/theme.dart';
import 'package:periscope/features/server/periscope_server.dart';
import 'package:periscope/features/server/strength_meter.dart';
import 'package:periscope/features/vault/vault.dart';
import 'package:periscope/l10n/l10n.dart';

void main() {
  Future<void> pump(
    WidgetTester tester,
    TextEditingController password,
    Future<PasswordStrength?> Function(String) judge,
    List<bool> said,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        theme: buildTheme(Brightness.dark),
        home: Scaffold(
          body: StrengthMeter(
            key: UniqueKey(),
            password: password,
            judge: judge,
            onOk: said.add,
          ),
        ),
      ),
    );
  }

  PasswordStrength judged(int score, {bool required = true}) =>
      PasswordStrength(
        score: score,
        warning: score < 3 ? 'This is a very common password.' : '',
        suggestions: score < 3
            ? const <String>['Add another word or two.']
            : const <String>[],
        required: required,
        strong: 3,
      );

  testWidgets('a weak password says so, and that the server wants Strong', (
    tester,
  ) async {
    final password = TextEditingController();
    final said = <bool>[];
    await pump(tester, password, (pw) async => judged(1), said);
    expect(find.text('Weak'), findsNothing);
    password.text = 'password123';
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pump();
    expect(find.text('Weak'), findsOneWidget);
    expect(find.text('This server asks for Strong or better.'), findsOneWidget);
    expect(find.textContaining('very common'), findsOneWidget);
    expect(said.last, isFalse);

    // Without a Strong policy, a weak one still goes.
    final said2 = <bool>[];
    await pump(
      tester,
      password,
      (pw) async => judged(1, required: false),
      said2,
    );
    password.text = 'password1234';
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pump();
    expect(find.text('This server asks for Strong or better.'), findsNothing);
    expect(said2.last, isTrue);
  });

  testWidgets('a strong one, and a server that can\'t judge', (tester) async {
    final password = TextEditingController();
    final said = <bool>[];
    await pump(tester, password, (pw) async => judged(4), said);
    password.text = 'copper harbor lantern ninety';
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pump();
    expect(find.text('Very Strong'), findsOneWidget);
    expect(said.last, isTrue);

    // Too old to judge: the meter steps aside and the server decides.
    final said2 = <bool>[];
    await pump(tester, password, (pw) async => null, said2);
    password.text = 'anything at all here';
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pump();
    expect(find.text('Checking…'), findsNothing);
    expect(said2.last, isTrue);
  });

  test('the server\'s answer, read', () async {
    FlutterSecureStorage.setMockInitialValues(<String, String>{});
    final dir = Directory.systemTemp.createTempSync('periscope-strength');
    addTearDown(() => dir.deleteSync(recursive: true));
    final settings = SettingsStore(directoryOverride: dir);
    await settings.load();
    late http.Request asked;
    final server = PeriscopeServer(
      settings: settings,
      vault: Vault(),
      client: MockClient((r) async {
        asked = r;
        if (r.url.path != '/api/password-strength') {
          return http.Response('Not found', 404);
        }
        return http.Response(
          jsonEncode(<String, Object>{
            'score': 2,
            'warning': 'Names are easy to guess.',
            'suggestions': <String>['Add another word or two.'],
            'required': true,
            'strong': 3,
            'ok': false,
          }),
          200,
          headers: const <String, String>{'content-type': 'application/json'},
        );
      }),
    );
    final s = await server.passwordStrength(
      'http://192.0.2.10:28740',
      'jodie2026',
      mine: const <String>['Jodie Rivera'],
    );
    expect(s!.score, 2);
    expect(s.serverOk, isFalse);
    expect(s.ok, isFalse);
    expect(s.suggestions, <String>['Add another word or two.']);
    expect(jsonDecode(asked.body), <String, Object>{
      'password': 'jodie2026',
      'mine': <String>['Jodie Rivera'],
    });
    // A reset link's token goes along, for the server to find its person.
    await server.passwordStrength(
      'http://192.0.2.10:28740',
      'jodie2026',
      token: 'RESET-TOKEN',
    );
    expect((jsonDecode(asked.body) as Map)['token'], 'RESET-TOKEN');
  });

  test('the server\'s verdict wins over the score (its length rule)', () {
    const short = PasswordStrength(
      score: 4,
      warning: '',
      suggestions: <String>[],
      required: false,
      strong: 3,
      serverOk: false,
    );
    expect(short.ok, isFalse);
  });

  testWidgets('a name typed after the password asks again, and a pending '
      'check holds the button on a Strong server', (tester) async {
    final password = TextEditingController();
    final name = TextEditingController();
    final said = <bool>[];
    final asked = <String>[];
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        theme: buildTheme(Brightness.dark),
        home: Scaffold(
          body: StrengthMeter(
            password: password,
            also: <Listenable>[name],
            judge: (pw) async {
              asked.add('${name.text}:$pw');
              return PasswordStrength(
                score: name.text.isEmpty ? 4 : 1,
                warning: '',
                suggestions: const <String>[],
                required: true,
                strong: 3,
                serverOk: name.text.isEmpty,
              );
            },
            onOk: said.add,
          ),
        ),
      ),
    );
    password.text = 'quornbury12';
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pump();
    expect(said.last, isTrue);
    name.text = 'Quornbury';
    // At once, before the answer: not ready.
    await tester.pump();
    expect(said.last, isFalse);
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pump();
    expect(asked.last, 'Quornbury:quornbury12');
    expect(find.text('Weak'), findsOneWidget);
    expect(said.last, isFalse);
  });
}
