import 'dart:async';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../app/app_scope.dart';
import '../../core/theme/tokens.dart';
import '../../core/widgets/adaptive.dart';
import '../../l10n/l10n.dart';
import 'host_mirror.dart';
import 'mirror_merge.dart';
import 'sync_service.dart';

/// What the mirror between this device's hosts and the web console's did:
/// what came in, what went out, and for each clash which edit won and why,
/// with the other value kept so it can be taken back.
class MirrorHistoryScreen extends StatefulWidget {
  const MirrorHistoryScreen({required this.sync, super.key});
  final SyncService sync;

  @override
  State<MirrorHistoryScreen> createState() => _MirrorHistoryScreenState();
}

class _MirrorHistoryScreenState extends State<MirrorHistoryScreen> {
  MirrorLog? _log;
  List<MirrorNote> _notes = const <MirrorNote>[];

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    final log = await widget.sync.mirrorLog();
    if (!mounted) return;
    setState(() {
      _log = log;
      _notes = log.read();
    });
  }

  String _field(AppLocalizations l, String f) => switch (f) {
    'label' => l.mhFieldLabel,
    'protocol' => l.mhFieldProtocol,
    'address' => l.mhFieldAddress,
    'port' => l.mhFieldPort,
    'username' => l.mhFieldUsername,
    'group' => l.mhFieldGroup,
    'auth' => l.mhFieldAuth,
    'quality' => l.mhFieldQuality,
    'layout' => l.mhFieldLayout,
    'size' => l.mhFieldSize,
    'wallpaper' => l.mhFieldWallpaper,
    'animations' => l.mhFieldAnimations,
    'visual_styles' => l.mhFieldVisualStyles,
    'font_smoothing' => l.mhFieldFontSmoothing,
    'gateway' => l.mhFieldGateway,
    'gateway_user' => l.mhFieldGatewayUser,
    'sound' => l.mhFieldSound,
    'drive' => l.mhFieldDrive,
    'microphone' => l.mhFieldMicrophone,
    'view_only' => l.mhFieldViewOnly,
    'mac' => l.mhFieldMac,
    'wake_via' => l.mhFieldWakeVia,
    'favorite' => l.mhFieldFavorite,
    'notes' => l.mhFieldNotes,
    'tags' => l.mhFieldTags,
    _ => f,
  };

  String _value(AppLocalizations l, Object? v) {
    if (v == null || v == '') return l.mhNone;
    if (v is bool) return v ? l.mhOn : l.mhOff;
    final text = v is List ? v.join(', ') : '$v';
    final one = text.replaceAll(RegExp(r'\s+'), ' ');
    return one.length > 80 ? '${one.substring(0, 80)}…' : one;
  }

  String _when(int secs) => DateFormat.MMMd().add_jm().format(
    DateTime.fromMillisecondsSinceEpoch(secs * 1000),
  );

  /// The line for an entry that isn't a clash.
  String _line(AppLocalizations l, MirrorNote n) {
    final fields = <String>[for (final f in n.fields) _field(l, f)].join(', ');
    final device = n.kept == Side.device;
    return switch (n.kind) {
      'in' => l.mhIn(n.host, fields),
      'out' => l.mhOut(n.host, fields),
      'added' => device ? l.mhAddedDevice(n.host) : l.mhAddedWeb(n.host),
      'removed' => device ? l.mhRemovedDevice(n.host) : l.mhRemovedWeb(n.host),
      'kept' => device ? l.mhKeptDevice(n.host) : l.mhKeptWeb(n.host),
      'blocked' => l.mhBlocked('${n.fields.length}'),
      'trusted_in' => l.mhTrustIn(n.host),
      'trusted_out' => l.mhTrustOut(n.host),
      'trust_differs' => l.mhTrustDiffers(n.host),
      _ => n.host,
    };
  }

  IconData _icon(MirrorNote n) => switch (n.kind) {
    'in' => Icons.south_west_rounded,
    'out' => Icons.north_east_rounded,
    'added' => Icons.add_circle_outline_rounded,
    'removed' => Icons.remove_circle_outline_rounded,
    'kept' => Icons.shield_outlined,
    'trusted_in' ||
    'trusted_out' ||
    'trust_differs' => Icons.verified_user_outlined,
    _ => Icons.merge_type_rounded,
  };

  /// Takes back the value that lost: it's edited in here now, so it is the
  /// newest and goes to the web console on the next sync.
  Future<void> _turnAround(MirrorNote n) async {
    final scope = AppScope.of(context);
    final host = scope.hosts.hosts.where((h) => h.id == n.hostId).firstOrNull;
    final log = _log;
    if (host == null || log == null || n.field == null) return;
    // What this device holds now: the web's value if that's what won.
    final value = n.otherValue;
    await scope.hosts.update(
      hostWith(host, withField(MirrorHost.of(host), n.field!, value)),
    );
    await log.replace(n, n.asUndone());
    unawaited(widget.sync.syncNow());
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final theme = Theme.of(context);
    final hosts = AppScope.of(context).hosts;
    return Scaffold(
      appBar: AppBar(
        title: Text(l.mhTitle),
        actions: <Widget>[
          if (_notes.isNotEmpty)
            TextButton(
              onPressed: () async {
                await _log?.clear();
                await _load();
              },
              child: Text(l.mhClear),
            ),
        ],
      ),
      body: _log == null
          ? const SizedBox.shrink()
          : _notes.isEmpty
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(Tk.s6),
                child: Text(
                  l.mhEmpty,
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodyMedium,
                ),
              ),
            )
          : AdaptivePage(
              children: <Widget>[
                for (final n in _notes)
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(Tk.s4),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: <Widget>[
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: <Widget>[
                              Icon(_icon(n), size: 20),
                              const SizedBox(width: Tk.s3),
                              Expanded(
                                child: Text(
                                  n.kind == 'clash'
                                      ? l.mhClash(n.host, _field(l, n.field!))
                                      : _line(l, n),
                                  style: theme.textTheme.titleSmall,
                                ),
                              ),
                              Text(
                                DateFormat.MMMd().add_jm().format(n.at),
                                style: theme.textTheme.bodySmall,
                              ),
                            ],
                          ),
                          if (n.kind == 'clash') ...<Widget>[
                            const SizedBox(height: Tk.s2),
                            Text(
                              l.mhClashKept(
                                n.kept == Side.device
                                    ? l.mhSideDevice
                                    : l.mhSideWeb,
                                _value(l, n.keptValue),
                                _value(l, n.otherValue),
                              ),
                            ),
                            const SizedBox(height: Tk.s1),
                            Text(
                              n.byTime
                                  ? l.mhWhyTime(
                                      _when(n.keptAt),
                                      _when(n.otherAt),
                                    )
                                  : l.mhWhyTie,
                              style: theme.textTheme.bodySmall,
                            ),
                            const SizedBox(height: Tk.s2),
                            if (n.undone)
                              Text(
                                l.mhUndone,
                                style: theme.textTheme.labelMedium,
                              )
                            else if (hosts.hosts.any((h) => h.id == n.hostId))
                              Align(
                                alignment: Alignment.centerLeft,
                                child: OutlinedButton(
                                  onPressed: () => unawaited(_turnAround(n)),
                                  child: Text(
                                    n.kept == Side.device
                                        ? l.mhUseWeb
                                        : l.mhUseDevice,
                                  ),
                                ),
                              ),
                          ],
                        ],
                      ),
                    ),
                  ),
              ],
            ),
    );
  }
}
