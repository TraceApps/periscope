import 'package:flutter/foundation.dart';

import '../../../core/settings/settings_store.dart';
import '../../tunnels/port_forward.dart';
import '../../session/keyboard_layouts.dart';
import 'host_os.dart';

/// Protocols Periscope can open a session with.
///
/// Ordered by how much of the app they exercise, which is also the build
/// order: SSH needs no Rust core, VNC proves the texture pipeline, RDP is the
/// hardest.
enum Protocol {
  ssh(label: 'SSH', defaultPort: 22),

  /// Files only: SSH underneath, but the host opens its files rather than a
  /// terminal. For accounts that allow SFTP and no shell (web hosting, NAS,
  /// seedboxes), and for anyone who thinks of a machine as a file server.
  sftp(label: 'SFTP', defaultPort: 22),
  vnc(label: 'VNC', defaultPort: 5900),
  rdp(label: 'RDP', defaultPort: 3389),

  /// Periscope's own agent on the machine: its screen as H.264 over
  /// WebRTC. A preview: reached directly on the same network for now.
  agent(label: 'Agent', defaultPort: 8740);

  const Protocol({required this.label, required this.defaultPort});

  final String label;
  final int defaultPort;

  /// Reached with an SSH connection (SSH and SFTP hosts): keys, host key
  /// checks and the file browser apply. Running commands does not; that
  /// takes [ssh], since an SFTP account may have no shell.
  bool get overSsh => this == ssh || this == sftp;

  static Protocol fromName(String name) => Protocol.values.firstWhere(
    (p) => p.name == name,
    orElse: () => Protocol.ssh,
  );
}

/// How a backend should authenticate.
///
/// Deliberately per host rather than a global default. KDE's krdp rejects
/// NLA-only clients because it compares a cleartext password that NLA never
/// supplies, while most Windows hosts expect NLA. One setting cannot serve
/// both, and guessing wrong looks like an unexplained instant disconnect.
enum AuthMode {
  auto,
  tlsOnly,
  nla;

  static AuthMode fromName(String name) => AuthMode.values.firstWhere(
    (m) => m.name == name,
    orElse: () => AuthMode.auto,
  );
}

/// Last known reachability, used to decide what the host tile offers.
enum Reachability {
  /// Port answered.
  reachable,

  /// Host did not answer but we hold a MAC, so it can probably be woken.
  sleeping,

  /// No answer and nothing to wake.
  unreachable,

  /// Not probed yet this session.
  unknown,

  /// Checked, but the minute's recheck can't tell without a knock it
  /// shouldn't have (a desktop that announces every knock, where ping
  /// can't run or isn't answered): Recheck All asks properly.
  untold,
}

@immutable
class Host {
  const Host({
    required this.id,
    required this.label,
    required this.address,
    required this.protocol,
    required this.port,
    this.username,
    this.macAddress,
    this.authMode = AuthMode.auto,
    this.tags = const <String>[],
    this.group,
    this.lastConnected,
    this.sshKeyId,
    this.resolution,
    this.jumpHostId,
    this.wakeViaId,
    this.forwards = const <PortForward>[],
    this.quality,
    this.playAudio,
    this.shareClipboard,
    this.keyboardLayout,
    this.shareFolder,
    this.microphone,
    this.gateway,
    this.gatewayUsername,
    this.favorite = false,
    this.os,
    this.notes,
    this.forwardAgent = false,
    this.viewOnly = false,
    this.webPrivate = false,
    this.wallpaper,
    this.animations,
    this.visualStyles,
    this.fontSmoothing,
    this.allMonitors = false,
    this.modified,
  });

  final String id;
  final String label;

  /// When the host was last edited (not connected to): what tells which of two
  /// copies, here and on the server, is the newer edit. Null for a host from
  /// before it was kept.
  final DateTime? modified;

  /// Hostname or IP. Kept as typed; resolution happens at connect time.
  final String address;

  final Protocol protocol;
  final int port;
  final String? username;

  /// Needed for Wake-on-LAN. Stored normalized as lowercase colon-separated.
  final String? macAddress;

  final AuthMode authMode;
  final List<String> tags;

  /// The section the host list shows it under ("Home", "Work"); null for
  /// none. One group per host, where tags are many.
  final String? group;
  final DateTime? lastConnected;

  /// The SSH key to offer before falling back to a password.
  final String? sshKeyId;

