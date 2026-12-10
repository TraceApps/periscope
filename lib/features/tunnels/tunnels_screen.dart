import 'package:periscope/core/theme/ps_icons.g.dart';
import 'dart:io' show Platform;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../app/app_scope.dart';
import '../../l10n/l10n.dart';
import '../../core/widgets/adaptive.dart';
import '../../core/theme/theme.dart';
import '../../core/theme/tokens.dart';
import '../files/downloads.dart';
import '../hosts/model/host.dart';
import 'port_forward.dart';
import '../../core/widgets/pill_choice.dart';
import '../../core/widgets/toast.dart';
import '../../core/widgets/page_parts.dart';
import '../../core/widgets/spinner.dart';
import '../../core/widgets/dialog_motion.dart';

/// Saved port forwards on one SSH host, each started and stopped here.
class TunnelsScreen extends StatelessWidget {
  const TunnelsScreen({required this.hostId, super.key});

  final String hostId;

  @override
  Widget build(BuildContext context) {
    final scope = AppScope.of(context);
    return ListenableBuilder(
      listenable: Listenable.merge(<Listenable>[scope.hosts, scope.tunnels]),
      builder: (context, _) {
        final host = scope.hosts.hosts.where((h) => h.id == hostId).firstOrNull;
        if (host == null) return const Scaffold(body: SizedBox.shrink());
        return Scaffold(
          appBar: AppBar(title: Text(context.l10n.tunnelsTitle(host.label))),
          floatingActionButton: FloatingActionButton.extended(
            onPressed: () => _edit(context, host, null),
            icon: const Icon(PsIcons.plus),
            label: Text(context.l10n.tunnelsAdd),
          ),
          body: host.forwards.isEmpty
              ? const _Empty()
              // The cards side by side on a wide window, clear of the
              // floating button at the end.
              : AdaptivePage(
                  runSpacing: Tk.s3,
                  bottomPadding: 96,
                  footer: Text(
                    context.l10n.tunnelsIntro,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                  children: <Widget>[
                    for (final f in host.forwards)
                      _ForwardCard(host: host, forward: f),
                  ],
                ),
        );
      },
    );
  }
}

Future<void> _edit(
  BuildContext context,
  Host host,
  PortForward? existing,
) async {
  final scope = AppScope.of(context);
  final messenger = ScaffoldMessenger.of(context);
  final result = await showPsDialog<PortForward>(
    context: context,
    builder: (_) => _ForwardDialog(
      existing: existing,
      others: <PortForward>[
        for (final f in host.forwards)
          if (f != existing) f,
      ],
    ),
  );
  // Nothing changed: a running forward keeps running.
  if (result == null || result == existing) return;
  final wasRunning =
      existing != null && scope.tunnels.active(host, existing) != null;
  if (existing != null) await scope.tunnels.stop(host, existing);
  final forwards = <PortForward>[
    for (final f in host.forwards) f == existing ? result : f,
  ];
  if (existing == null && !forwards.contains(result)) forwards.add(result);
  final updated = host.copyWith(forwards: forwards);
  await scope.hosts.update(updated);
  // Edited while it ran: running again as it is now, not left stopped.
  if (wasRunning && context.mounted) {
    final problem = await scope.tunnels.start(context, updated, result);
    if (problem != null) {
      messenger.toast(problem, error: true);
    }
  }
}

/// What's wrong with [value] as a forward's target host, or null: a whole
/// address ("http://web", "db:5432") passes a not-empty check and then every
/// connection through the forward fails with no word why.
String? tunnelTargetProblem(String value, AppLocalizations l) {
  final v = value.trim();
  if (v.isEmpty) return l.editorRequired;
  if (v.contains(RegExp(r'\s'))) return l.tunnelsTargetNoSpaces;
  if (v.contains('://') || v.contains('/')) return l.tunnelsTargetNoScheme;
  // One colon is a port; an IPv6 address has more, or comes in brackets.
  final bracketed = v.startsWith('[') && v.endsWith(']');
  if (!bracketed && ':'.allMatches(v).length == 1) return l.tunnelsTargetNoPort;
  if (v.startsWith('[') && !bracketed) return l.tunnelsTargetNoPort;
  return null;
}

/// Whether listening on [port] here needs administrator rights (Linux and
/// Android keep ports below 1024 for root).
bool tunnelPortNeedsAdmin(int? port) =>
    port != null &&
    port > 0 &&
    port < 1024 &&
    (Platform.isLinux || Platform.isAndroid);

class _Empty extends StatelessWidget {
  const _Empty();

