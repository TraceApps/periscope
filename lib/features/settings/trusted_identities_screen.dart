import 'package:flutter/material.dart';

import '../../core/theme/theme.dart';
import '../../core/theme/tokens.dart';
import '../../core/widgets/settings_widgets.dart';
import '../../core/widgets/trust_dialog.dart';
import '../terminal/known_hosts.dart';
import '../../l10n/l10n.dart';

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

  @override
  void initState() {
    super.initState();
    Future.wait(<Future<void>>[_ssh.load(), _rdp.load()]).then((_) {
      if (mounted) setState(() => _loaded = true);
    });
  }

  Future<void> _forget(KnownHosts store, String endpoint) async {
    final go = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(context.l10n.trustedForgetTitle(endpoint)),
        content: Text(context.l10n.trustedForgetBody),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(context.l10n.commonCancel),
          ),
          FilledButton(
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
    KnownHosts store, {
    required bool hex,
  }) {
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
                    hex ? formatFingerprint(e.value) : e.value,
                    style: monoStyle(context, size: 11, color: c.textFaint),
                  ),
                  trailing: IconButton(
                    tooltip: context.l10n.trustedForget,
                    icon: const Icon(Icons.delete_outline, size: 20),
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
          ? const Center(child: CircularProgressIndicator())
          : Align(
              alignment: Alignment.topCenter,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 720),
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(
                    Tk.s4,
                    Tk.s3,
                    Tk.s4,
                    Tk.s7,
                  ),
                  children: <Widget>[
                    _group(
                      context.l10n.trustedSshKeys,
                      Icons.terminal_rounded,
                      _ssh,
                      hex: false,
                    ),
                    _group(
                      context.l10n.trustedRdpCerts,
                      Icons.desktop_windows_outlined,
                      _rdp,
                      hex: true,
                    ),
                  ],
                ),
              ),
            ),
    );
  }
}