  /// A fixed desktop size, or null to match this device's window and follow
  /// it as it changes. [Resolution.server] (VNC) leaves the size alone.
  final Resolution? resolution;

  /// An SSH host to tunnel this VNC or RDP connection through, for servers
  /// that only listen on localhost or sit behind a bastion.
  final String? jumpHostId;

  /// An SSH host on the same network as this one that sends its magic
  /// packet (a router, say), for waking it from somewhere a broadcast
  /// cannot reach. Null sends it from this device.
  final String? wakeViaId;

  /// Port forwards saved on an SSH host.
  final List<PortForward> forwards;

  // Per-host overrides of the app-wide settings. Null follows the app.
  final QualityPreset? quality;
  final bool? playAudio;
  final bool? shareClipboard;

  /// The remote's keyboard layout, for RDP typing; null follows the app's.
  final RemoteLayout? keyboardLayout;

  /// Shows the transfer folder to the remote as a drive (RDP); null follows
  /// the app.
  final bool? shareFolder;

  /// Sends this device's microphone (RDP); null follows the app.
  final bool? microphone;

  /// A Remote Desktop Gateway to reach this host through, as `host` or
  /// `host:port`; null connects directly. Its password is in the keychain.
  final String? gateway;

  /// The gateway account, when it differs from the host's.
  final String? gatewayUsername;

  /// Starred: kept at the top of the list whatever the sort.
  final bool favorite;

  /// Kept off the server's web console even when this device's hosts are
  /// shown there (a host only this device can reach, or one not to list).
  final bool webPrivate;

  /// What the machine runs, once found out (see os_detection.dart).
  final HostOs? os;

  /// The user's own description ("Living room PC, BIOS is F2"). Stored with
  /// the host list, not the keychain, so never a place for passwords.
  final String? notes;

  /// Lends this SSH host Periscope's keys for signing in onward (git, other
  /// servers), as `ssh -A` does. Off unless turned on, since anyone with
  /// root there can use the keys while connected.
  final bool forwardAgent;

  /// A desktop session that only watches: no mouse, keyboard or clipboard
  /// goes to the remote. Switchable in the session too.
  final bool viewOnly;

  // RDP desktop effects, each over what the Quality preset chooses; null
  // follows it. See desktop_effects.dart.
  final bool? wallpaper;
  final bool? animations;
  final bool? visualStyles;
  final bool? fontSmoothing;

  /// An RDP session spread across every monitor on this computer, one
  /// remote screen per monitor (Windows and KDE Plasma).
  final bool allMonitors;

  bool get canWake => macAddress != null && macAddress!.isNotEmpty;

  /// A computer the signed-in Periscope Server lists (see PeriscopeServer),
  /// reached through it: not saved here, so nothing about it is edited.
  bool get fromServer => id.startsWith('server:');

  /// The id prefix of a host someone else shared with this person in the
  /// server's web console (see SharedHosts).
  static const String sharedPrefix = 'shared:';

  /// A host someone else shared with this person: opened as it is, never
  /// edited, moved or deleted here.
  bool get sharedWithMe => id.startsWith(sharedPrefix);

  /// What a user would type to reach this host, e.g. `198.51.100.159:33892`.
  /// The port is shown whenever it is not the protocol default, because a
  /// non-default port is exactly the detail people forget.
  String get endpoint =>
      port == protocol.defaultPort ? address : '$address:$port';

