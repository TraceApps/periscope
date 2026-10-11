import 'package:periscope/core/theme/ps_icons.g.dart';

import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../../app/app_scope.dart';
import '../../../core/theme/tokens.dart';
import '../../../l10n/l10n.dart';
import 'log_screen.dart';
import 'manage_common.dart';

/// One of a computer's logs, as its agent lists them: one for each session
/// (from a viewer's first try until a little after the last one left), one
/// for each run of the agent between sessions, the installed Windows
/// agent's own output, or an older agent's one log.
class AgentLog {
  const AgentLog({
    required this.id,
    required this.kind,
    this.started,
    this.ended,
    this.viewers = const <String>[],
    this.bytes,
    this.detailed = false,
  });

  factory AgentLog.fromJson(Map<String, dynamic> j) => AgentLog(
    id: j['id'] as String? ?? '',
    kind: j['kind'] as String? ?? 'older',
    started: (j['started'] as num?)?.toInt(),
    ended: (j['ended'] as num?)?.toInt(),
    viewers: (j['viewers'] as List<dynamic>? ?? const <dynamic>[])
        .whereType<String>()
        .toList(),
    bytes: (j['bytes'] as num?)?.toInt(),
    detailed: j['detailed'] == true,
  );

  final String id;

  /// "session", "agent" (between sessions), "output" or "older".
  final String kind;

  /// Seconds since 1970; no end while it's being written.
  final int? started;
  final int? ended;
  final List<String> viewers;
  final int? bytes;
  final bool detailed;

  bool get live => ended == null && kind == 'session';
}

/// "Session with Sam", "Between Sessions", "Other Output", "Agent Log"; the
/// web console says the same (web/src/lib/logs.js).
String agentLogTitle(AppLocalizations l, AgentLog log) => switch (log.kind) {
  'session' when log.viewers.isNotEmpty => l.agentLogSessionWith(
    log.viewers.join(', '),
  ),
  'session' => l.agentLogSession,
  'agent' => l.agentLogBetween,
  'output' => l.agentLogOutput,
  _ => l.agentLogTitle,
};

/// "Today 7:26 AM", "Yesterday 9:10 PM", "Oct 2, 9:10 PM".
String agentLogWhen(AppLocalizations l, int t, DateTime now, String locale) {
  final when = DateTime.fromMillisecondsSinceEpoch(t * 1000);
  final time = DateFormat.jm(locale).format(when);
  // Rounded: a day of 23 or 25 hours (daylight saving) is still a day.
  final hours = DateTime(
    now.year,
    now.month,
    now.day,
  ).difference(DateTime(when.year, when.month, when.day)).inHours;
  final days = (hours / 24).round();
  if (days == 0) return l.agentLogToday(time);
  if (days == 1) return l.agentLogYesterday(time);
  return '${DateFormat.MMMd(locale).format(when)}, $time';
}

/// "Under 1 min", "12 min", "2 h", "2 h 5 min".
String agentLogLength(AppLocalizations l, int seconds) {
  if (seconds < 60) return l.agentLogUnderMinute;
  if (seconds < 3600) return l.agentLogMinutes(seconds ~/ 60);
  final m = seconds ~/ 60 % 60;
  final h = seconds ~/ 3600;
  return m == 0 ? l.agentLogHours(h) : l.agentLogHoursMinutes(h, m);
}

/// "Today 7:26 AM · 12 min · 48 KB", "... · 3 min so far · ...",
/// "· Detailed".
String agentLogDetail(
  AppLocalizations l,
  AgentLog log,
  DateTime now,
  String locale,
) {
  final parts = <String>[];
  final started = log.started;
  if (started != null && started > 0) {
    parts.add(agentLogWhen(l, started, now, locale));
    if (log.kind == 'session' || log.kind == 'agent') {
      final end = log.ended ?? now.millisecondsSinceEpoch ~/ 1000;
      final length = agentLogLength(l, (end - started).clamp(0, 1 << 31));
      parts.add(log.ended == null ? l.agentLogSoFar(length) : length);
    }
  }
  final bytes = log.bytes;
  if (bytes != null) {
    parts.add(l.agentLogKb((bytes / 1024).round().clamp(1, 1 << 31)));
  }
  if (log.detailed) parts.add(l.agentLogDetailed);
  return parts.join(' · ');
}

/// A computer's agent logs (its page, Diagnostics): the list, fetched from
/// it through the server while it's online, once when it opens and again
/// with Refresh; picking one reads it in a [LogScreen]. The web console's
/// Agent Logs dialog is the same.
class AgentLogsScreen extends StatefulWidget {
  const AgentLogsScreen({
    required this.id,
    required this.name,
    this.fetchList,
    this.fetchLog,
    this.now,
    super.key,
  });