  @override
  Widget build(BuildContext context) {
    final c = PsColors.of(context);
    final t = Theme.of(context).textTheme;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(Tk.s6),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Icon(PsIcons.arrowsLeftRight, size: 40, color: c.textFaint),
            const SizedBox(height: Tk.s3),
            Text(context.l10n.tunnelsEmptyTitle, style: t.titleMedium),
            const SizedBox(height: Tk.s2),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Text(
                context.l10n.tunnelsEmptyBody,
                textAlign: TextAlign.center,
                style: t.bodyMedium?.copyWith(color: c.textSecondary),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

enum _ForwardAction { edit, delete }

class _ForwardCard extends StatefulWidget {
  const _ForwardCard({required this.host, required this.forward});

  final Host host;
  final PortForward forward;

  @override
  State<_ForwardCard> createState() => _ForwardCardState();
}

class _ForwardCardState extends State<_ForwardCard> {
  bool _busy = false;

  Future<void> _toggle(bool on) async {
    final tunnels = AppScope.of(context).tunnels;
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _busy = true);
    if (on) {
      final problem = await tunnels.start(context, widget.host, widget.forward);
      if (problem != null) {
        messenger.toast(problem, error: true);
      }
    } else {
      await tunnels.stop(widget.host, widget.forward);
    }
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final c = PsColors.of(context);
    final t = Theme.of(context).textTheme;
    final scope = AppScope.of(context);
    final running = scope.tunnels.active(widget.host, widget.forward);
    final f = widget.forward;

    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(Tk.s4, Tk.s3, Tk.s2, Tk.s3),
        child: Row(
          children: <Widget>[
            Container(
              padding: const EdgeInsets.symmetric(
                horizontal: Tk.s2,
                vertical: 2,
              ),
              decoration: BoxDecoration(
                color: c.accentMuted,
                borderRadius: BorderRadius.circular(Tk.radiusSm),
              ),
              child: Text(
                f.kind.label,
                style: Theme.of(context).textTheme.labelSmall?.copyWith(color: c.accent),
              ),
            ),
            const SizedBox(width: Tk.s3),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(f.summary, style: monoStyle(context, size: 13)),
                  const SizedBox(height: 2),
                  if (running == null)
                    Text(context.l10n.tunnelsStopped, style: t.bodySmall)
                  else
                    ListenableBuilder(
                      listenable: running,
                      builder: (context, _) => Text(
                        '${_where(running)}  ·  ${running.connections} '
                        '${running.connections == 1 ? 'connection' : 'connections'}  ·  '
                        '${formatBytes(running.bytesIn)} in, ${formatBytes(running.bytesOut)} out',
                        style: t.bodySmall?.copyWith(color: c.reachable),
                      ),
                    ),
                ],
              ),
            ),
            if (running != null && f.kind != ForwardKind.remote)
              IconButton(
                tooltip: context.l10n.tunnelsCopyAddress,
                icon: const Icon(PsIcons.copy, size: 18),
                onPressed: () => Clipboard.setData(
                  ClipboardData(text: '127.0.0.1:${running.boundPort}'),
                ),
              ),
            _busy
                ? const Padding(
                    padding: EdgeInsets.all(Tk.s3),
                    child: SizedBox(
                      width: 20,
                      height: 20,
                      child: PsSpinner(strokeWidth: 2),
                    ),
                  )
                : Switch(value: running != null, onChanged: _toggle),
            PopupMenuButton<_ForwardAction>(
              popUpAnimationStyle: AnimationStyle.noAnimation,
              icon: const Icon(PsIcons.dotsThreeVertical),
              tooltip: context.l10n.tunnelsActions,
              onSelected: (a) async {
                switch (a) {
                  case _ForwardAction.edit:
                    await _edit(context, widget.host, f);
                  case _ForwardAction.delete:
                    await scope.tunnels.stop(widget.host, f);
                    await scope.hosts.update(
                      widget.host.copyWith(
                        forwards: widget.host.forwards
                            .where((x) => x != f)
                            .toList(),
                      ),
                    );
                }
              },
              itemBuilder: (_) => <PopupMenuEntry<_ForwardAction>>[
                PopupMenuItem(
                  value: _ForwardAction.edit,
                  child: Text(context.l10n.commonEdit),
                ),
                PopupMenuItem(
                  value: _ForwardAction.delete,
                  child: Text(
                    context.l10n.commonDelete,
                    style: TextStyle(color: PsColors.of(context).danger),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  static String _where(ActiveForward running) => switch (running.spec.kind) {
    ForwardKind.remote => tr.tunnelsListeningServer,
    _ => tr.tunnelsListeningLocal('${running.boundPort}'),
  };
}

class _ForwardDialog extends StatefulWidget {
  const _ForwardDialog({this.existing, this.others = const <PortForward>[]});

  final PortForward? existing;

  /// The host's other forwards: one just like them is refused.
  final List<PortForward> others;

  @override
  State<_ForwardDialog> createState() => _ForwardDialogState();
}

class _ForwardDialogState extends State<_ForwardDialog> {
  final _form = GlobalKey<FormState>();
  late ForwardKind _kind = widget.existing?.kind ?? ForwardKind.local;
  late final TextEditingController _listen = TextEditingController(
    text: widget.existing == null ? '' : '${widget.existing!.listenPort}',
  );
  late final TextEditingController _host = TextEditingController(
    text: widget.existing?.targetHost ?? 'localhost',
  );
  late final TextEditingController _port = TextEditingController(
    text: (widget.existing?.targetPort ?? 0) == 0
        ? ''
        : '${widget.existing!.targetPort}',
  );

  @override
  void dispose() {
    _listen.dispose();
    _host.dispose();
    _port.dispose();
    super.dispose();
  }

  String? _portValidator(String? v) {
    final n = int.tryParse(v?.trim() ?? '');
    return n == null || n < 1 || n > 65535 ? '1 to 65535' : null;
  }

  PortForward _made() => PortForward(
    kind: _kind,
    listenPort: int.parse(_listen.text.trim()),
    targetHost: _kind == ForwardKind.dynamic
        ? 'localhost'
        : _bare(_host.text.trim()),
    targetPort: _kind == ForwardKind.dynamic
        ? 0
        : int.parse(_port.text.trim()),
  );

  /// An IPv6 address as a socket takes it, without its brackets.
  static String _bare(String host) =>
      host.startsWith('[') && host.endsWith(']')
      ? host.substring(1, host.length - 1)
      : host;

  bool _duplicate = false;

  void _save() {
    setState(() => _duplicate = false);
    if (!_form.currentState!.validate()) return;
    final made = _made();
    if (widget.others.contains(made)) {
      setState(() => _duplicate = true);
      return;
    }
    Navigator.of(context).pop(made);
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final help = switch (_kind) {
      ForwardKind.local => context.l10n.tunnelsLocalBody,
      ForwardKind.remote => context.l10n.tunnelsRemoteBody,
      ForwardKind.dynamic => context.l10n.tunnelsDynamicBody,
    };
    return AlertDialog(
      title: DialogTitle(widget.existing == null
            ? context.l10n.tunnelsAdd
            : context.l10n.tunnelsEditTitle),
      content: DialogWidth(
        child: Form(
          key: _form,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                PillChoice<ForwardKind>(
                  options: <PillOption<ForwardKind>>[
                    for (final k in ForwardKind.values)
                      PillOption<ForwardKind>(k, k.label),
                  ],
                  value: _kind,
                  onChanged: (s) => setState(() => _kind = s),
                ),
                const SizedBox(height: Tk.s2),
                Text(help, style: t.bodySmall),
                const SizedBox(height: Tk.s3),
                LabeledField(label: _kind == ForwardKind.remote
                        ? context.l10n.tunnelsPortServer
                        : context.l10n.tunnelsPortDevice, child: TextFormField(
                  controller: _listen,
                  keyboardType: TextInputType.number,
                  decoration: InputDecoration(
                  ),
                  validator: _portValidator,
                  onChanged: (_) => setState(() => _duplicate = false),
                )),
                // Listening here below 1024: said before it fails with
                // "Permission denied".
                if (_kind != ForwardKind.remote &&
                    tunnelPortNeedsAdmin(int.tryParse(_listen.text.trim())))
                  Padding(
                    padding: const EdgeInsets.only(top: Tk.s1),
                    child: Text(context.l10n.tunnelsLowPort, style: t.bodySmall),
                  ),
                if (_kind != ForwardKind.dynamic) ...<Widget>[
                  const SizedBox(height: Tk.s3),
                  LabeledField(label: context.l10n.tunnelsTargetHost, child: TextFormField(
                    controller: _host,
                    autocorrect: false,
                    decoration: InputDecoration(
                    ),
                    validator: (v) => tunnelTargetProblem(v ?? '', context.l10n),
                  )),
                  const SizedBox(height: Tk.s3),
                  LabeledField(label: context.l10n.tunnelsTargetPort, child: TextFormField(
                    controller: _port,
                    keyboardType: TextInputType.number,
                    decoration: InputDecoration(
                    ),
                    validator: _portValidator,
                  )),
                ],
                if (_duplicate)
                  Padding(
                    padding: const EdgeInsets.only(top: Tk.s3),
                    child: Text(
                      context.l10n.tunnelsDuplicate,
                      style: t.bodySmall?.copyWith(
                        color: PsColors.of(context).danger,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
      actions: <Widget>[
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(context.l10n.commonCancel),
        ),
        FilledButton(onPressed: _save, child: Text(context.l10n.editorSave)),
      ],
    );
  }
}