  Host copyWith({
    String? label,
    String? address,
    Protocol? protocol,
    int? port,
    String? username,
    String? macAddress,
    AuthMode? authMode,
    List<String>? tags,
    String? group,
    bool clearGroup = false,
    DateTime? lastConnected,
    String? sshKeyId,
    Resolution? resolution,
    bool clearResolution = false,
    String? jumpHostId,
    bool clearJumpHost = false,
    String? wakeViaId,
    bool clearWakeVia = false,
    List<PortForward>? forwards,
    QualityPreset? quality,
    bool clearQuality = false,
    bool? playAudio,
    bool clearPlayAudio = false,
    bool? shareClipboard,
    bool clearShareClipboard = false,
    RemoteLayout? keyboardLayout,
    bool clearKeyboardLayout = false,
    bool? shareFolder,
    bool clearShareFolder = false,
    bool? microphone,
    bool clearMicrophone = false,
    String? gateway,
    bool clearGateway = false,
    String? gatewayUsername,
    bool clearGatewayUsername = false,
    bool? favorite,
    bool? webPrivate,
    HostOs? os,
    String? notes,
    bool clearNotes = false,
    bool? forwardAgent,
    bool? viewOnly,
    bool? wallpaper,
    bool clearWallpaper = false,
    bool? animations,
    bool clearAnimations = false,
    bool? visualStyles,
    bool clearVisualStyles = false,
    bool? fontSmoothing,
    bool clearFontSmoothing = false,
    bool? allMonitors,
    DateTime? modified,
    bool clearMac = false,
    bool clearUsername = false,
    bool clearSshKey = false,
  }) {
    return Host(
      id: id,
      label: label ?? this.label,
      address: address ?? this.address,
      protocol: protocol ?? this.protocol,
      port: port ?? this.port,
      username: clearUsername ? null : (username ?? this.username),
      macAddress: clearMac ? null : (macAddress ?? this.macAddress),
      authMode: authMode ?? this.authMode,
      tags: tags ?? this.tags,
      group: clearGroup ? null : (group ?? this.group),
      lastConnected: lastConnected ?? this.lastConnected,
      sshKeyId: clearSshKey ? null : (sshKeyId ?? this.sshKeyId),
      resolution: clearResolution ? null : (resolution ?? this.resolution),
      jumpHostId: clearJumpHost ? null : (jumpHostId ?? this.jumpHostId),
      wakeViaId: clearWakeVia ? null : (wakeViaId ?? this.wakeViaId),
      forwards: forwards ?? this.forwards,
      quality: clearQuality ? null : (quality ?? this.quality),
      playAudio: clearPlayAudio ? null : (playAudio ?? this.playAudio),
      shareClipboard: clearShareClipboard
          ? null
          : (shareClipboard ?? this.shareClipboard),
      keyboardLayout: clearKeyboardLayout
          ? null
          : (keyboardLayout ?? this.keyboardLayout),
      shareFolder: clearShareFolder ? null : (shareFolder ?? this.shareFolder),
      microphone: clearMicrophone ? null : (microphone ?? this.microphone),
      gateway: clearGateway ? null : (gateway ?? this.gateway),
      gatewayUsername: clearGatewayUsername
          ? null
          : (gatewayUsername ?? this.gatewayUsername),
      favorite: favorite ?? this.favorite,
      webPrivate: webPrivate ?? this.webPrivate,
      os: os ?? this.os,
      notes: clearNotes ? null : (notes ?? this.notes),
      forwardAgent: forwardAgent ?? this.forwardAgent,
      viewOnly: viewOnly ?? this.viewOnly,
      wallpaper: clearWallpaper ? null : (wallpaper ?? this.wallpaper),
      animations: clearAnimations ? null : (animations ?? this.animations),
      visualStyles: clearVisualStyles
          ? null
          : (visualStyles ?? this.visualStyles),
      fontSmoothing: clearFontSmoothing
          ? null
          : (fontSmoothing ?? this.fontSmoothing),
      allMonitors: allMonitors ?? this.allMonitors,
      modified: modified ?? this.modified,
    );
  }

  Map<String, Object?> toJson() => <String, Object?>{
    'id': id,
    'label': label,
    'address': address,
    'protocol': protocol.name,
    'port': port,
    'username': username,
    'macAddress': macAddress,
    'authMode': authMode.name,
    'tags': tags,
    'group': group,
    'lastConnected': lastConnected?.toIso8601String(),
    'sshKeyId': sshKeyId,
    'resolution': resolution?.toString(),
    'jumpHostId': jumpHostId,
    'wakeViaId': wakeViaId,
    'forwards': <Object?>[for (final f in forwards) f.toJson()],
    'quality': quality?.name,
    'playAudio': playAudio,
    'shareClipboard': shareClipboard,
    'keyboardLayout': keyboardLayout?.name,
    'shareFolder': shareFolder,
    'microphone': microphone,
    'gateway': gateway,
    'gatewayUsername': gatewayUsername,
    'favorite': favorite,
    if (webPrivate) 'webPrivate': true,
    'os': os?.toJson(),
    'notes': notes,
    'forwardAgent': forwardAgent,
    'viewOnly': viewOnly,
    'wallpaper': wallpaper,
    'animations': animations,
    'visualStyles': visualStyles,
    'fontSmoothing': fontSmoothing,
    'allMonitors': allMonitors,
    'modified': modified?.toUtc().toIso8601String(),
  };

