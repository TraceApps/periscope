import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../../app/app_scope.dart';
import '../../core/diagnostics.dart';
import '../../core/platform/save_file.dart';
import '../../core/theme/tokens.dart';
import '../../core/widgets/settings_widgets.dart';
import '../../l10n/l10n.dart';
import '../../src/rust/api/diagnostics.dart' as rust;
import '../hosts/model/host.dart';
import '../lock/app_lock.dart';
import '../settings/settings_screen.dart';

/// Keeps the Rust core's detail level in step with the setting.
void applyDiagnosticLogging(bool on) {
  Diagnostics.instance.enabled = on;
  rust.setDiagnosticLogging(enabled: on);
}

/// Troubleshooting: turns on Diagnostic Logging, and copies or saves what it
/// recorded for a bug report.
class DiagnosticsScreen extends StatelessWidget {
  const DiagnosticsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final settings = AppScope.of(context).settings;
    final c = PsColors.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(l.diagnosticsTitle)),
      body: ListenableBuilder(
        listenable: settings,
        builder: (context, _) => ListView(
          // Readable lines on a tablet or an unfolded foldable.
          padding: EdgeInsets.symmetric(
            horizontal: math.max(
              Tk.s4,
              (MediaQuery.sizeOf(context).width - 720) / 2,
            ),
            vertical: Tk.s4,
          ),
          children: <Widget>[
            Padding(
              padding: const EdgeInsets.fromLTRB(Tk.s1, 0, Tk.s1, Tk.s4),
              child: Text(
                l.diagnosticsIntro,
                style: Theme.of(context).textTheme.bodyMedium
                    ?.copyWith(color: c.textSecondary),
              ),
            ),
            SettingsGroup(
              footer: l.diagnosticsPrivacy,
              children: <Widget>[
                SettingsSwitch(
                  icon: Icons.bug_report_outlined,
                  title: l.diagnosticsLogging,
                  subtitle: l.diagnosticsLoggingBody,
                  value: settings.diagnosticLogging,
                  onChanged: (v) {
                    applyDiagnosticLogging(v);
                    settings.setDiagnosticLogging(v);
                  },
                ),
                // A phone's share sheet reaches email, messages and the
                // rest; a computer has Save and Copy for those.
                if (Platform.isAndroid || Platform.isIOS)
                  SettingsRow(
                    icon: Icons.share_outlined,
                    title: l.diagnosticsShare,
                    subtitle: l.diagnosticsShareBody,
                    onTap: () => _share(context),
                  ),
                SettingsRow(
                  icon: Icons.content_copy_outlined,
                  title: l.diagnosticsCopy,
                  subtitle: l.diagnosticsCopyBody,
                  onTap: () => _copy(context),
                ),
                SettingsRow(
                  icon: Icons.save_alt_outlined,
                  title: l.diagnosticsSave,
                  onTap: () => _save(context),
                ),
                SettingsRow(
                  icon: Icons.delete_outline,
                  title: l.diagnosticsClear,
                  onTap: () {
                    Diagnostics.instance.clear();
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(content: Text(l.diagnosticsCleared)),
                    );
                  },
                ),
              ],
            ),
            SettingsGroup(
              title: l.diagnosticsTools,
              children: <Widget>[
                SettingsSwitch(
                  icon: Icons.receipt_long_outlined,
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

  String _report(BuildContext context) {
    final scope = AppScope.of(context);
    final hosts = scope.hosts.hosts;
    int count(Protocol p) => hosts.where((h) => h.protocol == p).length;
    return Diagnostics.instance.report(<String, Object?>{
      'App version': scope.updates?.displayVersion ?? '?',
      'Hosts':
          'RDP ${count(Protocol.rdp)}, VNC ${count(Protocol.vnc)}, '
          'SSH ${count(Protocol.ssh)}, SFTP ${count(Protocol.sftp)}',
    });
  }

  Future<void> _copy(BuildContext context) async {
    final l = context.l10n;
    final messenger = ScaffoldMessenger.of(context);
    if (Diagnostics.instance.isEmpty) {
      messenger.showSnackBar(SnackBar(content: Text(l.diagnosticsEmpty)));
      return;
    }
    await Clipboard.setData(ClipboardData(text: _report(context)));
    messenger.showSnackBar(SnackBar(content: Text(l.diagnosticsCopied)));
  }

  String _fileName() =>
      'periscope-diagnostics-'
      '${DateFormat('yyyy-MM-dd-HHmm').format(DateTime.now())}.txt';

  /// Shares the log as a text file, so it arrives whole even where a
  /// message would cut it short.
  Future<void> _share(BuildContext context) async {
    final l = context.l10n;
    final messenger = ScaffoldMessenger.of(context);
    if (Diagnostics.instance.isEmpty) {
      messenger.showSnackBar(SnackBar(content: Text(l.diagnosticsEmpty)));
      return;
    }
    final report = _report(context);
    final file = File(
      '${(await getTemporaryDirectory()).path}${Platform.pathSeparator}'
      '${_fileName()}',
    );
    await file.writeAsString(report, flush: true);
    await leavingBriefly(
      () => SharePlus.instance.share(
        ShareParams(
          files: <XFile>[XFile(file.path, mimeType: 'text/plain')],
          subject: l.diagnosticsShareSubject,
        ),
      ),
    );
  }

  Future<void> _save(BuildContext context) async {
    final l = context.l10n;
    final messenger = ScaffoldMessenger.of(context);
    if (Diagnostics.instance.isEmpty) {
      messenger.showSnackBar(SnackBar(content: Text(l.diagnosticsEmpty)));
      return;
    }
    final name = _fileName();
    try {
      final saved = await saveFileAs(
        utf8.encode(_report(context)),
        name,
        mime: 'text/plain',
        typeLabel: l.diagnosticsFileType,
        extension: 'txt',
      );
      if (saved == null) return;
      messenger.showSnackBar(
        SnackBar(content: Text(l.diagnosticsSaved(saved))),
      );
    } catch (_) {
      messenger.showSnackBar(SnackBar(content: Text(l.diagnosticsSaveFailed)));
    }
  }
}
