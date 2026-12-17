import 'package:flutter_test/flutter_test.dart';
import 'package:periscope/features/files/files_home.dart';
import 'package:periscope/features/hosts/model/host.dart';

Host _h(String id, String address, Protocol p, {int? port}) => Host(
  id: id,
  label: id,
  address: address,
  protocol: p,
  port: port ?? p.defaultPort,
);

void main() {
  test('one row per machine, under its SSH host when it has one', () {
    final machines = FilesHome.machines(<Host>[
      _h('Office screen 1', '198.51.100.10', Protocol.rdp, port: 13389),
      _h('Office screen 2', '198.51.100.10', Protocol.rdp, port: 13390),
      _h('nas', '203.0.113.40', Protocol.rdp),
      _h('nas ssh', '203.0.113.40', Protocol.ssh),
      _h('mac', 'mac.lan', Protocol.vnc),
    ]);
    expect(machines.map((h) => h.id), <String>[
      'mac',
      'nas ssh',
      'Office screen 1',
    ]);
  });
}
