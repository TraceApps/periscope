import 'package:dartssh2/dartssh2.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:periscope/core/widgets/sign_in_prompt.dart';
import 'package:periscope/features/terminal/ssh_client_service.dart';
import 'package:periscope/l10n/l10n.dart';

SSHUserInfoRequest _ask(List<(String, bool)> prompts, {String name = ''}) =>
    SSHUserInfoRequest(name, '', <SSHUserInfoPrompt>[
      for (final (text, echo) in prompts) SSHUserInfoPrompt(text, echo),
    ]);

void main() {
  group('the saved password answers', () {
    test('a hidden password prompt', () {
      expect(
        answerWithPassword(_ask(<(String, bool)>[('Password: ', false)]), 'pw'),
        <String>['pw'],
      );
    });

    test('nothing else: codes, shown prompts, several at once', () {
      for (final r in <SSHUserInfoRequest>[
        _ask(<(String, bool)>[('Verification code: ', false)]),
        _ask(<(String, bool)>[('One-time password: ', false)]),
        _ask(<(String, bool)>[('Password: ', true)]),
        _ask(<(String, bool)>[('Password: ', false), ('Code: ', false)]),
        _ask(<(String, bool)>[('Username: ', true)]),
      ]) {
        expect(answerWithPassword(r, 'pw'), isNull, reason: '$r');
      }
    });

    test('never with no password saved', () {
      expect(
        answerWithPassword(_ask(<(String, bool)>[('Password: ', false)]), null),
        isNull,
      );
    });
  });

  testWidgets('the dialog asks each prompt and answers in order', (t) async {
    List<String>? answers;
    await t.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () async => answers = await promptSignIn(
              context,
              host: 'Bastion',
              request: _ask(<(String, bool)>[
                ('Password: ', false),
                ('Verification code: ', false),
              ], name: 'Two-step verification'),
            ),
            child: const Text('go'),
          ),
        ),
      ),
    );
    await t.tap(find.text('go'));
    await t.pumpAndSettle();
    expect(find.text('Two-step verification'), findsOneWidget);
    final fields = t.widgetList<TextField>(find.byType(TextField)).toList();
    // The password hidden; the code shown, on a number pad, for autofill.
    expect(fields[0].obscureText, isTrue);
    expect(fields[1].obscureText, isFalse);
    expect(fields[1].keyboardType, TextInputType.number);
    expect(fields[1].autofillHints, contains(AutofillHints.oneTimeCode));
    await t.enterText(find.byType(TextField).at(0), 'hunter2');
    await t.enterText(find.byType(TextField).at(1), '123456');
    await t.tap(find.text('Sign In'));
    await t.pumpAndSettle();
    expect(answers, <String>['hunter2', '123456']);
  });
}
