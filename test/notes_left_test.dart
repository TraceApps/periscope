// Notes Left and Leave a Note against a server answering as the real one
// does, as the web console's NotesLeft.svelte and NoteDialog.svelte: Delete
// asks first, quoting the note; a Delete refused (read meanwhile) closes
// the ask, says why and reads the list again; the dialog isn't closed by a
// tap beside it.
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:periscope/core/settings/settings_store.dart';
import 'package:periscope/core/theme/theme.dart';
import 'package:periscope/features/notes/leave_note_dialog.dart';
import 'package:periscope/features/notes/notes_left.dart';
import 'package:periscope/features/server/manage/manage_common.dart';
import 'package:periscope/features/server/periscope_server.dart';
import 'package:periscope/features/vault/vault.dart';
import 'package:periscope/l10n/generated/app_localizations.dart';
import 'package:periscope/l10n/l10n.dart';

void main() {
  final l = lookupAppLocalizations(const Locale('en'));
  late Directory dir;
  setUp(() {
    FlutterSecureStorage.setMockInitialValues(<String, String>{});
    dir = Directory.systemTemp.createTempSync('periscope-notes');
  });
  tearDown(() => dir.deleteSync(recursive: true));

  Future<void> settle(WidgetTester t) async {
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
    await t.pumpAndSettle();
  }

  Map<String, Object?> note({bool read = false}) => <String, Object?>{
    'id': 3,
    'from': 'Jay',
    'mine': true,
    'text': 'Printer driver updated.\nRestart when convenient.',
    'created': 1797327000,
    'delivered_at': null,
    'read_at': read ? 1797327060 : null,
    'can_delete': !read,
  };

  testWidgets('Delete quotes the note; refused, the ask closes, why is said and the list is read again', (t) async {
    var lists = 0;
    var read = false;
    final s = await t.runAsync(() async {
      final settings = SettingsStore(directoryOverride: dir);
      await settings.load();
      final s = PeriscopeServer(
        settings: settings,
        vault: Vault(),
        client: MockClient((r) async {
          switch ((r.method, r.url.path)) {
            case ('GET', '/api/me'):
              return http.Response('{"username":"jay","name":"Jay","role":"admin"}', 200);
            case ('GET', '/api/devices'):
              return http.Response('{"devices":[]}', 200);
            case ('GET', '/api/devices/7/notes'):
              lists++;
              return http.Response(jsonEncode(<String, Object?>{'notes': <Object?>[note(read: read)], 'agent': 'ok', 'most': 2000}), 200);
            case ('DELETE', '/api/devices/7/notes/3'):
              read = true;
              return http.Response('{"error":"It\'s been read already."}', 409);
          }
          return http.Response('{}', 200);
        }),
      );
      await s.load();
      await s.signInWithToken('http://srv', 't0k3n');
      return s;
    });
    await t.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        theme: buildTheme(Brightness.dark),
        home: Scaffold(body: SingleChildScrollView(child: NotesLeft(server: s!, id: 7, host: 'Desk'))),
      ),
    );
    await settle(t);
    expect(lists, 1);
    await t.tap(find.text(l.commonDelete));
    await t.pumpAndSettle();
    expect(find.text(l.noteDeleteTitle), findsOneWidget);
    // The note quoted under the ask, as the web's blockquote.
    expect(find.descendant(of: find.byType(ConfirmQuote), matching: find.text('Printer driver updated.\nRestart when convenient.')), findsOneWidget);
    await t.tap(find.text(l.commonDelete).last);
    await settle(t);
    expect(find.text(l.noteDeleteTitle), findsNothing, reason: 'the ask is closed');
    expect(find.text("It's been read already."), findsOneWidget);
    expect(lists, 2, reason: 'read again');
    expect(find.text(l.commonDelete), findsNothing, reason: 'read now: no Delete');
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 10));
  });

  testWidgets("Leave a Note isn't closed by a tap beside it", (t) async {
    await t.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        theme: buildTheme(Brightness.dark),
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => showLeaveNote(context, host: 'Desk', leave: (_) async => null),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await t.tap(find.text('open'));
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextField), 'Back at 3');
    await t.tapAt(const Offset(5, 5));
    await t.pumpAndSettle();
    expect(find.text('Back at 3'), findsOneWidget);
  });
}
