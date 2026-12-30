import 'package:periscope/core/theme/ps_icons.g.dart';
import 'dart:async';
import 'dart:convert';

import 'package:dartssh2/dartssh2.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:xterm/xterm.dart';

import '../../app/app_scope.dart';
import '../../core/widgets/sign_in_prompt.dart';
import '../../core/widgets/toast.dart';
import '../../core/platform/full_screen_button.dart';
import '../../core/settings/settings_store.dart' show SettingsStore;
import '../../core/theme/theme.dart';
import '../../core/theme/tokens.dart';
import '../../core/widgets/password_prompt.dart';
import '../../core/widgets/trust_dialog.dart';
import '../hosts/model/host.dart';
import '../lock/app_lock.dart';
import '../files/files_screen.dart';
import '../sessions/session_manager.dart';
import 'known_hosts.dart';
import 'terminal_themes.dart';
import 'ssh_agent.dart';
import 'ssh_client_service.dart';
import 'ssh_connect_flow.dart';
import '../../l10n/l10n.dart';
import '../wake/mac_learning.dart';
import 'terminal_folder.dart';
import '../hosts/model/host_os.dart';
import '../hosts/os_detection.dart';
import '../wake/mac_lookup.dart';
import 'snippets_sheet.dart';
import 'terminal_ended_bar.dart';
import 'terminal_key_bar.dart';
import 'terminal_search.dart';
import 'terminal_search_bar.dart';
import 'terminal_tool_bar.dart';
import '../../core/platform/keep_alive.dart';
import '../../core/platform/hardware_keyboard_state.dart';
import '../previews/preview_store.dart';
import '../power/power_sheet.dart';
import '../hosts/ui/host_editor.dart';
import '../session/widgets/session_overlay.dart';
import '../wake/wake_dialog.dart';

