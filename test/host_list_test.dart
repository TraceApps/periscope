import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:periscope/core/settings/settings_store.dart';
import 'package:periscope/features/hosts/model/host.dart';
import 'package:periscope/features/hosts/model/host_os.dart';
import 'package:periscope/features/import/host_export.dart';
import 'package:periscope/features/import/importers.dart';
import 'package:periscope/features/session/keyboard_layouts.dart';
import 'package:periscope/features/tunnels/port_forward.dart';

/// What the web console's Export Hosts writes (host-import.js, exportHosts):
/// the app's field names, and the options as the server keeps them.
const _webExport = '''
{
  "format": "periscope-hosts",
  "version": 1,
  "created": "2026-10-02T18:04:11.532Z",
  "hosts": [
    {
      "id": "3f2b8c1e-5a7d-4e7a-9a43-0c1d2e3f4a5b",
      "label": "Router",
      "address": "198.51.100.1",
      "protocol": "ssh",
      "port": 22,
      "username": "admin",
      "group": "Home",
      "tags": [],
      "favorite": false,
      "notes": null,
      "macAddress": null,
      "authMode": "auto",
      "quality": null,
      "resolution": null,
      "gateway": null,
      "gatewayUsername": null,
      "playAudio": null,
      "shareFolder": null,
      "microphone": null,
      "viewOnly": false,
      "wallpaper": null,
      "animations": null,
      "visualStyles": null,
      "fontSmoothing": null,
      "os": {"id": "openwrt", "name": "OpenWrt 24.10.2"},
      "options": {"os": {"id": "openwrt", "name": "OpenWrt 24.10.2"}}
    },
    {
      "id": "17",
      "label": "Office PC",
      "address": "office.lan",
      "protocol": "rdp",
      "port": 13391,
      "username": "WORKGROUP\\\\sam",
      "group": "Home",
      "tags": ["gaming", "windows"],
      "favorite": true,
      "notes": "BIOS is F2.\\nWakes from the router.",
      "macAddress": "00:00:5e:00:53:04",
      "authMode": "nla",
      "quality": "best",
      "resolution": "2560x1440",
      "gateway": "gw.example.com",
      "gatewayUsername": "sam@example.com",
      "playAudio": true,
      "shareFolder": false,
      "microphone": true,
      "viewOnly": false,
      "wallpaper": false,
      "animations": null,
      "visualStyles": true,
      "fontSmoothing": true,
      "os": {"id": "windows", "name": "Windows 11"},
      "options": {
        "quality": "best",
        "layout": 1033,
        "size": "2560x1440",
        "wallpaper": false,
        "visual_styles": true,
        "font_smoothing": true,
        "gateway": "gw.example.com",
        "gateway_user": "sam@example.com",
        "sound": true,
        "drive": false,
        "microphone": true,
        "mac": "00:00:5e:00:53:04",
        "wake_via": "3f2b8c1e-5a7d-4e7a-9a43-0c1d2e3f4a5b",
        "favorite": true,
        "notes": "BIOS is F2.\\nWakes from the router.",
        "tags": ["gaming", "windows"],
        "os": {"id": "windows", "name": "Windows 11"}
      }
    },
    {
      "id": "18",
      "label": "Living Room Mac",
      "address": "mac.lan",
      "protocol": "vnc",
      "port": 5900,
      "username": null,
      "group": null,
      "tags": [],
      "favorite": false,
      "notes": null,
      "macAddress": null,
      "authMode": "auto",
      "quality": "bandwidth",
      "resolution": null,
      "gateway": null,
      "gatewayUsername": null,
      "playAudio": null,
      "shareFolder": null,
      "microphone": null,
      "viewOnly": true,
      "wallpaper": null,
      "animations": null,
      "visualStyles": null,
      "fontSmoothing": null,
      "os": null,
      "options": {"quality": "bandwidth", "view_only": true, "unknown": 5}
    },
    {
      "id": "19",
      "label": "No Address",
      "address": " ",
      "protocol": "ssh",
      "port": 22,
      "options": {}
    }
  ]
}
''';

/// What the import makes of [h]: the host HostStore.add saves, then its
/// group and the list's choices, as showImportPreview does.
Host _imported(ImportedHost h) {
  final fresh = Host(
    id: 'new-${h.exportId}',
    label: h.label,
    address: h.address,
    protocol: h.protocol,
    port: h.port,
    username: h.username,
    authMode: h.authMode,
    tags: h.tags,
  );
  final full = withListOptions(fresh, h);
  return h.group == null ? full : full.copyWith(group: h.group);
}

