import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../../core/settings/settings_store.dart';
import '../../l10n/l10n.dart';
import '../hosts/data/host_store.dart';
import '../hosts/model/host.dart';
import '../wake/wake_relay.dart';

/// What a launcher shortcut, the Quick Settings tile or a link asks for.
enum HostRequestKind {
  connect,
  wake,

  /// An `ssh://`, `vnc://` or `rdp://` link; the request carries the link
  /// rather than a host id.
  link,
}

/// Requests from outside the app (a shortcut, the tile) for the Hosts
/// screen to carry out, since it holds the wake-then-connect logic.
class HostRequests extends ChangeNotifier {
  HostRequests._();
  static final HostRequests instance = HostRequests._();

  final List<(HostRequestKind, String)> _queue = <(HostRequestKind, String)>[];

  void add(HostRequestKind kind, String hostId) {
    _queue.add((kind, hostId));
    notifyListeners();
  }

  /// Everything waiting, in order, and forgets it.
  List<(HostRequestKind, String)> take() {
    final all = List<(HostRequestKind, String)>.of(_queue);
    _queue.clear();
    return all;
  }
}

/// Keeps Android's launcher shortcuts (long-press the app icon) and the
/// Wake-on-LAN Quick Settings tile in step with the host list.
class LauncherShortcuts {
  LauncherShortcuts({
    required this.hosts,
    required this.settings,
    @visibleForTesting MethodChannel? channel,
    @visibleForTesting bool? enabled,
  }) : _channel = channel ?? const MethodChannel('app.periscope/shortcuts'),
       _enabled = enabled ?? (!kIsWeb && Platform.isAndroid);

  final HostStore hosts;
  final SettingsStore settings;
  final MethodChannel _channel;
  final bool _enabled;

  String? _lastShortcuts;
  String? _lastTile;
  String? _lastWidget;

  void start() {
    if (!_enabled) return;
    hosts.addListener(_update);
    settings.addListener(_update);
    _update();
  }

  void dispose() {
    hosts.removeListener(_update);
    settings.removeListener(_update);
  }

  /// Up to three recent hosts to connect to, and one to wake: Android shows
  /// four or five, and a wake is the one thing worth doing without looking.
  @visibleForTesting
  List<Map<String, Object>> shortcuts(AppLocalizations l) {
    final byRecent = <Host>[...hosts.hosts]
      ..sort((a, b) {
        final at = a.lastConnected, bt = b.lastConnected;
        if (at == null && bt == null) return 0;
        if (at == null) return 1;
        if (bt == null) return -1;
        return bt.compareTo(at);
      });
    final wakeable = byRecent.where((h) => h.canWake).firstOrNull;
    return <Map<String, Object>>[
      for (final h in byRecent.take(wakeable == null ? 4 : 3))
        <String, Object>{
          'id': 'connect-${h.id}',
          'host': h.id,
          'label': h.label,
          'longLabel': l.shortcutConnect(h.label),
          'action': 'connect',
          'terminal': h.protocol == Protocol.ssh,
        },
      if (wakeable != null)
        <String, Object>{
          'id': 'wake-${wakeable.id}',
          'host': wakeable.id,
          'label': l.shortcutWake(wakeable.label),
          'longLabel': l.shortcutWake(wakeable.label),
          'action': 'wake',
        },
    ];
  }

  /// The tile's host, described for the Kotlin side, or null for none.
  @visibleForTesting
  Map<String, Object?>? tile(AppLocalizations l) {
    final id = settings.tileHostId;
    final host = hosts.hosts.where((h) => h.id == id && h.canWake).firstOrNull;
    if (host == null) return null;
    return <String, Object?>{
      'id': host.id,
      'label': l.shortcutWake(host.label),
      'mac': host.macAddress,
      'address': host.address,
      'relay': host.wakeViaId != null,
      'subtitle': host.label,
      'sending': l.tileSending,
      'sent': l.tileSent,
      'failed': l.tileFailed,
      'default': l.tileDefault,
    };
  }

