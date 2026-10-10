import 'package:fake_async/fake_async.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:periscope/core/diagnostics.dart';
import 'package:periscope/features/hosts/model/host.dart';
import 'package:periscope/l10n/l10n.dart';
import 'package:periscope/features/server/periscope_server.dart';
import 'package:periscope/features/wake/router_networks.dart';
import 'package:periscope/features/wake/wake_and_wait.dart';
import 'package:periscope/features/wake/wake_job.dart';
import 'package:periscope/features/wake/wake_log.dart';
import 'package:periscope/features/wake/wake_relay.dart';
import 'package:periscope/features/wake/wake_sender.dart';
import 'package:periscope/features/wake/wake_service.dart';

/// A router that lists [interfaces] and answers the wake command with
/// [exit] and [stderr].
class _Shell implements RouterShell {
  _Shell(this.interfaces, {this.exit = 0, this.stderr = ''});

  final String interfaces;
  final int exit;
  final String stderr;
  final List<String> ran = <String>[];

  @override
  Future<String> output(String command) async => interfaces;

  @override
  Future<(int?, String)> run(String command) async {
    ran.add(command);
    return (exit, stderr);
  }
}

const _router = Host(
  id: 'r1',
  label: 'Router',
  address: '192.0.2.1',
  protocol: Protocol.ssh,
  port: 22,
);

const _asus = '''
2: eth0    inet 203.0.113.7/24 brd 203.0.113.255 scope global eth0
5: br0    inet 192.0.2.1/24 brd 192.0.2.255 scope global br0
9: br1    inet 192.168.101.1/24 brd 192.168.101.255 scope global br1
''';