  final int id;
  final String name;

  /// Reads the list and a log; the server's, unless a test stands in.
  final Future<List<AgentLog>> Function()? fetchList;
  final Future<String> Function(String id)? fetchLog;

  /// The time now, for a test.
  final DateTime Function()? now;

  @override
  State<AgentLogsScreen> createState() => _AgentLogsScreenState();
}

class _AgentLogsScreenState extends State<AgentLogsScreen> {
  List<AgentLog>? _logs;
  String? _error;
  bool _busy = false;
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    unawaited(_load());
  }

  Future<List<AgentLog>> _fetchList() async {
    final read = widget.fetchList;
    if (read != null) return read();
    final server = AppScope.of(context).server!;
    final bytes = await server.apiBytes('/devices/${widget.id}/logs?list=true');
    final text = utf8.decode(bytes, allowMalformed: true);
    Object? body;
    try {
      body = jsonDecode(text);
    } on FormatException {
      body = null;
    }
    // A server from before sends the agent's one log, not a list.
    if (body is! Map<String, dynamic>) {
      _olderLog = text;
      return <AgentLog>[
        AgentLog(id: 'newest', kind: 'older', bytes: bytes.length),
      ];
    }
    return (body['logs'] as List<dynamic>? ?? const <dynamic>[])
        .whereType<Map<String, dynamic>>()
        .map(AgentLog.fromJson)
        .toList();
  }

  /// What a server from before sent for the list: the log itself.
  String? _olderLog;

  Future<String> _fetchLog(String id) async {
    final read = widget.fetchLog;
    if (read != null) return read(id);
    final older = _olderLog;
    if (id == 'newest' && older != null) return older;
    final server = AppScope.of(context).server!;
    final bytes = await server.apiBytes(
      '/devices/${widget.id}/logs?log=${Uri.encodeQueryComponent(id)}',
    );
    return utf8.decode(bytes, allowMalformed: true);
  }

  Future<void> _load() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final logs = await _fetchList();
      if (!mounted) return;
      setState(() => _logs = logs);
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = '$e');
    }
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _open(AgentLog log) async {
    final l = context.l10n;
    final locale = Localizations.localeOf(context).toString();
    final now = widget.now?.call() ?? DateTime.now();
    final fetch = _fetchLog;
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => LogScreen(
          title: agentLogTitle(l, log),
          intro: l.agentLogReadIntro(agentLogDetail(l, log, now, locale)),
          fetch: (_) => fetch(log.id),
          fileName: () =>
              '${widget.name}-${log.id == 'newest' ? 'periscope-agent' : log.id}',
          extension: 'log',
          fileType: l.deviceLogFileType,
          empty: (_) => l.agentLogNone,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final c = PsColors.of(context);
    final locale = Localizations.localeOf(context).toString();
    final now = widget.now?.call() ?? DateTime.now();
    final logs = _logs;
    return Scaffold(
      appBar: AppBar(
        title: Text(l.agentLogsTitle),
        actions: <Widget>[
          IconButton(
            tooltip: l.serverLogRefresh,
            onPressed: _busy ? null : () => unawaited(_load()),
            icon: const Icon(PsIcons.arrowClockwise),
          ),
        ],
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1100),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(Tk.s4, Tk.s3, Tk.s4, Tk.s4),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  Text(
                    l.agentLogsIntro(widget.name),
                    style: Theme.of(context).textTheme.bodyMedium
                        ?.copyWith(color: c.textSecondary),
                  ),
                  const SizedBox(height: Tk.s4),
                  Expanded(
                    child: logs == null || _error != null
                        ? LoadState(
                            error: _error,
                            onRetry: () => unawaited(_load()),
                          )
                        : logs.isEmpty
                        ? Center(
                            child: Text(
                              l.agentLogsNone,
                              style: TextStyle(color: c.textFaint),
                            ),
                          )
                        : ListView.separated(
                            itemCount: logs.length,
                            separatorBuilder: (_, _) =>
                                Divider(height: 1, color: c.border),
                            itemBuilder: (context, i) {
                              final log = logs[i];
                              return ListTile(
                                leading: Icon(
                                  log.kind == 'session'
                                      ? PsIcons.screencast
                                      : PsIcons.scroll,
                                ),
                                title: Text(
                                  agentLogTitle(l, log),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                                subtitle: Text(
                                  agentLogDetail(l, log, now, locale),
                                ),
                                trailing: log.live
                                    ? Text(
                                        l.agentLogNow,
                                        style: TextStyle(
                                          color: c.reachable,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      )
                                    : const Icon(PsIcons.caretRight),
                                onTap: () => unawaited(_open(log)),
                              );
                            },
                          ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
