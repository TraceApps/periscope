import 'package:flutter_test/flutter_test.dart';
import 'package:periscope/features/files/files_host.dart';
import 'package:periscope/features/hosts/model/host.dart';

Host _h(String id, String address, Protocol p, {int? port}) => Host(
  id: id,
  label: id,
  address: address,
  protocol: p,
  port: port ?? p.defaultPort,
  username: 'sam',
);

void main() {
  test('an SSH host browses its own files', () {
    final ssh = _h('s', '198.51.100.159', Protocol.ssh, port: 2222);
    expect(filesHostFor(<Host>[ssh], ssh), same(ssh));
  });

  test('a desktop host uses the saved SSH host for the same machine', () {
    final rdp = _h('r', '198.51.100.159', Protocol.rdp);
    final ssh = _h('s', '198.51.100.159', Protocol.ssh, port: 2222);
    final other = _h('o', '198.51.100.160', Protocol.ssh);
    expect(filesHostFor(<Host>[other, rdp, ssh], rdp), same(ssh));
  });

  test('otherwise the same machine on port 22, keeping its id', () {
    final vnc = _h('v', 'mac.lan', Protocol.vnc);
    final files = filesHostFor(<Host>[vnc], vnc);
    expect(files.id, 'v');
    expect(files.protocol, Protocol.ssh);
    expect(files.port, 22);
    expect(files.address, 'mac.lan');
    expect(files.username, 'sam');
  });
}
