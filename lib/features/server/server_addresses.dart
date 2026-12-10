import 'package:periscope/core/theme/ps_icons.g.dart';

import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/theme/tokens.dart';
import '../../l10n/l10n.dart';
import 'periscope_server.dart';
import '../../core/widgets/page_parts.dart';
import '../../core/widgets/dialog_motion.dart';

/// "Home" or "Remote": which of the server's two addresses is in use now.
/// Nothing when it has one address, where there is no choice to report.
class ServerAddressPill extends StatelessWidget {
  const ServerAddressPill(this.server, {super.key});
  final PeriscopeServer server;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: server,
      builder: (context, _) {
        if (!server.hasBothAddresses) return const SizedBox.shrink();
        final c = PsColors.of(context);
        final l = context.l10n;
        final home = server.onHome;
        return Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
          decoration: BoxDecoration(
            color: home ? c.accentMuted : c.surfaceHigh,
            borderRadius: BorderRadius.circular(99),
          ),
          child: Text(
            home ? l.serverAddressHome : l.serverAddressRemote,
            style: Theme.of(context).textTheme.labelSmall?.copyWith(
              color: home ? c.accent : c.textSecondary,
              fontWeight: FontWeight.w700,
            ),
          ),
        );
      },
    );
  }
}

/// The server's home and remote addresses, to change.
Future<void> showServerAddresses(
  BuildContext context,
  PeriscopeServer server,
) => showPsDialog<void>(
  context: context,
  builder: (_) => _AddressesDialog(server),
);

/// Whether [url] is plainly on a home network: plain http, a private or
/// link-local number, a ".local" or dotless name. Used only to guess which
/// field the address in use belongs in.
bool looksLikeHome(String url) {
  final uri = Uri.tryParse(url);
  final host = uri?.host ?? '';
  if (host.isEmpty) return false;
  if (host.endsWith('.local') || !host.contains('.')) return true;
  final p = host.split('.').map(int.tryParse).toList();
  if (p.length == 4 && p.every((x) => x != null)) {
    final a = p[0]!, b = p[1]!;
    return a == 10 ||
        (a == 172 && b >= 16 && b <= 31) ||
        (a == 192 && b == 168) ||
        (a == 169 && b == 254) ||
        a == 127;
  }
  return false;
}

class _AddressesDialog extends StatefulWidget {
  const _AddressesDialog(this.server);
  final PeriscopeServer server;

  @override
  State<_AddressesDialog> createState() => _AddressesDialogState();
}

class _AddressesDialogState extends State<_AddressesDialog> {
  late final TextEditingController _home;
  late final TextEditingController _remote;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    final s = widget.server.settings;
    final now = s.serverUrl ?? '';
    // Before there are two: the address in use goes where it belongs.
    final both = s.serverHomeUrl != null || s.serverRemoteUrl != null;
    _home = TextEditingController(
      text: both ? s.serverHomeUrl ?? '' : (looksLikeHome(now) ? now : ''),
    );
    _remote = TextEditingController(
      text: both ? s.serverRemoteUrl ?? '' : (looksLikeHome(now) ? '' : now),
    );
    _home.addListener(() => setState(() {}));
    _remote.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _home.dispose();
    _remote.dispose();
    super.dispose();
  }

  bool get _ready =>
      !_busy &&
      (_home.text.trim().isNotEmpty || _remote.text.trim().isNotEmpty);

  Future<void> _save() async {
    setState(() => _busy = true);
    await widget.server.setAddresses(home: _home.text, remote: _remote.text);
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    return AlertDialog(
      title: DialogTitle(l.serverAddressesTitle),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            LabeledField(
              label: l.serverAddressHomeLabel,
              child: TextField(
                controller: _home,
                keyboardType: TextInputType.url,
                autocorrect: false,
                decoration: InputDecoration(
                  hintText: l.serverAddressHomeHint,
                  prefixIcon: const Icon(PsIcons.house),
                ),
              ),
            ),
            const SizedBox(height: Tk.s3),
            LabeledField(
              label: l.serverAddressRemoteLabel,
              child: TextField(
                controller: _remote,
                keyboardType: TextInputType.url,
                autocorrect: false,
                decoration: InputDecoration(
                  hintText: l.serverAddressRemoteHint,
                  prefixIcon: const Icon(PsIcons.globe),
                ),
              ),
            ),
            const SizedBox(height: Tk.s4),
            Text(
              l.serverAddressHelp,
              style: Theme.of(context).textTheme.bodySmall
                  ?.copyWith(color: PsColors.of(context).textSecondary),
            ),
          ],
        ),
      ),
      actions: <Widget>[
        TextButton(
          onPressed: _busy ? null : () => Navigator.of(context).pop(),
          child: Text(l.commonCancel),
        ),
        FilledButton(
          onPressed: _ready ? () => unawaited(_save()) : null,
          child: Text(l.manageSave),
        ),
      ],
    );
  }
}