/// The visible screen of [terminal] as plain text, for a host card: its
/// last [maxLines] lines with anything after the last written line left
/// off. Null when the screen is blank.
@visibleForTesting
String? terminalSnapshot(Terminal terminal, {int maxLines = 14}) {
  final buffer = terminal.buffer;
  final start = (buffer.height - terminal.viewHeight).clamp(0, buffer.height);
  final lines = <String>[
    for (var i = start; i < buffer.height; i++)
      buffer.lines[i].getText().trimRight(),
  ];
  while (lines.isNotEmpty && lines.last.isEmpty) {
    lines.removeLast();
  }
  if (lines.isEmpty) return null;
  return lines
      .skip(lines.length > maxLines ? lines.length - maxLines : 0)
      .join('\n');
}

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

  /// The host this one is reached through, signed in once and kept across
  /// retries (a trusted key, a typed password) until the terminal closes.
  SSHClient? _jump;
  SSHSession? _shell;

  /// A password typed here that signed in, kept in memory until this
  /// terminal closes (never saved): reconnecting after a drop uses it
  /// rather than asking again on every try, as the web terminal does.
  String? _typedPassword;

  /// What was saved for the host when [_typedPassword] was typed: a
  /// different one saved since (Edit Host, from the ended bar) is the
  /// newer word and takes its place.
  String? _savedWhenTyped;

  /// Each call of [_connect] has its number; one overtaken by a later call
  /// (Reconnect pressed during Wake and Connect, Cancel while it tries)
  /// lets go of whatever it opened instead of leaving it signed in.
  int _connectCall = 0;

  /// Reconnect was pressed: once in, a later drop gets its tries anew.
  bool _askedToReconnect = false;
  AppLock? _lock;
  StreamSubscription<void>? _stdoutSub;
  StreamSubscription<void>? _stderrSub;

  final TerminalModifiers _modifiers = TerminalModifiers();

  late String _state = tr.sshConnecting;

  /// Why the connection could not be made; shown over the terminal with a
  /// way to try again. Null while connecting or connected.
  String? _failure;

  /// The failure as the library reported it, behind Details.
  String? _technical;

  /// It failed without an answer, so Wake and Connect is offered.
  bool _unreachable = false;
  double _pinchBase = 13;
  bool _connected = false;

  /// It has been in at least once: a later end is "disconnected", not
  /// "couldn't connect", and the terminal stays in sight while it retries.
  bool _everConnected = false;

  // A dropped connection (not an exit) signs in again by itself, as the web
  // terminal's: three times at most, 2, 4 then 8 s apart, counted down in a
  // note; a session that stays up half a minute starts the count again.
  static const int _maxReconnects = 3;
  int _reconnectAttempts = 0;
  bool _retrying = false;
  DateTime? _readyAt;
  Timer? _reconnectTimer;

  /// Where the screen is kept for the host card, once output settles.
  PreviewStore? _previews;
  Timer? _previewTimer;

  /// The shell's folder, when it reports it (OSC 7), so Files can open
  /// there.
  String? _folder;

  // Find in the terminal: the bar, what it looks for, and where the view is
  // scrolled to show the current match.
  late final TerminalSearch _search = TerminalSearch(
    terminal: _terminal,
    controller: _controller,
  )..addListener(_revealMatch);
  bool _searchOpen = false;
  final TextEditingController _searchField = TextEditingController();
  final FocusNode _searchFocus = FocusNode();
  final FocusNode _terminalFocus = FocusNode();
  final GlobalKey<TerminalViewState> _terminalKey =
      GlobalKey<TerminalViewState>();
  final ScrollController _scroll = ScrollController();
  Timer? _searchRefresh;
  TerminalMatch? _revealed;
  TerminalTheme? _searchTheme;

  @override
  void initState() {
    super.initState();
    HardwareKeyboardState.instance.addListener(_rebuild);
    WidgetsBinding.instance.addPostFrameCallback((_) => _connect());
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _previews = AppScope.of(context).previews;
    final lock = AppScope.of(context).lock;
    if (!identical(lock, _lock)) {
      _lock?.removeListener(_onLock);
      _lock = lock?..addListener(_onLock);
    }
  }

  /// The app locked: a typed password isn't kept past that.
  void _onLock() {
    if (_lock?.locked ?? false) _typedPassword = null;
  }

  /// The connection and the host it goes through, let go of once a
  /// session is over for good (an exit, the tries used up, Cancel, the tab
  /// closed): Reconnect makes its own, and one left open would stay signed
  /// in.
  void _letGo() {
    final client = _client;
    final jump = _jump;
    _client = null;
    _jump = null;
    if (client == null) {
      jump?.close();
    } else {
      client.close();
      // After the connection through it has closed, not under it.
      if (jump != null) unawaited(client.done.whenComplete(jump.close));
    }
  }

  /// Keeps the terminal's screen for the host card: a few seconds after
  /// output stops, rather than on every byte, and once more on closing.
  void _schedulePreview() {
    _previewTimer?.cancel();
    _previewTimer = Timer(const Duration(seconds: 4), _savePreview);
  }

  void _savePreview() {
    _previewTimer?.cancel();
    final previews = _previews;
    if (previews == null || widget.host.id.startsWith('quick:')) return;
    final text = terminalSnapshot(_terminal);
    if (text != null) unawaited(previews.saveText(widget.host.id, text));
  }

  @override
  void dispose() {
    if (_connected) _savePreview();
    _previewTimer?.cancel();
    _reconnectTimer?.cancel();
    _searchRefresh?.cancel();
    _search.dispose();
    _searchField.dispose();
    _searchFocus.dispose();
    _terminalFocus.dispose();
    _scroll.dispose();
    _stdoutSub?.cancel();
    _stderrSub?.cancel();
    _shell?.close();
    _letGo();
    _controller.dispose();
    _modifiers.dispose();
    HardwareKeyboardState.instance.removeListener(_rebuild);
    _lock?.removeListener(_onLock);
    super.dispose();
  }

  /// Asks the machine for its own MAC address, so Wake-on-LAN works for it
  /// without anyone looking the address up.
  Future<void> _learnMac(SSHClient client) async {
    final scope = AppScope.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final l = context.l10n;
    final host = scope.hosts.hosts
        .where((h) => h.id == widget.host.id)
        .firstOrNull;
    if (host == null || host.canWake) return;
    final String? mac;
    try {
      mac = await macOverSsh(client);
    } on Object {
      // The connection went while asking (a drop): learned next time.
      return;
    }
    if (mac == null || !mounted) return;
    final updated = host.copyWith(macAddress: mac);
    await scope.hosts.update(updated);
    await shareMacWithSameMachine(scope, updated);
    messenger.showPsSnackBar(
      SnackBar(content: Text(l.wakeLearnedMac(host.label))),
    );
  }

  /// Asks the machine what it runs, for its card and its settings.
  Future<void> _learnOs(SSHClient client) async {
    final scope = AppScope.of(context);
    final HostOs? os;
    try {
      os = await osOverSsh(client);
    } on Object {
      // The connection went while asking (a drop): learned next time.
      return;
    }
    if (os == null || !mounted) return;
    final host = scope.hosts.hosts
        .where((h) => h.id == widget.host.id)
        .firstOrNull;
    if (host != null) await saveHostOs(scope, host, os);
  }

  void _status(String s) {
    if (mounted) setState(() => _state = s);
  }

  void _fail(
    String s, {
    String? technical,
    bool unreachable = false,
    bool network = false,
  }) {
    // Still out of reach while reconnecting: the next try may find it. Out
    // of tries: lost, as the web says, with the last try's reason behind
    // Details.
    if (_retrying && network) {
      if (_scheduleRetry()) return;
      technical = [s, ?technical].join('\n');
      s = tr.sessionConnectionLost;
    }
    _retrying = false;
    // Ended: the connection and the host it went through are let go of
    // (Reconnect and Try Again make their own).
    _letGo();
    if (mounted) {
      setState(() {
        _state = s;
        _failure = s;
        _technical = technical;
        _unreachable = unreachable;
      });
    }
  }

  /// Wakes the machine, waits for it to answer, then connects again.
  Future<void> _wakeAndConnect() async {
    final go = await wakeAndWaitFor(context, _host);
    if (go && mounted) await _connect();
  }

  /// The host as it is now, not as it was when the tab opened, so a fix
  /// made through Edit Host (the address, a port) applies on Try Again.
  Host get _host =>
      AppScope.of(context).hosts.hosts
          .where((h) => h.id == widget.host.id)
          .firstOrNull ??
      widget.host;

  Future<void> _connect({String? passwordOverride}) async {
    final call = ++_connectCall;
    bool overtaken() => call != _connectCall;
    final scope = AppScope.of(context);
    final host = _host;

    final username = host.username;
    if (username == null || username.isEmpty) {
      _fail(tr.sshNoUsername);
      return;
    }

    if (mounted) setState(() => _failure = null);
    // While it reconnects, the note keeps its own words.
    if (!_retrying) _status(tr.sshConnecting);
    final saved = await scope.vault.password(host.id);
    // The typed one, unless a different one has been saved since.
    if (_typedPassword != null && saved != _savedWhenTyped) {
      _typedPassword = null;
    }
    final password = passwordOverride ?? _typedPassword ?? saved;
    final identities = await scope.keys.identities(host.sshKeyId);
    final agent = host.forwardAgent
        ? PeriscopeAgent(await scope.keys.agentKeys(), onSigned: _agentSigned)
        : null;
    if (!mounted || overtaken()) return;
    if (host.sshKeyId != null && identities == null) {
      // Deleted, or the keychain would not give it up. Say so rather than
      // failing over to a password prompt that looks unexplained.
      ScaffoldMessenger.of(context)
          .showPsSnackBar(SnackBar(content: Text(tr.sshKeyUnloadable)));
    }

    // Through the host's Connect Through, when it has one.
    var jump = _jump;
    if (host.jumpHostId != null && (jump == null || jump.isClosed)) {
      final (reached, opened) = await openJumpFor(context, host);
      if (!mounted || overtaken()) {
        opened?.close();
        return;
      }
      if (!reached) {
        _fail(tr.sshJumpFailed);
        return;
      }
      jump = _jump = opened;
    }

    final result = await _ssh.connect(
      via: jump,
      onPrompt: (request) async => mounted
          ? promptSignIn(context, host: host.label, request: request)
          : null,
      host: host.address,
      port: host.port,
      username: username,
      knownHosts: _knownHosts,
      password: password,
      identities: identities,
      agent: agent,
      columns: _terminal.viewWidth,
      rows: _terminal.viewHeight,
    );

    if (!mounted || overtaken()) {
      // Closed while connecting, or overtaken by a later try: a session
      // opened for nobody must not stay signed in on the server.
      if (result is SshConnected) {
        result.shell.close();
        result.client.close();
      }
      return;
    }

    switch (result) {
      case SshConnected(client: final client, shell: final shell):
        _client = client;
        _shell = shell;
        if (passwordOverride != null) {
          _typedPassword = passwordOverride;
          _savedWhenTyped = saved;
        }
        if (_askedToReconnect) {
          _askedToReconnect = false;
          _reconnectAttempts = 0;
        }
        _attach(shell);
        await scope.hosts.markConnected(host.id);
        unawaited(_learnMac(client));
        unawaited(_learnOs(client));
        _status(tr.sshConnected);
        if (mounted) {
          if (_retrying) {
            ScaffoldMessenger.of(context).showPsSnackBar(
              SnackBar(content: Text(tr.sessionReconnected)),
            );
          }
          setState(() {
            _connected = true;
            _everConnected = true;
            _retrying = false;
            _readyAt = DateTime.now();
          });
        }
        unawaited(SessionKeepAlive.askForNotifications());

      case SshHostKeyUnknown(endpoint: final ep, fingerprint: final fp):
        final accept = await showTrustDialog(
          context,
          title: context.l10n.sshUnknownKeyTitle,
          body: context.l10n.sshUnknownKeyBody(ep),
          details: <(String, String)>[(context.l10n.sshFingerprint, formatFingerprint(fp))],
          acceptLabel: context.l10n.sshAccept,
        );
        if (!mounted || overtaken()) return;
        if (accept) {
          await _knownHosts.trust(ep, fp);
          if (mounted && !overtaken()) await _connect(passwordOverride: passwordOverride);
        } else {
          _fail(tr.sshKeyRejected);
        }

      case SshHostKeyChanged(
        endpoint: final ep,
        expected: final was,
        actual: final now,
      ):
        final accept = await showTrustDialog(
          context,
          title: context.l10n.sshChangedKeyTitle,
          body: context.l10n.sshChangedKeyBody(ep),
          details: <(String, String)>[
            (context.l10n.sshPrevious, formatFingerprint(was)),
            (context.l10n.sshNow, formatFingerprint(now)),
          ],
          acceptLabel: context.l10n.sshAcceptNew,
          danger: true,
        );
        if (!mounted || overtaken()) return;
        if (accept) {
          await _knownHosts.trust(ep, now);
          if (mounted && !overtaken()) await _connect(passwordOverride: passwordOverride);
        } else {
          _fail(tr.sshKeyRejected);
        }

      case SshNeedsPassword(:final keyRejected):
        if (keyRejected) {
          ScaffoldMessenger.of(context)
              .showPsSnackBar(SnackBar(content: Text(tr.sshKeyNotAccepted)));
        }
        // The one kept didn't work (changed on the host since): asked again.
        _typedPassword = null;
        final entered = await _promptPassword();
        if (!mounted || overtaken()) return;
        if (entered == null) {
          _fail(tr.sshCanceled);
          return;
        }
        if (mounted) await _connect(passwordOverride: entered);

      case SshClientOpen(:final client):
        // connect() always opens a shell; this is here for exhaustiveness.
        client.close();
        _fail(tr.sshNoShell);

      case SshCanceled():
        _fail(tr.sshCanceled);

      case SshFailed(message: final m, :final technical, :final mayBeAsleep, :final network):
        _fail(m, technical: technical, unreachable: mayBeAsleep, network: network);
    }
  }

  /// When the host signed with a lent key, and which: a note says so, at
  /// most every few seconds per key, since a git pull can ask more than once.
  final Map<String, DateTime> _agentNoted = <String, DateTime>{};

  void _agentSigned(String keyName) {
    if (!mounted) return;
    final now = DateTime.now();
    final last = _agentNoted[keyName];
    if (last != null && now.difference(last) < const Duration(seconds: 5)) {
      return;
    }
    _agentNoted[keyName] = now;
    ScaffoldMessenger.of(context).showPsSnackBar(
      SnackBar(content: Text(context.l10n.sshAgentUsed(_host.label, keyName))),
    );
  }

  /// Files, opened at the folder the shell is in: as the shell reported
  /// it, or as the connection can find out.
  Future<void> _browseFiles() async {
    final client = _client;
    final folder =
        _folder ?? (client == null ? null : await shellFolder(client));
    if (!mounted) return;
    // A tab of its own when this terminal is a tab; a new screen when it
    // was opened standalone.
    if (SessionFrame.maybeOf(context) != null) {
      AppScope.of(context).sessions
          .open(_host, SessionKind.files, path: folder);
    } else {
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => FilesScreen(host: _host, initialPath: folder),
        ),
      );
    }
  }

  void _attach(SSHSession shell) {
    // Typed characters pick up a Ctrl or Alt held on the key bar.
    // Only while this shell is the live one: the terminal stays on screen
    // after it ends (and while it reconnects), and a key or a new size sent
    // to a closed channel throws.
    var open = true;
    void whileOpen(void Function() send) {
      if (!open || !identical(shell, _shell)) return;
      try {
        send();
      } on SSHStateError {
        // Closed a moment ago; its end is on its way here.
        open = false;
      }
    }

    _terminal.onOutput = (data) =>
        whileOpen(() => shell.write(utf8.encode(_modifiers.apply(data))));
    _terminal.onResize = (w, h, _, _) =>
        whileOpen(() => shell.resizeTerminal(w, h));
    _terminal.onPrivateOSC = (code, args) {
      if (code == '7') _folder = folderFromOsc7(args) ?? _folder;
    };

    // A decoder per stream and per shell: a character split across two
    // packets is put back together, and never with another stream's bytes.
    final out = TerminalStreamDecoder();
    final err = TerminalStreamDecoder();
    _stdoutSub = shell.stdout.listen((data) {
      _terminal.write(out.convert(data));
      _schedulePreview();
      _scheduleSearchRefresh();
    });
    _stderrSub = shell.stderr.listen(
      (data) => _terminal.write(err.convert(data)),
    );

    shell.done.then((_) {
      open = false;
      if (!mounted || !identical(shell, _shell)) return;
      _connected = false;
      // An exit (the shell said how it ended): ended, with Reconnect. A
      // drop: signed in again by itself, a few times.
      if (shell.exitCode != null || shell.exitSignal != null) {
        // Its connection is done with too, and the host it went through
        // (_fail lets go of both): one left open would stay signed in.
        _fail(tr.sessionEndedDetail);
        return;
      }
      if (_readyAt != null &&
          DateTime.now().difference(_readyAt!) > const Duration(seconds: 30)) {
        _reconnectAttempts = 0;
      }
      _readyAt = null;
      // The dropped connection's client is done with; the next try makes
      // its own (through the same jump host, kept).
      _client?.close();
      _client = null;
      if (!_scheduleRetry()) {
        _retrying = false;
        _fail(tr.sessionConnectionLost);
      }
    });
  }

  /// The next try after a drop, counted down in the note: false when the
  /// tries are used up.
  bool _scheduleRetry() {
    if (_reconnectAttempts >= _maxReconnects) return false;
    _reconnectAttempts++;
    var left = 1 << _reconnectAttempts;
    String countdown() =>
        tr.sessionReconnectingIn(left, _reconnectAttempts, _maxReconnects);
    setState(() {
      _retrying = true;
      _failure = null;
      _state = countdown();
    });
    _reconnectTimer?.cancel();
    _reconnectTimer = Timer.periodic(const Duration(seconds: 1), (t) {
      if (!mounted) return t.cancel();
      if (--left > 0) return setState(() => _state = countdown());
      t.cancel();
      setState(() => _state = tr.sessionReconnectingNow(_reconnectAttempts, _maxReconnects));
      unawaited(_connect());
    });
    return true;
  }

  /// Cancel while it reconnects: given up on, ended with Reconnect.
  void _stopRetrying() {
    _reconnectTimer?.cancel();
    _retrying = false;
    // A try under way is overtaken: what it opens is closed, not kept.
    _connectCall++;
    _fail(tr.sessionConnectionLost);
  }

  /// Reconnect from the ended page or bar: a fresh count of tries. Once it
  /// has been in, the terminal stays in sight under the reconnecting note
  /// while it tries (as the web terminal's), so it never looks live while
  /// keys go nowhere.
  void _reconnectNow() {
    _reconnectTimer?.cancel();
    if (_everConnected) {
      _reconnectAttempts = 1;
      _askedToReconnect = true;
      setState(() {
        _retrying = true;
        _failure = null;
        _state = tr.sessionReconnectingNow(1, _maxReconnects);
      });
    } else {
      _reconnectAttempts = 0;
      _retrying = false;
    }
    unawaited(_connect());
  }

  /// Opens the find bar, with what was last looked for selected so typing
  /// replaces it.
  void _openSearch() {
    setState(() => _searchOpen = true);
    _searchField.selection = TextSelection(
      baseOffset: 0,
      extentOffset: _searchField.text.length,
    );
    if (_searchField.text.isNotEmpty) _search.search(_searchField.text);
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => _searchFocus.requestFocus(),
    );
  }

  void _closeSearch() {
    _searchRefresh?.cancel();
    _search.clear();
    _revealed = null;
    setState(() => _searchOpen = false);
    _terminalFocus.requestFocus();
  }

  /// Output arriving while the bar is open is searched too, once it pauses.
  void _scheduleSearchRefresh() {
    if (!_searchOpen || _search.query.isEmpty) return;
    _searchRefresh?.cancel();
    _searchRefresh = Timer(const Duration(milliseconds: 300), () {
      if (mounted && _searchOpen) _search.refresh();
    });
  }

  /// Scrolls the current match into the middle of the view, when it moves.
  void _revealMatch() {
    final match = _search.currentMatch;
    if (match == null || match == _revealed) return;
    _revealed = match;
    final view = _terminalKey.currentState;
    if (view == null || !_scroll.hasClients) return;
    final line = view.renderTerminal.lineHeight;
    final position = _scroll.position;
    final target = (match.startY * line - position.viewportDimension / 2).clamp(
      0.0,
      position.maxScrollExtent,
    );
    _scroll.jumpTo(target);
  }

  /// Ctrl+Shift+F finds, as in desktop terminals (Ctrl+F belongs to the
  /// shell); anything else is the terminal's.
  KeyEventResult _terminalKeys(FocusNode _, KeyEvent event) {
    if (event is KeyDownEvent &&
        event.logicalKey == LogicalKeyboardKey.keyF &&
        HardwareKeyboard.instance.isControlPressed &&
        HardwareKeyboard.instance.isShiftPressed &&
        !HardwareKeyboard.instance.isAltPressed) {
      _openSearch();
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  /// Sends a snippet as if typed, whatever Ctrl or Alt is held.
  void _openSnippets() => showSnippets(
    context,
    onSend: (s) {
      final shell = _shell;
      if (shell == null || !_connected) return;
      shell.write(utf8.encode(s.payload));
    },
  );

  void _rebuild() {
    if (mounted) setState(() {});
  }

  /// Copy Selection: what's selected in the terminal, to the clipboard.
  Future<void> _copySelection() async {
    final messenger = ScaffoldMessenger.of(context);
    final l = context.l10n;
    final selection = _controller.selection;
    final text = selection == null ? '' : _terminal.buffer.getText(selection);
    if (text.isEmpty) {
      messenger
        ..hideCurrentSnackBar()
        ..showPsSnackBar(SnackBar(content: Text(l.terminalSelectFirst)));
      return;
    }
    await Clipboard.setData(ClipboardData(text: text));
    messenger
      ..hideCurrentSnackBar()
      ..showPsSnackBar(SnackBar(content: Text(l.terminalCopied)));
  }

  /// Paste: the clipboard's text, typed into the shell as a paste.
  Future<void> _paste() async {
    final text = (await Clipboard.getData(Clipboard.kTextPlain))?.text;
    if (!mounted) return;
    if (text != null && text.isNotEmpty) _terminal.paste(text);
    _terminalFocus.requestFocus();
  }

  /// Clear Screen: the screen and what scrolled off it, here.
  void _clearScreen() {
    clearTerminal(_terminal);
    _terminalFocus.requestFocus();
  }

  bool get _touch {
    final p = Theme.of(context).platform;
    return p == TargetPlatform.android || p == TargetPlatform.iOS;
  }

  Future<String?> _promptPassword() => promptPassword(
    context,
    title: context.l10n.sshPasswordFor(_host.username ?? ''),
  );

  @override
  Widget build(BuildContext context) {
    final settings = AppScope.of(context).settings;
    final colors = terminalColors(
      settings.terminalTheme,
      accent: PsColors.of(context).accent,
    );
    final c = PsColors.of(context);
    // The theme is made afresh on every build; repaint the highlights only
    // when its search colors actually change.
    final was = _searchTheme;
    if (was == null ||
        was.searchHitBackground != colors.searchHitBackground ||
        was.searchHitBackgroundCurrent != colors.searchHitBackgroundCurrent) {
      _searchTheme = colors;
      _search.setColors(colors);
    }
    return Scaffold(
      backgroundColor: colors.background,
      appBar: AppBar(
        backgroundColor: c.canvas,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              children: <Widget>[
                Container(
                  width: 7,
                  height: 7,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: _connected
                        ? c.reachable
                        : (_failure != null ? c.danger : c.textFaint),
                  ),
                ),
                const SizedBox(width: Tk.s2),
                Flexible(
                  child: Text(_host.label, overflow: TextOverflow.ellipsis),
                ),
              ],
            ),
            Text(
              _connected || _failure != null
                  ? '${_host.username}@${_host.endpoint}'
                  : _state,
              overflow: TextOverflow.ellipsis,
              style: monoStyle(context, size: 12, color: c.textFaint),
            ),
          ],
        ),
        actions: <Widget>[
          const FullScreenButton(),
          // A phone's title bar has room for the host's name or three
          // buttons, not both; there they wait in a menu (snippets are on
          // the key bar as well).
          if (MediaQuery.sizeOf(context).width < 600)
            PopupMenuButton<VoidCallback>(
              popUpAnimationStyle: AnimationStyle.noAnimation,
              tooltip: context.l10n.commonMore,
              icon: const Icon(PsIcons.dotsThreeVertical),
              onSelected: (action) => action(),
              itemBuilder: (_) => <PopupMenuEntry<VoidCallback>>[
                _menuItem(
                  _openSearch,
                  PsIcons.magnifyingGlass,
                  context.l10n.terminalFind,
                ),
                if (AppScope.of(context).snippets != null)
                  _menuItem(
                    _openSnippets,
                    PsIcons.notepad,
                    context.l10n.snippetsTitle,
                  ),
                _menuItem(
                  _browseFiles,
                  PsIcons.folderOpen,
                  context.l10n.sshBrowseFiles,
                ),
                if (!_host.id.startsWith(
                  'quick:',
                )) ...<PopupMenuEntry<VoidCallback>>[
                  const PopupMenuDivider(),
                  _menuItem(
                    () => showPower(context, _host),
                    PsIcons.plugCharging,
                    context.l10n.powerMenu,
                  ),
                ],
              ],
            )
          else ...<Widget>[
            IconButton(
              tooltip: context.l10n.terminalFind,
              icon: const Icon(PsIcons.magnifyingGlass),
              onPressed: _openSearch,
            ),
            if (AppScope.of(context).snippets != null)
              IconButton(
                tooltip: context.l10n.snippetsTitle,
                icon: const Icon(PsIcons.notepad),
                onPressed: _openSnippets,
              ),
            IconButton(
              tooltip: context.l10n.sshBrowseFiles,
              icon: const Icon(PsIcons.folderOpen),
              onPressed: _browseFiles,
            ),
            if (!_host.id.startsWith('quick:'))
              IconButton(
                tooltip: context.l10n.powerMenu,
                icon: const Icon(PsIcons.plugCharging),
                onPressed: () => showPower(context, _host),
              ),
          ],
        ],
        // The terminal's own tools, as the web terminal's: text size,
        // colors, copy, paste and clear.
        // Kept once it has ended too: what's on screen can still be copied.
        bottom: !_everConnected
            ? null
            : PreferredSize(
                preferredSize: const Size.fromHeight(44),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: TerminalToolBar(
                    fontSize: settings.terminalFontSize,
                    onFontSize: settings.setTerminalFontSize,
                    theme: settings.terminalTheme,
                    onTheme: settings.setTerminalTheme,
                    onCopy: _copySelection,
                    onPaste: _paste,
                    onClear: _clearScreen,
                  ),
                ),
              ),
      ),
      body: SafeArea(
        // Pinching changes the font size, as it does in any terminal app on a
        // phone, and the choice sticks.
        child: GestureDetector(
          onScaleStart: (_) => _pinchBase = settings.terminalFontSize,
          onScaleUpdate: (d) {
            if (d.pointerCount < 2) return;
            final size = (_pinchBase * d.scale)
                .clamp(terminalFontMin, terminalFontMax)
                .roundToDouble();
            if (size != settings.terminalFontSize) {
              unawaited(settings.setTerminalFontSize(size));
            }
          },
          // The same page as a remote desktop that couldn't connect. Once
          // it has been in, an end leaves the terminal in sight instead,
          // under a bar saying so (below): what it last printed is often
          // why it ended.
          child: _failure != null && !_everConnected
              ? SessionStateOverlay(
                  stage: SessionStage.ended,
                  hostLabel: _host.label,
                  endpoint: _host.endpoint,
                  detail: _failure!,
                  technical: _technical,
                  neverConnected: !_everConnected,
                  os: _host.os,
                  onReconnect: _reconnectNow,
                  onWakeAndConnect: _unreachable && _host.canWake
                      ? _wakeAndConnect
                      : null,
                  onClose: () => closeSession(context),
                  onEdit:
                      widget.host.id.isEmpty ||
                          widget.host.id.startsWith('quick:')
                      ? null
                      : () => showHostEditor(context, existing: _host),
                )
              // Connecting, the first time: the connecting page (its steps,
              // a hint when it's slow, Cancel), as the web terminal's.
              : !_everConnected && !_connected
              ? SessionStateOverlay(
                  stage: SessionStage.connecting,
                  hostLabel: _host.label,
                  endpoint: _host.endpoint,
                  detail: _state,
                  os: _host.os,
                  onReconnect: _reconnectNow,
                  onClose: () => closeSession(context),
                )
              : Column(
                  children: <Widget>[
                    if (_failure != null)
                      TerminalEndedBar(
                        detail: _failure!,
                        technical: _technical,
                        onReconnect: _reconnectNow,
                        onWakeAndConnect: _unreachable && _host.canWake
                            ? _wakeAndConnect
                            : null,
                        onClose: () => closeSession(context),
                        onEdit:
                            widget.host.id.isEmpty ||
                                widget.host.id.startsWith('quick:')
                            ? null
                            : () => showHostEditor(context, existing: _host),
                      ),
                    Expanded(child: _terminalStack(settings, colors)),
                  ],
                ),
        ),
      ),
      // A phone keyboard has no Esc, Ctrl or arrows; a hardware one does.
      bottomNavigationBar:
          _everConnected &&
              _failure == null &&
              _touch &&
              settings.showKeyBar &&
              !HardwareKeyboardState.instance.value
          ? TerminalKeyBar(
              terminal: _terminal,
              modifiers: _modifiers,
              onSnippets: _openSnippets,
            )
          : null,
    );
  }

  /// The terminal, the find bar over it, and the note while it reconnects.
  Widget _terminalStack(SettingsStore settings, TerminalTheme colors) =>
      Stack(
                  children: <Widget>[
                    Positioned.fill(
                      child: TerminalView(
                        _terminal,
                        key: _terminalKey,
                        controller: _controller,
                        scrollController: _scroll,
                        focusNode: _terminalFocus,
                        autofocus: true,
                        // Ended: read, scrolled and copied from, not typed
                        // into.
                        readOnly: _failure != null,
                        onKeyEvent: _terminalKeys,
                        shortcuts: terminalShortcuts(),
                        theme: colors,
                        textStyle: TerminalStyle(
                          fontSize: settings.terminalFontSize,
                          fontFamily: terminalFont,
                          fontFamilyFallback: const <String>['monospace'],
                        ),
                        backgroundOpacity: 1,
                        // While finding, the view makes room at the top for
                        // the bar, so no line hides under it, without
                        // telling the remote shell it got smaller: that
                        // would reflow what is being searched (and a phone's
                        // keyboard coming up for the find field would too).
                        autoResize: !_searchOpen,
                        padding: EdgeInsets.fromLTRB(
                          Tk.s3,
                          _searchOpen ? _findBarSpace : Tk.s3,
                          Tk.s3,
                          Tk.s3,
                        ),
                      ),
                    ),
                    if (_searchOpen)
                      Positioned(
                        top: Tk.s2,
                        left: Tk.s2,
                        right: Tk.s2,
                        child: Align(
                          alignment: Alignment.topRight,
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 520),
                            child: TerminalSearchBar(
                              search: _search,
                              field: _searchField,
                              focusNode: _searchFocus,
                              onClose: _closeSearch,
                            ),
                          ),
                        ),
                      ),
                    // Back after a drop: the terminal as it was, dimmed,
                    // under the note counting down to the next try.
                    // Fading in and out on the move token, as the web
                    // console's card and dimming.
                    Positioned.fill(
                      child: AnimatedSwitcher(
                        duration: MediaQuery.disableAnimationsOf(context)
                            ? Duration.zero
                            : Tk.move,
                        switchInCurve: Tk.ease,
                        switchOutCurve: Tk.exitReverse,
                        child: !_retrying
                            ? const SizedBox.shrink()
                            : SessionStateOverlay(
                                stage: SessionStage.reconnecting,
                                retrying: true,
                                dimOver: colors.background,
                                hostLabel: _host.label,
                                endpoint: _host.endpoint,
                                detail: _state,
                                os: _host.os,
                                onReconnect: () {
                                  _reconnectTimer?.cancel();
                                  unawaited(_connect());
                                },
                                onStopRetrying: _stopRetrying,
                                onClose: () => closeSession(context),
                              ),
                      ),
                    ),
                  ],
                );
}

/// Room at the top of the terminal for the find bar: its height and the
/// gap above it.
const double _findBarSpace = 64;

PopupMenuItem<VoidCallback> _menuItem(
  VoidCallback action,
  IconData icon,
  String label,
) => PopupMenuItem<VoidCallback>(
  value: action,
  child: Row(
    children: <Widget>[
      Icon(icon, size: 18),
      const SizedBox(width: Tk.s3),
      // A long label wraps rather than running off the menu.
      Flexible(child: Text(label)),
    ],
  ),
);
