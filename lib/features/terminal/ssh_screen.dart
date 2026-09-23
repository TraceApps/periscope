import 'dart:async';
import 'dart:convert';

import 'package:dartssh2/dartssh2.dart';
import 'package:flutter/material.dart';
import 'package:xterm/xterm.dart';

import '../../app/app_scope.dart';
import '../../core/theme/theme.dart';
import '../../core/theme/tokens.dart';
import '../hosts/model/host.dart';
import 'known_hosts.dart';
import 'ssh_client_service.dart';

class SshScreen extends StatefulWidget {
  const SshScreen({required this.host, super.key});

  final Host host;

  @override
  State<SshScreen> createState() => _SshScreenState();
}

class _SshScreenState extends State<SshScreen> {
  final Terminal _terminal = Terminal(maxLines: 8000);
  final TerminalController _controller = TerminalController();
  final KnownHosts _knownHosts = KnownHosts();
  final SshClientService _ssh = const SshClientService();

  SSHClient? _client;
  SSHSession? _shell;
  StreamSubscription<void>? _stdoutSub;
  StreamSubscription<void>? _stderrSub;

  String _state = 'Connecting';
  bool _connected = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _connect());
  }

  @override
  void dispose() {
    _stdoutSub?.cancel();
    _stderrSub?.cancel();
    _shell?.close();
    _client?.close();
    _controller.dispose();
    super.dispose();
  }

  void _status(String s) {
    if (mounted) setState(() => _state = s);
  }

  Future<void> _connect({String? passwordOverride}) async {
    final scope = AppScope.of(context);
    final host = widget.host;

    final username = host.username;
    if (username == null || username.isEmpty) {
      _status('No username set for this host');
      return;
    }

    _status('Connecting');
    final password =
        passwordOverride ?? await scope.vault.password(host.id);

    final result = await _ssh.connect(
      host: host.address,
      port: host.port,
      username: username,
      knownHosts: _knownHosts,
      password: password,
      columns: _terminal.viewWidth,
      rows: _terminal.viewHeight,
    );

    if (!mounted) return;

    switch (result) {
      case SshConnected(client: final client, shell: final shell):
        _client = client;
        _shell = shell;
        _attach(shell);
        await scope.hosts.markConnected(host.id);
        _status('Connected');
        if (mounted) setState(() => _connected = true);

      case SshHostKeyUnknown(endpoint: final ep, fingerprint: final fp):
        final accept = await _confirmHostKey(
          title: 'Unknown host key',
          body:
              'Periscope has not connected to $ep before. Accept this key?',
          fingerprint: fp,
        );
        if (accept == true) {
          await _knownHosts.trust(ep, fp);
          if (mounted) await _connect(passwordOverride: passwordOverride);
        } else {
          _status('Host key rejected');
        }

      case SshHostKeyChanged(
        endpoint: final ep,
        expected: final was,
        actual: final now,
      ):
        final accept = await _confirmHostKey(
          title: 'Host key CHANGED',
          body:
              'The key for $ep is not the one previously accepted. This can '
              'mean the server was rebuilt, or that the connection is being '
              'intercepted. Only continue if you know why it changed.',
          fingerprint: 'was  $was\nnow  $now',
          danger: true,
        );
        if (accept == true) {
          await _knownHosts.trust(ep, now);
          if (mounted) await _connect(passwordOverride: passwordOverride);
        } else {
          _status('Host key rejected');
        }

      case SshNeedsPassword():
        final entered = await _promptPassword();
        if (entered == null) {
          _status('Cancelled');
          return;
        }
        if (mounted) await _connect(passwordOverride: entered);

      case SshFailed(message: final m):
        _status(m);
    }
  }

  void _attach(SSHSession shell) {
    _terminal.onOutput = (data) => shell.write(utf8.encode(data));
    _terminal.onResize = (w, h, _, _) => shell.resizeTerminal(w, h);

    _stdoutSub = shell.stdout
        .listen((data) => _terminal.write(terminalDecoder.convert(data)));
    _stderrSub = shell.stderr
        .listen((data) => _terminal.write(terminalDecoder.convert(data)));

    shell.done.then((_) {
      if (!mounted) return;
      setState(() {
        _connected = false;
        _state = 'Session closed';
      });
    });
  }

  Future<bool?> _confirmHostKey({
    required String title,
    required String body,
    required String fingerprint,
    bool danger = false,
  }) {
    final c = PsColors.of(context);
    return showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Row(
          children: <Widget>[
            Icon(
              danger ? Icons.warning_amber_rounded : Icons.key_outlined,
              color: danger ? c.danger : c.textSecondary,
              size: 20,
            ),
            const SizedBox(width: Tk.s2),
            Expanded(child: Text(title)),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(body, style: Theme.of(ctx).textTheme.bodyMedium),
            const SizedBox(height: Tk.s3),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(Tk.s3),
              decoration: BoxDecoration(
                color: c.mono,
                borderRadius: BorderRadius.circular(Tk.radius),
                border: Border.all(color: c.border),
              ),
              child: SelectableText(
                fingerprint,
                style: monoStyle(ctx, size: 11.5),
              ),
            ),
          ],
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: danger
                ? FilledButton.styleFrom(backgroundColor: c.danger)
                : null,
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(danger ? 'Accept new key' : 'Accept'),
          ),
        ],
      ),
    );
  }

  Future<String?> _promptPassword() {
    final controller = TextEditingController();
    return showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Password for ${widget.host.username}'),
        content: TextField(
          controller: controller,
          obscureText: true,
          autofocus: true,
          decoration: const InputDecoration(labelText: 'Password'),
          onSubmitted: (v) => Navigator.of(ctx).pop(v),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(controller.text),
            child: const Text('Connect'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = PsColors.of(context);
    return Scaffold(
      backgroundColor: c.mono,
      appBar: AppBar(
        backgroundColor: c.canvas,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(widget.host.label),
            Text(
              '${widget.host.username}@${widget.host.endpoint}',
              style: monoStyle(context, size: 11, color: c.textFaint),
            ),
          ],
        ),
        actions: <Widget>[
          Padding(
            padding: const EdgeInsets.only(right: Tk.s4),
            child: Row(
              children: <Widget>[
                Container(
                  width: 7,
                  height: 7,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: _connected ? c.reachable : c.textFaint,
                  ),
                ),
                const SizedBox(width: Tk.s2),
                Text(_state, style: Theme.of(context).textTheme.bodySmall),
              ],
            ),
          ),
        ],
      ),
      body: SafeArea(
        child: TerminalView(
          _terminal,
          controller: _controller,
          autofocus: true,
          backgroundOpacity: 0,
          padding: const EdgeInsets.all(Tk.s3),
        ),
      ),
    );
  }
}
