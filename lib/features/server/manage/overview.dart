import 'package:flutter/material.dart';

import '../../../core/format.dart';
import '../../../core/theme/ps_icons.g.dart';
import '../../../core/theme/theme.dart';
import '../../../core/theme/tokens.dart';
import '../../../core/widgets/settings_widgets.dart';
import '../../../l10n/l10n.dart';
import '../../files/downloads.dart' show formatBytes;

/// How a check stands, as the server judged it (GET /api/health).
enum HealthState { ok, info, attention }

/// One line of the server's Overview: what it is, how it stands, in words,
/// and where it's fixed: a Server section, or another place.
class HealthLine {
  const HealthLine(this.key, this.state, this.title, this.detail, this.to);

  final String key;
  final HealthState state;
  final String title;
  final String detail;

  /// A Server section ('backups', 'notifications', 'connection', 'sign-in',
  /// 'diagnostics') or a place ('/deploy', '/people'), as the web console's.
  final String to;
}

const _platforms = <String, String>{
  'x86_64': 'Linux x86_64',
  'aarch64': 'Linux aarch64',
  'windows-x64': 'Windows x64',
};

/// "3 h ago", and "yesterday" or "just now" inside a sentence.
String _when(int at, AppLocalizations l, DateTime? now) {
  final words = timeAgo(
    DateTime.fromMillisecondsSinceEpoch(at * 1000),
    l,
    now: now,
  );
  return words == l.timeYesterday || words == l.timeJustNow
      ? words.toLowerCase()
      : words;
}

/// The checks in [h] (from /api/health) as lines, what needs an admin
/// first, worded as the web console's Overview words them
/// (web/src/lib/health.js).
List<HealthLine> healthLines(
  Map<String, Object?> h,
  AppLocalizations l, {
  DateTime? now,
}) {
  Map<String, Object?>? part(String key) =>
      (h[key] as Map?)?.cast<String, Object?>();
  HealthState state(Map<String, Object?> c) => switch (c['state']) {
    'attention' => HealthState.attention,
    'ok' => HealthState.ok,
    _ => HealthState.info,
  };
  int n(Object? v) => (v as num?)?.toInt() ?? 0;
  final lines = <HealthLine>[];
  void add(
    String key,
    Map<String, Object?>? c,
    String title,
    String Function(Map<String, Object?>) detail,
    String to,
  ) {
    if (c != null) lines.add(HealthLine(key, state(c), title, detail(c), to));
  }

  String schedule(Object? s) => switch (s) {
    'daily' => l.bkDaily,
    'weekly' => l.bkWeekly,
    'monthly' => l.bkMonthly,
    _ => '$s',
  };

  add('backups', part('backups'), l.manageBackups, (b) {
    if (b['error'] case final String error) {
      return l.healthBackupsFailed(error);
    }
    if (b['schedule'] == 'off') return l.healthBackupsOff;
    if (b['overdue'] == true) {
      return l.healthBackupsOverdue(schedule(b['schedule']));
    }
    if (b['last'] case final num last) {
      return l.healthBackupsLast(
        schedule(b['schedule']),
        _when(last.toInt(), l, now),
      );
    }
    return l.healthBackupsNone(schedule(b['schedule']));
  }, 'backups');

  add('agents', part('agents'), l.healthAgents, (a) {
    if (n(a['computers']) == 0) return l.healthAgentsNone;
    if (n(a['behind']) > 0) return l.healthAgentsBehind(n(a['behind']));
    if (n(a['unchecked']) > 0) {
      return l.healthAgentsUnchecked(n(a['unchecked']));
    }
    return l.healthAgentsCurrent;
  }, '/deploy');

  add('two_step', part('two_step'), l.healthTwoStep, (s) {
    if (s['passwords'] != true) return l.healthTwoStepNoPasswords;
    final without = (s['without'] as List? ?? const <Object?>[])
        .map((w) => '$w')
        .toList();
    if (without.isEmpty) return l.healthTwoStepAll;
    return l.healthTwoStepMissing(without.length, andList(without));
  }, '/people');

  add('alerts', part('alerts'), l.healthAlerts, (a) {
    if (a['on'] == true) return l.healthAlertsOn(n(a['watched']));
    if (n(a['watched']) > 0) return l.healthAlertsNowhere(n(a['watched']));
    return l.healthAlertsOff;
  }, 'notifications');

  add(
    'email',
    part('email'),
    l.healthEmail,
    (e) => e['on'] == true ? l.healthEmailOn : l.healthEmailOff,
    'notifications',
  );

  add(
    'address',
    part('address'),
    l.healthAddress,
    (a) => a['url'] as String? ?? l.healthAddressUnset,
    'connection',
  );

  add('relay', part('relay'), l.healthRelay, (r) {
    if (r['on'] != true) return l.healthRelayOff;
    if (r['last'] case final num last) {
      return l.healthRelayLast(_when(last.toInt(), l, now));
    }
    return l.healthRelayUnused;
  }, 'connection');

  add(
    'passwords',
    part('passwords'),
    l.healthPasswords,
    (p) => p['strong'] == true
        ? l.healthPasswordsStrong
        : l.healthPasswordsStandard,
    'sign-in',
  );

  add('builds', part('builds'), l.healthBuilds, (b) {
    final missing = (b['missing'] as List? ?? const <Object?>[])
        .map((p) => _platforms['$p'] ?? '$p')
        .toList();
    if (missing.isEmpty) return l.healthBuildsAll;
    if (missing.length == _platforms.length) return l.healthBuildsNone;
    return l.healthBuildsMissing(andList(missing));
  }, '/deploy');

  add('disk', part('disk'), l.healthDisk, (d) {
    final free = formatBytes(n(d['free']));
    final total = formatBytes(n(d['total']));
    return d['state'] == 'attention'
        ? l.healthDiskLow(free, total)
        : l.healthDiskFree(free, total);
  }, 'diagnostics');

  // What needs an admin first, then the rest in their order (a stable sort).
  final first = lines.where((x) => x.state == HealthState.attention);
  final rest = lines.where((x) => x.state != HealthState.attention);
  return <HealthLine>[...first, ...rest];
}

