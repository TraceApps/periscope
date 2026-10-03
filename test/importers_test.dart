import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:periscope/features/hosts/model/host.dart';
import 'package:periscope/features/import/importers.dart';

/// As mstsc saves it: UTF-16 LE with a byte order mark, CRLF lines.
Uint8List _utf16le(String s) {
  final out = <int>[0xFF, 0xFE];
  for (final c in s.codeUnits) {
    out
      ..add(c & 0xff)
      ..add(c >> 8);
  }
  return Uint8List.fromList(out);
}

const _rdp =
    'screen mode id:i:2\r\n'
    'use multimon:i:0\r\n'
    'desktopwidth:i:1920\r\n'
    'desktopheight:i:1080\r\n'
    'session bpp:i:32\r\n'
    'audiomode:i:0\r\n'
    'redirectclipboard:i:1\r\n'
    'full address:s:198.51.100.159:33892\r\n'
    'username:s:WORKGROUP\\sam\r\n'
    'gatewayhostname:s:\r\n'
    'gatewayusagemethod:i:4\r\n';

const _remmina = '''
[remmina]
name=Office Desktop
protocol=RDP
server=198.51.100.159:33892
username=sam
domain=
password=.
group=Home
resolution_mode=2
resolution_width=2560
resolution_height=1440
sound=off
disableclipboard=1
''';

const _remminaSsh = '''
[remmina]
name=Router
protocol=SSH
server=198.51.100.1
username=admin
ssh_auth=0
''';

const _ardp = '''<?xml version='1.0' encoding='UTF-8' standalone='yes' ?>
<database><table name="CONNECTION_BEAN"><row _id="1" NICKNAME="Office" ADDRESS="198.51.100.159" PORT="33892" USERNAME="sam" PASSWORD="hunter2" KEEPPASSWORD="1" RDPDOMAIN="" CONNECTIONTYPE="0" /><row _id="2" NICKNAME="Mac" ADDRESS="mac.lan" PORT="5900" PASSWORD="nope" KEEPPASSWORD="0" /><row _id="3" NICKNAME="Empty" ADDRESS="" /></table><table name="META_LIST"><row _id="1" NAME="DEFAULT" /></table></database>''';

void main() {
  test('a Windows .rdp file in UTF-16', () {
    final r = readImport(_utf16le(_rdp))!;
    expect(r.source, ImportSource.rdpFile);
    final h = r.hosts.single;
    expect(h.address, '198.51.100.159');
    expect(h.port, 33892);
    expect(h.protocol, Protocol.rdp);
    expect(h.username, r'WORKGROUP\sam');
    expect(h.resolution, const Resolution(1920, 1080));
    expect(h.playAudio, isTrue);
    expect(h.shareClipboard, isTrue);
    expect(h.gateway, isNull);
  });

  test('.rdp: the file name is the label; port can be separate', () {
    final h = parseRdpFile(
      'full address:s:desk.lan\nserver port:i:3390\n'
      'gatewayhostname:s:gw.example.com\ngatewayusagemethod:i:1\n',
      fileName: '/tmp/My Desk.rdp',
    )!;
    expect(h.label, 'My Desk');
    expect(h.port, 3390);
    expect(h.gateway, 'gw.example.com');
  });

  test('a Remmina RDP profile', () {
    final r = readImport(Uint8List.fromList(utf8.encode(_remmina)))!;
    expect(r.source, ImportSource.remmina);
    final h = r.hosts.single;
    expect(h.label, 'Office Desktop');
    expect(h.port, 33892);
    expect(h.username, 'sam');
    expect(h.password, isNull, reason: 'Remmina encrypts it');
    expect(h.resolution, const Resolution(2560, 1440));
    expect(h.playAudio, isFalse);
    expect(h.shareClipboard, isFalse);
    expect(h.group, 'Home');
  });

  test('a Remmina SSH profile gets the SSH port', () {
    final h = parseRemmina(_remminaSsh)!;
    expect(h.protocol, Protocol.ssh);
    expect(h.port, 22);
    expect(h.username, 'admin');
  });

  test('an aRDP export: passwords only when kept, VNC by port', () {
    final r = readImport(Uint8List.fromList(utf8.encode(_ardp)))!;
    expect(r.source, ImportSource.ardp);
    expect(r.hosts, hasLength(2), reason: 'the row with no address is skipped');
    final msi = r.hosts.first;
    expect(msi.label, 'Office');
    expect(msi.protocol, Protocol.rdp);
    expect(msi.password, 'hunter2');
    final mac = r.hosts.last;
    expect(mac.protocol, Protocol.vnc);
    expect(mac.password, isNull);
  });

  test('anything else is not an import', () {
    expect(readImport(Uint8List.fromList(utf8.encode('hello'))), isNull);
    expect(
      readImport(
        Uint8List.fromList(utf8.encode('[remmina]\nprotocol=SPICE\nserver=x')),
      ),
      isNull,
    );
    expect(readImport(Uint8List.fromList(<int>[0xFF, 0xFE, 0x41])), isNull);
  });

  test('duplicates are the same protocol, address, port and username', () {
    final h = parseRemmina(_remminaSsh)!;
    // As the web console tells them: address and username in any case.
    const same = Host(
      id: 'a',
      label: 'x',
      address: '198.51.100.1 ',
      protocol: Protocol.ssh,
      port: 22,
      username: 'Admin',
    );
    const otherProtocol = Host(
      id: 'b',
      label: 'x',
      address: '198.51.100.1',
      protocol: Protocol.rdp,
      port: 3389,
      username: 'admin',
    );
    const otherAccount = Host(
      id: 'c',
      label: 'x',
      address: '198.51.100.1',
      protocol: Protocol.ssh,
      port: 22,
      username: 'root',
    );
    const noAccount = Host(
      id: 'd',
      label: 'x',
      address: '198.51.100.1',
      protocol: Protocol.ssh,
      port: 22,
    );
    expect(h.sameAs(same), isTrue);
    expect(h.sameAs(otherProtocol), isFalse);
    expect(h.sameAs(otherAccount), isFalse);
    expect(h.sameAs(noAccount), isFalse);
  });
}
