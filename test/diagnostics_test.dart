import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:periscope/core/diagnostics.dart';

void main() {
  final d = Diagnostics.instance;
  tearDown(d.reset);

  test('records nothing while off', () {
    d.add('app', 'hello');
    expect(d.isEmpty, isTrue);
  });

  test('a full log keeps its start and its newest lines', () {
    d.enabled = true;
    d.add('app', 'how it began');
    for (var i = 0; i < 20000; i++) {
      d.add('rust', 'line $i ${'x' * 40}');
    }
    final log = d.logs.single;
    expect(log.kind, 'agent');
    final text = d.read(log.id)!;
    expect(utf8.encode(text).length, lessThanOrEqualTo(Diagnostics.most));
    expect(text, contains('[app] how it began'));
    expect(text, contains('lines dropped here, to keep this log under 256 KB'));
    expect(text, contains('[rust] line 19999 '));
    expect(text, isNot(contains('[rust] line 5000 ')));
    final report = d.report(<String, Object?>{'App version': '1.0.0'});
    expect(report, contains('App version: 1.0.0'));
    expect(report, contains('[rust] line 19999 '));
  });

  test('a log full of other alphabets is kept to its size in bytes', () {
    d.enabled = true;
    for (var i = 0; i < 8000; i++) {
      d.add('app', 'línea $i ${'日本語' * 10}');
    }
    final text = d.read(d.logs.single.id)!;
    expect(utf8.encode(text).length, lessThanOrEqualTo(Diagnostics.most));
    expect(d.logs.single.bytes, lessThanOrEqualTo(Diagnostics.most));
  });

  test('a line said again is counted', () {
    d.enabled = true;
    for (var i = 0; i < 341; i++) {
      d.add('app', 'same again');
    }
    d.add('app', 'different');
    final text = d.read(d.logs.single.id)!;
    expect('[app] same again'.allMatches(text).length, 1);
    expect(text, contains('(the line before, 340 more times)'));
    expect(text, contains('[app] different'));
  });

  test('each session has its own log, kept on the device', () async {
    final dir = Directory.systemTemp.createTempSync('periscope-diag-logs');
    addTearDown(() => dir.deleteSync(recursive: true));
    d
      ..keepIn(dir)
      ..enabled = true
      ..add('app', 'before the session')
      ..sessionsOpen(<String>['WIN-DESKTOP'])
      ..add('rust', 'rdp: connecting');
    var logs = d.logs;
    expect(logs.first.kind, 'session');
    expect(logs.first.live, isTrue);
    expect(logs.first.names, <String>['WIN-DESKTOP']);
    final session = logs.first.id;
    final run = logs.firstWhere((l) => l.kind == 'agent').id;
    expect(d.read(session), contains('[rust] rdp: connecting'));
    expect(d.read(session), isNot(contains('before the session')));
    expect(d.read(run), contains('a session starts'));
    // Closed: written down, and listed from the files after a restart.
    d
      ..sessionsOpen(const <String>[])
      ..endSession();
    await d.flush();
    expect(
      File('${dir.path}/$session.log').readAsStringSync(),
      endsWith('(the session ends)\n'),
    );
    d.reset();
    d.keepIn(dir);
    logs = d.logs;
    expect(logs.map((l) => l.id), containsAll(<String>[session, run]));
    expect(logs.firstWhere((l) => l.id == session).live, isFalse);
    expect(d.read(session), contains('[rust] rdp: connecting'));
    expect(d.read('../secrets'), isNull);
    // Cleared: gone from the device too.
    d.clear();
    expect(d.logs, isEmpty);
    expect(dir.listSync(), isEmpty);
  });
}
