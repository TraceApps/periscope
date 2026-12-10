import 'package:periscope/core/theme/ps_icons.g.dart';
import 'package:flutter/material.dart';

import '../../core/widgets/adaptive.dart';
import '../server/manage/manage_common.dart';
import '../../core/theme/theme.dart';
import '../../core/theme/tokens.dart';
import '../../core/widgets/settings_widgets.dart';
import '../../core/widgets/trust_dialog.dart';
import '../terminal/known_hosts.dart';
import '../../l10n/l10n.dart';
import '../../core/widgets/page_parts.dart';
import '../../core/widgets/dialog_motion.dart';

/// SSH host keys and RDP certificates the user has accepted, each one
/// forgettable. Forgetting one means the next connection asks again, which is
/// the fix when a server was rebuilt and its old identity is in the way.
class TrustedIdentitiesScreen extends StatefulWidget {
  const TrustedIdentitiesScreen({super.key});

  @override
  State<TrustedIdentitiesScreen> createState() =>
      _TrustedIdentitiesScreenState();
}

class _TrustedIdentitiesScreenState extends State<TrustedIdentitiesScreen> {
  final KnownHosts _ssh = KnownHosts();
  final KnownHosts _rdp = KnownHosts.certificates();
  bool _loaded = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loaded = false;
      _error = null;
    });
    try {
      await Future.wait(<Future<void>>[_ssh.load(), _rdp.load()]);
      if (mounted) setState(() => _loaded = true);
    } catch (_) {
      if (mounted) setState(() => _error = context.l10n.commonSomethingWrong);
    }
  }

  Future<void> _forget(KnownHosts store, String endpoint) async {
    final go = await showPsDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: DialogTitle(context.l10n.trustedForgetTitle(endpoint)),
        content: Text(context.l10n.trustedForgetBody),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(context.l10n.commonCancel),
          ),
          FilledButton(
            style: dangerButtonStyle(ctx),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(context.l10n.trustedForget),
          ),
        ],
      ),
    );
    if (go != true) return;
    await store.forget(endpoint);
    if (mounted) setState(() {});
  }

  Widget _group(
    String title,
    IconData icon,
    KnownHosts store,
  ) {
    final c = PsColors.of(context);
    final entries = store.entries.entries.toList()
      ..sort((a, b) => a.key.compareTo(b.key));
    return SettingsGroup(
      title: title,
      children: entries.isEmpty
          ? <Widget>[
              SettingsRow(
                icon: icon,
                title: context.l10n.trustedNone,
                subtitle: context.l10n.trustedNoneBody,
              ),
            ]
          : <Widget>[
              for (final e in entries)
                SettingsRow(
                  icon: icon,
                  title: e.key,
                  below: SelectableText(
                    // Grouped for comparing by eye, as the web shows it.
                    formatFingerprint(e.value),
                    style: monoStyle(context, size: 12, color: c.textFaint),
                  ),
                  trailing: IconButton(
                    tooltip: context.l10n.trustedForget,
                    icon: const Icon(PsIcons.eraser, size: 20),
                    onPressed: () => _forget(store, e.key),
                  ),
                ),
            ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(context.l10n.settingsTrustedServers)),
      body: !_loaded
          ? LoadState(error: _error, onRetry: _load)
          : AdaptivePage(
              children: <Widget>[
                _group(
                  context.l10n.trustedSshKeys,
                  PsIcons.terminalWindow,
                  _ssh,
                ),
                _group(
                  context.l10n.trustedRdpCerts,
                  PsIcons.desktopTower,
                  _rdp,
                ),
              ],
            ),
    );
  }
}
