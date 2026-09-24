import 'package:flutter_test/flutter_test.dart';
import 'package:periscope/features/hosts/model/host.dart';
import 'package:periscope/features/hosts/ui/quick_connect.dart';

void main() {
  QuickTarget? p(String s) => QuickTarget.parse(s);

  test('addresses', () {
    expect(p('198.51.100.159')?.address, '198.51.100.159');
    expect(p('desk.local')?.address, 'desk.local');
    expect(p(' 192.168.1.20 ')?.address, '192.168.1.20');
  });

  test('ports, and what they imply', () {
    final rdp = p('198.51.100.159:33892')!;
    expect(rdp.port, 33892);
    expect(rdp.protocol, isNull);
    expect(p('pi.lan:22')!.protocol, Protocol.ssh);
    expect(p('mac.lan:5901')!.protocol, Protocol.vnc);
    expect(p('win:3389')!.protocol, Protocol.rdp);
  });

  test('users and schemes', () {
    final t = p('pi@10.0.0.5')!;
    expect(t.username, 'pi');
    expect(t.address, '10.0.0.5');
    final s = p('ssh://root@router.lan:2222/')!;
    expect(s.protocol, Protocol.ssh);
    expect(s.username, 'root');
    expect(s.port, 2222);
    expect(p('VNC://desk')!.protocol, Protocol.vnc);
  });

  test('IPv6', () {
    expect(p('fe80::1')?.address, 'fe80::1');
    final b = p('[fe80::1]:3390')!;
    expect(b.address, 'fe80::1');
    expect(b.port, 3390);
  });

  test('searches and nonsense are not addresses', () {
    expect(p(''), isNull);
    expect(p('desk'), isNull, reason: 'a lone word is a search');
    expect(p('living room'), isNull);
    expect(p('work'), isNull);
    expect(p('host:notaport'), isNull);
    expect(p('host:70000'), isNull);
    expect(p('@host.lan'), isNull);
    expect(p('bad_name.lan'), isNull);
  });

  test('a lone word becomes an address once it has a user or port', () {
    expect(p('sam@desk')?.address, 'desk');
    expect(p('desk:3390')?.address, 'desk');
  });
}
