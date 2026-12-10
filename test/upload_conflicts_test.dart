// A file sent to a folder that already has one by its name is asked about
// (Replace, Keep Both, Skip): the same cases as the web console's
// tests/uploads.test.mjs.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:periscope/features/files/sftp_browser.dart';
import 'package:periscope/features/files/upload_conflicts.dart';
import 'package:periscope/core/theme/theme.dart';
import 'package:periscope/l10n/l10n.dart';

void main() {
  test('a name nothing in the folder has', () {
    final taken = FolderNames(<(String, bool)>[
      ('report.pdf', false),
      ('report (2).pdf', false),
      ('notes', false),
      ('.bashrc', false),
      ('a.tar.gz', false),
      ('Photos', true),
    ]);
    expect(taken.free('new.txt'), 'new.txt');
    expect(taken.free('report.pdf'), 'report (3).pdf');
    expect(taken.free('notes'), 'notes (2)');
    expect(taken.free('.bashrc'), '.bashrc (2)');
    expect(taken.free('a.tar.gz'), 'a.tar (2).gz');
    expect(taken.has('REPORT.PDF'), isFalse);
    expect(taken.isFolder('Photos'), isTrue);
    final windows = FolderNames(<(String, bool)>[('Report.pdf', false)], caseless: true);
    expect(windows.has('report.PDF'), isTrue);
    expect(windows.free('report.pdf'), 'report (2).pdf');
  });

  test('a Windows computer\'s folder, however its path is spelled, ignores capitals', () {
    // /C:/Users/jo is how Windows OpenSSH's SFTP gives it.
    for (final p in <String>[r'C:\Users\jo', 'C:/Users/jo', '/C:/Users/jo', '/c:/', r'\\nas\share']) {
      expect(SftpBrowser.isWindowsPath(p), isTrue, reason: p);
    }
    for (final p in <String>['/home/jo', '/', '/Cellar/x', '', '/mnt/c:/x', r'/home/a\b']) {
      expect(SftpBrowser.isWindowsPath(p), isFalse, reason: p);
    }
    final taken = FolderNames(<(String, bool)>[('Report.pdf', false)], caseless: SftpBrowser.isWindowsPath('/C:/Users/jo'));
    expect(taken.has('report.pdf'), isTrue);
    expect(taken.free('report.pdf'), 'report (2).pdf');
  });

  test('a rename onto its own name in other capitals is its own; onto another\'s is not', () {
    final windows = FolderNames(<(String, bool)>[('report.pdf', false), ('Notes.txt', false)], caseless: true);
    expect(windows.takenBy('Report.pdf', renaming: 'report.pdf'), isFalse);
    expect(windows.takenBy('notes.txt', renaming: 'report.pdf'), isTrue);
    expect(windows.takenBy('notes.txt'), isTrue);
    expect(windows.takenBy('new.txt', renaming: 'report.pdf'), isFalse);
    // Where capitals tell names apart, A.txt is another file.
    final linux = FolderNames(<(String, bool)>[('a.txt', false), ('A.txt', false)]);
    expect(linux.takenBy('A.txt', renaming: 'a.txt'), isTrue);
    expect(linux.takenBy('a.txt', renaming: 'a.txt'), isFalse);
    expect(linux.takenBy('b.txt', renaming: 'a.txt'), isFalse);
  });

  test('a taken name is asked about; nothing is replaced unasked', () async {
    final asked = <(String, String, bool, bool)>[];
    final answers = <(UploadChoice, bool)?>[
      (UploadChoice.keepBoth, false),
      (UploadChoice.replace, false),
      null,
      (UploadChoice.skip, true),
    ];
    final c = UploadConflicts(({required name, required other, required canReplace, required more}) async {
      asked.add((name, other, canReplace, more));
      return answers.removeAt(0);
    });
    final taken = FolderNames(<(String, bool)>[
      for (final n in <String>['a.txt', 'b.txt', 'c.txt', 'd.txt', 'e.txt']) (n, false),
    ]);
    expect(await c.nameFor('new.txt', taken, more: true), 'new.txt');
    expect(asked, isEmpty);
    expect(await c.nameFor('a.txt', taken, more: true), 'a (2).txt');
    expect(asked.single, ('a.txt', 'a (2).txt', true, true));
    expect(await c.nameFor('b.txt', taken, more: true), 'b.txt');
    // Put away without an answer: skipped, and the next is asked again.
    expect(await c.nameFor('c.txt', taken, more: true), isNull);
    expect(await c.nameFor('d.txt', taken, more: true), isNull);
    // "Do the Same for the Rest": no more questions.
    expect(await c.nameFor('e.txt', taken, more: false), isNull);
    expect(asked, hasLength(4));
    expect(c.skipped, 3);
    // The same name twice in one send: the second is asked about too.
    final two = UploadConflicts(({required name, required other, required canReplace, required more}) async => (UploadChoice.keepBoth, true));
    final empty = FolderNames(const <(String, bool)>[]);
    expect(await two.nameFor('x.txt', empty, more: true), 'x.txt');
    expect(await two.nameFor('x.txt', empty, more: false), 'x (2).txt');
    expect(await two.nameFor('x.txt', empty, more: false), 'x (3).txt');
  });

  test('Replace for the rest still asks about a folder in the way', () async {
    final asked = <bool>[];
    final c = UploadConflicts(({required name, required other, required canReplace, required more}) async {
      asked.add(canReplace);
      return asked.length == 1 ? (UploadChoice.replace, true) : (UploadChoice.keepBoth, false);
    });
    final taken = FolderNames(<(String, bool)>[('a', false), ('b', true), ('c', false)]);
    expect(await c.nameFor('a', taken, more: true), 'a');
    expect(await c.nameFor('b', taken, more: true), 'b (2)');
    expect(asked, <bool>[true, false]);
    expect(await c.nameFor('c', taken, more: false), 'c');
    expect(asked, hasLength(2));
  });

  group('the question', () {
    Future<(UploadChoice, bool)?> Function() open(WidgetTester tester, {bool canReplace = true, bool more = true}) {
      (UploadChoice, bool)? answer;
      var done = false;
      return () async {
        await tester.pumpWidget(
          MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            theme: buildTheme(Brightness.dark),
            home: Builder(
              builder: (context) => TextButton(
                onPressed: () async {
                  answer = await askUploadConflict(context, host: 'Desk', name: 'config.yml', other: 'config (2).yml', canReplace: canReplace, more: more);
                  done = true;
                },
                child: const Text('go'),
              ),
            ),
          ),
        );
        await tester.tap(find.text('go'));
        await tester.pumpAndSettle();
        expect(done, isFalse);
        return answer;
      };
    }

    testWidgets('Skip, Keep Both, Replace, in that order, Replace last and in red', (tester) async {
      await open(tester)();
      expect(find.text('Replace or Keep Both?'), findsOneWidget);
      expect(find.textContaining('Desk already has config.yml in this folder.'), findsOneWidget);
      expect(find.textContaining('config (2).yml'), findsOneWidget);
      final x = <double>[for (final w in <String>['Skip', 'Keep Both', 'Replace']) tester.getCenter(find.text(w)).dx];
      expect(x[0] < x[1] && x[1] < x[2], isTrue);
      expect(find.widgetWithText(FilledButton, 'Replace'), findsOneWidget);
      expect(find.text('Do the Same for the Rest'), findsOneWidget);
    });

    testWidgets('a folder in the way can\'t be replaced; one file has no "rest"', (tester) async {
      await open(tester, canReplace: false, more: false)();
      expect(find.text('Replace'), findsNothing);
      expect(find.textContaining('a folder named config.yml'), findsOneWidget);
      expect(find.text('Do the Same for the Rest'), findsNothing);
    });

    testWidgets('the answer carries the tick', (tester) async {
      (UploadChoice, bool)? answer;
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
            theme: buildTheme(Brightness.dark),
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () async => answer = await askUploadConflict(context, host: 'Desk', name: 'a', other: 'a (2)', canReplace: true, more: true),
              child: const Text('go'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('go'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Do the Same for the Rest'));
      await tester.pump();
      await tester.tap(find.text('Keep Both'));
      await tester.pumpAndSettle();
      expect(answer, (UploadChoice.keepBoth, true));
    });
  });
}
