import 'package:periscope/core/theme/ps_icons.g.dart';
import 'dart:async';

import 'package:flutter/material.dart';

import '../../app/app_scope.dart';
import '../../core/widgets/adaptive.dart';
import '../../core/diagnostics.dart';
import '../../core/theme/tokens.dart';
import '../../core/widgets/settings_widgets.dart';
import '../../l10n/l10n.dart';
import '../../src/rust/api/diagnostics.dart' as rust;
import '../hosts/model/host.dart';
import '../server/manage/agent_logs.dart';
import '../server/manage/log_screen.dart';
import '../server/manage/manage_common.dart';
import '../settings/settings_screen.dart';
import '../../core/widgets/toast.dart';

/// Keeps the Rust core's detail level in step with the setting.
void applyDiagnosticLogging(bool on) {
  Diagnostics.instance.enabled = on;
  rust.setDiagnosticLogging(enabled: on);
}

/// Troubleshooting: turns on Diagnostic Logging, and lists what it
/// recorded (a log for each session, one for the time between them), each
/// to read, copy, share or save for a bug report, as a computer's Agent
/// Logs are.
class DiagnosticsScreen extends StatefulWidget {
  const DiagnosticsScreen({super.key});

  @override
  State<DiagnosticsScreen> createState() => _DiagnosticsScreenState();
}

class _DiagnosticsScreenState extends State<DiagnosticsScreen> {
  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final settings = AppScope.of(context).settings;
    final c = PsColors.of(context);
    final locale = Localizations.localeOf(context).toString();
    final now = DateTime.now();
    final logs = Diagnostics.instance.logs;
    return Scaffold(
      appBar: AppBar(
        title: Text(l.diagnosticsTitle),
        actions: <Widget>[
          IconButton(
            tooltip: l.serverLogRefresh,
            onPressed: () => setState(() {}),
            icon: const Icon(PsIcons.arrowClockwise),
          ),
        ],
      ),
      body: ListenableBuilder(
        listenable: settings,
        builder: (context, _) => AdaptivePage(
          intro: Text(
            l.diagnosticsIntro,
            style: Theme.of(context).textTheme.bodyMedium
                ?.copyWith(color: c.textSecondary),
          ),
          children: <Widget>[
            SettingsGroup(
              footer: l.diagnosticsPrivacy,
              children: <Widget>[
                SettingsSwitch(
                  icon: PsIcons.chartLine,
                  title: l.diagnosticsLogging,
                  subtitle: l.diagnosticsLoggingBody,
                  value: settings.diagnosticLogging,
                  onChanged: (v) {
                    applyDiagnosticLogging(v);
                    settings.setDiagnosticLogging(v);
                  },
                ),
              ],
            ),
            SettingsGroup(
              title: l.diagnosticsLogs,
              children: <Widget>[
                if (logs.isEmpty)
                  Padding(
                    padding: const EdgeInsets.all(Tk.s4),
                    child: Text(
                      l.diagnosticsEmpty,
                      style: TextStyle(color: c.textSecondary),
                    ),
                  ),
                for (final log in logs)
                  SettingsRow(
                    icon: log.kind == 'session'
                        ? PsIcons.screencast
                        : PsIcons.scroll,
                    title: agentLogTitle(l, _asAgentLog(log)),
                    subtitle: agentLogDetail(l, _asAgentLog(log), now, locale),
                    onTap: () => _open(log),
                  ),
                if (logs.isNotEmpty)
                  SettingsRow(
                    icon: PsIcons.xCircle,
                    title: l.diagnosticsClear,
                    onTap: _clear,
                  ),
              ],
            ),
            SettingsGroup(
              title: l.diagnosticsTools,
              children: <Widget>[
                SettingsSwitch(
                  icon: PsIcons.scroll,
                  title: l.settingsInputLog,
                  subtitle: l.settingsInputLogBody,
                  value: settings.showInputLog,
                  onChanged: settings.setShowInputLog,
                ),
              ],
            ),
            SettingsGroup(
              title: l.settingsEngine,
              children: const <Widget>[EngineStatus()],
            ),
          ],
        ),
      ),
    );
  }

  AgentLog _asAgentLog(DiagnosticLog log) => AgentLog(
    id: log.id,
    kind: log.kind,
    started: log.started.millisecondsSinceEpoch ~/ 1000,
    ended: log.ended == null ? null : log.ended!.millisecondsSinceEpoch ~/ 1000,
    viewers: log.names,
    bytes: log.bytes,
  );

  String _report(String id) {
    final scope = AppScope.of(context);
    final hosts = scope.hosts.hosts;
    int count(Protocol p) => hosts.where((h) => h.protocol == p).length;
    return Diagnostics.instance.report(<String, Object?>{
      'App version': scope.updates?.displayVersion ?? '?',
      'Hosts':
          'RDP ${count(Protocol.rdp)}, VNC ${count(Protocol.vnc)}, '
          'SSH ${count(Protocol.ssh)}, SFTP ${count(Protocol.sftp)}',
    }, id: id);
  }

  /// One log, in the viewer the Server Log and Agent Logs use (Copy,
  /// Share and Save are there).
  Future<void> _open(DiagnosticLog log) async {
    final l = context.l10n;
    final locale = Localizations.localeOf(context).toString();
    final agentLog = _asAgentLog(log);
    unawaited(Diagnostics.instance.flush());
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => LogScreen(
          title: agentLogTitle(l, agentLog),
          intro: l.agentLogReadIntro(
            agentLogDetail(l, agentLog, DateTime.now(), locale),
          ),
          fetch: (_) async => _report(log.id),
          fileName: () => 'periscope-${log.id}',
          fileType: l.diagnosticsFileType,
          empty: (_) => l.diagnosticsEmpty,
        ),
      ),
    );
    if (mounted) setState(() {});
  }

  Future<void> _clear() async {
    final l = context.l10n;
    final messenger = ScaffoldMessenger.of(context);
    final go = await confirmAction(
      context,
      title: l.diagnosticsClearTitle,
      body: l.diagnosticsClearBody,
      action: l.diagnosticsClearAction,
    );
    if (!go || !mounted) return;
    Diagnostics.instance.clear();
    setState(() {});
    messenger.toast(l.diagnosticsCleared);
  }
}