/// How many lines in [h] need an admin.
int healthNeeds(Map<String, Object?> h, AppLocalizations l) =>
    healthLines(h, l).where((x) => x.state == HealthState.attention).length;

/// Server > Overview: the version, who and what's on it, then a line per
/// check, what needs you first, each opening where it's fixed ([onOpen]).
/// The web console's Overview tab is the same.
class ServerOverview extends StatelessWidget {
  const ServerOverview({required this.health, required this.onOpen, super.key});

  final Map<String, Object?> health;
  final ValueChanged<String> onOpen;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final c = PsColors.of(context);
    final t = Theme.of(context).textTheme;
    final h = health;
    final lines = healthLines(h, l);
    final needs = lines.where((x) => x.state == HealthState.attention).length;
    int n(Object? v) => (v as num?)?.toInt() ?? 0;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        SettingsGroup(
          children: <Widget>[
            Padding(
              padding: const EdgeInsets.all(Tk.s4),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Wrap(
                    spacing: Tk.s4,
                    runSpacing: Tk.s1,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: <Widget>[
                      Text(
                        l.settingsVersion('${h['version']}'),
                        style: monoStyle(context, size: 12),
                      ),
                      Text(l.healthPeople(n(h['people'])), style: t.bodySmall),
                      Text(
                        l.healthOnline(n(h['online']), n(h['computers'])),
                        style: t.bodySmall,
                      ),
                      if (n(h['in_use']) > 0)
                        Text(l.healthInUse(n(h['in_use'])), style: t.bodySmall),
                    ],
                  ),
                  const SizedBox(height: Tk.s3),
                  Semantics(
                    liveRegion: true,
                    child: Row(
                      children: <Widget>[
                        Icon(
                          needs > 0 ? PsIcons.warning : PsIcons.checkCircle,
                          color: needs > 0 ? c.accent : c.reachable,
                        ),
                        const SizedBox(width: Tk.s2),
                        Expanded(
                          child: Text(
                            needs > 0
                                ? l.healthNeedsYou(needs)
                                : l.healthAllSet,
                            style: t.titleMedium?.copyWith(
                              color: needs > 0 ? c.accent : c.reachable,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        SettingsGroup(
          children: <Widget>[
            for (final line in lines)
              SettingsLink(
                key: ValueKey<String>('health-${line.key}'),
                icon: PsIcons.heartbeat,
                leading: _mark(line.state, c),
                title: line.title,
                subtitle: line.detail,
                onTap: () => onOpen(line.to),
              ),
          ],
        ),
      ],
    );
  }

  static Widget _mark(HealthState state, PsColors c) => SizedBox(
    width: 24,
    child: Center(
      child: switch (state) {
        HealthState.attention => Icon(
          PsIcons.warning,
          size: 18,
          color: c.accent,
        ),
        HealthState.ok => Icon(
          PsIcons.checkCircle,
          size: 18,
          color: c.reachable,
        ),
        HealthState.info => Container(
          width: 8,
          height: 8,
          decoration: BoxDecoration(color: c.textFaint, shape: BoxShape.circle),
        ),
      },
    ),
  );
}
