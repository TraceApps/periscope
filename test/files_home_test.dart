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
      _h('Office screen 1', '198.51.100.159', Protocol.rdp, port: 33890),
      _h('Office screen 2', '198.51.100.159', Protocol.rdp, port: 33891),
      _h('mini', '192.0.2.4', Protocol.rdp),
      _h('mini ssh', '192.0.2.4', Protocol.ssh),
      _h('mac', 'mac.lan', Protocol.vnc),
    ]);
    expect(machines.map((h) => h.id), <String>[
      'mac',
      'mini ssh',
      'Office screen 1',
    ]);
  });
}
