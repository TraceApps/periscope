import 'dart:async';
import 'dart:convert';

import 'package:dartssh2/dartssh2.dart';
import 'package:flutter/material.dart';
import 'package:xterm/xterm.dart';

import '../../app/app_scope.dart';
import '../../core/theme/theme.dart';
import '../../core/theme/tokens.dart';
import '../../core/widgets/password_prompt.dart';
import '../../core/widgets/trust_dialog.dart';
import '../hosts/model/host.dart';
import '../files/files_screen.dart';
import '../sessions/session_manager.dart';
import 'known_hosts.dart';
import 'terminal_themes.dart';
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
  double _pinchBase = 13;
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
    final password = passwordOverride ?? await scope.vault.password(host.id);
    final identities = await scope.keys.identities(host.sshKeyId);
    if (!mounted) return;
    if (host.sshKeyId != null && identities == null) {
      // Deleted, or the keychain would not give it up. Say so rather than
      // failing over to a password prompt that looks unexplained.
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'The key for this host could not be loaded, so only the password will be tried.',
          ),
        ),
      );
    }

    final result = await _ssh.connect(
      host: host.address,
      port: host.port,
      username: username,
      knownHosts: _knownHosts,
      password: password,
      identities: identities,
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
        final accept = await showTrustDialog(
          context,
          title: 'Unknown Host Key',
          body:
              'Periscope has not connected to $ep before. Check that this '
              'matches the host\'s key before accepting it.',
          details: <(String, String)>[('Fingerprint', fp)],
          acceptLabel: 'Accept',
        );
        if (accept) {
          await _knownHosts.trust(ep, fp);
          if (mounted) await _connect(passwordOverride: passwordOverride);
        } else {
          _status('Host Key Rejected');
        }

      case SshHostKeyChanged(
        endpoint: final ep,
        expected: final was,
        actual: final now,
      ):
        final accept = await showTrustDialog(
          context,
          title: 'Host Key Changed',
          body:
              'The key for $ep is not the one previously accepted. This can '
              'mean the server was rebuilt, or that the connection is being '
              'intercepted. Only continue if you know why it changed.',
          details: <(String, String)>[('Previous', was), ('Now', now)],
          acceptLabel: 'Accept New Key',
          danger: true,
        );
        if (accept) {
          await _knownHosts.trust(ep, now);
          if (mounted) await _connect(passwordOverride: passwordOverride);
        } else {
          _status('Host Key Rejected');
        }

      case SshNeedsPassword(:final keyRejected):
        if (keyRejected) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text(
                'The server did not accept the key. Install it on the host '
                'from Settings, SSH Keys, or sign in with the password.',
              ),
            ),
          );
        }
        final entered = await _promptPassword();
        if (entered == null) {
          _status('Canceled');
          return;
        }
        if (mounted) await _connect(passwordOverride: entered);

      case SshClientOpen(:final client):
        // connect() always opens a shell; this is here for exhaustiveness.
        client.close();
        _status('Could not open a shell');

      case SshFailed(message: final m):
        _status(m);
    }
  }

  void _attach(SSHSession shell) {
    _terminal.onOutput = (data) => shell.write(utf8.encode(data));
    _terminal.onResize = (w, h, _, _) => shell.resizeTerminal(w, h);

    _stdoutSub = shell.stdout.listen(
      (data) => _terminal.write(terminalDecoder.convert(data)),
    );
    _stderrSub = shell.stderr.listen(
      (data) => _terminal.write(terminalDecoder.convert(data)),
    );

    shell.done.then((_) {
      if (!mounted) return;
      setState(() {
        _connected = false;
        _state = 'Session Closed';
      });
    });
  }

  Future<String?> _promptPassword() =>
      promptPassword(context, title: 'Password for ${widget.host.username}');

  @override
  Widget build(BuildContext context) {
    final settings = AppScope.of(context).settings;
    final colors = terminalColors(
      settings.terminalTheme,
      accent: PsColors.of(context).accent,
    );
    final c = PsColors.of(context);
    return Scaffold(
      backgroundColor: colors.background,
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
          IconButton(
            tooltip: 'Browse Files',
            icon: const Icon(Icons.folder_open_outlined),
            onPressed: () {
              // A tab of its own when this terminal is a tab; a new screen
              // when it was opened standalone.
              if (SessionFrame.maybeOf(context) != null) {
                AppScope.of(context).sessions
                    .open(widget.host, SessionKind.files);
              } else {
                Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => FilesScreen(host: widget.host),
                  ),
                );
              }
            },
          ),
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
        // Pinching changes the font size, as it does in any terminal app on a
        // phone, and the choice sticks.
        child: GestureDetector(
          onScaleStart: (_) => _pinchBase = settings.terminalFontSize,
          onScaleUpdate: (d) {
            if (d.pointerCount < 2) return;
            final size = (_pinchBase * d.scale)
                .clamp(8.0, 28.0)
                .roundToDouble();
            if (size != settings.terminalFontSize) {
              unawaited(settings.setTerminalFontSize(size));
            }
          },
          child: TerminalView(
            _terminal,
            controller: _controller,
            autofocus: true,
            theme: colors,
            textStyle: TerminalStyle(
              fontSize: settings.terminalFontSize,
              fontFamily: monoFont,
              fontFamilyFallback: const <String>['monospace'],
            ),
            backgroundOpacity: 1,
            padding: const EdgeInsets.all(Tk.s3),
          ),
        ),
      ),
    );
  }
}
