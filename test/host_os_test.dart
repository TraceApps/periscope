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
    expect(
      osFromRdpPlatform('windows', windowsBuild: 22631)!.name,
      'Windows 11',
    );
    expect(
      osFromRdpPlatform('windows', windowsBuild: 19045)!.name,
      'Windows 10',
    );
    expect(
      osFromRdpPlatform('windows', windowsBuild: 22631)!.version,
      'build 22631',
    );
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

  group('routers and NAS boxes', () {
    String probe({
      String release = '',
      String uname = '',
      String device = '',
    }) =>
        '@@OSRELEASE\n$release\n@@UNAME\n$uname\n@@SWVERS\n@@DEVICE\n$device\n@@END';

    test('ASUS (Asuswrt): model and firmware from nvram', () {
      final os = parseOsProbe(
        probe(
          uname: 'Linux 2.6.36.4brcmarm armv7l',
          device:
              'nvram.productid=RT-AC68U\nnvram.firmver=3.0.0.4\n'
              'nvram.buildno=386\nnvram.extendno=51529\nnvram.DD_BOARD=',
        ),
      )!;
      expect(os.id, 'asus');
      expect(os.name, 'ASUS RT-AC68U');
      expect(os.version, '3.0.0.4.386_51529');
      expect(os.arch, 'armv7l');
    });

    test('DD-WRT is told apart from ASUS', () {
      final os = parseOsProbe(
        probe(
          uname: 'Linux 4.4.302 armv7l',
          device:
              'nvram.productid=\nnvram.firmver=\nnvram.DD_BOARD=Netgear R7000',
        ),
      )!;
      expect(os.id, 'ddwrt');
      expect(os.name, 'DD-WRT (Netgear R7000)');
    });

    test('OpenWrt shows the hardware maker', () {
      final os = parseOsProbe(
        probe(
          release: 'ID="openwrt"\nPRETTY_NAME="OpenWrt 23.05.4"\nVERSION_ID="23.05.4"',
          uname: 'Linux 5.15.162 mips',
          device: 'model=TP-Link Archer C7 v5',
        ),
      )!;
      expect(os.id, 'tplink');
      expect(os.name, 'TP-Link Archer C7 v5 (OpenWrt 23.05.4)');
      final gl = parseOsProbe(
        probe(
          release: 'ID="openwrt"\nPRETTY_NAME="OpenWrt 21.02"',
          device: 'model=GL.iNet GL-MT3000',
        ),
      )!;
      expect(gl.id, 'gldotinet');
      final plain = parseOsProbe(
        probe(
          release: 'ID="openwrt"\nPRETTY_NAME="OpenWrt 23.05"',
          device: 'model=Some Unknown Board',
        ),
      )!;
      expect(plain.id, 'openwrt');
    });

    test('pfSense, OPNsense, Ubiquiti, Synology, QNAP and Firewalla', () {
      expect(
        parseOsProbe(
          probe(
            uname: 'FreeBSD 14.0-CURRENT amd64',
            device: 'platform=pfSense\netcversion=2.7.2-RELEASE',
          ),
        )!.name,
        'pfSense 2.7.2-RELEASE',
      );
      final opn = parseOsProbe(
        probe(
          uname: 'FreeBSD 14.1-RELEASE-p5 amd64',
          device: 'opnsense=OPNsense 24.7.9',
        ),
      )!;
      expect(opn.id, 'opnsense');
      expect(opn.version, '24.7.9');
      expect(
        parseOsProbe(probe(device: 'ubnt.model=UDM-Pro'))!.name,
        'Ubiquiti UDM-Pro',
      );
      expect(
        parseOsProbe(probe(device: 'edgeos=1'))!.name,
        'Ubiquiti EdgeRouter',
      );
      final syno = parseOsProbe(
        probe(
          release: 'ID=debian',
          device:
              'syno.os_name=DSM\nsyno.productversion=7.2.2\nsyno.model=DS920+',
        ),
      )!;
      expect(syno.id, 'synology');
      expect(syno.name, 'Synology DS920+ (DSM 7.2.2)');
      expect(parseOsProbe(probe(device: 'qnap.model=TS-453D'))!.id, 'qnap');
      expect(
        parseOsProbe(probe(release: 'ID=ubuntu', device: 'firewalla=1'))!.id,
        'firewalla',
      );
    });

    // The real probe, run by the shell against a stand-in for Asuswrt's
    // nvram: the whole chain from command to name.
    test('the probe itself names an ASUS router', () async {
      final dir = Directory.systemTemp.createTempSync('periscope-asus-');
      addTearDown(() => dir.deleteSync(recursive: true));
      File('${dir.path}/nvram').writeAsStringSync(
        '#!/bin/sh\n'
        'case "\$2" in productid) echo RT-AC68U;; firmver) echo 3.0.0.4;; '
        'buildno) echo 386;; extendno) echo 51529-gbad6a4b;; esac\n',
      );
      await Process.run('chmod', <String>['+x', '${dir.path}/nvram']);
      final out = await Process.run(
        '/bin/sh',
        <String>['-c', osProbeCommand],
        environment: <String, String>{'PATH': '${dir.path}:/usr/bin:/bin'},
        includeParentEnvironment: false,
      );
      final os = parseOsProbe('${out.stdout}')!;
      expect(os.id, 'asus');
      expect(os.name, 'ASUS RT-AC68U');
      expect(os.version, '3.0.0.4.386_51529-gbad6a4b');
    }, skip: !Platform.isLinux);

    test('an ordinary machine is left to os-release', () {
      final os = parseOsProbe(
        probe(
          release: 'ID=arch\nPRETTY_NAME="Arch Linux"',
          uname: 'Linux 7.2.6-arch2-1 x86_64',
        ),
      )!;
      expect(os.id, 'arch');
    });

    test('banners name MikroTik, Cisco and Huawei', () {
      expect(osFromSshBanner('SSH-2.0-ROSSSH')!.id, 'mikrotik');
      expect(osFromSshBanner('SSH-2.0-Cisco-1.25')!.id, 'cisco');
      expect(osFromSshBanner('SSH-2.0-HUAWEI-1.5')!.id, 'huawei');
    });
  });
}
