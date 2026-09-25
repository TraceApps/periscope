import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:periscope/features/hosts/model/host.dart';
import 'package:periscope/features/hosts/model/host_os.dart';

void main() {
  test('Arch, as this project was developed on', () {
    final os = parseOsProbe(
      File('test/fixtures/os_probe_arch.txt').readAsStringSync(),
    )!;
    expect(os.id, 'arch');
    expect(os.name, 'Arch Linux');
    expect(os.version, 'rolling');
    expect(os.kernel, startsWith('Linux '));
    expect(os.arch, 'x86_64');
    expect(os.source, OsSource.ssh);
  });

  test('Ubuntu', () {
    const out = '''@@OSRELEASE
PRETTY_NAME="Ubuntu 24.04.1 LTS"
NAME="Ubuntu"
VERSION_ID="24.04"
ID=ubuntu
@@UNAME
Linux 6.8.0-45-generic aarch64
@@SWVERS
@@END''';
    final os = parseOsProbe(out)!;
    expect(os.id, 'ubuntu');
    expect(os.name, 'Ubuntu 24.04.1 LTS');
    expect(os.version, '24.04');
    expect(os.arch, 'aarch64');
  });

  test('macOS', () {
    const out = '''@@OSRELEASE
@@UNAME
Darwin 24.1.0 arm64
@@SWVERS
ProductName:		macOS
ProductVersion:		15.1
BuildVersion:		24B83
@@END''';
    final os = parseOsProbe(out)!;
    expect(os.id, 'macos');
    expect(os.name, 'macOS 15.1');
    expect(os.kernel, 'Darwin 24.1.0');
    expect(os.arch, 'arm64');
  });

  test('a Windows shell leaves the markers out', () {
    expect(parseOsProbe("'echo' is not recognized"), isNull);
    final os = parseWindowsVer(
      '\r\nMicrosoft Windows [Version 10.0.22631.4317]\r\n',
    )!;
    expect(os.name, 'Windows 11');
    expect(os.version, 'build 22631');
    expect(os.kernel, '10.0.22631.4317');
    expect(
      parseWindowsVer('Microsoft Windows [Version 10.0.19045.5011]')!.name,
      'Windows 10',
    );
  });

  test('hints from what servers say before signing in', () {
    expect(
      osFromSshBanner('SSH-2.0-OpenSSH_9.6p1 Ubuntu-3ubuntu13.5')!.id,
      'ubuntu',
    );
    expect(
      osFromSshBanner('SSH-2.0-OpenSSH_9.2p1 Debian-2+deb12u3')!.id,
      'debian',
    );
    expect(osFromSshBanner('SSH-2.0-OpenSSH_for_Windows_9.5')!.id, 'windows');
    expect(osFromSshBanner('SSH-2.0-OpenSSH_10.0'), isNull);
    expect(osFromRfbVersion('RFB 003.889\n')!.id, 'macos');
    expect(osFromRfbVersion('RFB 003.008\n'), isNull);
  });

  test('RDP platforms, and vague hints keep a detailed one', () {
    expect(osFromRdpPlatform('unix')!.id, 'linux');
    expect(osFromRdpPlatform('windows')!.name, 'Windows');
    expect(osFromRdpPlatform('windows', windowsBuild: 22631)!.name, 'Windows 11');
    expect(osFromRdpPlatform('windows', windowsBuild: 19045)!.name, 'Windows 10');
    expect(osFromRdpPlatform('windows', windowsBuild: 22631)!.version, 'build 22631');
    expect(osFromRdpPlatform('other'), isNull);
    final detailed = HostOs(
      id: 'windows',
      name: 'Windows 11',
      version: 'build 22631',
      source: OsSource.hint,
      checked: DateTime(2026),
    );
    expect(detailed.supersededBy(osFromRdpPlatform('windows')!), isFalse);
    expect(osFromRdpPlatform('windows')!.supersededBy(detailed), isTrue);
  });

  test('a hint never replaces what SSH found', () {
    final ssh = parseOsProbe(
      File('test/fixtures/os_probe_arch.txt').readAsStringSync(),
    )!;
    final hint = osFromSshBanner('SSH-2.0-OpenSSH_9.6p1 Ubuntu')!;
    expect(ssh.supersededBy(hint), isFalse);
    expect(hint.supersededBy(ssh), isTrue);
  });

  test('notes and SFTP survive the host JSON round trip', () {
    const host = Host(
      id: 'o',
      label: 'Oracle VM',
      address: '150.136.150.39',
      protocol: Protocol.sftp,
      port: 22,
      notes: 'Web server backups',
    );
    final back = Host.fromJson(host.toJson());
    expect(back.protocol, Protocol.sftp);
    expect(back.protocol.overSsh, isTrue);
    expect(Protocol.ssh.overSsh, isTrue);
    expect(Protocol.rdp.overSsh, isFalse);
    expect(back.notes, 'Web server backups');
    expect(back.copyWith(clearNotes: true).notes, isNull);
  });

  test('survives the host JSON round trip', () {
    final os = parseOsProbe(
      File('test/fixtures/os_probe_arch.txt').readAsStringSync(),
    )!;
    final host = Host(
      id: 'h',
      label: 'Office',
      address: '198.51.100.159',
      protocol: Protocol.rdp,
      port: 3389,
      os: os,
    );
    final back = Host.fromJson(host.toJson());
    expect(back.os, os);
    expect(
      Host.fromJson(<String, Object?>{...host.toJson(), 'os': null}).os,
      isNull,
    );
  });
}
