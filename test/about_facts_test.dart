import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:periscope/features/server/manage/about_facts.dart';
import 'package:periscope/l10n/generated/app_localizations_en.dart';

/// About This Computer's groups, as the web console's
/// (web/tests/facts.test.mjs expects the same, from the same computer).
void main() {
  setUpAll(() => initializeDateFormatting('en'));
  final l = AppLocalizationsEn();
  // Noon on October 11, 2026, here (the web's test uses the same moment).
  final noon = DateTime(2026, 10, 11, 12);
  int at(DateTime d) => d.millisecondsSinceEpoch ~/ 1000;
  const gb = 1 << 30;

  // A Windows desktop with a service agent, as the server sends it.
  final desktop = <String, Object?>{
    'online': true,
    'manage': true,
    'address': '203.0.113.98',
    'last_seen': at(DateTime(2026, 10, 11, 6, 34)),
    'about': {
      'id': 'windows',
      'name': 'Windows 11 Pro',
      'version': '25H2',
      'kernel': 'Windows build 26200',
      'host': 'WIN-DESKTOP',
      'arch': 'x86_64',
      'gpu': 'NVIDIA GeForce GTX 1080',
      'encoder': 'H.264 on the graphics card',
    },
    'machine': {
      'boot': at(DateTime(2026, 10, 9, 9)),
      'model': 'EVGA 000-XX-0000',
      'cpu': 'Intel(R) Core(TM) i7-6700K CPU @ 4.00GHz',
      'cores': 8,
      'user': 'SYSTEM',
      'memory': 16 * gb,
      'memory_free': 6 * gb,
      'disks': [
        {'path': r'D:\', 'label': 'GAMES', 'size': 1024 * gb, 'free': 242 * gb},
        {
          'path': r'C:\',
          'label': 'OS',
          'size': 239 * gb,
          'free': 20 * gb,
          'system': true,
        },
      ],
      'addresses': [
        {
          'network': 'Ethernet',
          'kind': 'wired',
          'address': '192.0.2.106',
          'mac': '00:00:5e:00:53:13',
        },
      ],
    },
  };

  List<Object?> flat(List<AboutSection> sections) => <Object?>[
    for (final s in sections)
      <Object?>[
        s.title,
        <Object?>[
          for (final f in s.facts)
            <Object?>[
              f.label,
              f.value,
              f.tag,
              f.share == null ? null : (f.share! * 100).round(),
            ],
        ],
      ],
  ];

  Map<String, Object?> withMachine(Map<String, Object?> more) =>
      <String, Object?>{
        ...desktop,
        'machine': <String, Object?>{
          ...(desktop['machine']! as Map<String, Object?>),
          ...more,
        },
      };

  test("a Windows computer's facts, grouped", () {
    expect(flat(aboutSections(desktop, l, now: noon)), <Object?>[
      <Object?>[
        'Software',
        <Object?>[
          <Object?>['System', 'Windows 11 Pro 25H2', null, null],
          <Object?>['Build', '26200', null, null],
          <Object?>['Computer Name', 'WIN-DESKTOP', null, null],
          <Object?>['Up For', '2 days, 3 h', null, null],
        ],
      ],
      <Object?>[
        'Hardware',
        <Object?>[
          <Object?>['Model', 'EVGA 000-XX-0000', null, null],
          <Object?>[
            'Processor',
            'Intel(R) Core(TM) i7-6700K CPU @ 4.00GHz, 8 cores',
            null,
            null,
          ],
          <Object?>['Architecture', 'x86_64', null, null],
          <Object?>['Graphics', 'NVIDIA GeForce GTX 1080', null, null],
          <Object?>['Memory', '6.0 GB free of 16.0 GB', null, 63],
        ],
      ],
      <Object?>[
        'Storage',
        <Object?>[
          <Object?>['C: OS', '20.0 GB free of 239 GB', 'System', 92],
          <Object?>['D: GAMES', '242 GB free of 1.0 TB', null, 76],
        ],
      ],
      <Object?>[
        'Network',
        <Object?>[
          <Object?>['Ethernet', '192.0.2.106', 'Wired', null],
          <Object?>['Public Address', '203.0.113.98', null, null],
          <Object?>['Last Seen', 'Now', null, null],
        ],
      ],
      <Object?>[
        'Streaming',
        <Object?>[
          <Object?>['Video Encoder', 'H.264 on the graphics card', null, null],
        ],
      ],
    ]);
  });

  test('who is signed in: the person, no one, never the service account', () {
    String? signedIn(Map<String, Object?> machine) => aboutSections(
      withMachine(machine),
      l,
      now: noon,
    ).first.facts.where((f) => f.label == 'Signed In').firstOrNull?.value;
    expect(signedIn({}), isNull);
    expect(signedIn({'user': 'root'}), isNull);
    expect(signedIn({'user': 'sam'}), 'sam');
    expect(signedIn({'signed_in': 'Sam'}), 'Sam');
    expect(signedIn({'signed_in': ''}), 'No One');
  });

  test('times as both sides say them', () {
    expect(
      uptimeText(at(DateTime(2026, 10, 10, 11)), l, now: noon),
      '1 day, 1 h',
    );
    expect(
      uptimeText(at(DateTime(2026, 10, 11, 9, 15)), l, now: noon),
      '2 h 45 min',
    );
    expect(
      uptimeText(at(DateTime(2026, 10, 11, 11, 50)), l, now: noon),
      '10 min',
    );
    expect(
      momentText(at(DateTime(2026, 10, 11, 6, 34)), l, now: noon),
      'Oct 11, 6:34 AM',
    );
    expect(
      momentText(at(DateTime(2025, 12, 31, 18, 5)), l, now: noon),
      'Dec 31, 2025, 6:05 PM',
    );
    final offline = flat(
      aboutSections(
        <String, Object?>{...desktop, 'online': false},
        l,
        now: noon,
      ),
    );
    expect(((offline[3]! as List)[1] as List).last, <Object?>[
      'Last Seen',
      'Oct 11, 6:34 AM',
      null,
      null,
    ]);
  });

  test('the encoder in use, in words', () {
    expect(
      encoderText({
        'video_encoder': ['h264_nvenc', 'hevc_nvenc'],
      }, l),
      'H.264 and H.265 on the graphics card (NVIDIA NVENC)',
    );
    expect(
      encoderText({
        'video_encoder': ['h264_mf_software'],
      }, l),
      'H.264 in software (Media Foundation)',
    );
    expect(
      encoderText({
        'video_encoder': ['h264_vaapi'],
      }, l),
      'H.264 on the graphics card (VA-API)',
    );
    expect(encoderText({'encoder': 'H.264'}, l), 'H.264');
    expect(encoderText({}, l), isNull);
  });

  test("a Linux computer's disks by their labels, the system's first", () {
    final linux = <String, Object?>{
      ...desktop,
      'about': <String, Object?>{
        ...(desktop['about']! as Map<String, Object?>),
        'id': 'arch',
        'kernel': 'Linux 7.2.7',
      },
      'machine': <String, Object?>{
        ...(desktop['machine']! as Map<String, Object?>),
        'disks': [
          {
            'path': '/mnt/Storage',
            'label': 'Storage',
            'size': 1024 * gb,
            'free': 142 * gb,
          },
          {
            'path': '/',
            'label': 'ArchLinux',
            'size': 930 * gb,
            'free': 506 * gb,
            'system': true,
          },
          {
            'path': '/mnt/Virtual_Machines',
            'label': 'Virtual_Machines',
            'size': 224 * gb,
            'free': 57 * gb,
          },
        ],
      },
    };
    expect(flat(aboutSections(linux, l, now: noon))[2], <Object?>[
      'Storage',
      <Object?>[
        <Object?>['ArchLinux', '506 GB free of 930 GB', 'System', 46],
        <Object?>['Storage', '142 GB free of 1.0 TB', null, 86],
        <Object?>['Virtual_Machines', '57.0 GB free of 224 GB', null, 75],
      ],
    ]);
    // From an agent before labels: the system's, the home folder's, or
    // where it's at.
    expect(
      <String>[
        for (final path in <String>['/', '/home', '/mnt/backup'])
          diskName(l, {'path': path}),
      ],
      <String>['System Disk', 'Home Disk', 'backup'],
    );
  });

  test('public addresses, and the ones only a network itself uses', () {
    for (final ip in ['203.0.113.98', '172.59.64.98', '2001:db8::1']) {
      expect(isPublicAddress(ip), isTrue, reason: ip);
    }
    for (final ip in [
      '192.0.2.106',
      '192.168.1.2',
      '172.16.0.1',
      '100.64.0.1',
      '127.0.0.1',
      'fe80::1',
      'fd00::1',
      '1',
      '1.2.3',
      '1.2.3.400',
    ]) {
      expect(isPublicAddress(ip), isFalse, reason: ip);
    }
  });

  test('response times, and Ping in words', () {
    expect(msText(null, l), 'No answer');
    expect(msText(0.4, l), '0.4 ms');
    expect(msText(3.25, l), '3.3 ms');
    expect(msText(4, l), '4.0 ms');
    expect(msNumber(0.3), '0.3');
    expect(msText(23.6, l), '24 ms');
    expect(pingSummary(<double?>[21, 24, null, 30], l), (
      'Lowest 21 ms, average 25 ms, highest 30 ms',
      '1 of 4 lost',
    ));
    expect(pingSummary(<double?>[0.2, 0.3], l), (
      'Lowest 0.2 ms, average 0.3 ms, highest 0.3 ms',
      'None lost',
    ));
    expect(pingSummary(<double?>[null, null], l), (null, '2 of 2 lost'));
    final online = <String, Object?>{
      ...desktop,
      'latency': [
        [1, 20],
        [2, null],
        [3, 31],
      ],
    };
    final rt = aboutSections(
      online,
      l,
      now: noon,
    )[3].facts.firstWhere((f) => f.label == 'Response Time');
    expect(rt.value, '31 ms');
    expect(rt.chart, hasLength(3));
    // Offline: no times, Check From the Network instead.
    final off = aboutSections(
      <String, Object?>{...online, 'online': false},
      l,
      now: noon,
    )[3].facts.firstWhere((f) => f.label == 'Response Time');
    expect(
      <Object?>[off.value, off.chart, off.probe],
      <Object?>['Not connected', null, '192.0.2.106'],
    );
  });

  test(
    'an offline computer can be checked from its network, at its wired address',
    () {
      final offline = <String, Object?>{
        ...desktop,
        'online': false,
        'machine': <String, Object?>{
          ...(desktop['machine']! as Map<String, Object?>),
          'addresses': [
            {'network': 'Wi-Fi', 'kind': 'wifi', 'address': '192.0.2.7'},
            {'network': 'Ethernet', 'kind': 'wired', 'address': '192.0.2.106'},
            {'network': 'Ethernet', 'kind': 'wired', 'address': 'fe80::1'},
          ],
        },
      };
      final rt = aboutSections(
        offline,
        l,
        now: noon,
      )[3].facts.firstWhere((f) => f.label == 'Response Time');
      expect(
        <Object?>[rt.value, rt.probe],
        <Object?>['Not connected', '192.0.2.106'],
      );
      // Someone it's only shared with sees it isn't connected, without Check.
      final shared = aboutSections(
        <String, Object?>{...offline, 'manage': false},
        l,
        now: noon,
      )[3].facts.firstWhere((f) => f.label == 'Response Time');
      expect(
        <Object?>[shared.value, shared.probe],
        <Object?>['Not connected', null],
      );
      final noAddress = <String, Object?>{
        ...offline,
        'machine': <String, Object?>{
          ...(offline['machine']! as Map<String, Object?>),
          'addresses': <Object?>[],
        },
      };
      expect(
        aboutSections(
          noAddress,
          l,
          now: noon,
        )[3].facts.any((f) => f.label == 'Response Time'),
        isFalse,
      );
    },
  );
}
