import '../../core/settings/settings_store.dart';
import '../server/periscope_server.dart';
import '../wake/router_networks.dart';

/// Keeps the look (theme, accent, pure black, less motion, the terminal's
/// colors) and the Wake routers the same here and in the web console, through
/// the server. Each choice has the time it was made (milliseconds), and the
/// newest wins on both sides: what's newer on the server is taken, and what's
/// newer here is sent. Text size and the rest stay per device.
Future<void> mirrorPrefs({
  required PeriscopeServer server,
  required SettingsStore settings,
}) async {
  final answer = await server.api('GET', '/me/prefs');
  final remote = <String, Map<String, Object?>>{
    if (answer is Map && answer['prefs'] is Map)
      for (final e in (answer['prefs']! as Map).entries)
        if (e.value is Map)
          '${e.key}': (e.value! as Map).cast<String, Object?>(),
  };

  // What's newer on the server comes in.
  final incoming = <String, Object?>{};
  final stamps = <String, Object?>{};
  for (final entry in _keys.entries) {
    final r = remote[entry.value];
    final at = (r?['at'] as num?)?.toInt() ?? 0;
    if (r == null || at <= 0) continue;
    incoming[entry.key] = _fromWire(entry.value, r['v']);
    stamps[entry.key] = at;
  }
  if (incoming.isNotEmpty) {
    await settings.applySync(<String, Object?>{
      ...incoming,
      '_changed': stamps,
    });
  }

  // What's newer here goes up.
  final mine = settings.syncExport();
  final at = (mine['_changed'] as Map?)?.cast<String, Object?>() ?? const {};
  final send = <String, Object?>{};
  for (final entry in _keys.entries) {
    // A choice made before choices had times (the app kept none before it
    // synced its settings) still counts, as the oldest there can be: it goes
    // up where the server has none, and loses to any choice with a time.
    final stamped = (at[entry.key] as num?)?.toInt() ?? 0;
    final localAt = stamped > 0
        ? stamped
        : mine.containsKey(entry.key)
        ? 1
        : 0;
    final remoteAt = (remote[entry.value]?['at'] as num?)?.toInt() ?? 0;
    if (localAt <= 0 || localAt <= remoteAt || !mine.containsKey(entry.key)) {
      continue;
    }
    final v = _toWire(entry.value, mine[entry.key]);
    if (v != null) send[entry.value] = <String, Object?>{'v': v, 'at': localAt};
  }
  if (send.isNotEmpty) {
    await server.api(
      'PUT',
      '/me/prefs',
      body: <String, Object?>{'prefs': send},
    );
  }
}

/// This app's setting for each name the server keeps.
const _keys = <String, String>{
  'themeMode': 'theme',
  'accent': 'accent',
  'amoled': 'black',
  'reduceMotion': 'calm',
  'terminalTheme': 'terminal_theme',
  'wakeRouters': 'wake_routers',
  'confirmBeforeWake': 'confirm_wake',
};

/// The routers as both sides write them: `[{id, networks, manual?}]`, in
/// order, each once, as many and with ids the server takes (prefs.rs).
List<Object?> _routers(Object? v) {
  final seen = <String>{};
  return <Object?>[
    if (v is List)
      for (final e in v)
        if (WakeRouterEntry.fromJson(e) case final r?
            when _routerId.hasMatch(r.id) &&
                r.networks.length <= 32 &&
                seen.add(r.id))
          r.toJson(),
  ].take(20).toList();
}

final RegExp _routerId = RegExp(r'^[A-Za-z0-9._-]{1,64}$');

Object? _fromWire(String key, Object? v) => switch (key) {
  // The accent travels as #rrggbb; here it's an opaque ARGB color, or none.
  'accent' =>
    v is String && v.length == 7 && v.startsWith('#')
        ? 0xFF000000 | (int.tryParse(v.substring(1), radix: 16) ?? 0)
        : null,
  'wake_routers' => _routers(v),
  _ => v,
};

Object? _toWire(String key, Object? v) => switch (key) {
  'accent' =>
    v is int ? '#${(v & 0xFFFFFF).toRadixString(16).padLeft(6, '0')}' : '',
  'wake_routers' => _routers(v),
  _ => v,
};
