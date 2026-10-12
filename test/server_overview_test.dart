import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:periscope/features/server/manage/overview.dart';
import 'package:periscope/l10n/generated/app_localizations_en.dart';

/// Server > Overview's lines, worded as the web console's (the same cases
/// and sentences as web/tests/health.test.mjs).
void main() {
  // The app has the date words from its localizations; a test, from here.
  setUpAll(() => initializeDateFormatting('en'));
  final l = AppLocalizationsEn();
  final now = DateTime(2026, 10, 10, 12);
  final at = now.millisecondsSinceEpoch ~/ 1000;

  Map<String, Object?> health([
    Map<String, Object?> over = const {},
  ]) => <String, Object?>{
    'version': '1.0.0',
    'people': 2,
    'computers': 3,
    'online': 2,
    'in_use': 1,
    'address': {'url': 'https://periscope.example.com', 'state': 'ok'},
    'relay': {'on': true, 'last': at - 3 * 3600, 'state': 'ok'},
    'email': {'on': false, 'state': 'info'},
    'alerts': {'on': false, 'watched': 0, 'state': 'info'},
    'backups': {
      'schedule': 'daily',
      'last': at - 86400 - 60,
      'overdue': false,
      'error': null,
      'state': 'ok',
    },
    'agents': {'computers': 3, 'behind': 0, 'state': 'ok'},
    'two_step': {'passwords': true, 'without': <String>[], 'state': 'ok'},
    'passwords': {'strong': true, 'state': 'ok'},
    'builds': {
      'missing': ['aarch64'],
      'state': 'info',
    },
    'disk': {'free': 40 * (1 << 30), 'total': 200 * (1 << 30), 'state': 'ok'},
    ...over,
  };

  Map<String, HealthLine> byKey(List<HealthLine> lines) => {
    for (final x in lines) x.key: x,
  };

  test('every check gets a line that says where to fix it', () {
    final x = byKey(healthLines(health(), l, now: now));
    expect(x.keys.toList()..sort(), <String>[
      'address',
      'agents',
      'alerts',
      'backups',
      'builds',
      'disk',
      'email',
      'passwords',
      'relay',
      'two_step',
    ]);
    expect(x['relay']!.detail, 'On. Last carried a connection 3 h ago.');
    expect(x['backups']!.detail, 'Daily. Last made yesterday.');
    expect(x['address']!.detail, 'https://periscope.example.com');
    expect(
      x['builds']!.detail,
      "None for Linux aarch64. Those computers can't be added or updated.",
    );
    expect(x['disk']!.detail, '40.0 GB free of 200 GB.');
    expect(x['backups']!.to, 'backups');
    expect(x['agents']!.to, '/deploy');
    expect(x['two_step']!.to, '/people');
  });

  test('what needs you comes first, in words', () {
    final lines = healthLines(
      health({
        'two_step': {
          'passwords': true,
          'without': ['Sam Rivera', 'Alex Chen'],
          'state': 'attention',
        },
        'agents': {'computers': 3, 'behind': 1, 'state': 'attention'},
        'alerts': {'on': false, 'watched': 2, 'state': 'attention'},
      }),
      l,
      now: now,
    );
    expect(lines.take(3).map((x) => x.key), <String>[
      'agents',
      'two_step',
      'alerts',
    ]);
    final x = byKey(lines);
    expect(
      x['two_step']!.detail,
      'Sam Rivera and Alex Chen sign in without it.',
    );
    expect(x['agents']!.detail, "1 computer has an out-of-date agent.");
    expect(
      x['alerts']!.detail,
      '2 computers are watched, but alerts go nowhere.',
    );
    expect(healthNeeds(health(), l), 0);
  });

  test("agents that can't be checked are said so, not called up to date", () {
    final x = byKey(
      healthLines(
        health({
          'agents': {
            'computers': 3,
            'behind': 0,
            'unchecked': 2,
            'state': 'info',
          },
        }),
        l,
        now: now,
      ),
    );
    expect(
      x['agents']!.detail,
      "2 computers' agents can't be checked: no download for their system "
      "here, or they haven't said which build they run.",
    );
  });

  test("times read as the web's: by the calendar, then the date", () {
    String relay(DateTime when, DateTime at) => byKey(
      healthLines(
        health({
          'relay': {
            'on': true,
            'last': when.millisecondsSinceEpoch ~/ 1000,
            'state': 'ok',
          },
        }),
        l,
        now: at,
      ),
    )['relay']!.detail;
    String said(String when) => 'On. Last carried a connection $when.';
    DateTime sec(int s) => now.subtract(Duration(seconds: s));
    expect(relay(sec(30), now), said('just now'));
    expect(relay(sec(50), now), said('1 min ago'));
    expect(relay(sec(3 * 3600), now), said('3 h ago'));
    final early = DateTime(2026, 10, 10, 0, 30);
    expect(
      relay(early.subtract(const Duration(hours: 25)), early),
      said('2 days ago'),
    );
    expect(relay(DateTime(2026, 10, 9, 8), now), said('yesterday'));
    expect(relay(DateTime(2026, 9, 28, 12), now), said('Sep 28'));
    expect(relay(DateTime(2025, 9, 28, 12), now), said('Sep 28, 2025'));
  });

  test('backups say why they need you', () {
    String b(Map<String, Object?> over) => byKey(
      healthLines(
        health({
          'backups': <String, Object?>{
            'schedule': 'weekly',
            'last': null,
            'overdue': false,
            'error': null,
            'state': 'ok',
            ...over,
          },
        }),
        l,
        now: now,
      ),
    )['backups']!.detail;
    expect(b({}), 'Weekly. None made yet.');
    expect(
      b({'schedule': 'off'}),
      "No schedule. Nothing's backed up unless you make one.",
    );
    expect(b({'overdue': true}), "Weekly, but the last one due wasn't made.");
    expect(b({'error': 'disk full'}), 'The last backup failed: disk full');
  });

  test('a server that can say nothing about its disk leaves the line out', () {
    expect(
      healthLines(health({'disk': null}), l).any((x) => x.key == 'disk'),
      isFalse,
    );
  });
}