void main() {
  test("the web console's export is read whole, no host it can't keep", () {
    final r = readImport(Uint8List.fromList(utf8.encode(_webExport)))!;
    expect(r.source, ImportSource.periscope);
    expect(r.hosts.map((h) => h.label), <String>[
      'Router',
      'Office PC',
      'Living Room Mac',
    ]);

    final router = r.hosts[0];
    expect(router.protocol, Protocol.ssh);
    expect(router.username, 'admin');
    expect(router.group, 'Home');
    expect(router.exportId, '3f2b8c1e-5a7d-4e7a-9a43-0c1d2e3f4a5b');
    expect(router.password, isNull);

    final office = r.hosts[1];
    expect(office.protocol, Protocol.rdp);
    expect(office.port, 13391);
    expect(office.username, r'WORKGROUP\sam');
    expect(office.authMode, AuthMode.nla);
    expect(office.options['wake_via'], router.exportId);

    // Only the options the app has settings for.
    expect(r.hosts[2].options, <String, Object?>{
      'quality': 'bandwidth',
      'view_only': true,
    });

    final host = _imported(office);
    expect(host.authMode, AuthMode.nla);
    expect(host.group, 'Home');
    expect(host.quality, QualityPreset.best);
    expect(host.keyboardLayout, RemoteLayout.us);
    expect(host.resolution, const Resolution(2560, 1440));
    expect(host.wallpaper, isFalse);
    expect(host.animations, isNull);
    expect(host.visualStyles, isTrue);
    expect(host.fontSmoothing, isTrue);
    expect(host.gateway, 'gw.example.com');
    expect(host.gatewayUsername, 'sam@example.com');
    expect(host.playAudio, isTrue);
    expect(host.shareFolder, isFalse);
    expect(host.microphone, isTrue);
    expect(host.macAddress, '00:00:5e:00:53:04');
    expect(host.favorite, isTrue);
    expect(host.notes, 'BIOS is F2.\nWakes from the router.');
    expect(host.tags, <String>['gaming', 'windows']);
    expect(host.os?.id, 'windows');
    expect(host.os?.name, 'Windows 11');
    // Settled by the import once every host exists (the list's id is not
    // one here).
    expect(host.wakeViaId, isNull);

    final mac = _imported(r.hosts[2]);
    expect(mac.viewOnly, isTrue);
    expect(mac.quality, QualityPreset.bandwidth);
    expect(mac.username, isNull);
    expect(mac.group, isNull);
  });

  test('other JSON is not a host list', () {
    expect(parsePeriscopeJson('{"format": "something", "hosts": []}'), isNull);
    expect(parsePeriscopeJson('{"hosts": []}'), isNull);
    expect(parsePeriscopeJson('{not json'), isNull);
    expect(readImport(Uint8List.fromList(utf8.encode('{"a": 1}'))), isNull);
  });

  test('an app backup\'s hosts (no options) come in by their fields', () {
    final hosts = parsePeriscopeJson(
      jsonEncode(<String, Object?>{
        'format': 'periscope-backup',
        'hosts': <Object?>[
          const Host(
            id: 'x1',
            label: 'Desk',
            address: 'desk.lan',
            protocol: Protocol.rdp,
            port: 3389,
            authMode: AuthMode.tlsOnly,
            quality: QualityPreset.balanced,
            favorite: true,
            tags: <String>['work'],
            sshKeyId: 'secret-key',
          ).toJson(),
        ],
      }),
    )!;
    final h = hosts.single;
    expect(h.authMode, AuthMode.tlsOnly);
    expect(h.options, <String, Object?>{
      'quality': 'balanced',
      'favorite': true,
      'tags': <String>['work'],
    });
  });

  test('export, then import: the same hosts and choices', () {
    final checked = DateTime.utc(2026, 9, 30);
    final hosts = <Host>[
      const Host(
        id: 'router-id',
        label: 'Router',
        address: '198.51.100.1',
        protocol: Protocol.ssh,
        port: 2222,
        username: 'admin',
        group: 'Home',
        tags: <String>['network'],
        notes: 'The one in the closet.',
        // Device-only: never in the file.
        sshKeyId: 'key-1',
        forwardAgent: true,
        forwards: <PortForward>[
          PortForward(
            kind: ForwardKind.local,
            listenPort: 8080,
            targetHost: 'localhost',
            targetPort: 80,
          ),
        ],
      ),
      Host(
        id: 'office-id',
        label: 'Office PC',
        address: 'office.lan',
        protocol: Protocol.rdp,
        port: 13391,
        username: r'WORKGROUP\sam',
        group: 'Home',
        authMode: AuthMode.nla,
        macAddress: '00:00:5e:00:53:04',
        wakeViaId: 'router-id',
        jumpHostId: 'router-id',
        quality: QualityPreset.best,
        keyboardLayout: RemoteLayout.german,
        resolution: const Resolution(1920, 1080),
        playAudio: false,
        shareFolder: true,
        microphone: false,
        gateway: 'gw.example.com:443',
        gatewayUsername: 'gw-user',
        favorite: true,
        notes: 'Line one.\nLine two.',
        tags: const <String>['gaming'],
        wallpaper: true,
        animations: false,
        visualStyles: false,
        fontSmoothing: true,
        os: HostOs(
          id: 'windows',
          name: 'Windows 11',
          source: OsSource.ssh,
          checked: checked,
        ),
      ),
      const Host(
        id: 'mac-id',
        label: 'Mac',
        address: 'mac.lan',
        protocol: Protocol.vnc,
        port: 5901,
        viewOnly: true,
        quality: QualityPreset.bandwidth,
      ),
      const Host(
        id: 'nas-id',
        label: 'NAS Files',
        address: 'nas.lan',
        protocol: Protocol.sftp,
        port: 22,
        username: 'files',
      ),
    ];
    final now = DateTime.utc(2026, 10, 3, 12, 30, 15, 250, 999);
    final text = exportHostsJson(hosts, now: now);
    expect(text, endsWith('}\n'));
    expect(
      hostListFileName(DateTime(2026, 10, 3)),
      'periscope-hosts-2026-10-03.json',
    );

    final json = jsonDecode(text) as Map<String, Object?>;
    expect(json['format'], 'periscope-hosts');
    expect(json['version'], 1);
    // As JavaScript's toISOString writes it.
    expect(json['created'], '2026-10-03T12:30:15.250Z');
    final entries = (json['hosts']! as List).cast<Map<String, Object?>>();
    for (final e in entries) {
      for (final secret in <String>[
        'sshKeyId',
        'jumpHostId',
        'forwards',
        'forwardAgent',
        'password',
      ]) {
        expect(e.containsKey(secret), isFalse, reason: secret);
      }
    }
    // The fields the web console's export writes, in its names.
    final msiJson = entries[1];
    expect(msiJson['authMode'], 'nla');
    expect(msiJson['resolution'], '1920x1080');
    expect(msiJson['gatewayUsername'], 'gw-user');
    expect(msiJson['playAudio'], isFalse);
    expect(msiJson['os'], <String, Object?>{
      'id': 'windows',
      'name': 'Windows 11',
    });
    expect((msiJson['options']! as Map)['wake_via'], 'router-id');
    expect((msiJson['options']! as Map)['layout'], RemoteLayout.german.lcid);
    expect(entries[0]['quality'], isNull);
    expect(entries[0]['username'], 'admin');
    expect(entries[2]['username'], isNull);

    final back = parsePeriscopeJson(text)!;
    expect(back, hasLength(hosts.length));
    for (var i = 0; i < hosts.length; i++) {
      final want = hosts[i];
      final got = _imported(back[i]);
      expect(back[i].exportId, want.id);
      expect(got.label, want.label);
      expect(got.address, want.address);
      expect(got.protocol, want.protocol);
      expect(got.port, want.port);
      expect(got.username, want.username);
      expect(got.group, want.group);
      expect(got.authMode, want.authMode);
      expect(got.macAddress, want.macAddress);
      expect(got.quality, want.quality);
      expect(got.keyboardLayout, want.keyboardLayout);
      expect(got.resolution, want.resolution);
      expect(got.playAudio, want.playAudio);
      expect(got.shareFolder, want.shareFolder);
      expect(got.microphone, want.microphone);
      expect(got.gateway, want.gateway);
      expect(got.gatewayUsername, want.gatewayUsername);
      expect(got.favorite, want.favorite);
      expect(got.notes, want.notes);
      expect(got.tags, want.tags);
      expect(got.viewOnly, want.viewOnly);
      expect(got.wallpaper, want.wallpaper);
      expect(got.animations, want.animations);
      expect(got.visualStyles, want.visualStyles);
      expect(got.fontSmoothing, want.fontSmoothing);
      expect(got.os?.id, want.os?.id);
      expect(got.os?.name, want.os?.name);
      // Device-only, so not carried.
      expect(got.sshKeyId, isNull);
      expect(got.jumpHostId, isNull);
      expect(got.forwards, isEmpty);
      expect(got.forwardAgent, isFalse);
    }
    // Wake Through names the router by the list's id, settled on import.
    expect(back[1].options['wake_via'], back[0].exportId);

    // Imported again, every one is already there.
    final again = <Host>[for (final h in back) _imported(h)];
    for (final h in back) {
      expect(again.any(h.sameAs), isTrue);
    }
  });

  test('the same machine and account in any case is one host', () {
    final text = exportHostsJson(const <Host>[
      Host(
        id: 'a',
        label: 'A',
        address: 'A.lan',
        protocol: Protocol.ssh,
        port: 22,
        username: 'Me',
      ),
      Host(
        id: 'b',
        label: 'B',
        address: 'a.lan',
        protocol: Protocol.ssh,
        port: 22,
        username: 'me',
      ),
    ]);
    final hosts = parsePeriscopeJson(text)!;
    // The same machine and account: the second is a duplicate of the first.
    expect(hosts[0].key, hosts[1].key);
  });
}