  factory Host.fromJson(Map<String, Object?> json) {
    return Host(
      id: json['id']! as String,
      label: json['label']! as String,
      address: json['address']! as String,
      protocol: Protocol.fromName(json['protocol']! as String),
      port: json['port']! as int,
      username: json['username'] as String?,
      macAddress: json['macAddress'] as String?,
      authMode: AuthMode.fromName((json['authMode'] as String?) ?? 'auto'),
      tags:
          (json['tags'] as List<Object?>?)?.cast<String>() ?? const <String>[],
      group: switch (json['group']) {
        final String g when g.trim().isNotEmpty => g.trim(),
        _ => null,
      },
      lastConnected: switch (json['lastConnected']) {
        final String s => DateTime.tryParse(s),
        _ => null,
      },
      sshKeyId: json['sshKeyId'] as String?,
      resolution: Resolution.tryParse(json['resolution'] as String?),
      jumpHostId: json['jumpHostId'] as String?,
      wakeViaId: json['wakeViaId'] as String?,
      forwards: <PortForward>[
        for (final raw
            in (json['forwards'] as List<Object?>?) ?? const <Object?>[])
          ?PortForward.fromJson(raw),
      ],
      quality: QualityPreset.values
          .where((q) => q.name == json['quality'])
          .firstOrNull,
      playAudio: json['playAudio'] as bool?,
      shareClipboard: json['shareClipboard'] as bool?,
      keyboardLayout: RemoteLayout.fromName(json['keyboardLayout'] as String?),
      shareFolder: json['shareFolder'] as bool?,
      microphone: json['microphone'] as bool?,
      gateway: json['gateway'] as String?,
      gatewayUsername: json['gatewayUsername'] as String?,
      favorite: json['favorite'] as bool? ?? false,
      webPrivate: json['webPrivate'] as bool? ?? false,
      os: HostOs.fromJson(json['os']),
      notes: json['notes'] as String?,
      forwardAgent: json['forwardAgent'] as bool? ?? false,
      viewOnly: json['viewOnly'] as bool? ?? false,
      wallpaper: json['wallpaper'] as bool?,
      animations: json['animations'] as bool?,
      visualStyles: json['visualStyles'] as bool?,
      fontSmoothing: json['fontSmoothing'] as bool?,
      allMonitors: json['allMonitors'] as bool? ?? false,
      modified: switch (json['modified']) {
        final String s => DateTime.tryParse(s)?.toLocal(),
        _ => null,
      },
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) || (other is Host && other.id == id);

  @override
  int get hashCode => id.hashCode;
}

/// A fixed desktop size.
@immutable
class Resolution {
  const Resolution(this.width, this.height);

  final int width;
  final int height;

  /// VNC only: never ask the server for a size; the desktop stays as the
  /// server has it. Stored as `server`.
  static const Resolution server = Resolution(0, 0);

  /// Common sizes offered in the host editor.
  static const List<Resolution> presets = <Resolution>[
    Resolution(1280, 720),
    Resolution(1600, 900),
    Resolution(1920, 1080),
    Resolution(2560, 1440),
    Resolution(3840, 2160),
  ];

  static Resolution? tryParse(String? text) {
    if (text == 'server') return server;
    final m = RegExp(r'^(\d{3,4})x(\d{3,4})$').firstMatch(text ?? '');
    if (m == null) return null;
    return Resolution(int.parse(m.group(1)!), int.parse(m.group(2)!));
  }

  /// Shown in the editor, e.g. `1920 × 1080`.
  String get label => '$width × $height';

  @override
  String toString() => this == server ? 'server' : '${width}x$height';

  @override
  bool operator ==(Object other) =>
      other is Resolution && other.width == width && other.height == height;

  @override
  int get hashCode => Object.hash(width, height);
}

/// Normalizes the many ways people write a MAC address into
/// `aa:bb:cc:dd:ee:ff`. Accepts colons, hyphens, dots or nothing at all.
/// Returns null when the input is not twelve hex digits.
String? normalizeMac(String input) {
  final hex = input.replaceAll(RegExp(r'[^0-9a-fA-F]'), '').toLowerCase();
  if (hex.length != 12) return null;
  final parts = <String>[
    for (var i = 0; i < 12; i += 2) hex.substring(i, i + 2),
  ];
  return parts.join(':');
}
