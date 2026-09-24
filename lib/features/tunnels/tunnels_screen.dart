import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../app/app_scope.dart';
import '../../core/theme/theme.dart';
import '../../core/theme/tokens.dart';
import '../files/downloads.dart';
import '../hosts/model/host.dart';
import 'port_forward.dart';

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
          appBar: AppBar(title: Text('Port Forwards on ${host.label}')),
          floatingActionButton: FloatingActionButton.extended(
            onPressed: () => _edit(context, host, null),
            icon: const Icon(Icons.add),
            label: const Text('Add Forward'),
          ),
          body: host.forwards.isEmpty
              ? const _Empty()
              : ListView(
                  padding: const EdgeInsets.fromLTRB(Tk.s4, Tk.s2, Tk.s4, 96),
                  children: <Widget>[
                    for (final f in host.forwards) ...<Widget>[
                      _ForwardCard(host: host, forward: f),
                      const SizedBox(height: Tk.s3),
                    ],
                    Padding(
                      padding: const EdgeInsets.only(top: Tk.s2),
                      child: Text(
                        'Forwards run while Periscope is open, and listen on '
                        'this device only, never the network around it.',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ),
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
  final result = await showDialog<PortForward>(
    context: context,
    builder: (_) => _ForwardDialog(existing: existing),
  );
  if (result == null) return;
  if (existing != null) await scope.tunnels.stop(host, existing);
  final forwards = <PortForward>[
    for (final f in host.forwards) f == existing ? result : f,
  ];
  if (existing == null && !forwards.contains(result)) forwards.add(result);
  await scope.hosts.update(host.copyWith(forwards: forwards));
}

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
            Icon(Icons.alt_route, size: 40, color: c.textFaint),
            const SizedBox(height: Tk.s3),
            Text('No forwards yet', style: t.titleMedium),
            const SizedBox(height: Tk.s2),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Text(
                'Reach a service on the far side of this host as if it were '
                'running here: a web admin page, a database, a VNC server '
                'that only listens on localhost.',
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
        messenger.showSnackBar(SnackBar(content: Text(problem)));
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
                borderRadius: BorderRadius.circular(6),
              ),
              child: Text(
                f.kind.label,
                style: monoStyle(context, size: 11, color: c.accent),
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
                    Text('Stopped', style: t.bodySmall)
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
                tooltip: 'Copy Address',
                icon: const Icon(Icons.copy, size: 18),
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
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                  )
                : Switch(value: running != null, onChanged: _toggle),
            PopupMenuButton<_ForwardAction>(
              tooltip: 'Forward Actions',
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
              itemBuilder: (_) => const <PopupMenuEntry<_ForwardAction>>[
                PopupMenuItem(value: _ForwardAction.edit, child: Text('Edit')),
                PopupMenuItem(
                  value: _ForwardAction.delete,
                  child: Text('Delete'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  static String _where(ActiveForward running) => switch (running.spec.kind) {
    ForwardKind.remote => 'Listening on the server',
    _ => 'Listening on 127.0.0.1:${running.boundPort}',
  };
}

class _ForwardDialog extends StatefulWidget {
  const _ForwardDialog({this.existing});

  final PortForward? existing;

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

  void _save() {
    if (!_form.currentState!.validate()) return;
    Navigator.of(context).pop(
      PortForward(
        kind: _kind,
        listenPort: int.parse(_listen.text.trim()),
        targetHost: _kind == ForwardKind.dynamic
            ? 'localhost'
            : _host.text.trim(),
        targetPort: _kind == ForwardKind.dynamic
            ? 0
            : int.parse(_port.text.trim()),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final help = switch (_kind) {
      ForwardKind.local =>
        'A port on this device reaches the target as seen from the server. '
            'The usual way to reach something behind it.',
      ForwardKind.remote =>
        'A port on the server reaches the target as seen from this device. '
            'Useful for showing the server something running here.',
      ForwardKind.dynamic =>
        'A SOCKS proxy on this device. Point a browser at it and everything '
            'it loads goes out through the server.',
    };
    return AlertDialog(
      title: Text(widget.existing == null ? 'Add Forward' : 'Edit Forward'),
      content: SizedBox(
        width: 440,
        child: Form(
          key: _form,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                SegmentedButton<ForwardKind>(
                  segments: <ButtonSegment<ForwardKind>>[
                    for (final k in ForwardKind.values)
                      ButtonSegment<ForwardKind>(
                        value: k,
                        label: Text(k.label),
                      ),
                  ],
                  selected: <ForwardKind>{_kind},
                  showSelectedIcon: false,
                  onSelectionChanged: (s) => setState(() => _kind = s.first),
                ),
                const SizedBox(height: Tk.s2),
                Text(help, style: t.bodySmall),
                const SizedBox(height: Tk.s3),
                TextFormField(
                  controller: _listen,
                  keyboardType: TextInputType.number,
                  decoration: InputDecoration(
                    labelText: _kind == ForwardKind.remote
                        ? 'Port on the Server'
                        : 'Port on This Device',
                  ),
                  validator: _portValidator,
                ),
                if (_kind != ForwardKind.dynamic) ...<Widget>[
                  const SizedBox(height: Tk.s3),
                  TextFormField(
                    controller: _host,
                    autocorrect: false,
                    decoration: const InputDecoration(labelText: 'Target Host'),
                    validator: (v) =>
                        (v == null || v.trim().isEmpty) ? 'Required' : null,
                  ),
                  const SizedBox(height: Tk.s3),
                  TextFormField(
                    controller: _port,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(labelText: 'Target Port'),
                    validator: _portValidator,
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
      actions: <Widget>[
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(onPressed: _save, child: const Text('Save')),
      ],
    );
  }
}