  /// The home screen widget's hosts, best first (favorites, then the most
  /// recently used), and the words it shows, in the app's language.
  @visibleForTesting
  Map<String, Object?> widget(AppLocalizations l) {
    final list = <Host>[...hosts.hosts]
      ..sort((a, b) {
        if (a.favorite != b.favorite) return a.favorite ? -1 : 1;
        final at = a.lastConnected, bt = b.lastConnected;
        if (at == null && bt == null) return 0;
        if (at == null) return 1;
        if (bt == null) return -1;
        return bt.compareTo(at);
      });
    return <String, Object?>{
      'hosts': <Map<String, Object?>>[
        for (final h in list.take(20))
          <String, Object?>{
            'id': h.id,
            'label': h.label,
            'subtitle': '${h.endpoint} · ${h.protocol.label}',
            'address': h.address,
            'port': h.port,
            'mac': h.canWake ? h.macAddress : null,
            'relay':
                wakeRelayFor(h, hosts.hosts, settings.wakeRouterId) != null,
            'tunneled': h.jumpHostId != null,
          },
      ],
      'labels': <String, Object?>{
        'title': 'Periscope',
        'empty': l.widgetEmpty,
        'refresh': l.hostsRecheckAll,
        'wake': l.commonWake,
        'sent': l.hostsMagicPacketSent('{host}'),
        'failed': l.tileFailed,
        'status': <String, String>{
          'online': l.statusOnline,
          'asleep': l.statusAsleep,
          'offline': l.statusOffline,
        },
      },
    };
  }

  /// Tells the widget what the host list's check found.
  static Future<void> reportStatus(Map<String, Reachability> status) async {
    if (kIsWeb || !Platform.isAndroid || status.isEmpty) return;
    try {
      await const MethodChannel('app.periscope/shortcuts')
          .invokeMethod<void>('setWidget', <String, Object?>{
            'status': <String, String>{
              for (final e in status.entries)
                if (e.value != Reachability.unknown)
                  e.key: switch (e.value) {
                    Reachability.reachable => 'online',
                    Reachability.sleeping => 'asleep',
                    _ => 'offline',
                  },
            },
          });
    } catch (_) {}
  }

  void _update() {
    if (!hosts.isLoaded) return;
    final l = tr;
    final widgetData = widget(l);
    final widgetKey = widgetData.toString();
    if (widgetKey != _lastWidget) {
      _lastWidget = widgetKey;
      _channel
          .invokeMethod<void>('setWidget', widgetData)
          .catchError((Object _) {});
    }
    final items = shortcuts(l);
    final key = items.toString();
    if (key != _lastShortcuts) {
      _lastShortcuts = key;
      _channel
          .invokeMethod<void>('setDynamic', items)
          .catchError((Object _) {});
    }
    final tileHost = tile(l);
    final tileKey = tileHost.toString();
    if (tileKey != _lastTile) {
      _lastTile = tileKey;
      _channel
          .invokeMethod<void>('setTile', tileHost)
          .catchError((Object _) {});
    }
  }

  /// Puts [host] on the home screen. False when the launcher refuses.
  static Future<bool> pin(Host host, AppLocalizations l) async {
    try {
      return await const MethodChannel('app.periscope/shortcuts')
              .invokeMethod<bool>('pin', <String, Object>{
                'id': 'pinned-${host.id}',
                'host': host.id,
                'label': host.label,
                'longLabel': l.shortcutConnect(host.label),
                'action': 'connect',
                'terminal': host.protocol == Protocol.ssh,
              }) ??
          false;
    } catch (_) {
      return false;
    }
  }

  /// Whether Android can offer to add the tile itself (13 and later).
  static Future<bool> canAddTile() async {
    if (kIsWeb || !Platform.isAndroid) return false;
    try {
      return await const MethodChannel('app.periscope/shortcuts')
              .invokeMethod<bool>('canAddTile') ??
          false;
    } catch (_) {
      return false;
    }
  }

  static Future<bool> addTile(String label) async {
    try {
      return await const MethodChannel(
            'app.periscope/shortcuts',
          ).invokeMethod<bool>('addTile', <String, String>{'label': label}) ??
          false;
    } catch (_) {
      return false;
    }
  }
}