void main() {
  // What the app's diagnostics log gets: debugPrint, as main() routes it.
  late List<String> printed;
  late DebugPrintCallback before;
  setUp(() {
    printed = <String>[];
    before = debugPrint;
    debugPrint = (String? m, {int? wrapWidth}) {
      if (m != null) {
        printed.add(m);
        Diagnostics.instance.add('app', m);
      }
    };
    Diagnostics.instance
      ..enabled = true
      ..clear();
  });
  tearDown(() {
    debugPrint = before;
    Diagnostics.instance
      ..enabled = false
      ..clear();
  });

  test('a wake through a router logs its interfaces, the ones chosen, the '
      'command, its exit status and errors', () async {
    final log = WakeLog('WIN-DESKTOP');
    final shell = _Shell(_asus);
    final r = await wakeThroughShell(
      shell,
      _router,
      'aa:bb:cc:dd:ee:ff',
      ipv4ToInt('192.0.2.106'),
      log,
    );
    expect(r.sent, isTrue);
    expect(printed, contains(startsWith('WAKE WIN-DESKTOP: interfaces: ')));
    expect(
      printed,
      contains("WAKE WIN-DESKTOP: chosen: br0 (on the computer's network)"),
    );
    expect(
      printed,
      contains('WAKE WIN-DESKTOP: command: ${shell.ran.single}'),
    );
    expect(shell.ran.single, contains('aa:bb:cc:dd:ee:ff'));
    expect(printed, contains('WAKE WIN-DESKTOP: exit 0'));
    // In the diagnostics log, and kept for the dialog's Details with the
    // time into the wake.
    expect(
      Diagnostics.instance.report(const <String, Object?>{}),
      contains('[app] WAKE WIN-DESKTOP: exit 0'),
    );
    expect(log.lines.last, '0:00 exit 0');

    final failed = WakeLog('WIN-DESKTOP');
    final r2 = await wakeThroughShell(
      _Shell(_asus, exit: 1, stderr: 'ether-wake: bad interface'),
      _router,
      'aa:bb:cc:dd:ee:ff',
      ipv4ToInt('172.16.0.4'),
      failed,
    );
    expect(r2.sent, isFalse);
    expect(
      failed.lines,
      contains(
        "0:00 chosen: br0, br1 (every LAN side: none is on the computer's "
        'network)',
      ),
    );
    expect(failed.lines.last, '0:00 exit 1, stderr: ether-wake: bad interface');
  });

  test(
    "a server's wake logs what the server answered and its own lines",
    () async {
      final job = ServerWakeJob(
        id: 3,
        label: 'WIN-DESKTOP',
        api: (method, path, {body}) async => <String, Object?>{
          'ok': true,
          'relayed': true,
          'direct': false,
          'through': <String>['Den PC'],
          'log': <String>[
            'wake: WIN-DESKTOP: asked by jay (computer #3)',
            'wake: WIN-DESKTOP: result: sent through Den PC',
          ],
        },
        hosts: () => const <Host>[],
        sendThrough: (_) async =>
            const WakeResult(targets: <String>[], arpCaveat: false),
      );
      final r = await job.send();
      expect(r.sent, isTrue);
      expect(job.log.lines, <String>[
        '0:00 asking the server to wake it',
        '0:00 server: passed on by Den PC',
        'wake: WIN-DESKTOP: asked by jay (computer #3)',
        'wake: WIN-DESKTOP: result: sent through Den PC',
      ]);
      expect(
        printed,
        contains('WAKE WIN-DESKTOP: server: passed on by Den PC'),
      );
      expect(
        printed,
        contains(
          'WAKE WIN-DESKTOP: [server] wake: WIN-DESKTOP: result: sent '
          'through Den PC',
        ),
      );

      // Refused: the reason, and the server's lines that go with it.
      final refused = ServerWakeJob(
        id: 3,
        label: 'WIN-DESKTOP',
        api: (method, path, {body}) async => throw const ServerException(
          "Couldn't wake WIN-DESKTOP.",
          data: <String, Object?>{
            'log': <String>['wake: WIN-DESKTOP: agents: none on its network'],
          },
        ),
        hosts: () => const <Host>[],
        sendThrough: (_) async =>
            const WakeResult(targets: <String>[], arpCaveat: false),
      );
      expect((await refused.send()).sent, isFalse);
      expect(refused.log.lines.skip(1), <String>[
        "0:00 server: Couldn't wake WIN-DESKTOP.",
        'wake: WIN-DESKTOP: agents: none on its network',
      ]);
    },
  );

  test('the waiting logs each resend and how it ended', () {
    fakeAsync((async) {
      final lines = <String>[];
      final w = WakeAndWait(
        sendPacket: () async =>
            const WakeResult(targets: <String>['x'], arpCaveat: false),
        isUp: () async => false,
        timeout: const Duration(seconds: 33),
        log: lines.add,
      );
      w.run().listen((_) {});
      async.elapse(const Duration(minutes: 1));
      expect(lines, <String>[
        'wake 1 sent',
        'resend after 16 s',
        'wake 2 sent',
        'resend after 32 s',
        'wake 3 sent',
        'no answer after 34 s, 3 wakes sent',
      ]);
    });
  });

  test('the route and why', () {
    final routers = <WakeRouterEntry>[
      WakeRouterEntry(
        'r1',
        networks: <Ipv4Net>[Ipv4Net.tryParse('192.0.2.0/24')!],
      ),
    ];
    const pc = Host(
      id: 'pc',
      label: 'PC',
      address: '192.0.2.106',
      protocol: Protocol.rdp,
      port: 3389,
    );
    expect(
      wakeRouteReason(pc, _router, const <Host>[_router], routers),
      'Wake Router, matched network 192.0.2.0/24',
    );
    const away = Host(
      id: 'away',
      label: 'Away',
      address: '172.16.0.4',
      protocol: Protocol.rdp,
      port: 3389,
    );
    expect(
      wakeRouteReason(away, null, const <Host>[_router], routers),
      'no Wake Router serves 172.16.0.4 (they serve 192.0.2.0/24)',
    );
    expect(
      wakeRouteReason(pc, null, const <Host>[], const <WakeRouterEntry>[]),
      'no Wake Through, and no Wake Routers set up',
    );
    expect(
      addressText('desk.lan', ipv4ToInt('192.0.2.106')),
      'desk.lan = 192.0.2.106',
    );
    expect(addressText('desk.lan', null), 'desk.lan (not resolved to IPv4)');
  });

  test('a server answer in words, the same as the web console says it', () {
    expect(
      describeWakeAnswer(<String, Object?>{
        'ok': true,
        'via': 'Router',
        'on': <String>['br0'],
      }),
      'through Router on br0',
    );
    expect(
      describeWakeAnswer(<String, Object?>{
        'ok': true,
        'unicast': true,
        'to': '192.0.2.106',
      }),
      'straight to its address (192.0.2.106), no broadcast',
    );
    expect(
      describeWakeAnswer(<String, Object?>{
        'ok': true,
        'unicast': true,
        'to': '198.51.100.159',
        'network': '198.51.100.255',
      }),
      'to its network (198.51.100.255) and straight to its address (198.51.100.159)',
    );
    expect(
      describeWakeAnswer(<String, Object?>{'ask': 'login', 'via': 'Router'}),
      "asks for Router's sign-in",
    );
    expect(
      describeWakeAnswer(<String, Object?>{'ok': true, 'direct': true}),
      'from the server',
    );
  });

  test('the names a wake went through, as a sentence the web says too', () {
    expect(
      wakeThrough(<String, Object?>{
        'via': 'Router',
        'on': <String>['br0'],
      }),
      <String>['Router'],
    );
    expect(
      wakeThrough(<String, Object?>{
        'through': <String>['Garage Pi', 'Studio PC', 'Media Server'],
      }),
      <String>['Garage Pi', 'Studio PC', 'Media Server'],
    );
    expect(wakeThrough(<String, Object?>{'direct': true}), isEmpty);
    expect(andList(const <String>[]), '');
    expect(andList(const <String>['Garage Pi']), 'Garage Pi');
    expect(
      andList(const <String>['Garage Pi', 'Studio PC']),
      'Garage Pi and Studio PC',
    );
    expect(
      tr.wakeSentThrough(
        andList(const <String>['Garage Pi', 'Studio PC', 'Media Server']),
      ),
      'Sent through Garage Pi, Studio PC and Media Server.',
    );
  });
}
