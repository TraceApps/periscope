import 'package:periscope/core/theme/ps_icons.g.dart';
import 'package:periscope/core/widgets/adaptive.dart';

import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:dartssh2/dartssh2.dart';
import 'package:desktop_drop/desktop_drop.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:window_manager/window_manager.dart';
import 'package:irondash_engine_context/irondash_engine_context.dart';

import '../../app/app_scope.dart';
import '../../core/platform/clipboard_files.dart';
import '../../core/platform/mouse_capture.dart';
import '../../core/platform/clipboard_image.dart';
import '../../core/platform/device_name.dart';
import '../../core/platform/full_screen.dart';
import '../../core/platform/full_screen_button.dart';
import '../../core/platform/monitor_span.dart';
import '../../core/platform/picture_in_picture.dart';
import '../../core/widgets/window_frame.dart' show hasWindowFrame;
import '../../core/platform/system_key_capture.dart';
import '../../core/settings/settings_store.dart';
import '../../core/theme/theme.dart';
import '../../core/theme/tokens.dart';
import '../../core/widgets/trust_dialog.dart';
import '../../src/rust/api/agent.dart' as agent;
import '../notes/leave_note_dialog.dart';
import '../notes/note_logic.dart';
import '../notes/notes_left.dart' show leaveNoteOn;
import '../../src/rust/api/rdp.dart' as rdp;
import '../../src/rust/api/recording.dart' as recording;
import '../../src/rust/api/session.dart' as rust;
import '../../src/rust/api/texture.dart' as tex;
import '../../src/rust/api/vnc.dart' as vnc;
import '../hosts/data/host_store.dart';
import '../hosts/model/host.dart';
import '../terminal/known_hosts.dart';
import '../terminal/ssh_connect_flow.dart';
import '../tunnels/port_forward.dart';
import '../previews/preview_store.dart';
import '../sessions/session_manager.dart';
import 'clipboard_sync.dart';
import 'follow_logic.dart';
import 'input/modifier_latch.dart';
import 'input/pen_logic.dart';
import 'input/session_input.dart';
import 'input/touch_interpreter.dart';
import 'keysym.dart';
import 'session_media.dart';
import 'session_info_text.dart';
import 'view/desktop_view.dart';
import 'widgets/chat_panel.dart';
import '../chat/chat_logic.dart';
import '../chat/chat_view.dart';
import '../../core/platform/chat_alerts.dart';
import 'widgets/cursor_arrow.g.dart';
import 'widgets/file_clip_card.dart';
import 'widgets/printed_card.dart';
import 'print_logic.dart';
import 'printouts.dart';
import 'widgets/key_bar.dart';
import 'widgets/remote_cursor.dart';
import 'widgets/soft_keyboard.dart';

import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:path_provider/path_provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../server/periscope_server.dart';
import '../../l10n/l10n.dart';
import '../files/agent_files.dart';
import '../forward/forward_logic.dart';
import '../forward/forward_sheet.dart';
import '../files/transfer_cancel.dart';
import '../files/transfer_notice.dart';
import '../files/downloads.dart';
import '../files/files_host.dart';
import '../files/files_screen.dart';
import '../hosts/model/host_os.dart';
import '../hosts/os_detection.dart';
import '../hosts/ui/host_card.dart' show serverPower;
import '../hosts/ui/host_editor.dart';
import 'widgets/session_overlay.dart';
import 'first_picture_watch.dart';
import '../previews/png.dart';
import '../wake/mac_learning.dart';
import '../wake/wake_dialog.dart';
import '../../core/net_errors.dart';
import '../transfer/shared_files_sheet.dart';
import '../transfer/transfer_folder.dart';
import '../../core/platform/keep_alive.dart';
import '../../core/platform/hardware_keyboard_state.dart';
import '../lock/app_lock.dart';
import 'captured_input.dart';
import '../../core/file_names.dart';
import '../power/power_sheet.dart';
import '../power/power.dart' show PowerAction;
import '../power/restart_wait.dart';
import 'privacy_chip.dart';
import 'privacy_logic.dart';
import 'widgets/desktop_minimap.dart';
import 'widgets/agent_auth_dialog.dart';
import 'widgets/magnifier_loupe.dart';
import 'widgets/stats_overlay.dart';

import 'package:share_plus/share_plus.dart';
import '../hosts/model/same_machine.dart';
import '../../core/widgets/dialog_motion.dart';
import '../draw/draw_input.dart';
import '../draw/draw_logic.dart';
import '../draw/draw_session.dart';
import 'widgets/draw_bar.dart';
import 'widgets/draw_layer.dart';
import '../server/manage/manage_common.dart' show confirmAction;
import 'together_logic.dart';
import 'together_words.dart';
import 'widgets/together_view.dart';

part 'session_draw.dart';
part 'session_together.dart';

/// A live remote desktop session, VNC or RDP.
///
/// Pixels arrive in a platform texture written by Rust, so nothing about the
/// framebuffer crosses the bridge. Only lifecycle events come back on a stream,
/// and only input goes the other way.
/// Whether AltGr is what's down rather than Ctrl and Alt: Linux says so
/// (AltGraph); Windows reports it as left Ctrl with right Alt, so there a
/// right Alt without the left one counts as AltGr (as the browser's
/// AltGraph does), and Ctrl+Alt shortcuts take the left Alt.
@visibleForTesting
bool altGrHeld(Set<LogicalKeyboardKey> down, {required bool windows}) =>
    down.contains(LogicalKeyboardKey.altGraph) ||
    (windows &&
        down.contains(LogicalKeyboardKey.altRight) &&
        !down.contains(LogicalKeyboardKey.altLeft));

/// A key's release that the remote never had the press of ([held]: the
/// keys down there): dropped, not sent (Esc that put the toolbar away, Home
/// of the chord that opened it, a key held as the session let go of all).
@visibleForTesting
bool releaseNotHeld(
  Map<PhysicalKeyboardKey, LogicalKeyboardKey> held,
  KeyEvent event,
) => event is KeyUpEvent && !held.containsKey(event.physicalKey);

/// A key event of one of the session's own shortcuts (Ctrl+Alt+End's End,
/// [swallow]: their keys still down): its repeats and its release stay in
/// the app, never the remote's, as the browser viewer keeps such keys
/// (pageKeys). The release takes it off the list.
@visibleForTesting
bool shortcutKeyEvent(Set<PhysicalKeyboardKey> swallow, KeyEvent event) =>
    switch (event) {
      KeyRepeatEvent() => swallow.contains(event.physicalKey),
      KeyUpEvent() => swallow.remove(event.physicalKey),
      _ => false,
    };

/// A session's end that trying again wouldn't change: turned away at the
/// computer, someone else on there (or this device's other session), nobody
/// answered, another device took over, no screen to share, or ended on
/// purpose. Waiting for a restart, such an end ends the wait so its own page
/// shows (In Use with Connect Here, and so on); any other failed try keeps
/// waiting and trying, as the agent may still be starting.
@visibleForTesting
bool sessionEndFinal(String? reason) =>
    reason != null &&
    (reason == _RemoteSessionScreenState._agentDenied ||
        reason.startsWith(_RemoteSessionScreenState._agentBusy) ||
        reason == _RemoteSessionScreenState._agentBusySame ||
        reason == _RemoteSessionScreenState._agentUnanswered ||
        reason == _RemoteSessionScreenState._agentReplaced ||
        reason.startsWith(_RemoteSessionScreenState._agentNoScreen) ||
        _RemoteSessionScreenState._endedOnPurpose(reason));

/// The ended page's words when someone on the computer removed this viewer
/// (Together), or this helper handed a help session over to another; null
/// for any other end. Neither connects again by itself.
@visibleForTesting
String? sessionTogetherEnded(AppLocalizations l, String? reason, String host) =>
    switch (reason) {
      _RemoteSessionScreenState._agentRemoved => l.sessionRemoved(host),
      _RemoteSessionScreenState._agentHanded => l.sessionHandedOver(host),
      _ => null,
    };

/// The ended page's words for a session ended on purpose: from the server,
/// or at the computer. A phone or a browser being helped ([helped]) ends it
/// there either way (the browser viewer words it the same).
@visibleForTesting
String sessionEndedWords(
  AppLocalizations l,
  String? reason,
  String host, {
  required bool helped,
}) => reason == _RemoteSessionScreenState._agentEnded && !helped
    ? l.sessionEndedFromServer(host)
    : l.sessionEndedRemotely(host);

/// An error that trying again wouldn't change: a certificate not trusted, a
/// sign-in turned down, a coded RDP failure. Ends a restart's wait too.
@visibleForTesting
bool sessionErrorFinal(String message) =>
    message == 'certificate not trusted' ||
    signInRefused(message) ||
    rdpFailureFinal(message);

/// Dark around the remote picture whatever the app's theme, as MSRDC,
/// Parsec and the browser viewer are: a light bar glares over a desktop.
/// The person's accent stays, and Pure Black where they chose it.
@visibleForTesting
ThemeData sessionTheme(BuildContext context) {
  final settings = AppScope.of(context).settings;
  return buildTheme(
    Brightness.dark,
    accent: settings.accent,
    amoled:
        settings.amoled && Theme.of(context).brightness == Brightness.dark,
    compact: settings.compact,
  );
}

class RemoteSessionScreen extends StatelessWidget {
  const RemoteSessionScreen({
    required this.host,
    this.passwordOverride,
    this.autoTrustCertificate = false,
    this.startInFiles = false,
    super.key,
  });

  final Host host;
  final bool startInFiles;
  final String? passwordOverride;
  final bool autoTrustCertificate;

  @override
  Widget build(BuildContext context) => Theme(
    data: sessionTheme(context),
    child: _RemoteSession(
      host: host,
      passwordOverride: passwordOverride,
      autoTrustCertificate: autoTrustCertificate,
      startInFiles: startInFiles,
    ),
  );
}

class _RemoteSession extends StatefulWidget {
  const _RemoteSession({
    required this.host,
    this.passwordOverride,
    this.autoTrustCertificate = false,
    this.startInFiles = false,
  });

  final Host host;

  /// Opened from Files: shows the computer's files once connected (an agent
  /// that takes files over the session).
  final bool startInFiles;

  /// Bypasses the keychain. Only used by the scripted connectivity test, where
  /// there is no keychain to read from.
  final String? passwordOverride;

  /// Trusts any certificate without asking. Only for the scripted test run.
  final bool autoTrustCertificate;

  @override
  State<_RemoteSession> createState() => _RemoteSessionScreenState();
}

class _RemoteSessionScreenState extends State<_RemoteSession>
    with _SessionDraw, _SessionTogether
    implements TouchActions {
  final FocusNode _focus = FocusNode(debugLabel: 'session');

  /// What the session says (saved, copied, couldn't): a pill at the top
  /// center below the toolbar, as the browsers say it; the app's own
  /// messages at the bottom once it has closed.
  final SessionNotices _notices = SessionNotices();

  /// The toolbar's, for the keyboard: Ctrl+Alt+Home puts focus on its first
  /// button, Escape gives it back to the desktop (see [_barFromKeys]).
  final FocusScopeNode _barScope = FocusScopeNode(debugLabel: 'session bar');
  final FocusNode _imeFocus = FocusNode(debugLabel: 'soft keyboard');

  /// The last few inputs this screen received, for the input log overlay
  /// (Settings, Touch and Input). What the phone's keyboard really sends is
  /// otherwise invisible, and differs between keyboards.
  final ValueNotifier<List<String>> _inputLog = ValueNotifier<List<String>>(
    const <String>[],
  );
  DateTime? _lastInputAt;

  void _logInput(String line) {
    if (!AppScope.of(context).settings.showInputLog) return;
    final now = DateTime.now();
    final gap = _lastInputAt == null
        ? 0
        : now.difference(_lastInputAt!).inMilliseconds;
    _lastInputAt = now;
    final next = <String>[..._inputLog.value, '+${'$gap'.padLeft(5)}ms  $line'];
    _inputLog.value = next.length > 14 ? next.sublist(next.length - 14) : next;
  }

  final ModifierLatch _latch = ModifierLatch();
  late final TouchInterpreter _touch = TouchInterpreter(this);

  int? _textureId;

  /// A texture beside [_textureId] for pictures kept on the graphics card
  /// (Linux), shown in its place while they come (_picturesOnCard).
  int? _cardTextureId;
  bool _picturesOnCard = false;
  SessionInput? _input;
  StreamSubscription<rust.BridgeEvent>? _events;
  late String _status = tr.sshConnecting;

  /// How the session ended, as the protocol said it, when [_status] puts it
  /// in plain words; and whether the machine simply didn't answer (so
  /// waking it may be the fix).
  String? _technical;
  bool _unreachable = false;
  bool _hasFrame = false;

  // Files on the RDP clipboard. Windows servers support them; krdp doesn't.
  bool _filesSupported = false;
  List<rust.BridgeRemoteFile> _remoteFiles = const <rust.BridgeRemoteFile>[];
  bool _remoteFilesDismissed = false;
  rust.BridgeTransfer? _transfer;

  /// Folders the remote's copies are read from on this computer (Linux):
  /// files in them are the remote's own, never offered back to it.
  final Set<String> _copyFolders = <String>{};

  /// The remote's copies go on this computer's clipboard, to paste in a
  /// file manager, so there's nothing to offer to save.
  bool _pastesHere = false;

  /// Where downloads are staged on Android before going to Downloads, and
  /// where picked files are copied before being offered; removed on close.
  final List<Directory> _fileStaging = <Directory>[];

  /// The session has ended, one way or another, and can be reconnected.
  bool _ended = false;

  /// Retries, once, a session that signs in and never gets a picture.
  final FirstPictureWatch _pictureWatch = FirstPictureWatch();

  /// The user gave the system keys back to this computer (Ctrl+Alt+Home),
  /// until they next click the remote desktop.
  bool _keysGivenBack = false;

  /// Said once per session when the system keys first go to the remote.
  bool _keysHinted = false;

  /// Keys whose press was taken here (Ctrl+Alt+Home, Ctrl+Alt+End), so
  /// their release doesn't reach the remote without it.
  final Set<PhysicalKeyboardKey> _swallowUp = <PhysicalKeyboardKey>{};

  /// Keys sent down and not yet up, to let go of on the remote when the
  /// session loses the keyboard: Alt+Tab to another window here takes the
  /// Alt release with it, and the remote would otherwise keep Alt held.
  final Map<PhysicalKeyboardKey, LogicalKeyboardKey> _heldKeys =
      <PhysicalKeyboardKey, LogicalKeyboardKey>{};

  /// Where connecting has got to, while there is no picture.
  SessionStage _pendingStage = SessionStage.connecting;

  /// Trying again on its own after a working session dropped: the last
  /// picture stays, dimmed, under a small note rather than the full page.
  bool _retrying = false;

  SessionStage get _stage => _hasFrame
      ? SessionStage.live
      : _restartWatch != null
      ? SessionStage.restarting
      : _ended
      ? SessionStage.ended
      : _pendingStage;

  /// The floating toolbar: shown while there is no picture, when the pointer
  /// reaches the top edge, or on a tap of its handle; hidden again after a
  /// few idle seconds so the desktop gets the whole window.
  bool _chromeVisible = true;
  bool _toolbarHovered = false;

  /// Files are being dragged over the session from this computer.
  bool _dragging = false;

  /// Where files were just dropped, until the server has taken them and
  /// they can be pasted there; and how long that may take.
  Offset? _dropAt;
  Timer? _dropTimeout;
  /// When the toolbar folds away (see [BarFold]).
  late final BarFold _barFold = BarFold(
    bar: _barScope,
    canFold: () =>
        mounted && _chromeVisible && !_toolbarHovered && _hasFrame,
    fold: () => setState(() => _chromeVisible = false),
  );

  final KnownHosts _certificates = KnownHosts.certificates();

  /// The SSH tunnel carrying this session, when the host is reached through
  /// another one.
  SSHClient? _jumpClient;
  ActiveForward? _jumpForward;

  /// Bumped by every teardown. A connect that resumes after an await to find
  /// it changed has been overtaken (the tab closed, say), and must release
  /// what it made instead of attaching it to a screen that has moved on.
  int _connectGeneration = 0;

  /// Set when the user has just trusted a certificate. Some servers give up
  /// on a client that takes a while to decide, so a failure right after is
  /// retried once, this time with the certificate already pinned.
  bool _retryAfterTrust = false;

  final DesktopView _viewport = DesktopView(
    remote: const Size(1024, 768),
    area: const Size(1, 1),
  );

  /// The trackpad cursor, in remote pixels.
  Offset _cursor = const Offset(512, 384);

  /// Shown once touch has been used in trackpad mode, so a mouse user on a
  /// tablet does not get a second, stray cursor.
  bool _cursorShown = false;

  bool _keysVisible = _isTouchPlatform;

  /// Automatic reconnection after a working session drops.
  static const int _maxReconnects = 3;
  int _reconnectAttempts = 0;

  /// Clears [_reconnectAttempts] once a session has stayed up a while.
  /// Clearing it at the first picture instead let a session that always
  /// failed a second after drawing (a picture the client can't decode, say)
  /// reconnect forever.
  Timer? _stableTimer;
  static const Duration _stableAfter = Duration(seconds: 30);
  bool _wasLive = false;

  /// How a VNC session signed in: encrypted (VeNCrypt or TLS), and with the
  /// server's certificate checked. Plain VNC is neither.
  bool _vncEncrypted = false;
  bool _vncVerified = false;

  /// What a VNC server calls its desktop, for Session Info.
  String? _desktopName;

  /// Every monitor here, for an RDP host set to use them all; null for one
  /// window. Worked out as the session connects.
  SpanLayout? _span;

  /// Whether this computer or phone can show a session small, in a corner.
  bool _pipSupported = false;

  /// What Android was last told about shrinking this session on leaving,
  /// so it's told only of changes.
  (bool, int, int)? _pipOffered;

  /// Whether this session was small in the corner when last told.
  bool _small = false;

  /// Whether this session is the one small in the corner now.
  bool get _inPip =>
      PictureInPicture.instance.value && mounted && isSessionVisible(context);

  /// Watching only: nothing goes to the remote. Starts as the host says.
  late bool _viewOnly = widget.host.viewOnly;

  /// Sound as the session was opened with it (the setting, or the host's
  /// own), and as switched from the menu since, which outlives reconnects.
  bool _soundAsked = false;
  bool? _soundChoice;

  /// Periscope's agent asking how this device means to get in; the dialog
  /// that asks the person follows it (see [AgentAuthDialog]).
  /// The stack the session's bar and sheets are laid out in.
  final GlobalKey _desktopStackKey = GlobalKey(debugLabel: 'session stack');

  final ValueNotifier<AgentAuthState?> _agentAuth =
      ValueNotifier<AgentAuthState?>(null);
  BuildContext? _agentAuthDialog;

  /// What the agent's computer said it is, for Session Info.
  String? _agentSystem;
  String? _agentDesktop;
  String? _agentGpu;
  String? _agentEncoder;

  /// The agent's computer takes game controllers held here.
  bool _agentGamepads = false;

  /// Chat with whoever's at the agent's computer (see ChatPanel): the
  /// messages, how many came while it was closed, and whether it's open
  /// (beside the picture on a wide screen, as a sheet on a phone).
  bool _agentChat = false;

  /// Game Mode (the agent's computer has it): smooth motion before sharp
  /// pictures, the least delay, and the virtual display as the primary
  /// display while it's shown. Remembered per computer.
  bool _agentGameMode = false;

  /// The keyboard and mouse at the agent's computer can be blocked by this
  /// viewer (its owner or an admin, where the computer can), and are now.
  bool _agentBlockInput = false;
  bool _inputBlocked = false;

  /// Privacy Mode: whether this viewer can turn it on there and why not
  /// (the agent's About), and whether it's on (the agent's "K"). Through a
  /// reconnect it's said again by the agent if it's still on, quietly, or
  /// that it ended while away (see privacyHeard).
  bool _agentPrivacy = false;

  /// Leave a Note there (About.notes): true, false (it can't show one), or
  /// null from an agent from before notes.
  bool? _agentNotes;

  /// Port Forwarding there (About.forwards): "local", "lan", or why not;
  /// null from an agent from before it.
  String? _agentForwards;

  /// Remote Printing there (About.printing): "on", or why not; null from
  /// an agent from before it.
  String? _agentPrinting;

  /// Printouts from the computer not yet dealt with, the oldest first (the
  /// card shows it).
  final List<Printout> _printouts = <Printout>[];

  /// Where this session's printouts are written to print, open or save
  /// (a folder of its own; see printouts.dart).
  final PrintoutFolder _printoutFolder = PrintoutFolder();

  /// What the agent can follow (About.follows_cursor, follows_focus): true,
  /// false (it can't say, Wayland's windows say), or null from an agent from
  /// before following.
  bool? _followsCursor;
  bool? _followsFocus;

  /// Following the computer's pointer and window in use (see
  /// follow_logic.dart), timed from when the session opened.
  final FollowLogic _follow = FollowLogic();
  final Stopwatch _followClock = Stopwatch()..start();
  Timer? _followTimer;
  String? _privacyWhy;
  String? _privacyName;
  PrivacyNow _privacyNow = privacyNone;
  bool get _privacyOn => _privacyNow.on;

  PrivacyMenu get _privacyMenu => privacyMenu(
    agent: _isAgent,
    phone: _isPhone,
    // Watching, why not (the agent's "control"), rather than nothing.
    viewOnly: _viewOnly && !_watching,
    on: _privacyOn,
    privacy: _agentPrivacy,
    privacyWhy: _privacyWhy,
    blockInput: _agentBlockInput,
    osId: _agentOsId,
  );

  Future<void> _privacy(bool on) async {
    final id = _textureId;
    if (id == null) return;
    if (on) {
      final settings = AppScope.of(context).settings;
      if (!settings.privacyConfirmed) {
        final go = await confirmPrivacy(
          context,
          host: _host.label,
          name: privacyConfirmName(_privacyName),
        );
        if (!go || !mounted) return;
        unawaited(settings.setPrivacyConfirmed(true));
      }
    }
    _privacyNow = privacyAsked(_privacyNow);
    try {
      agent.agentPrivacy(textureId: id, on_: on);
    } catch (_) {
      // The session's over: nothing to turn on or off.
    }
  }

  /// Beside the computer's name in the bar: Safe Mode while it's in it,
  /// Private while Privacy Mode is on (a tap turns it off), both when both.
  Widget? _sessionBadges() {
    final chips = <Widget>[
      if (_inSafeMode)
        SafeModeChip(
          host: _host.label,
          onTap: serverPower(context, _host)
              ? () => unawaited(_onAction(_SessionAction.power))
              : null,
        ),
      if (_privacyOn)
        PrivacyChip(
          host: _host.label,
          onTap: () => unawaited(_privacy(false)),
        ),
      // Together: Watching, and the faces of everyone on.
      ..._togetherBadges(),
    ];
    if (chips.length < 2) return chips.firstOrNull;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        for (final (i, chip) in chips.indexed) ...<Widget>[
          if (i > 0) const SizedBox(width: Tk.s1),
          chip,
        ],
      ],
    );
  }

  /// What the agent says of Privacy Mode there, said here.
  void _privacySaid(String state, String? why) {
    final heard = privacyHeard(_privacyNow, state, why);
    setState(() => _privacyNow = heard.now);
    final key = heard.notice;
    if (key == null) return;
    final say = privacyText(context.l10n, key, _host.label);
    _notices
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(say)));
  }

  /// Lock on Disconnect for this session, as the agent says it (only to its
  /// owner or an admin with control; null otherwise), and as chosen here
  /// from the menu (null: the computer's default). The choice is kept
  /// across a reconnect, where the agent starts at the default again.
  bool? _agentLockOnLeave;
  bool? _lockChoice;

  void _lockOnLeave(bool on) {
    final id = _textureId;
    if (id == null) return;
    _lockChoice = on;
    try {
      agent.agentLockOnLeave(textureId: id, locks: on);
    } catch (_) {
      // The session's over: nothing to change.
    }
  }

  /// What the agent says of Lock on Disconnect, kept and said here.
  void _lockOnLeaveSaid(bool? now) {
    final was = _agentLockOnLeave;
    setState(() => _agentLockOnLeave = now);
    if (now == null) return;
    final choice = _lockChoice;
    if (choice != null && choice != now) {
      // A reconnect started at the computer's default: as chosen again.
      _lockOnLeave(choice);
    } else if (was != null && was != now && mounted) {
      final l = context.l10n;
      _notices
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(
              now ? l.sessionLockOnLeaveOn : l.sessionLockOnLeaveOff,
            ),
          ),
        );
    }
  }

  void _blockInput(bool on) {
    final id = _textureId;
    if (id == null) return;
    try {
      agent.agentBlockInput(textureId: id, blocked: on);
    } catch (_) {
      // The session's over: nothing to block.
    }
  }

  /// What the agent says of the keyboard and mouse there, said here.
  void _inputBlockSaid(String state, String? why) {
    final l = context.l10n;
    final was = _inputBlocked;
    setState(() => _inputBlocked = state == 'on');
    final say = switch (state) {
      'on' => was ? null : l.sessionInputBlocked,
      'off' => was ? l.sessionInputUnblocked : null,
      'taken' => l.sessionInputTakenBack,
      _ => why,
    };
    if (say == null || say.isEmpty) return;
    _notices
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(say)));
  }

  /// What the agent's device is ("android" for a phone being helped: its
  /// Back, Home and Recent Apps offered).
  String? _agentOsId;

  /// Allowed only to watch there (About.limits has "control"), as the
  /// browser viewer reads it: view only, with no way to take control.
  bool _controlLimited = false;

  bool get _isPhone => _agentOsId == 'android';

  /// A browser being helped: it shows where the helper points.
  bool _agentPoints = false;

  /// A phone that shows where the helper points (About.limits has no
  /// "point"): while only watching, a click or tap points there.
  bool _phonePoints = false;

  /// A press that may be a point: its pointer, where and when.
  (int, Offset, DateTime)? _pointFrom;
  bool _gameMode = false;

  void _setGameMode(bool on, {bool quiet = false}) {
    final id = _textureId;
    if (id == null) return;
    setState(() => _gameMode = on);
    try {
      agent.agentGameMode(textureId: id, enabled: on);
    } catch (_) {
      return;
    }
    if (_host.id.isNotEmpty) {
      unawaited(AppScope.of(context).settings.setGameMode(_host.id, on));
    }
    if (quiet) return;
    final l = context.l10n;
    _notices
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(on ? l.sessionGameModeOn : l.sessionGameModeOff),
        ),
      );
  }

  /// Pen Pressure (pen_logic.dart, as the viewer's `<pen-logic>`): a pen
  /// goes as a pen where the agent can take one (About.pen), with its
  /// pressure, tilt, eraser and barrel button; otherwise, or with it off,
  /// as the mouse (touch's stylus path) as before. [_agentPen] is null
  /// from an agent from before it.
  bool? _agentPen;
  String? _penWhy;

  /// The computer records this session and keeps it on the server (Record
  /// Sessions): the Recorded pill; and whether that's been said.
  bool _serverRecorded = false;
  bool _recordedSaid = false;

  /// A pen has been used in this session: More offers Pen Pressure.
  bool _penSeen = false;

  /// A frame's pen samples, sent together on the next frame.
  final List<PenSample> _penHeld = <PenSample>[];
  bool _penScheduled = false;

  /// The pen was last sent in range, and where.
  bool _penNear = false;
  Offset _penLast = Offset.zero;

  /// Whether [e] is a pen's that goes as a pen (taken here) rather than
  /// the mouse; [gone] for the pen leaving the picture or the screen.
  bool _penTakes(PointerEvent e, {bool gone = false}) {
    if (!penKind(e.kind)) {
      // The mouse or a finger used: the pen's gone.
      if (_penNear) _penQueue(PenSample(x: _penLast.dx, y: _penLast.dy, inRange: false));
      return false;
    }
    if (!_penSeen) setState(() => _penSeen = true);
    final id = _textureId;
    final on =
        _isAgent &&
        id != null &&
        _agentPen == true &&
        !_viewOnly &&
        !_mouseCaptured &&
        AppScope.of(context).settings.penPressure;
    if (!on) {
      // Turned off mid-stroke: out of range there first.
      if (_penNear) _penQueue(PenSample(x: _penLast.dx, y: _penLast.dy, inRange: false));
      return false;
    }
    final r = _viewport.remote;
    if (r.width < 1 || r.height < 1) return true;
    final at = _viewport.toRemote(e.localPosition);
    final x = (at.dx / r.width).clamp(0.0, 1.0);
    final y = (at.dy / r.height).clamp(0.0, 1.0);
    _penQueue(
      penFromPointer(
        x: x,
        y: y,
        inverted: eraserKind(e.kind),
        down: e.down && e is! PointerUpEvent && !gone,
        buttons: e.buttons,
        pressure: e.pressure,
        pressureMin: e.pressureMin,
        pressureMax: e.pressureMax,
        tilt: e.tilt,
        orientation: e.orientation,
        inRange: !gone,
      ),
    );
    // The drawn pointer follows it, as a pen pointing (the viewer's too).
    if (!gone) _mouseAt.value = e.localPosition;
    return true;
  }

  void _penQueue(PenSample s) {
    _penHeld.add(s);
    _penNear = penFlags(s) != 0;
    _penLast = Offset(s.x, s.y);
    if (_penScheduled) return;
    _penScheduled = true;
    SchedulerBinding.instance.scheduleFrameCallback((_) => _penFlush());
    SchedulerBinding.instance.ensureVisualUpdate();
  }

  void _penFlush() {
    _penScheduled = false;
    final id = _textureId;
    final lines = penBatch(_penHeld);
    _penHeld.clear();
    if (id == null || lines.isEmpty) return;
    try {
      agent.agentPen(textureId: id, lines: lines.join('\n'));
    } catch (_) {}
  }

  /// The pen lifted and out of range at once, not on the next frame (an
  /// app in the background draws none): the app sent away mid-stroke.
  void _penLift() {
    if (!_penNear) return;
    _penHeld.add(PenSample(x: _penLast.dx, y: _penLast.dy, inRange: false));
    _penNear = false;
    _penFlush();
  }

  /// Remote Printing on or off for every session here, as the browser
  /// viewer keeps it in its browser; this one's agent is told now.
  void _setRemotePrinting(bool on) {
    unawaited(AppScope.of(context).settings.setRemotePrinting(on));
    _agentCall((id) => agent.agentPrinting(textureId: id, on_: on));
    setState(() {});
    final l = context.l10n;
    _notices
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(
            on
                ? l.sessionRemotePrintingOn(_host.label)
                : l.sessionRemotePrintingOff(_host.label),
          ),
        ),
      );
  }

  /// The printout shown is dealt with: the next one shows.
  void _printoutDone() {
    if (_printouts.isEmpty) return;
    setState(() => _printouts.removeAt(0));
  }

  /// Print. On Android, the system's print dialog, with the PDF handed
  /// over as it is; elsewhere (Windows, Linux) the system's own PDF app
  /// opens it, to print from there, as the browser viewer's Print opens the
  /// browser's PDF viewer. Periscope never reads the PDF itself: it's from
  /// another computer, and the system's viewers are built for that.
  Future<void> _printPrintout() async {
    if (!Platform.isAndroid) return _openPrintout();
    if (_printouts.isEmpty) return;
    final p = _printouts.first;
    final l = context.l10n;
    _printoutDone();
    try {
      final file = await _printoutFolder.write(p);
      final printed =
          await const MethodChannel('app.periscope/downloads').invokeMethod<bool>(
            'printPdf',
            <String, String>{'path': file.path, 'name': p.name},
          ) ??
          false;
      if (!printed) throw const FileSystemException('no printing here');
    } catch (e) {
      if (!mounted) return;
      _notices.showSnackBar(
        SnackBar(content: Text(l.printedCouldntPrint(p.name, '$e'))),
      );
    }
  }

  /// Open: in the device's own PDF app.
  Future<void> _openPrintout() async {
    if (_printouts.isEmpty) return;
    final p = _printouts.first;
    final l = context.l10n;
    _printoutDone();
    try {
      final file = await _printoutFolder.write(p);
      final opened = Platform.isAndroid
          ? await const MethodChannel('app.periscope/downloads')
                    .invokeMethod<bool>('openPdf', <String, String>{
                      'path': file.path,
                    }) ??
                false
          : await launchUrl(Uri.file(file.path));
      if (!opened) throw const FileSystemException('no app opens PDFs here');
    } catch (e) {
      if (!mounted) return;
      _notices.showSnackBar(
        SnackBar(content: Text(l.printedCouldntOpen(p.name, '$e'))),
      );
    }
  }

  /// Save: where downloads go (the Files Folder, or asked).
  Future<void> _savePrintout() async {
    if (_printouts.isEmpty) return;
    final p = _printouts.first;
    final l = context.l10n;
    final settings = AppScope.of(context).settings;
    final messenger = _notices;
    _printoutDone();
    try {
      final temp = await _printoutFolder.write(p);
      final where = await keepDownload(temp, p.name, settings: settings);
      if (where == null) return;
      messenger.showSnackBar(SnackBar(content: Text(l.filesSaved(where))));
    } catch (e) {
      messenger.showSnackBar(
        SnackBar(content: Text(l.printedCouldntSave(p.name, '$e'))),
      );
    }
  }

  void _setPenPressure(bool on) {
    unawaited(AppScope.of(context).settings.setPenPressure(on));
    setState(() {});
    final l = context.l10n;
    _notices
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(on ? l.sessionPenPressureOn : l.sessionPenPressureOff),
        ),
      );
  }

  /// The conversation with whoever's at the computer (see ChatController):
  /// Sent, Seen and typing said both ways once the agent's About says
  /// chat_live.
  late final ChatController _chat = ChatController(
    onTyping: (typing) => _agentCall(
      (id) => agent.agentChatTyping(textureId: id, typing: typing),
    ),
    onSeen: (seen) =>
        _agentCall((id) => agent.agentChatSeen(textureId: id, id: seen)),
  );

  /// What's half written, kept while the sheet is closed and opened again.
  final TextEditingController _chatDraft = TextEditingController();
  bool _chatBeside = false;
  bool _chatSheet = false;

  /// The newest message while chat is closed, under the toolbar for 6 s.
  ChatMessage? _chatPeek;
  Timer? _chatPeekTimer;

  bool get _chatShown => _chatBeside || _chatSheet;

  void _agentCall(void Function(int id) call) {
    final id = _textureId;
    if (id == null) return;
    try {
      call(id);
    } catch (_) {
      // The session's over.
    }
  }

  /// The window in front, and this session the one it shows (not a tab
  /// behind another, nor behind the host list).
  bool get _sessionInFront =>
      appInFront() && mounted && isSessionVisible(context);

  /// Chat in sight and the app in front: what's there is Seen, and its
  /// notification has done its job.
  void _chatInSight() {
    final on = _chatShown && _sessionInFront;
    if (on && !_chat.shown) unawaited(ChatAlerts.clear(key: widget.host.id));
    _chat.shown = on;
  }

  void _openChat() {
    _chatPeekTimer?.cancel();
    setState(() => _chatPeek = null);
    unawaited(ChatAlerts.clear(key: widget.host.id));
    if (MediaQuery.sizeOf(context).width >= 720) {
      setState(() => _chatBeside = true);
      _chatInSight();
      return;
    }
    _chatSheet = true;
    _chatInSight();
    setState(() {});
    unawaited(
      showModalBottomSheet<void>(
        context: context,
        sheetAnimationStyle: psSheetStyle(context),
        isScrollControlled: true,
        useSafeArea: true,
        showDragHandle: false,
        builder: (sheet) => Padding(
          // Above the keyboard.
          padding: EdgeInsets.only(
            bottom: MediaQuery.viewInsetsOf(sheet).bottom,
          ),
          child: SizedBox(
            height: MediaQuery.sizeOf(sheet).height * 0.62,
            child: _chatPanel(
              sheet: true,
              onClose: () => Navigator.of(sheet).pop(),
            ),
          ),
        ),
      ).whenComplete(() {
        _chatSheet = false;
        _chatInSight();
        if (mounted) setState(() {});
      }),
    );
  }

  void _closeChatBeside() {
    setState(() => _chatBeside = false);
    _chatInSight();
  }

  Widget _chatSide(BuildContext context) => SizedBox(
    width: ChatPanel.width,
    child: DecoratedBox(
      decoration: BoxDecoration(
        border: Border(left: BorderSide(color: PsColors.of(context).border)),
      ),
      child: _chatPanel(onClose: _closeChatBeside),
    ),
  );

  Widget _chatPanel({required VoidCallback onClose, bool sheet = false}) {
    final l = context.l10n;
    return ChatPanel(
      title: l.sessionChatWith(_host.label),
      empty: l.sessionChatEmpty(_host.label),
      computer: _host.label,
      controller: _chat,
      draft: _chatDraft,
      sheet: sheet,
      onSend: _sendChat,
      onClose: onClose,
    );
  }

  bool _sendChat(String text) {
    final id = _textureId;
    if (id == null) return false;
    final random = math.Random.secure();
    final key = List<String>.generate(
      12,
      (_) => random.nextInt(16).toRadixString(16),
    ).join();
    _chat.add(
      ChatMessage(
        id: key,
        mine: true,
        from: '',
        text: text,
        at: DateTime.now(),
      ),
    );
    try {
      agent.agentChat(textureId: id, id: key, text: text);
    } catch (_) {
      // The session's over.
    }
    return true;
  }

  /// Leave a Note: through the server for a computer of the server's (it
  /// keeps it, and the computer's page says when it's read), straight on
  /// the agent otherwise; shown there once nobody's connected.
  Future<void> _leaveNote() async {
    final l = context.l10n;
    final server = AppScope.of(context).server;
    final device = _host.fromServer ? server?.deviceFor(_host) : null;
    final host = _host.label;
    final left = await showLeaveNote(
      context,
      host: host,
      leave: (text) async {
        if (server != null && device != null) {
          return leaveNoteOn(server, device.id, text, l.noteFailed);
        }
        final id = _textureId;
        if (id == null) return l.noteFailed;
        try {
          agent.agentLeaveNote(
            textureId: id,
            id: '${DateTime.now().microsecondsSinceEpoch.toRadixString(36)}${math.Random().nextInt(1 << 30).toRadixString(36)}',
            text: text,
          );
          return null;
        } catch (_) {
          return l.noteFailed;
        }
      },
    );
    if (!left || !mounted) return;
    _notices.showSnackBar(SnackBar(content: Text(l.noteLeft(host))));
  }

  void _chatHeard(String id, String from, String text, int at) {
    if (_chat.has(id, mine: false)) return;
    final m = ChatMessage(
      id: id,
      mine: false,
      from: from,
      text: text,
      at: DateTime.fromMillisecondsSinceEpoch(at * 1000),
    );
    _chat.add(m);
    final alert = chatAlert(
      open: _chatShown,
      front: _sessionInFront,
      sound: _soundOn,
    );
    // A soft sound while it isn't in sight, as Play Sound allows.
    if (alert.chime) unawaited(agent.chatChime());
    // Out of sight: the system's notification, answered from there.
    if (alert.notify) {
      final l = context.l10n;
      unawaited(
        ChatAlerts.show(
          key: widget.host.id,
          title: from,
          text: text,
          unread: _chat.unread,
          channelName: l.sessionChat,
          reply: l.chatReplyTo(from),
          summary: l.chatNewMessages(_chat.unread),
          send: l.sessionChatSend,
          open: l.sessionChatOpen,
        ),
      );
    }
    if (_chatShown) return;
    _chatPeekTimer?.cancel();
    // In the notice's place: the message is what's new.
    _notices.hideCurrentSnackBar();
    setState(() => _chatPeek = m);
    _chatPeekTimer = Timer(const Duration(seconds: 6), () {
      if (mounted) setState(() => _chatPeek = null);
    });
  }

  /// A reply typed in the notification, for this session.
  void _chatReplied(String key, String text) {
    if (key != widget.host.id || text.trim().isEmpty) return;
    _sendChat(text.trim());
  }

  Future<void> _windowToFront() async {
    try {
      if (await windowManager.isMinimized()) await windowManager.restore();
      await windowManager.show();
      await windowManager.focus();
    } catch (_) {
      // Left where it is.
    }
  }

  /// The notification's Open, for this session: its tab to the front, the
  /// window too (a desktop), and its chat open.
  void _chatOpened(String key) {
    if (key != widget.host.id || !mounted) return;
    if (SessionFrame.maybeOf(context) != null) {
      AppScope.of(context).sessions.open(widget.host, SessionKind.desktop);
    }
    if (!kIsWeb && Platform.isWindows) unawaited(_windowToFront());
    // Once the tab's shown, so chat opens at this window's width.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && !_chatShown) _openChat();
    });
  }

  /// The agent's computer can make a virtual display for this screen: one
  /// its size and refresh rate, shown alone after the monitors. It stays
  /// while connected (windows moved onto it stay there), and goes after.
  bool _agentVirtualDisplay = false;

  /// Which screen the virtual display is, once made.
  int? _virtualScreen;
  bool _virtualWanted = false;

  /// The screen size it was asked for, in pixels: turning a phone asks
  /// again.
  Size? _virtualAsked;
  Timer? _virtualResize;

  /// This screen, in its pixels, and its scale.
  (Size, double) _screenForVirtual() {
    final view = View.of(context);
    final display = view.display;
    final size = display.size.isEmpty ? view.physicalSize : display.size;
    // A display's size stays as it's mounted; the window's says which way
    // a phone is held.
    final upright = view.physicalSize.height > view.physicalSize.width;
    final turned = (size.height > size.width) != upright;
    return (
      turned ? Size(size.height, size.width) : size,
      display.devicePixelRatio,
    );
  }

  void _askVirtual() {
    final id = _textureId;
    if (id == null) return;
    final (size, scale) = _screenForVirtual();
    _virtualAsked = size;
    try {
      agent.agentVirtualDisplay(
        textureId: id,
        width: size.width.round(),
        height: size.height.round(),
        scale: scale,
      );
    } catch (_) {
      // The session's over.
    }
  }

  void _pickVirtual() {
    final at = _virtualScreen;
    if (at != null) {
      _showMonitor(at);
      return;
    }
    _virtualWanted = true;
    _askVirtual();
    _notices
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(content: Text(context.l10n.sessionVirtualDisplayMaking)),
      );
  }

  /// The agent's answer: the virtual display made (and which screen it is),
  /// or gone.
  void _virtualSaid(int? screen) {
    final l = context.l10n;
    final first = _virtualScreen == null;
    String? say;
    // Shown once it's made, and again after a reconnect if it was being
    // looked at (asked for again then, it leaves the view as it is).
    if (screen != null && (first || _monitorShown == screen)) {
      _virtualScreen = screen;
      _showMonitor(screen);
    }
    setState(() {
      if (screen != null) {
        _virtualScreen = screen;
        if (first) say = l.sessionVirtualDisplayAdded;
      } else {
        if (_virtualWanted && _virtualScreen == null) {
          say = l.sessionVirtualDisplayFailed;
        }
        if (_monitorShown != null && _monitorShown == _virtualScreen) {
          _monitorShown = null;
        }
        _virtualScreen = null;
        _virtualWanted = false;
      }
    });
    final text = say;
    if (text == null) return;
    _notices
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text)));
  }

  /// Turned or resized: the display follows, while it's what's shown.
  void _followScreenForVirtual() {
    if (!_virtualWanted || _monitorShown != _virtualScreen) return;
    _virtualResize?.cancel();
    _virtualResize = Timer(const Duration(milliseconds: 600), () {
      if (!mounted) return;
      if (_screenForVirtual().$1 != _virtualAsked) _askVirtual();
    });
  }

  /// Android's controllers, read by the app's own side while an agent
  /// session is in front (MainActivity); Linux's and Windows' are read in
  /// the bridge.
  static const MethodChannel _padsChannel = MethodChannel(
    'app.periscope/gamepads',
  );
  bool _padsOn = false;
  bool _padsWatched = false;

  /// Whether the computer has said what it is (About), and so whether it
  /// takes controllers.
  bool _aboutHeard = false;

  /// Controllers touched before the computer said whether it takes them
  /// (a button pressed while connecting): said once it has.
  final List<String> _padsToSay = <String>[];

  /// Android's controllers' first touches, watched while the session's in
  /// front (Linux's and Windows' are found in the bridge).
  void _watchPads(bool want) {
    if (!Platform.isAndroid || want == _padsWatched) return;
    _padsWatched = want;
    if (want) {
      _padsOwner = this;
      _listenToPads();
      unawaited(_padsChannel.invokeMethod<void>('watch', true));
    } else if (identical(_padsOwner, this)) {
      // Only while it's this session's: another in front keeps it.
      unawaited(_padsChannel.invokeMethod<void>('watch', false));
      _letPadsGo();
    }
  }

  /// Whether this session is the one shown (not a tab behind another, or
  /// the app put away).
  bool _inFront = true;

  /// The session the controllers' channel answers to (Android has one for
  /// the app): the one in front, never one hidden or gone.
  static Object? _padsOwner;

  /// The channel let go once this session neither watches nor plays.
  void _letPadsGo() {
    if (!identical(_padsOwner, this) || _padsWatched || _padsOn) return;
    _padsChannel.setMethodCallHandler(null);
    _padsOwner = null;
  }

  /// A controller touched for the first time this session: said (whether it
  /// plays on the computer, as the browser viewer says it), and in the
  /// computer's log what this device found.
  void _controllerSeen(String description) {
    final id = _textureId;
    // Said by the session in front only (each of a computer's sessions
    // watches the controllers): a hidden one's would be about another.
    if (id == null || !mounted || !_inFront) return;
    if (!_aboutHeard) {
      _padsToSay.add(description);
      return;
    }
    final takes = _agentGamepads;
    try {
      agent.agentNote(
        textureId: id,
        text: 'controller seen: $description${!takes ? ', not offered by the computer' : _viewOnly ? ', only watching' : ''}',
      );
    } catch (_) {
      // The session's over.
    }
    final l = context.l10n;
    final name = _host.label;
    _notices
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(
            takes && _viewOnly
                ? l.sessionControllerViewOnly(name)
                : takes
                ? l.sessionControllerConnected(name)
                : _agentOsId == 'windows'
                ? l.sessionControllerNeedsDriver(name)
                : l.sessionControllerUnsupported(name),
          ),
        ),
      );
  }

  void _listenToPads() {
    _padsChannel.setMethodCallHandler((call) async {
      final id = _textureId;
      if (id == null) return;
      final args = call.arguments;
      try {
        if (call.method == 'seen' && args is String) {
          _controllerSeen(args);
        } else if (!_padsOn) {
          return;
        } else if (call.method == 'pad' && args is Map) {
          agent.agentGamepad(
            textureId: id,
            pad: args['pad'] as int,
            buttons: args['buttons'] as int,
            sticks: (args['sticks'] as List<Object?>).cast<int>(),
            triggers: (args['triggers'] as List<Object?>).cast<int>(),
          );
        } else if (call.method == 'gone' && args is int) {
          agent.agentGamepadGone(textureId: id, pad: args);
        }
      } catch (_) {
        // The session's over: nothing to play.
      }
    });
  }

  void _updateGamepads(bool want) {
    if (want == _padsOn) return;
    // Linux's and Windows': the bridge reads them, and sends them only
    // while this says (so one session at a time, and never View Only).
    if (!Platform.isAndroid) {
      final id = _textureId;
      if (id == null) return;
      _padsOn = want;
      agent.agentGamepadsOn(textureId: id, enabled: want);
      return;
    }
    _padsOn = want;
    if (want) {
      _padsOwner = this;
      _listenToPads();
      unawaited(_padsChannel.invokeMethod<void>('enable', true));
    } else if (identical(_padsOwner, this)) {
      unawaited(_padsChannel.invokeMethod<void>('enable', false));
      _letPadsGo();
    }
  }

  /// The mouse captured for games (Android's pointer capture; on Windows its
  /// raw input with the pointer held in the window, on Linux X11 XInput2's
  /// raw motion with the pointer grabbed): it moves the computer's pointer
  /// by how far it goes, as a mouse plugged in there would, and can't leave
  /// the session.
  /// The Monitors menu's item for the virtual display.
  static const int _virtualItem = -2;

  /// The Monitors menu's Follow Remote Cursor and Follow Remote Window
  /// Focus (switches, under the monitors).
  static const int _followCursorItem = -3;
  static const int _followFocusItem = -4;

  static const MethodChannel _mouseChannel = MethodChannel(
    'app.periscope/mouse',
  );
  bool _mouseCaptured = false;

  /// Where the computer has its pointer (fractions of the picture; null on
  /// a monitor not shown), which is where it's drawn while the mouse is
  /// captured.
  Offset? _agentPointer;

  void _drawAgentPointer() {
    final at = _agentPointer;
    final remote = _viewport.remote;
    _mouseAt.value = at == null
        ? null
        : _viewport.toScreen(
            Offset(at.dx * remote.width, at.dy * remote.height),
          );
  }

  static bool get _canCaptureMouse => Platform.isAndroid || Platform.isWindows || Platform.isLinux;

  /// Every desktop kind: the agent takes the movement itself, RDP and VNC
  /// the place it moves the pointer to.
  bool get _mouseCapturable => _canCaptureMouse && !_viewOnly;

  Future<void> _captureMouse(bool on) async {
    if (!_canCaptureMouse || (!on && !_mouseCaptured)) return;
    _mouseChannel.setMethodCallHandler(_onCapturedMouse);
    final got = await _mouseChannel.invokeMethod<bool>('capture', on) ?? false;
    if (!mounted) return;
    // Drawn where the computer has it (the agent says; elsewhere, where
    // the pointer last went), not where the mouse was caught.
    if (got && _isAgent) _drawAgentPointer();
    final input = _input;
    // Not when only watching: View Only lets the mouse go and clears it,
    // and this answer can come after.
    if (got && !_isAgent && input != null && !_viewOnly) _mouseAt.value = _viewport.toScreen(input.position);
    setState(() => _mouseCaptured = on && got);
    mouseCaptured.value = _mouseCaptured && !Platform.isAndroid;
    if (!on) return;
    final l = context.l10n;
    _notices
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(
            got
                ? l.sessionMouseCaptured
                : Platform.isAndroid
                ? l.sessionNoMouse
                // A Wayland desktop without the pointer lock protocols; X11
                // and Windows only refuse when something else holds it.
                : Platform.isLinux && Platform.environment['WAYLAND_DISPLAY'] != null
                ? l.sessionMouseWayland
                : l.sessionMouseRefused,
          ),
        ),
      );
  }

  Future<void> _onCapturedMouse(MethodCall call) async {
    final input = _input;
    final id = _textureId;
    final args = call.arguments;
    if (call.method == 'released') {
      mouseCaptured.value = false;
      if (mounted) setState(() => _mouseCaptured = false);
      return;
    }
    // Input for the app lock's idle time; nothing goes on while it's locked.
    if (!_captured.take()) return;
    if (input == null || id == null || input.viewOnly) return;
    switch (call.method) {
      case 'move' when args is List:
        // As the mouse moved, unscaled, as games want it.
        final dx = (args[0] as num).toDouble(), dy = (args[1] as num).toDouble();
        if (!_isAgent) {
          // The computer draws no pointer back: drawn where it's reckoned.
          input.moveBy(dx, dy, _viewport.remote);
          _mouseAt.value = _viewport.toScreen(input.position);
          return;
        }
        _follow.moved();
        try {
          agent.agentMoveBy(textureId: id, dx: dx, dy: dy);
        } catch (_) {
          // The session's over.
        }
      case 'buttons' when args is int:
        input.setButtons(args);
      case 'wheel' when args is List:
        input.wheel(
          dx: (args[0] as num).toDouble(),
          dy: (args[1] as num).toDouble(),
        );
    }
  }

  /// How the connection to the agent is doing, as it last said.
  rust.BridgeEvent_AgentQuality? _quality;

  /// Forgets [_quality] when the agent stops reporting it, so the
  /// indicator never shows a level that is no longer true (the viewer
  /// does the same).
  Timer? _qualityStale;

  /// The level forgotten when reports stopped, so the notices compare the
  /// next report with it ("Full quality again") rather than with nothing.
  rust.BridgeEvent_AgentQuality? _qualityBefore;

  /// The sign-in or lock screen (or an admin prompt) is up on an agent
  /// computer whose agent runs for one person, so it can't show it.
  bool _signInOutOfReach = false;

  /// The agent takes files over the session (it says so; one from before
  /// doesn't): Browse Files, Send Files and a drop go there, with no SSH.
  bool _agentFiles = false;
  bool _startedInFiles = false;
  bool get _soundOn => _soundChoice ?? _soundAsked;

  /// Periscope's agent can start or stop its sound at any time; RDP agrees
  /// on sound when it connects, so it can only be muted, and only when it
  /// was asked for. VNC has none.
  bool get _soundSwitchable => _isAgent || (!_isVnc && _soundAsked);
  Timer? _reconnectTimer;

  bool _keysVisibleSet = false;

  /// The default scaling is applied once, to the first frame; after that the
  /// view is the user's.
  bool _scalingApplied = false;
  double _lastPanZoomScale = 1;

  /// Set once the user zooms or pans the view themselves; until then the
  /// default scaling follows the screen turning.
  bool _userZoomed = false;
  bool? _areaPortrait;

  /// The overview of a zoomed desktop, shown while it is being moved.
  bool _minimapShown = false;
  Timer? _minimapTimer;

  /// The magnifier: where the finger is while it shows, and which finger.
  final ValueNotifier<Offset?> _loupeAt = ValueNotifier<Offset?>(null);
  int? _loupeFinger;
  bool _loupeArmed = false;

  /// Pointers that went down on the overview, which moves the view rather
  /// than touching the desktop under it.
  final Set<int> _overlayPointers = <int>{};

  /// The performance overlay's measurements.
  final StatsHistory _stats = StatsHistory();

  /// A camera flash over the desktop as a screenshot is taken.
  bool _flash = false;

  /// Record Session: when the recording started and the file it goes
  /// into (null while not recording), and a tick for its badge.
  DateTime? _recordingSince;
  String? _recordingPath;
  int? _recordingTexture;
  String _recordingHost = '';
  Timer? _recordingTick;

  /// A recording being started: a second Record does nothing, a stop wins.
  final RecordingStart _recordingStart = RecordingStart();
  final ValueNotifier<Duration> _recordedFor = ValueNotifier<Duration>(
    Duration.zero,
  );

  /// Set as the screen goes, when it can't be rebuilt any more.
  bool _disposed = false;

  /// Where a recording's notes go, and in which words, kept from when it
  /// started: it can finish as this screen goes.
  SessionNotices? _recordingMessenger;
  AppLocalizations? _recordingWords;
  SettingsStore? _recordingSettings;

  /// The text last copied on the computer, for Copy the Computer's
  /// Clipboard (whether or not the clipboard is shared).
  String? _remoteClipboard;

  /// The microphone (RDP, when the host sends it): set up with this
  /// session, muted here from the bar, and whether the computer is
  /// listening now.
  bool _micSent = false;
  bool _micMuted = false;
  bool _micOpen = false;

  /// The computer asked for the microphone and this device's couldn't be
  /// opened.
  bool _micFailed = false;

  late final ClipboardSync _clip = ClipboardSync(
    read: () async => (await Clipboard.getData(Clipboard.kTextPlain))?.text,
    send: (text) => _input?.clipboard(text),
    // Files copied here (in Dolphin, in Explorer) paste on the remote, where
    // the server takes files over the clipboard: RDP, and Windows servers.
    readFiles: ClipboardFiles.supported && (!_isVnc || _isAgent)
        ? () async => (_isAgent ? _agentFiles : _filesSupported)
              ? ClipboardFiles.read()
              : const <String>[]
        : null,
    sendFiles: _offerClipboardFiles,
    fromRemote: (path) => _copyFolders.any((f) => path.startsWith('$f/')),
  );

  /// Puts files copied on this computer on the remote's clipboard, as a
  /// copy of text goes there: ready for Ctrl+V.
  Future<void> _offerClipboardFiles(List<String> paths) async {
    final id = _textureId;
    if (id == null || paths.isEmpty) return;
    if (_isAgent) {
      await _agentCopy(id, paths);
      return;
    }
    debugPrint('FILES offering ${paths.length} copied here');
    rdp.offerRdpFiles(textureId: id, paths: paths);
  }

  late final AppLifecycleListener _lifecycle;

  /// What Periscope's agent was last told, for the texture it was told
  /// for: the screen's refresh rate, and whether the session is out of
  /// sight.
  (int, int, bool, Size)? _agentTold;
  Timer? _clipPoll;

  final RemoteCursor _remoteCursor = RemoteCursor();

  /// The desktop size last asked of the server, to tell a real window change
  /// from a rebuild.
  (int, int, int?)? _requestedDesktop;

  /// The remote desktop's monitors, when it has more than one, and which one
  /// is being shown on its own (null: all of them).
  List<Rect> _monitors = const <Rect>[];
  int? _monitorShown;
  Timer? _resizeDebounce;

  /// Refreshes the host's preview now and then, so even a session that ends
  /// badly leaves a recent picture behind.
  Timer? _previewTimer;
  PreviewStore? _previews;

  /// Where the mouse is over the desktop, or null when it is elsewhere. A
  /// notifier rather than state, so moving the mouse repaints the pointer
  /// and nothing else.
  final ValueNotifier<Offset?> _mouseAt = ValueNotifier<Offset?>(null);

  static bool get _isTouchPlatform => Platform.isAndroid || Platform.isIOS;

  /// A VNC-shaped session: VNC itself, or Periscope's agent, which takes the
  /// same input and is closed the same way.
  bool get _isVnc => widget.host.protocol == Protocol.vnc || _isAgent;

  bool get _isAgent => widget.host.protocol == Protocol.agent;

  HostStore? _hostStore;

  /// The host as it is now, not as it was when the tab opened, so a fix made
  /// through Edit Host (a username, a port) applies on the next Reconnect.
  /// The protocol stays the tab's own. Reads a store kept from
  /// didChangeDependencies, so it is safe during dispose.
  Host get _host =>
      _hostStore?.hosts.where((h) => h.id == widget.host.id).firstOrNull ??
      widget.host;

  @override
  void initState() {
    super.initState();
    // Listening to the app lock from the start (see [_releaseForLock]).
    _captured;
    HardwareKeyboardState.instance.addListener(_onHardwareKeyboard);
    _imeFocus.addListener(() => setState(() {}));
    _focus.addListener(_updateKeyCapture);
    _focus.addListener(() {
      if (!_focus.hasFocus) _releaseHeldKeys();
    });
    FullScreen.instance.addListener(_updateKeyCapture);
    GestureBinding.instance.pointerRouter.addGlobalRoute(_edgeBeyond);
    PictureInPicture.instance.addListener(_onPictureInPicture);
    unawaited(
      PictureInPicture.instance.supported.then((supported) {
        if (mounted) setState(() => _pipSupported = supported);
      }),
    );
    _lifecycle = AppLifecycleListener(
      onResume: _checkClipboard,
      onStateChange: (state) {
        // Mid-stroke: lifted now, before the agent hears the app's away, so
        // nothing stays pressed at the computer (no frame comes to send it).
        if (state != AppLifecycleState.resumed) _penLift();
        _updateClipboardPolling();
        _updateKeyCapture();
        _updateAgentStream();
        if (state != AppLifecycleState.resumed) _releaseHeldKeys();
        _chatInSight();
        if (state == AppLifecycleState.resumed && _chatShown) {
          unawaited(ChatAlerts.clear(key: widget.host.id));
        }
      },
    );
    ChatAlerts.listen(_chatReplied, open: _chatOpened);
    WidgetsBinding.instance.addPostFrameCallback((_) => _connect());
  }

  bool get _sharingClipboard =>
      _host.shareClipboard ?? AppScope.of(context).settings.shareClipboard;

  void _checkClipboard() {
    if (!mounted || !_hasFrame || !_sharingClipboard) return;
    unawaited(_clip.check());
    unawaited(_checkClipboardImage());
  }

  /// The clipboard's copy count when last looked at, and when a picture
  /// from the agent's computer was last put there (its own copy isn't news
  /// to send back).
  int? _imageStamp;
  DateTime _imagePutAt = DateTime.fromMillisecondsSinceEpoch(0);

  /// A picture copied here, since the last look, goes onto the agent's
  /// computer's clipboard, as text does.
  Future<void> _checkClipboardImage() async {
    final id = _textureId;
    if (!_isAgent || !_agentFiles || id == null || !ClipboardImage.supported) {
      return;
    }
    final stamp = await ClipboardImage.stamp();
    if (stamp == null || stamp == _imageStamp) return;
    final first = _imageStamp == null;
    _imageStamp = stamp;
    // What was copied before the session isn't sent; nor the picture that
    // just came from there.
    if (first ||
        DateTime.now().difference(_imagePutAt) < const Duration(seconds: 2)) {
      return;
    }
    final png = await ClipboardImage.read();
    if (png == null || !mounted) return;
    try {
      await agent.agentClipboardImage(textureId: id, png: png);
      debugPrint('CLIPBOARD picture sent, ${png.length} bytes');
    } catch (e) {
      debugPrint('CLIPBOARD picture not sent: $e');
    }
  }

  /// Desktop platforms get no notice when the clipboard changes, so it is
  /// checked every couple of seconds while this window is in front, and not
  /// at all otherwise. Android is only checked on resume: it announces every
  /// clipboard read to the user, so polling there would be both noisy and
  /// rude.
  void _updateClipboardPolling() {
    final active =
        WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;
    final want =
        !_isTouchPlatform &&
        active &&
        _hasFrame &&
        mounted &&
        isSessionVisible(context) &&
        _sharingClipboard;
    if (want && _clipPoll == null) {
      _clipPoll = Timer.periodic(
        const Duration(seconds: 2),
        (_) => _checkClipboard(),
      );
    } else if (!want) {
      _clipPoll?.cancel();
      _clipPoll = null;
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _touch.mode = AppScope.of(context).settings.touchMode;
    if (!_keysVisibleSet) {
      _keysVisibleSet = true;
      _keysVisible =
          _isTouchPlatform &&
          AppScope.of(context).settings.showKeyBar &&
          !HardwareKeyboardState.instance.value;
    }
    // Kept so dispose, which cannot look up the tree, can still save one.
    _previews = AppScope.of(context).previews;
    _hostStore = AppScope.of(context).hosts;
    _notices.fallback = ScaffoldMessenger.maybeOf(context);
    _followWindowSize();
    // Also runs when this tab is shown or hidden: only the tab in front
    // polls the clipboard.
    _updateClipboardPolling();
    // And its chat is only in sight (Seen) while it's the tab in front:
    // after this frame, as the count it clears is drawn above.
    isSessionVisible(context);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _chatInSight();
    });
  }

  /// The desktop to ask for: the host's fixed size, or this window in
  /// physical pixels with matching scaling, so text on the remote is the size
  /// it would be on this device.
  ///
  /// Measured from the window, not the space the desktop gets, so the soft
  /// keyboard or the key bar appearing does not resize the remote desktop.
  (int, int, int?) _desiredDesktop() {
    final fixed = _host.resolution;
    if (fixed != null && fixed != Resolution.server) {
      return (fixed.width, fixed.height, null);
    }
    final size = MediaQuery.sizeOf(context);
    final dpr = MediaQuery.devicePixelRatioOf(context);
    final pad = MediaQuery.paddingOf(context);
    final height = size.height - kToolbarHeight - pad.top - pad.bottom;
    // The protocol requires an even width between 200 and 8192.
    int physical(double logical) =>
        ((logical * dpr).round() ~/ 2 * 2).clamp(200, 8192);
    return (
      physical(size.width),
      physical(height),
      (dpr * 100).round().clamp(100, 500),
    );
  }

  /// Asks the server to follow the window, once the window has settled.
  void _followWindowSize() {
    // Across every monitor the desktop is those monitors, not the window.
    if (_span != null) return;
    // RDP asks for a fixed size as it connects; VNC can only ask once
    // signed in, so it asks for a fixed one here too. The server's own
    // size is never asked about.
    final fixed = _host.resolution;
    if (fixed == Resolution.server || (!_isVnc && fixed != null)) return;
    if (!_hasFrame) return;
    final id = _textureId;
    if (id == null) return;
    final want = _desiredDesktop();
    if (want == _requestedDesktop) return;
    _resizeDebounce?.cancel();
    // Dragging a window edge produces a size per frame; the server should
    // see only where it ends up.
    _resizeDebounce = Timer(const Duration(milliseconds: 500), () {
      if (!mounted || _textureId != id) return;
      _requestedDesktop = want;
      final (w, h, scale) = want;
      try {
        if (_isVnc) {
          // Servers of real screens say no, and aren't asked again.
          vnc.resizeVncDesktop(textureId: id, width: w, height: h);
        } else {
          rdp.resizeRdpDesktop(
            textureId: id,
            width: w,
            height: h,
            scale: scale,
          );
        }
      } catch (_) {
        // The session ended in the meantime; there is nothing to resize.
      }
    });
  }

  @override
  void dispose() {
    _disposed = true;
    _printoutFolder.forget();
    _followTimer?.cancel();
    _restartWatch?.dispose();
    _notices.dispose();
    final edge = _edgeFrame;
    if (edge != null) WidgetsBinding.instance.cancelFrameCallbackWithId(edge);
    GestureBinding.instance.pointerRouter.removeGlobalRoute(_edgeBeyond);
    _captured.dispose();
    // Closed on purpose: the agent needn't keep anything (a virtual
    // display) for this session to come back to.
    final leaving = _textureId;
    if (_isAgent && leaving != null) {
      try {
        agent.agentLeave(textureId: leaving);
      } catch (_) {
        // Already over.
      }
    }
    _updateGamepads(false);
    _watchPads(false);
    _virtualResize?.cancel();
    _chat.dispose();
    _chatDraft.dispose();
    _chatPeekTimer?.cancel();
    ChatAlerts.forget(_chatReplied, open: _chatOpened);
    unawaited(ChatAlerts.clear(key: widget.host.id));
    if (_mouseCaptured) {
      mouseCaptured.value = false;
      unawaited(_mouseChannel.invokeMethod<bool>('capture', false));
    }
    PictureInPicture.instance.removeListener(_onPictureInPicture);
    if (_pipOffered?.$1 ?? false) {
      unawaited(PictureInPicture.instance.offer(false));
    }
    // A session going away while small puts the window back.
    if (_small) {
      unawaited(PictureInPicture.instance.exit());
    }
    // A session across every monitor gives the window back as it goes.
    if (_span != null && FullScreen.instance.spanning) {
      unawaited(FullScreen.instance.set(false));
    }
    _clipPoll?.cancel();
    _dropTimeout?.cancel();
    _qualityStale?.cancel();
    _resizeDebounce?.cancel();
    _reconnectTimer?.cancel();
    _stableTimer?.cancel();
    _pictureWatch.dispose();
    _previewTimer?.cancel();
    _barFold.dispose();
    _minimapTimer?.cancel();
    _loupeAt.dispose();
    _agentAuth.dispose();
    _stats.dispose();
    _lifecycle.dispose();
    _remoteCursor.dispose();
    _mouseAt.dispose();
    HardwareKeyboardState.instance.removeListener(_onHardwareKeyboard);
    FullScreen.instance.removeListener(_updateKeyCapture);
    unawaited(SystemKeyCapture.instance.release(this));
    _touch.dispose();
    _teardown();
    _latch.dispose();
    // After the teardown, which finishes a recording.
    _recordingTick?.cancel();
    _recordedFor.dispose();
    _focus.dispose();
    _barScope.dispose();
    _imeFocus.dispose();
    _inputLog.dispose();
    for (final dir in _fileStaging) {
      unawaited(dir.delete(recursive: true).catchError((Object _) => dir));
    }
    super.dispose();
  }

  // Connection ---------------------------------------------------------------

  String get _endpoint => '${_host.address}:${_host.port}';

  /// Signed in, but still no picture after the session's own nudges and
  /// its request to restart the picture: connect again, as the user would.
  void _noPicture() {
    if (!mounted || _hasFrame || _ended) return;
    // Counting down to a retry already.
    if (_reconnectTimer?.isActive ?? false) return;
    debugPrint('SESSIONSTATUS no picture after signing in; connecting again');
    _reconnect(retrying: _retrying);
  }

  /// Ends the current session and releases its texture.
  void _teardown() {
    _connectGeneration++;
    // The session's gone: the mouse with it, or its pointer would stay
    // hidden and held with nothing to send to (and Reconnect unclickable).
    unawaited(_captureMouse(false));
    // A session that ends before it has been up a while hasn't earned a
    // fresh set of retries.
    _stableTimer?.cancel();
    _pictureWatch.cancel();
    // Let go of latched modifiers before the session goes, or a reconnect
    // would find Ctrl still held on the remote.
    _latch.sender = null;
    _events?.cancel();
    _events = null;
    // A recording ends with its session, and is saved.
    unawaited(_finishRecording());
    final id = _textureId;
    if (id != null) {
      // Closing drops the input channel, which is what ends the session
      // thread on the Rust side for both protocols.
      if (_isVnc) {
        unawaited(vnc.closeVncSession(textureId: id));
      } else {
        unawaited(rdp.closeRdpSession(textureId: id));
      }
      // The last look at the desktop goes to the host list; the texture is
      // released only after that copy is taken.
      final capture = _hasFrame ? _capturePreview(id) : Future<void>.value();
      unawaited(capture.whenComplete(() => tex.disposeTexture(textureId: id)));
    }
    _textureId = null;
    _cardTextureId = null;
    _picturesOnCard = false;
    _input = null;
    unawaited(_jumpForward?.close());
    _jumpForward = null;
    _jumpClient?.close();
    _jumpClient = null;
  }

  /// The RDP options that need looking up before connecting: the folder to
  /// share, the microphone (asking Android for it the first time), and the
  /// gateway and its password.
  Future<
    ({
      String? folder,
      bool microphone,
      String? gateway,
      String? gatewayUsername,
      String? gatewayPassword,
    })
  >
  _rdpExtras(Host host) async {
    final scope = AppScope.of(context);
    final settings = scope.settings;
    String? folder;
    if (rdpSharesFolder && (host.shareFolder ?? settings.shareFolder)) {
      try {
        folder = (await transferFolder(settings)).path;
      } catch (_) {}
    }
    var microphone = host.microphone ?? settings.microphone;
    if (microphone && Platform.isAndroid) {
      try {
        microphone =
            await const MethodChannel('app.periscope/permissions')
                .invokeMethod<bool>('microphone') ??
            false;
      } catch (_) {
        microphone = false;
      }
    }
    final gateway = host.gateway?.trim();
    final hasGateway = gateway != null && gateway.isNotEmpty;
    return (
      folder: folder,
      microphone: microphone,
      gateway: hasGateway ? gateway : null,
      gatewayUsername: hasGateway ? host.gatewayUsername : null,
      gatewayPassword: hasGateway
          ? await scope.vault.gatewayPassword(host.id)
          : null,
    );
  }

  /// Opens the tunnel for a host reached through an SSH host, and returns the
  /// local end to connect to; the host's own address when there is none.
  /// Null means the tunnel could not be opened and the reason is shown.
  Future<(String, int)?> _route(Host host, int generation) async {
    final jumpId = host.jumpHostId;
    // A gateway reaches the host itself; the address goes to it as is.
    final gateway = !_isVnc && (host.gateway?.trim().isNotEmpty ?? false);
    if (jumpId == null || gateway) return (host.address, host.port);
    final l = context.l10n;
    final hosts = AppScope.of(context).hosts.hosts;
    final jump = hosts.where((h) => h.id == jumpId).firstOrNull;
    if (jump == null) {
      _setStatus(l.sessionTunnelHostGone);
      return null;
    }
    _pendingStage = SessionStage.tunnel;
    _setStatus(l.sessionTunnelOpening(jump.label));
    final client = await openSshClient(context, jump);
    if (client == null) {
      _setStatus(l.sessionTunnelFailedHost(jump.label));
      return null;
    }
    if (!mounted || generation != _connectGeneration) {
      client.close();
      return null;
    }
    try {
      final forward = await ActiveForward.start(
        client,
        PortForward(
          kind: ForwardKind.local,
          listenPort: 0,
          targetHost: host.address,
          targetPort: host.port,
        ),
      );
      if (!mounted || generation != _connectGeneration) {
        unawaited(forward.close());
        client.close();
        return null;
      }
      _jumpClient = client;
      _jumpForward = forward;
      return ('127.0.0.1', forward.boundPort);
    } catch (e) {
      client.close();
      _setStatus(l.sessionTunnelFailed('$e'));
      return null;
    }
  }

  /// When a picture of this computer last went to the server.
  DateTime? _pictureSent;

  /// A computer on the Periscope Server gets a small picture of its screen on
  /// the server's list (when the server keeps them), from this session.
  Future<void> _sharePicture(Uint8List rgba, int width, int height) async {
    final scope = AppScope.of(context);
    final server = scope.server;
    if (server == null || !server.signedIn) return;
    // A host of this device's own kept in step with the web console, or one
    // shared with this person: their picture of it goes to the server too,
    // so their web card has it.
    if (!_host.id.startsWith(PeriscopeServer.hostPrefix)) {
      if (!scope.settings.syncWeb && !_host.sharedWithMe) return;
      if (_host.id.startsWith('quick:') || isBlankPicture(rgba)) return;
      final png = await pngFromRgba(rgba, width, height);
      if (png == null) return;
      try {
        await server.uploadHostPicture(_host.id, png);
      } on Object {
        // Cosmetic: never disturbs the session.
      }
      return;
    }
    final device = int.tryParse(
      _host.id.substring(PeriscopeServer.hostPrefix.length),
    );
    if (device == null) return;
    // A blank frame would replace the last good picture on the server.
    if (isBlankPicture(rgba)) return;
    _pictureSent = DateTime.now();
    final png = await pngFromRgba(rgba, width, height);
    if (png == null) return;
    try {
      await server.uploadPicture(device, png);
    } on Object {
      // Cosmetic: never disturbs the session.
    }
  }

  Future<void> _capturePreview(int textureId) async {
    final previews = _previews;
    // A Quick Connect session is not kept, so neither is its picture.
    if (previews == null || _host.id.startsWith('quick:')) return;
    try {
      final shot = await tex.snapshotTexture(
        textureId: textureId,
        maxWidth: 640,
      );
      if (shot == null) return;
      await previews.save(_host.id, shot.width, shot.height, shot.rgba);
      await _sharePicture(shot.rgba, shot.width, shot.height);
    } catch (_) {
      // A missing preview is cosmetic; never let it disturb a session.
    }
  }

  /// Tries again after a working session drops, a few times with growing
  /// waits, when the setting allows. A session that never worked is not
  /// retried: the cause (a wrong password, a refused certificate) will not
  /// fix itself. Returns whether a retry was scheduled.
  /// Whether the server ended the session deliberately, as the Rust side
  /// reports it (`SERVER_ENDED`, `SERVER_CLOSED` in periscope-rdp).
  /// How the agent's session says the computer turned this device away
  /// (periscope_stream::DENIED).
  static const String _agentDenied = "The computer didn't let this device in";

  /// Why an agent session ends when another device connects in its place
  /// (periscope_stream::REPLACED).
  static const String _agentReplaced =
      'another device connected to the computer';

  /// Why an agent session ends when someone on the computer removed this
  /// viewer (Together: the agent's "e removed", as periscope_stream says
  /// an ended session).
  static const String _agentRemoved = 'the computer ended the session: removed';

  /// Why an agent session ends when this helper handed a help session over
  /// to another (the agent's "e handed").
  static const String _agentHanded = 'the computer ended the session: handed';

  /// Why an agent session ends when it was ended from the server (the
  /// agent's "e ended"); stopped at the computer itself, it's "e stopped".
  static const String _agentEnded = 'the computer ended the session: ended';

  /// Why a session connecting again by itself ends when someone else is
  /// on now (who follows), or this device's other session
  /// (periscope_stream::BUSY, BUSY_SAME); and when it waited beside another
  /// and nobody answered (UNANSWERED).
  static const String _agentBusy = 'someone else is connected: ';
  static const String _agentBusySame =
      'this computer is open in another session here';
  static const String _agentUnanswered = 'nobody answered in time';

  /// How an agent session's end starts when the computer let this device in
  /// but couldn't share its screen (periscope_stream::NO_SCREEN); why, in
  /// the agent's words, follows.
  static const String _agentNoScreen = "the computer couldn't share its screen";

  /// The agent session dropped and is connecting again by itself, the last
  /// picture held (a note says so) until pictures come again.
  bool _resuming = false;

  /// This session, to the agent: kept while the screen is open, so a
  /// reconnect is the same session back (let straight in) and another
  /// session of this device is another viewer (asked about first).
  final String _agentInstance = () {
    final random = math.Random.secure();
    const digits = 'abcdefghijklmnopqrstuvwxyz0123456789';
    return String.fromCharCodes(
      List<int>.generate(16, (_) => digits.codeUnitAt(random.nextInt(36))),
    );
  }();

  /// The person said to take over from whoever is watching (Connect Here):
  /// said on the next connection only, never on one made again by itself.
  bool _takeNext = false;

  /// Another device (or session) took over: the ended page offers Connect
  /// Here, which takes it back only when the person says so.
  bool _replaced = false;

  /// Removed by someone on the computer (Together): Reconnect comes back
  /// watching, as its person says (the agent never gives it control).
  bool _removed = false;

  /// This device's identity for Periscope's agent, made once and kept with
  /// the app's secrets: pairing lasts as long as it does.
  Future<String> _agentIdentity() async {
    final vault = AppScope.of(context).vault;
    final kept = await vault.secret('agentIdentity');
    if (kept != null && kept.isNotEmpty) return kept;
    final made = await agent.newAgentIdentity();
    await vault.setSecret('agentIdentity', made);
    return made;
  }

  /// Back after a drop, as the web console and the browser viewer say it.
  void _saidReconnected() => _notices.showSnackBar(
    SnackBar(content: Text(context.l10n.sessionReconnected)),
  );

  static bool _endedOnPurpose(String? reason) =>
      reason != null &&
      (reason.startsWith('server ended the session') ||
          reason.startsWith('server closed the connection') ||
          // Ended at the computer (e ended, e stopped): a phone, browser or
          // Periscope Help that stopped sharing, or ended from the server.
          reason.startsWith('the computer ended the session'));

  bool _maybeReconnect(String why) {
    // It dropped: whatever it was building towards a clean slate is void.
    _stableTimer?.cancel();
    // Restarting: its page waits for the new start (Restart and Reconnect).
    if (_restartWatch != null) return true;
    // One of the server's computers may have been restarted (from here,
    // another device, or its page): its page then takes over.
    if (_host.fromServer && mounted) unawaited(_checkRestart());
    if (!mounted || !_wasLive || !AppScope.of(context).settings.autoReconnect) {
      return false;
    }
    if (_reconnectAttempts >= _maxReconnects) return false;
    _reconnectAttempts++;
    // A retry that signed in and dropped before its picture: its wait for
    // one is void too, or it would cut the countdown short.
    _pictureWatch.cancel();
    // The desktop as it was when it dropped, for the note to sit over; the
    // texture holds its last frame until the retry releases it.
    final id = _textureId;
    if (_hasFrame && id != null) unawaited(_capturePreview(id));
    var left = 1 << _reconnectAttempts;
    String countdown() => context.l10n.sessionReconnectingIn(
      left,
      _reconnectAttempts,
      _maxReconnects,
    );
    setState(() {
      _hasFrame = false;
      _retrying = true;
      _pendingStage = SessionStage.reconnecting;
      _status = countdown();
    });
    // Counting down in the note, a second at a time.
    _reconnectTimer?.cancel();
    _reconnectTimer = Timer.periodic(const Duration(seconds: 1), (t) {
      if (!mounted) return t.cancel();
      if (--left > 0) return setState(() => _status = countdown());
      t.cancel();
      _reconnect(retrying: true);
    });
    return true;
  }

  // Restart and Reconnect (restart_wait.dart) -------------------------------

  /// Restarted through Power: where it has got to, until it's back.
  RestartWatch? _restartWatch;

  /// When connecting was last tried once it was back.
  DateTime? _restartTried;

  /// Safe Mode, as the server said when the picture came (and once back).
  bool? _safeModeSaid;

  /// The computer started in Safe Mode: the bar says so.
  bool get _inSafeMode =>
      _host.fromServer &&
      (_safeModeSaid ??
          AppScope.of(context).server?.deviceFor(_host)?.safeMode ??
          false);

  /// Whether it's in Safe Mode, asked of the server.
  Future<void> _readSafeMode() async {
    final server = AppScope.of(context).server;
    final id = server?.deviceFor(_host)?.id;
    if (server == null || id == null) return;
    try {
      final d = await server.api('GET', '/devices/$id');
      if (mounted && d is Map) setState(() => _safeModeSaid = d['safe_mode'] == true);
    } on Object {
      // Said again next time.
    }
  }

  /// Dropped: if the server says the computer is restarting (from here,
  /// another device or its page), its Restarting page takes over.
  Future<void> _checkRestart() async {
    final server = AppScope.of(context).server;
    final id = server?.deviceFor(_host)?.id;
    if (server == null || id == null) return;
    try {
      final d = await server.api('GET', '/devices/$id');
      final r = d is Map ? (d['restart'] as Map?)?.cast<String, Object?>() : null;
      if (mounted && !_hasFrame && restartWaiting(r)) _beginRestart(first: r);
    } on Object {
      // The countdown carries on as before.
    }
  }

  /// Leaves the picture for the Restarting page, which waits for the
  /// computer's new start and then connects again by itself.
  void _beginRestart({Map<String, Object?>? first}) {
    final server = AppScope.of(context).server;
    final id = server?.deviceFor(_host)?.id;
    if (server == null || id == null || _restartWatch != null) return;
    _reconnectTimer?.cancel();
    _pictureWatch.cancel();
    _teardown();
    _restartTried = null;
    _restartWatch = RestartWatch(server, id, first: first)
      ..addListener(_restartMoved);
    setState(() {
      _hasFrame = false;
      _ended = false;
      _retrying = false;
      _unreachable = false;
      _technical = null;
    });
  }

  void _restartMoved() {
    final watch = _restartWatch;
    if (watch == null || !mounted) return;
    if (_hasFrame) return _endRestart();
    if (watch.late) {
      _endRestart();
      _teardown();
      setState(() {
        _ended = true;
        _status = context.l10n.restartLate(_host.label);
      });
      return;
    }
    // Back: connecting again, and again every few seconds while a try
    // doesn't get in (its agent may still be starting its services).
    final tried = _restartTried;
    if (watch.back &&
        (tried == null ||
            (DateTime.now().difference(tried) > const Duration(seconds: 12) &&
                (_ended || _pendingStage == SessionStage.connecting)))) {
      _restartTried = DateTime.now();
      _safeModeSaid = watch.safeMode;
      _reconnectAttempts = 0;
      _reconnect(retrying: true);
      return;
    }
    setState(() {});
  }

  /// No longer waiting (back, or given up on).
  void _endRestart() {
    final watch = _restartWatch;
    if (watch == null) return;
    _restartWatch = null;
    // Often called from its own listener: disposed after that round.
    watch
      ..removeListener(_restartMoved)
      ..stop();
    scheduleMicrotask(watch.dispose);
    if (mounted) setState(() {});
  }

  /// Stop Waiting: the session is left ended, with Reconnect.
  void _stopWaitingForRestart() {
    _endRestart();
    _teardown();
    setState(() {
      _ended = true;
      _retrying = false;
      _status = context.l10n.restartStopped(_host.label);
    });
  }

  void _applyDefaultScaling() {
    if (!mounted) return;
    final settings = AppScope.of(context).settings;
    final dpr = MediaQuery.devicePixelRatioOf(context);
    setState(() {
      switch (settings.scaling) {
        case ScalingMode.auto:
          _viewport.setZoom(_viewport.fitWastesArea ? _viewport.coverZoom : 1);
        case ScalingMode.fit:
          _viewport.setZoom(1);
        case ScalingMode.fill:
          final fit = _viewport.fitScale;
          final r = _viewport.remote;
          final a = _viewport.area;
          if (fit > 0 && !r.isEmpty) {
            _viewport.setZoom(
              math.max(a.width / (r.width * fit), a.height / (r.height * fit)),
            );
          }
        case ScalingMode.actual:
          final z = _viewport.actualSizeZoom(dpr);
          _viewport
            ..setMinZoom(z)
            ..setZoom(z);
      }
    });
    // Say so when the desktop starts larger than the screen.
    if (_viewport.overflows) _pokeMinimap(const Duration(milliseconds: 2500));
  }

  /// Shows the overview for a moment after the view moves.
  void _pokeMinimap([Duration hold = const Duration(milliseconds: 1400)]) {
    if (!mounted || !_viewport.overflows) return;
    if (!_minimapShown) setState(() => _minimapShown = true);
    _minimapTimer?.cancel();
    _minimapTimer = Timer(hold, () {
      if (mounted) setState(() => _minimapShown = false);
    });
  }

  /// Wakes the machine, waits for it to answer, then connects again.
  Future<void> _wakeAndReconnect() async {
    final go = await wakeAndWaitFor(context, _host);
    if (go && mounted) _reconnect();
  }

  /// Cancel while it reconnects: given up on, and the session left ended
  /// with Reconnect, as the browser viewer and the web console leave it.
  void _stopRetrying() {
    _reconnectTimer?.cancel();
    _teardown();
    setState(() {
      _hasFrame = false;
      _retrying = false;
      _resuming = false;
      _ended = true;
      _unreachable = false;
      _status = context.l10n.sessionConnectionLost;
      _technical = null;
    });
  }

  void _reconnect({bool retrying = false}) {
    _reconnectTimer?.cancel();
    _technical = null;
    _unreachable = false;
    _teardown();
    setState(() {
      _hasFrame = false;
      _ended = false;
      _retrying = retrying;
      _pendingStage = SessionStage.connecting;
      _status = retrying
          ? context.l10n.sessionStageReconnecting
          : tr.sshConnecting;
    });
    unawaited(_connect());
  }

  Future<void> _connect() async {
    final generation = _connectGeneration;
    bool overtaken() => !mounted || generation != _connectGeneration;
    final host = _host;
    final scope = AppScope.of(context);
    // Across every monitor: one remote screen each, and a desktop the size
    // of them all. Only where there's more than one and the desktop lets
    // the window cover them (Windows, KDE Plasma, X11).
    _span = !_isVnc && host.allMonitors
        ? await MonitorSpan.instance.layout()
        : null;
    if (!mounted || overtaken()) return;
    final span = _span?.desktop;
    final (int, int, int?) desired = span == null
        ? _desiredDesktop()
        : (
            span.width,
            span.height,
            (_span!.monitors.first.scale * 100).round().clamp(100, 500),
          );
    // VNC asks once the first picture is in (see _followWindowSize).
    _requestedDesktop = _isVnc ? null : desired;
    final (desiredWidth, desiredHeight, scale) = desired;
    if (!_isVnc) {
      // Start the texture at the size being asked for; the server has the
      // final say and the sink follows it.
      _viewport.resize(
        remote: Size(desiredWidth.toDouble(), desiredHeight.toDouble()),
      );
    }
    final remote = _viewport.remote;

    // RDP servers need an account name; without one the attempt can only
    // fail, so say what to fix instead of trying.
    if (!_isVnc && (host.username?.trim().isEmpty ?? true)) {
      _setStatus(context.l10n.sessionNeedsUsername);
      setState(() => _ended = true);
      return;
    }

    final route = await _route(host, generation);
    if (overtaken()) return;
    if (route == null) {
      setState(() => _ended = true);
      return;
    }
    final (address, port) = route;

    try {
      final handle = await EngineContext.instance.getEngineHandle();
      // The texture starts at a provisional size; the server tells us the real
      // one and the sink reallocates. The agent sends video, which the
      // phone's decoder can draw into a video texture itself.
      final id = _isAgent
          ? await tex.createVideoTexture(
              engineHandle: handle,
              width: remote.width.toInt(),
              height: remote.height.toInt(),
            )
          : await tex.createFrameTexture(
              engineHandle: handle,
              width: remote.width.toInt(),
              height: remote.height.toInt(),
            );
      if (overtaken()) {
        unawaited(tex.disposeTexture(textureId: id));
        return;
      }
      final input = _isVnc ? SessionInput.vnc(id) : SessionInput.rdp(id);
      final settings = scope.settings;
      if (_isAgent) {
        agent.setVideoCodec(pref: settings.videoCodec);
        agent.setFramePacing(ms: FramePacing.parse(settings.framePacing).ms);
      }
      input.unicodeText = () => !settings.typeTextAsKeys;
      input.layout = () => _host.keyboardLayout ?? settings.remoteLayout;
      input.viewOnly = _viewOnly;
      // Moved here (a move that went, as the viewer's sendMove): a monitor
      // picked by hand no longer holds following off.
      input.onMoved = _follow.moved;
      _latch.sender = input.key;
      setState(() {
        _textureId = id;
        _cardTextureId = _isAgent ? tex.cardTextureId(textureId: id) : null;
        _input = input;
      });

      final password =
          widget.passwordOverride ?? await scope.vault.password(host.id) ?? '';
      final rdpExtras = _isVnc ? null : await _rdpExtras(host);
      _micSent = rdpExtras?.microphone ?? false;
      _micOpen = false;
      await _certificates.load();
      // The texture is this screen's now; teardown releases it.
      if (overtaken()) return;
      _soundAsked =
          (_isAgent || !_isVnc) && (host.playAudio ?? scope.settings.playAudio);
      final request = rust.SessionRequest(
        protocol: _isAgent
            ? rust.BridgeProtocol.agent
            : _isVnc
            ? rust.BridgeProtocol.vnc
            : rust.BridgeProtocol.rdp,
        host: address,
        port: port,
        // VNC signs in with a password alone, bar a Mac's own sign-in, so
        // an empty username is fine there.
        username: host.username ?? '',
        password: password,
        authMode: switch (host.authMode) {
          AuthMode.auto => rust.BridgeAuthMode.auto,
          AuthMode.tlsOnly => rust.BridgeAuthMode.tlsOnly,
          AuthMode.nla => rust.BridgeAuthMode.nla,
        },
        width: remote.width.toInt(),
        height: remote.height.toInt(),
        // VNC's is for VeNCrypt servers with a certificate. A Periscope
        // Server's computer must be the one the server knows.
        certificatePin: host.fromServer
            ? scope.server?.deviceFor(host)?.fingerprint
            : _certificates.fingerprintFor(_endpoint),
        // VNC has no sound; RDP and Periscope's agent do.
        playAudio: _soundAsked,
        scaleFactor: _isVnc ? null : scale,
        quality: switch (host.quality ?? scope.settings.quality) {
          QualityPreset.auto => rust.BridgeQuality.auto,
          QualityPreset.best => rust.BridgeQuality.best,
          QualityPreset.balanced => rust.BridgeQuality.balanced,
          QualityPreset.bandwidth => rust.BridgeQuality.bandwidth,
        },
        keyboardLayout: _isVnc
            ? 0
            : (host.keyboardLayout ?? scope.settings.remoteLayout).lcid,
        sharedFolderPath: rdpExtras?.folder,
        sharedFolderName: rdpExtras?.folder == null ? null : transferDriveName,
        microphone: rdpExtras?.microphone ?? false,
        hardwareDecode: scope.settings.hardwareDecode,
        gatewayEndpoint: rdpExtras?.gateway,
        gatewayUsername: rdpExtras?.gatewayUsername,
        gatewayPassword: rdpExtras?.gatewayPassword,
        monitors: <rust.BridgeClientMonitor>[
          for (final m in _span?.monitors ?? const <LocalMonitor>[])
            rust.BridgeClientMonitor(
              x: m.x,
              y: m.y,
              width: m.width,
              height: m.height,
              primary: m.primary,
            ),
        ],
        // Null follows the Quality preset.
        wallpaper: _isVnc ? null : host.wallpaper,
        animations: _isVnc ? null : host.animations,
        visualStyles: _isVnc ? null : host.visualStyles,
        fontSmoothing: _isVnc ? null : host.fontSmoothing,
      );

      // For Diagnostics: what was asked for, never the credentials.
      debugPrint(
        'SESSIONOPEN ${widget.host.protocol.name} $_endpoint '
        '${request.width}x${request.height} auth=${host.authMode.name}'
        '${rdpExtras?.gateway == null ? '' : ' via gateway'}'
        '${password.isEmpty ? ' no password' : ''}',
      );
      final take = _takeNext;
      _takeNext = false;
      final stream = _isAgent
          ? agent.openAgentSession(
              request: request,
              textureId: id,
              identity: await _agentIdentity(),
              deviceName: await deviceName(),
              viaServer: host.fromServer,
              // The server's own public address services (none when it
              // has them off); an older server names none, and the
              // built-in ones are asked.
              stun: host.fromServer ? scope.server?.stun : null,
              instance: _agentInstance,
              take: take,
            )
          : _isVnc
          ? vnc.openVncSession(request: request, textureId: id)
          : rdp.openRdpSession(request: request, textureId: id);
      // The session's events stopped with no end said (its thread gone
      // without a word): ended as a drop, with Reconnect, never a still
      // picture with input going nowhere.
      var endSaid = false;
      _events = stream.listen(
        (event) {
          if (event is rust.BridgeEvent_Disconnected ||
              event is rust.BridgeEvent_Error) {
            endSaid = true;
          }
          _onEvent(event);
        },
        onError: (Object e) => _setStatus('$e'),
        onDone: () {
          if (!mounted || _ended || endSaid) return;
          _onEvent(const rust.BridgeEvent.disconnected(reason: null));
        },
      );
    } catch (e) {
      _setStatus('$e');
      if (mounted) setState(() => _ended = true);
    }
  }

  Future<void> _answerCertificate(int id, {required bool trust}) async {
    if (_isAgent) {
      agent.answerAgentCertificate(textureId: id, trust: trust);
    } else if (_isVnc) {
      await vnc.answerVncCertificate(textureId: id, trust: trust);
    } else {
      await rdp.answerRdpCertificate(textureId: id, trust: trust);
    }
  }

  /// Asks the person how to get in to the agent's computer, once; later
  /// answers from the agent update the same dialog.
  void _showAgentAuth() {
    final id = _textureId;
    if (_agentAuthDialog != null || id == null || !mounted) return;
    void act(void Function() call) {
      try {
        call();
      } catch (_) {
        // The session has ended; its own event says why.
      }
    }

    unawaited(
      showPsDialog<bool>(
        context: context,
        barrierDismissible: false,
        builder: (dialog) {
          _agentAuthDialog = dialog;
          return AgentAuthDialog(
            host: _host.label,
            auth: _agentAuth,
            onPair: () => act(() => agent.agentPair(textureId: id)),
            onPairCode: (code) =>
                act(() => agent.agentPairCode(textureId: id, code: code)),
            onOnce: () => act(() => agent.agentAllowOnce(textureId: id)),
            onPassword: (password, remember) => act(
              () => agent.agentPassword(
                textureId: id,
                password: password,
                remember: remember,
              ),
            ),
            onCode: (code) =>
                act(() => agent.agentOneTimeCode(textureId: id, code: code)),
            onTake: () => act(() => agent.agentTake(textureId: id)),
            onJoin: () => act(() => agent.agentJoin(textureId: id)),
            onBusyCancel: () {
              final said = _agentAuth.value?.methods ?? const <String>[];
              final who = said.isEmpty ? '' : said.first;
              _endWithConnectHere(
                said.contains('same')
                    ? context.l10n.sessionOpenHereNow(_host.label)
                    : context.l10n.sessionInUseNow(who, _host.label),
                close: true,
              );
            },
          );
        },
      ).then((cancelled) {
        _agentAuthDialog = null;
        if (cancelled == true && mounted) closeSession(context);
      }),
    );
  }

  /// Not connected because someone else is: the session ends (its
  /// connection closed when [close]) with [why] and Connect Here, which
  /// takes over when the person says so.
  void _endWithConnectHere(String why, {bool close = false}) {
    if (close) _teardown();
    if (!mounted) return;
    setState(() {
      _replaced = true;
      _resuming = false;
      _hasFrame = false;
      _ended = true;
      _status = why;
      _technical = null;
    });
  }

  void _closeAgentAuth() {
    final dialog = _agentAuthDialog;
    _agentAuthDialog = null;
    _agentAuth.value = null;
    if (dialog != null && dialog.mounted) Navigator.of(dialog).pop(false);
  }

  Future<void> _onCertificate(rust.BridgeEvent_Certificate cert) async {
    final id = _textureId;
    if (id == null) return;
    _pendingStage = SessionStage.verifying;
    _setStatus(tr.sessionStatusVerifying);
    if (widget.autoTrustCertificate) {
      debugPrint('SESSIONCERT trusted ${cert.sha256} ${cert.subject}');
      await _answerCertificate(id, trust: true);
      return;
    }
    final previous = cert.previous;
    final details = <(String, String)>[
      if (previous != null)
        (context.l10n.certPreviousFingerprint, formatFingerprint(previous)),
      (
        previous == null
            ? context.l10n.certFingerprint
            : context.l10n.certNewFingerprint,
        formatFingerprint(cert.sha256),
      ),
      (context.l10n.certSubject, cert.subject),
      if (cert.issuer != cert.subject) (context.l10n.certIssuer, cert.issuer),
      if (cert.notAfter.isNotEmpty) (context.l10n.certExpires, cert.notAfter),
    ];
    final trusted = await showTrustDialog(
      context,
      title: previous == null
          ? context.l10n.certVerifyTitle
          : context.l10n.certChangedTitle,
      body: previous == null
          ? context.l10n.certFirstBody(_endpoint)
          : context.l10n.certChangedBody(_endpoint),
      details: details,
      acceptLabel: previous == null
          ? context.l10n.certTrustAndConnect
          : context.l10n.certTrustNew,
      danger: previous != null,
    );
    if (!mounted || _textureId != id) return;
    if (trusted) {
      await _certificates.trust(_endpoint, cert.sha256);
      _retryAfterTrust = true;
      _setStatus(tr.sessionStatusAuthenticating);
    }
    try {
      await _answerCertificate(id, trust: trusted);
    } catch (_) {
      // The session gave up waiting; the error event explains it, and a
      // trusted certificate is retried from there.
    }
  }

  void _setStatus(String s) {
    debugPrint('SESSIONSTATUS $s');
    if (mounted) setState(() => _status = s);
  }

  void _setRemoteSize(int width, int height) {
    final size = Size(width.toDouble(), height.toDouble());
    _viewport.resize(remote: size);
    _cursor = size.center(Offset.zero);
  }

  void _onEvent(rust.BridgeEvent event) {
    // Printed so a scripted run can assert on the lifecycle without a UI;
    // not the ones that come every second or with every pointer move.
    if (event is! rust.BridgeEvent_Stats &&
        event is! rust.BridgeEvent_CursorShape &&
        event is! rust.BridgeEvent_CursorDefault &&
        event is! rust.BridgeEvent_AgentPointer &&
        event is! rust.BridgeEvent_AgentDraw) {
      debugPrint(
        event is rust.BridgeEvent_Error
            ? 'SESSIONEVENT ${event.runtimeType}: ${event.message}'
            : 'SESSIONEVENT ${event.runtimeType}',
      );
    }
    if (!mounted) return;
    switch (event) {
      case rust.BridgeEvent_Connecting():
        _pendingStage = SessionStage.connecting;
        _setStatus(tr.sshConnecting);
      case rust.BridgeEvent_Authenticating():
        _pendingStage = SessionStage.signingIn;
        _setStatus(tr.sessionStatusAuthenticating);
      case rust.BridgeEvent_Connected(:final width, :final height):
        _pictureWatch.signedIn(_noPicture);
        // Switched from the menu before a reconnect: switched still.
        if (_soundChoice != null) _applySound();
        if (_micMuted) _applyMicrophone();
        setState(() {
          _pendingStage = SessionStage.firstPicture;
          _status = tr.sshConnected;
          _setRemoteSize(width, height);
        });
        unawaited(AppScope.of(context).hosts.markConnected(_host.id));
        // A server's computer: its address is the server's.
        if (!_host.fromServer) unawaited(_learnMac());
      case rust.BridgeEvent_FirstFrame():
        _pictureWatch.picture();
        // Only now is there anything to look at. Connected on its own is not
        // enough, which the Phase 0 spike demonstrated the hard way.
        _retryAfterTrust = false;
        _stableTimer?.cancel();
        _stableTimer = Timer(_stableAfter, () => _reconnectAttempts = 0);
        if (!_wasLive) unawaited(SessionKeepAlive.askForNotifications());
        if (_wasLive && !_hasFrame && _retrying && _restartWatch == null) {
          _saidReconnected();
        }
        _wasLive = true;
        setState(() {
          _hasFrame = true;
          _status = tr.sshConnected;
        });
        // Back from a restart: the wait is over, and whether it's Safe
        // Mode is asked again.
        _endRestart();
        if (_host.fromServer) unawaited(_readSafeMode());
        if (_isVnc) _followWindowSize();
        // Only now, with a picture to show, does the window cover every
        // monitor; a session that never connects leaves it where it was.
        final span = _span;
        if (span != null && !FullScreen.instance.spanning) {
          unawaited(FullScreen.instance.span(span));
        }
        // On a computer the desktop takes the keyboard as it appears, as a
        // remote desktop window does, rather than waiting for a click (Tab
        // would otherwise move between Periscope's own buttons).
        if (!_isTouchPlatform && isSessionVisible(context)) {
          _focus.requestFocus();
        }
        _pokeChrome();
        if (!_scalingApplied) {
          _scalingApplied = true;
          WidgetsBinding.instance.addPostFrameCallback(
            (_) => _applyDefaultScaling(),
          );
        }
        _previewTimer?.cancel();
        _previewTimer = Timer.periodic(const Duration(minutes: 1), (_) {
          final id = _textureId;
          // Only while someone is looking: a hidden tab or a backgrounded
          // app has nothing new worth keeping, and the copy costs battery.
          final watched =
              mounted &&
              isSessionVisible(context) &&
              WidgetsBinding.instance.lifecycleState ==
                  AppLifecycleState.resumed;
          if (id != null && _hasFrame && watched) {
            unawaited(_capturePreview(id));
          }
        });
        // Offer whatever is already copied, so pasting on the remote works
        // straight away.
        _checkClipboard();
        _updateClipboardPolling();
      case rust.BridgeEvent_Resized(:final width, :final height):
        setState(() => _setRemoteSize(width, height));
      case rust.BridgeEvent_AgentAuth(
        :final state,
        :final methods,
        :final code,
      ):
        if (state == 'ok') {
          _closeAgentAuth();
          _setStatus(tr.sessionStatusAuthenticating);
        } else {
          _agentAuth.value = (state: state, methods: methods, code: code);
          _showAgentAuth();
        }
      case rust.BridgeEvent_AgentAbout(
        :final osId,
        :final osName,
        :final osVersion,
        :final kernel,
        :final arch,
        :final desktop,
        :final session,
        :final gpu,
        :final encoder,
        :final files,
        :final gamepads,
        :final virtualDisplay,
        :final chat,
        :final chatLive,
        :final gameMode,
        :final blockInput,
        :final lockOnDisconnect,
        :final limits,
        :final points,
        :final privacy,
        :final privacyWhy,
        :final privacyName,
        :final notes,
        :final followsCursor,
        :final followsFocus,
        :final forwards,
        :final pen,
        :final penWhy,
        :final recorded,
        :final printing,
      ):
        setState(() {
          _serverRecorded = recorded == true;
          _agentPrinting = printing;
          _agentPen = pen;
          _penWhy = penWhy;
          _agentNotes = notes;
          _agentForwards = forwards;
          _followsCursor = followsCursor;
          _followsFocus = followsFocus;
          _agentSystem = agentSystemText(osName, osVersion);
          _agentDesktop = agentDesktopText(desktop, session);
          _agentGpu = gpu;
          _agentEncoder = encoder;
          _agentFiles = files;
          _agentGamepads = gamepads;
          _agentVirtualDisplay = virtualDisplay;
          _agentChat = chat;
          _chat.live = chatLive;
          _agentGameMode = gameMode;
          _agentBlockInput = blockInput;
          _agentPrivacy = privacy;
          _privacyWhy = privacyWhy;
          _privacyName = privacyName;
          _agentOsId = osId;
          _aboutHeard = true;
        });
        _drawAbout(event);
        _togetherAbout(event);
        // Printouts from there come here unless Remote Printing is off
        // (said again on each connection, by the session).
        _agentCall(
          (id) => agent.agentPrinting(
            textureId: id,
            on_: AppScope.of(context).settings.remotePrinting,
          ),
        );
        _lockOnLeaveSaid(lockOnDisconnect);
        // Recorded and kept on the server: said once as it starts, then
        // the Recorded pill stays.
        if (recorded == true && !_recordedSaid && mounted) {
          _recordedSaid = true;
          _notices.showSnackBar(SnackBar(content: Text(context.l10n.sessionRecordedTip)));
        }
        // Controllers touched before it said whether it takes them.
        if (_padsToSay.isNotEmpty) {
          final waiting = List<String>.of(_padsToSay);
          _padsToSay.clear();
          waiting.forEach(_controllerSeen);
        }
        // A phone being helped (by its id, from before it said so) or a
        _agentPoints = points;
        // browser sharing its screen for help shows where you point.
        _phonePoints =
            (osId == 'android' || points) && !limits.contains('point');
        // Only to watch there: view only, saying so; allowed again (control
        // turned on at a phone being helped), control is back.
        final limited = limits.contains('control');
        if (limited != _controlLimited) {
          _controlLimited = limited;
          if (limited) {
            if (!_viewOnly) _setViewOnly(true);
            _notices
              ..hideCurrentSnackBar()
              ..showSnackBar(
                SnackBar(
                  content: Text(
                    osId != 'android'
                        ? (_phonePoints
                              ? context.l10n.sessionScreenLimited
                              : context.l10n.sessionControlLimited)
                        : _phonePoints
                        ? context.l10n.sessionPhoneLimited
                        : context.l10n.sessionPhoneLimitedNoPoint,
                  ),
                ),
              );
          } else if (_viewOnly) {
            _setViewOnly(false);
          }
        }
        if (widget.startInFiles &&
            files &&
            !_startedInFiles &&
            _textureId != null) {
          _startedInFiles = true;
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) _browseFiles();
          });
        }
        // On again, as it was last time with this computer.
        if (gameMode &&
            !_gameMode &&
            _host.id.isNotEmpty &&
            AppScope.of(context).settings.gameModeFor(_host.id)) {
          _setGameMode(true, quiet: true);
        }
        // Not for a server's computer, whose address (the server's) other
        // saved hosts may share.
        if (osId != null && osName != null && !_host.fromServer) {
          unawaited(
            saveHostOs(
              AppScope.of(context),
              _host,
              HostOs(
                id: osId,
                name: osName,
                version: osVersion,
                kernel: kernel,
                arch: arch,
                desktop: agentDesktopText(desktop, session),
                source: OsSource.agent,
                checked: DateTime.now(),
              ),
            ),
          );
        }
      case rust.BridgeEvent_AgentTrusted(:final sha256):
        // Let in by this computer: remembered, so another answering at
        // this address later is noticed. A server's computer is checked
        // against the server's record instead.
        if (!_host.fromServer) {
          unawaited(_certificates.trust(_endpoint, sha256));
        }
      case rust.BridgeEvent_AgentOffer(:final sdp):
        unawaited(_carryOffer(sdp));
      case rust.BridgeEvent_Clipboard(:final text):
        // Kept for Copy the Computer's Clipboard.
        if (text.isNotEmpty) _remoteClipboard = text;
        // Some servers announce an empty clipboard on connect; writing that
        // locally would wipe whatever the user had copied.
        if (_sharingClipboard && text.isNotEmpty) {
          _clip.remoteChanged(text);
          unawaited(Clipboard.setData(ClipboardData(text: text)));
        }
      case rust.BridgeEvent_ServerPlatform(
        :final platform,
        :final windowsBuild,
      ):
        final os = osFromRdpPlatform(platform, windowsBuild: windowsBuild);
        if (os != null) {
          unawaited(saveHostOs(AppScope.of(context), _host, os));
        }
      case rust.BridgeEvent_DesktopName(:final name):
        _desktopName = name;
      case rust.BridgeEvent_Security(:final encrypted, :final verified):
        _vncEncrypted = encrypted;
        _vncVerified = verified;
      case rust.BridgeEvent_ServerVersion(:final version):
        // A Mac says so in its protocol version; worth a logo until SSH
        // can say more.
        final os = osFromRfbVersion(version);
        if (os != null) {
          unawaited(saveHostOs(AppScope.of(context), _host, os));
        }
      case rust.BridgeEvent_FilesOffered(:final ok):
        _filesOffered(ok);
      case rust.BridgeEvent_FilesSupported(:final supported):
        setState(() => _filesSupported = supported);
      case rust.BridgeEvent_RemoteFiles(:final files):
        setState(() {
          _remoteFiles = files;
          _remoteFilesDismissed = _pastesHere;
        });
      case rust.BridgeEvent_RemoteFilesHere(:final paths):
        // Copied on the remote, pasted here like a copy in a file manager:
        // the files come over only as the paste reads them.
        if (_sharingClipboard && paths.isNotEmpty) {
          _copyFolders.add(File(paths.first).parent.parent.path);
          unawaited(
            ClipboardFiles.put(paths).then((ok) {
              debugPrint('FILES ${paths.length} ready to paste here: $ok');
              if (ok && mounted) {
                setState(() => _pastesHere = _remoteFilesDismissed = true);
              }
            }),
          );
        }
      case rust.BridgeEvent_FileTransfer(:final progress):
        setState(() => _transfer = progress.finished ? null : progress);
        if (progress.finished) unawaited(_onTransferFinished(progress));
      case rust.BridgeEvent_Microphone(:final open):
        setState(() {
          _micOpen = open;
          if (open) _micFailed = false;
        });
      case rust.BridgeEvent_MicrophoneFailed():
        setState(() => _micFailed = true);
        // Said, not only in the button's tooltip: a phone has no hover,
        // and a crossed-out microphone alone says nothing of why.
        _notices
          ..hideCurrentSnackBar()
          ..showSnackBar(
            SnackBar(content: Text(context.l10n.sessionMicUnavailable)),
          );
      case rust.BridgeEvent_Disconnected(:final reason):
        // Why it ended, for the log: what decides whether it reconnects.
        debugPrint('SESSIONEND $reason');
        _drawReset();
        _togetherReset();
        // Nothing to send the mouse to: it's let go, reconnecting or not.
        unawaited(_captureMouse(false));
        // What was recorded is saved, whether or not it connects again.
        unawaited(_finishRecording());
        _closeAgentAuth();
        // Waiting for a restart, a definite end ends the wait, so its page
        // shows rather than the Restarting one trying on under it.
        if (sessionEndFinal(reason)) _endRestart();
        // Turned away by the agent's computer: said plainly, and not
        // retried, which would only ask again.
        if (reason == _agentDenied) {
          setState(() {
            _hasFrame = false;
            _ended = true;
            _status = context.l10n.agentAuthDenied(_host.label);
            _technical = null;
          });
          return;
        }
        // Another device took over: said, and not connected again, which
        // would take it back.
        // Someone else on when it connected again by itself: over, with
        // Connect Here, as the browser viewer says it (never asked
        // mid-session).
        if (reason != null &&
            (reason.startsWith(_agentBusy) || reason == _agentBusySame)) {
          _endWithConnectHere(
            reason == _agentBusySame
                ? context.l10n.sessionOpenHereNow(_host.label)
                : context.l10n.sessionInUseNow(
                    reason.substring(_agentBusy.length),
                    _host.label,
                  ),
          );
          return;
        }
        if (reason == _agentUnanswered) {
          setState(() {
            _resuming = false;
            _hasFrame = false;
            _ended = true;
            _status = context.l10n.sessionUnanswered;
            _technical = null;
          });
          return;
        }
        // Removed by someone on the computer (Together): said, and not
        // connected again by itself; Reconnect is theirs to choose.
        if (reason == _agentRemoved) {
          setState(() {
            _removed = true;
            _resuming = false;
            _hasFrame = false;
            _ended = true;
            _status = sessionTogetherEnded(context.l10n, reason, _host.label)!;
            _technical = null;
          });
          return;
        }
        // Handed over to another helper (a help session): said, and not
        // connected again by itself; Reconnect connects as usual.
        if (reason == _agentHanded) {
          setState(() {
            _resuming = false;
            _hasFrame = false;
            _ended = true;
            _status = sessionTogetherEnded(context.l10n, reason, _host.label)!;
            _technical = null;
          });
          return;
        }
        if (reason == _agentReplaced) {
          setState(() {
            _replaced = true;
            _resuming = false;
            _hasFrame = false;
            _ended = true;
            _status = context.l10n.agentReplaced(_host.label);
            _technical = null;
          });
          return;
        }
        // Let in, but there's no screen to show (no monitor, the screen
        // share refused at the computer): said, with the agent's reason
        // under Details, and not tried again by itself.
        if (reason != null && reason.startsWith(_agentNoScreen)) {
          setState(() {
            _resuming = false;
            _hasFrame = false;
            _ended = true;
            _status = context.l10n.agentNoScreen(_host.label);
            _technical = reason.length > _agentNoScreen.length ? reason : null;
          });
          return;
        }
        if (_resuming) setState(() => _resuming = false);
        _clipPoll?.cancel();
        _clipPoll = null;
        // Ended on purpose over there (someone disconnected this session on
        // the remote machine): coming straight back would undo their choice.
        // Only a failed connection is retried.
        final onPurpose = _endedOnPurpose(reason);
        if (!onPurpose &&
            _maybeReconnect(reason ?? context.l10n.sessionClosedByServer)) {
          return;
        }
        // Dropped by the server after the handshake but before anything was
        // drawn: that is how servers such as krdp turn down a username or
        // password, and the protocol-level reason says nothing useful. A
        // "session error" is this client failing to read what arrived, which
        // is not the password's fault, so its own message stands.
        final refusedAtSignIn =
            !_wasLive &&
            _pendingStage == SessionStage.firstPicture &&
            !(reason?.startsWith('session error') ?? false);
        final network = refusedAtSignIn || onPurpose || reason == null
            ? null
            : describeNetworkError(
                reason,
                _host.address,
                _host.port,
                context.l10n,
              );
        setState(() {
          _hasFrame = false;
          _ended = true;
          _unreachable = network != null && mayBeAsleep(reason!);
          _status = refusedAtSignIn
              ? context.l10n.sessionSignInRefused(
                  reason ?? context.l10n.sessionClosedByServer,
                )
              : onPurpose && _wasLive
              // Why, in words, where the computer said (someone else
              // connected, it was idle too long), as the web console says.
              ? describeRdpError(reason ?? '', _host.label, context.l10n) ??
                    sessionEndedWords(
                      context.l10n,
                      reason,
                      _host.label,
                      helped: _isPhone || _agentPoints,
                    )
              : (reason == null
                    ? context.l10n.sessionClosedByServer
                    : network ?? reason);
          // The protocol's own words, without the code put there for the
          // words above.
          _technical = reason != null && _status != reason
              ? splitRdpFailure(reason).$2
              : null;
        });
      case rust.BridgeEvent_Error(:final message):
        unawaited(_captureMouse(false));
        _closeAgentAuth();
        unawaited(_finishRecording());
        if (_retryAfterTrust) {
          _retryAfterTrust = false;
          _reconnect();
          return;
        }
        // A sign-in the computer turned down is final, as a certificate
        // refused is: trying a changed password three times a drop can
        // lock the account.
        // A coded RDP failure (a settings mismatch, a sign-in turned down)
        // is final too: the same again gets the same answer.
        if (!sessionErrorFinal(message) && _maybeReconnect(message)) return;
        // Final: a restart's wait is over too, so its page shows.
        _endRestart();
        final (_, raw) = splitRdpFailure(message);
        final network = describeNetworkError(
          raw,
          _host.address,
          _host.port,
          context.l10n,
        );
        setState(() {
          _hasFrame = false;
          _ended = true;
          _status = message == 'certificate not trusted'
              ? context.l10n.sessionCertRejected
              : describeRdpError(message, _host.label, context.l10n) ??
                    describeVncError(raw, context.l10n) ??
                    network ??
                    raw;
          _unreachable = _status == network && mayBeAsleep(raw);
          // The protocol's own words, behind Details.
          _technical = _status != raw ? raw : null;
        });
      case final rust.BridgeEvent_Certificate cert:
        unawaited(_onCertificate(cert));
      case rust.BridgeEvent_CursorShape(
        :final width,
        :final height,
        :final hotX,
        :final hotY,
        :final rgba,
      ):
        _remoteCursor.showShape(
          width: width,
          height: height,
          hotX: hotX,
          hotY: hotY,
          rgba: rgba,
        );
      case rust.BridgeEvent_CursorDefault():
        _remoteCursor.showSystem();
      case rust.BridgeEvent_CursorHidden():
        _remoteCursor.hide();
      case rust.BridgeEvent_AgentClipboardImage(:final png):
        // Copied there: here too, when the clipboard is shared.
        if (_sharingClipboard && ClipboardImage.supported) {
          _imagePutAt = DateTime.now();
          unawaited(
            ClipboardImage.put(png).then((ok) async {
              debugPrint(
                'CLIPBOARD picture from there, ${png.length} bytes: $ok',
              );
              // Its own copy counted as seen.
              _imageStamp = await ClipboardImage.stamp();
            }),
          );
        }
      case rust.BridgeEvent_AgentPrinted(:final name, :final pages, :final pdf):
        debugPrint('PRINTED $name, ${pages ?? '?'} pages, ${pdf.length} bytes');
        // Never more than a few held here, nor more than so much.
        if (!printoutFits(_printouts, pdf.length)) {
          _notices.showSnackBar(
            SnackBar(content: Text(context.l10n.printedTooMany(name))),
          );
          return;
        }
        setState(
          () => _printouts.add(Printout(name: name, pages: pages, pdf: pdf)),
        );
      case rust.BridgeEvent_AgentFilesCopied(:final files):
        unawaited(_agentCopiedThere(files));
      case rust.BridgeEvent_AgentControllerSeen(:final description):
        _controllerSeen(description);
      case rust.BridgeEvent_AgentPointer(:final x, :final y, :final shown):
        _agentPointer = shown ? Offset(x, y) : null;
        if (_mouseCaptured || _viewOnly) _drawAgentPointer();
      case rust.BridgeEvent_AgentVirtualDisplay(:final screen):
        _virtualSaid(screen);
      case rust.BridgeEvent_AgentFollow(:final cursor, :final focus):
        _follow.report(_followClock.elapsedMilliseconds, cursor, focus);
        _followCheck();
      case rust.BridgeEvent_AgentSignInScreen(:final up):
        setState(() => _signInOutOfReach = up);
      case rust.BridgeEvent_AgentPicturesOnCard(:final fromCard):
        setState(() => _picturesOnCard = fromCard);
      case rust.BridgeEvent_AgentInputBlock(:final state, :final why):
        _inputBlockSaid(state, why);
      case rust.BridgeEvent_AgentPrivacy(:final state, :final why):
        _privacySaid(state, why);
      case rust.BridgeEvent_AgentHandoff(:final device):
        unawaited(_handedOver(device));
      case rust.BridgeEvent_AgentChat(
        :final id,
        :final from,
        :final text,
        :final at,
      ):
        _chatHeard(id, from, text, at);
      case rust.BridgeEvent_AgentChatAck(:final id):
        _chat.acked(id);
      case rust.BridgeEvent_AgentChatSeen(:final id):
        _chat.seen(id);
      case rust.BridgeEvent_AgentChatTyping(:final typing):
        _chat.typing(typing);
      case rust.BridgeEvent_AgentDraw(:final json):
        _drawRemote(json);
      // Together: who's on, where they point, and what happens among them.
      case rust.BridgeEvent_AgentPeople(:final json):
        _togetherPeople(json);
      case rust.BridgeEvent_AgentPersonPointer(
        :final id,
        :final x,
        :final y,
        :final shown,
      ):
        _togetherPointer(id, x, y, shown);
      case rust.BridgeEvent_AgentGoings(:final json):
        _togetherGoings(json);
      case rust.BridgeEvent_AgentReconnecting():
        _drawReset();
        _togetherReset();
        // Said again by the agent if it's still up once back.
        setState(() {
          _resuming = true;
          _signInOutOfReach = false;
          // Let go of there as this viewer's connection dropped.
          _inputBlocked = false;
          // Kept on there for a while to come back to: said again if so.
          _privacyNow = privacyReconnect(_privacyNow);
          // Said again once pictures come from the card again.
          _picturesOnCard = false;
        });
      case final rust.BridgeEvent_AgentQuality q:
        final was = _quality ?? _qualityBefore;
        _qualityBefore = null;
        setState(() => _quality = q);
        _sayQuality(was, q);
        _qualityStale?.cancel();
        _qualityStale = Timer(const Duration(seconds: 25), () {
          if (!mounted) return;
          _qualityBefore = _quality;
          setState(() => _quality = null);
        });
      case rust.BridgeEvent_Stats(
        :final fps,
        :final kbps,
        :final rttMs,
        :final codec,
        :final decodeMs,
        :final width,
        :final height,
        :final dropped,
        :final gaps,
      ):
        // Pictures again: back.
        if (_resuming) {
          setState(() => _resuming = false);
          _saidReconnected();
        }
        // A long session refreshes its computer's picture on the server now
        // and then (a host kept in step with the web console's, or shared
        // with this person, too).
        final shared = _pictureSent;
        if (_textureId != null &&
            (_host.id.startsWith(PeriscopeServer.hostPrefix) ||
                _host.sharedWithMe ||
                AppScope.of(context).settings.syncWeb) &&
            (shared == null ||
                DateTime.now().difference(shared) >
                    const Duration(minutes: 3))) {
          _pictureSent = DateTime.now();
          unawaited(_capturePreview(_textureId!));
        }
        _stats.add(
          SessionStats(
            fps: fps,
            kbps: kbps,
            rttMs: rttMs ?? _quality?.rttMs,
            codec: codec,
            width: width,
            height: height,
            lossPermille: _quality?.loss,
            path: _quality?.path,
            allowedKbps: _quality?.kbps,
            fullKbps: _quality?.fullKbps,
            dropped: dropped,
            decodeMs: decodeMs,
            gaps: gaps,
          ),
        );
      case rust.BridgeEvent_Bell():
        unawaited(SystemSound.play(SystemSoundType.alert));
      case rust.BridgeEvent_Monitors(:final monitors):
        setState(() {
          _monitors = <Rect>[
            for (final m in monitors)
              Rect.fromLTWH(
                m.x.toDouble(),
                m.y.toDouble(),
                m.width.toDouble(),
                m.height.toDouble(),
              ),
          ];
          if (_monitorShown != null &&
              _monitorShown! >= _monitors.length &&
              _monitorShown != _virtualScreen) {
            _monitorShown = null;
            _viewport.setZoom(1);
          }
        });
    }
  }

  /// A hardware keyboard has every key the bar offers: the bar goes when
  /// one is attached, and comes back when it is not.
  void _onHardwareKeyboard() {
    if (!mounted || !_isTouchPlatform) return;
    setState(
      () => _keysVisible =
          !HardwareKeyboardState.instance.value &&
          AppScope.of(context).settings.showKeyBar,
    );
  }

  // Mouse --------------------------------------------------------------------

  /// A mouse (or a touchpad) points where it is, whatever Touch Mode is
  /// set: the trackpad cursor goes, and comes back where the mouse left the
  /// computer's pointer when a finger moves it again.
  void _mousePoints(Offset local) {
    if (_viewOnly) return;
    _cursor = _viewport.toRemote(local);
    if (_cursorShown) setState(() => _cursorShown = false);
  }

  /// A stylus hovering ([pen]) points directly, as its touch does: the
  /// computer's pointer goes under it, but it isn't the mouse (the trackpad
  /// cursor stays, following it) and pushes no edge, as the web console's
  /// and the viewer's (pointsAsMouse).
  void _mouseMove(Offset local, {bool pen = false}) {
    // Only watching, the drawn pointer is the computer's, where it has it.
    if (!_viewOnly) _mouseAt.value = local;
    // Reaching for the top edge is how the toolbar is asked for.
    if (local.dy < 36) _pokeChrome();
    if (pen) {
      if (!_viewOnly) {
        _cursor = _viewport.toRemote(local);
        if (_cursorShown) setState(() {});
      }
    } else {
      _mousePoints(local);
      _edgeArmed = true;
      _edgeFollow(local);
    }
    final input = _input;
    if (input == null) return;
    input.moveTo(_viewport.toRemote(local));
  }

  // Zoomed in, the desktop stays still under the mouse, which moves one to
  // one over what shows, and scrolls only while the pointer pushes against
  // an edge, a frame at a time (DesktopView.edgeScroll), as the web
  // console's and the viewer's.
  Offset? _edgeAt;
  int? _edgeFrame;
  final Stopwatch _edgeClock = Stopwatch();
  final GlobalKey _desktopKey = GlobalKey();
  final GlobalKey _barKey = GlobalKey();
  final GlobalKey _barHandleKey = GlobalKey();

  /// Whether [global] is over the toolbar or its handle.
  bool _overBar(Offset global) => <GlobalKey>[_barKey, _barHandleKey].any((
    k,
  ) {
    final box = k.currentContext?.findRenderObject();
    if (box is! RenderBox || !box.attached || !box.hasSize) return false;
    return (box.localToGlobal(Offset.zero) & box.size).contains(global);
  });

  /// Pushing against the top edge reaches the toolbar (and opens it): the
  /// edge keeps going over it and its handle, as the web console's and the
  /// viewer's. Anywhere else (a panel, out of the window) it stops.
  void _edgeOverBar(PointerEvent e) {
    if (e.kind != PointerDeviceKind.mouse || _mouseCaptured) return;
    final box = _desktopKey.currentContext?.findRenderObject();
    if (box is! RenderBox || !box.attached) return;
    _edgeFollow(box.globalToLocal(e.position));
  }

  /// The mouse was last on the desktop: gone on past its edge (a tab strip,
  /// a sidebar, the rest of a window the desktop doesn't fill), it still
  /// pushes against that edge, until it presses out there or leaves the
  /// window.
  bool _edgeArmed = false;

  /// Where [global] is over the desktop, or null when the desktop isn't
  /// laid out. Outside its bounds when the mouse is past an edge.
  Offset? _onDesktop(Offset global) {
    final box = _desktopKey.currentContext?.findRenderObject();
    if (box is! RenderBox || !box.attached || !box.hasSize) return null;
    return box.globalToLocal(global);
  }

  bool _beyondDesktop(Offset global) {
    final box = _desktopKey.currentContext?.findRenderObject();
    if (box is! RenderBox || !box.attached || !box.hasSize) return false;
    return !(Offset.zero & box.size).contains(box.globalToLocal(global));
  }

  /// Every pointer event in the window (a global route): the mouse past the
  /// desktop's edge keeps the edge scroll going. Never claims anything, so
  /// a tab or a sidebar takes its clicks as ever; a press there, leaving the
  /// window or a dialog or menu on top stops it.
  void _edgeBeyond(PointerEvent e) {
    if (e.kind != PointerDeviceKind.mouse || !mounted) return;
    if (e is PointerRemovedEvent) {
      _edgeArmed = false;
      _edgeAt = null;
      return;
    }
    final beyond = _beyondDesktop(e.position);
    if (e is PointerDownEvent) {
      // Anything pressed waits for the mouse back over the desktop (a drag
      // from the desktop is the desktop's own); out here it stops now.
      _edgeArmed = false;
      if (beyond) _edgeAt = null;
      return;
    }
    if (e is! PointerHoverEvent && e is! PointerMoveEvent) return;
    // Over the desktop, its own handlers have it.
    if (!beyond || !_edgeArmed) return;
    final local = _onDesktop(e.position);
    if (local == null ||
        _mouseCaptured ||
        !isSessionVisible(context) ||
        !(ModalRoute.isCurrentOf(context) ?? true)) {
      _edgeAt = null;
      return;
    }
    _edgeFollow(local);
  }

  void _edgeFollow(Offset local) {
    // A monitor shown scrolls too, zoomed in past it (within it: _edgeWithin).
    if (!_viewport.overflows) {
      _edgeAt = null;
      return;
    }
    _edgeAt = local;
    if (_edgeFrame != null) return;
    _edgeClock
      ..reset()
      ..start();
    _edgeFrame = WidgetsBinding.instance.scheduleFrameCallback(_edgeStep);
  }

  /// One monitor framed of a desktop that spans several (RDP, VNC): the
  /// edge scroll keeps to it. The agent sends only the monitor shown, so
  /// all of its picture is that monitor.
  Rect? get _edgeWithin {
    final shown = _monitorShown;
    if (_isAgent || shown == null || shown >= _monitors.length) return null;
    return _monitors[shown];
  }

  /// A zoom or pan of the user's that takes the view off the monitor shown
  /// (a zoom out past its framing, or the next monitor in sight) shows the
  /// desktop instead, as Fit does; one inside it keeps it (and its edge
  /// scroll within it). The agent's picture is the monitor itself, as the
  /// viewer's: nothing to leave.
  void _keepMonitor() {
    final region = _edgeWithin;
    if (region != null && !_viewport.keepsTo(region)) _monitorShown = null;
  }

  /// What the shown monitor was last framed for (area, desktop, monitor):
  /// framed again only when one changes, so a zoom or an edge scroll inside
  /// it stays.
  (Size, Size, Rect)? _framedFor;

  void _edgeStep(Duration _) {
    _edgeFrame = null;
    final at = _edgeAt;
    if (!mounted || at == null || _mouseCaptured) return;
    final dt = _edgeClock.elapsedMicroseconds / 1e6;
    _edgeClock
      ..reset()
      ..start();
    final moved = _viewport.edgeScroll(at, dt, within: _edgeWithin);
    // Away from the edges, or at the desktop's own: nothing until the mouse
    // moves again. (A frame straight after the move, the clock not yet on,
    // tries again.)
    if (!moved && dt > 0) return;
    if (moved) {
      setState(() {});
      _pokeMinimap();
      // The desktop slid under a still pointer: it's over another spot now.
      _mousePoints(at);
      _input?.moveTo(_viewport.toRemote(at));
    }
    _edgeFrame = WidgetsBinding.instance.scheduleFrameCallback(_edgeStep);
  }

  void _mouseButtons(PointerEvent e) {
    if (!_viewOnly) _mouseAt.value = e.localPosition;
    _mousePoints(e.localPosition);
    final input = _input;
    if (input == null) return;
    // Some mice (and Android's injected clicks) press without saying which
    // button; that is the main one.
    final mask = e is PointerDownEvent && e.buttons == 0
        ? _maskFor(kPrimaryMouseButton)
        : _maskFor(e.buttons);
    final released = mask & input.buttons != input.buttons;
    input
      ..moveTo(_viewport.toRemote(e.localPosition))
      ..setButtons(mask);
    if (released) _latch.consumeOnce();
  }

  void _onScroll(PointerScrollEvent e) {
    // Flutter reports roughly 50 logical pixels per wheel notch across
    // platforms; positive dy is downward, which is a negative (towards the
    // user) wheel rotation.
    _input?.wheel(dy: -e.scrollDelta.dy / 50, dx: e.scrollDelta.dx / 50);
  }

  void _onPanZoomStart(PointerPanZoomStartEvent e) => _lastPanZoomScale = 1;

  /// Laptop trackpads send gestures, not wheel events: two-finger movement
  /// scrolls the remote and a pinch zooms the view, as on touch.
  void _onPanZoomUpdate(PointerPanZoomUpdateEvent e) {
    final factor = e.scale / _lastPanZoomScale;
    _lastPanZoomScale = e.scale;
    if ((factor - 1).abs() > 0.001) {
      _userZoomed = true;
      setState(() {
        _viewport.zoomAt(factor, e.localPosition);
        _keepMonitor();
      });
      _pokeMinimap();
      return;
    }
    _input?.wheel(dy: e.localPanDelta.dy / 40, dx: -e.localPanDelta.dx / 40);
  }

  // Touch --------------------------------------------------------------------

  /// A finger, or a pen either end (a stylus, its eraser): never the mouse.
  bool _isTouch(PointerEvent e) => !DesktopView.pointsAsMouse(e.kind);

  void _touchDown(PointerDownEvent e) {
    // A stylus is precise enough to point directly whatever the setting.
    _touch.mode = e.kind != PointerDeviceKind.touch
        ? TouchMode.direct
        : AppScope.of(context).settings.touchMode;
    if (_touch.mode == TouchMode.trackpad && !_cursorShown) {
      setState(() => _cursorShown = true);
    }
    _touch.down(e.pointer, e.localPosition);
  }

  @override
  void pointerAt(Offset local) {
    final remote = _viewport.toRemote(local);
    _cursor = remote;
    _input?.moveTo(remote);
  }

  @override
  void pointerBy(Offset delta) {
    // One-to-one with what is on screen, plus acceleration for fast strokes
    // so crossing a large desktop does not take several swipes.
    final speed = AppScope.of(context).settings.pointerSpeed;
    final accel = (1 + (delta.distance / 18).clamp(0.0, 2.0)) * speed;
    final moved = _cursor + delta / _viewport.scale * accel;
    final r = _viewport.remote;
    setState(() {
      _cursor = Offset(
        moved.dx.clamp(0, r.width - 1),
        moved.dy.clamp(0, r.height - 1),
      );
      if (!_viewport.isFitted) {
        final before = _viewport.origin;
        _viewport.ensureVisible(_cursor);
        if (_viewport.origin != before) {
          _pokeMinimap();
          _keepMonitor();
        }
      }
    });
    _input?.moveTo(_cursor);
  }

  @override
  void press(int button) {
    // The remote pointer only learns where the drawn cursor is when it
    // moves; a press before any movement would land in the corner.
    _input?.moveTo(_cursor);
    _input?.press(button);
  }

  @override
  void release(int button) {
    _input?.release(button);
    _latch.consumeOnce();
  }

  @override
  void click(int button, {Offset? at}) {
    if (at != null) {
      pointerAt(at);
    } else {
      _input?.moveTo(_cursor);
    }
    _input?.click(button);
    _latch.consumeOnce();
  }

  @override
  void twoFingerDrag(Offset delta) {
    // Pointing directly at a zoomed desktop, two fingers pan the view, as in
    // any other zoomed thing on a phone. Otherwise they scroll the remote,
    // with the content following the fingers.
    if (_touch.mode == TouchMode.direct && !_viewport.isFitted) {
      _userZoomed = true;
      setState(() {
        _viewport.panBy(delta);
        _keepMonitor();
      });
      _pokeMinimap();
      return;
    }
    // Natural: content follows the fingers. Otherwise, as a wheel.
    final sign = AppScope.of(context).settings.naturalScroll ? 1 : -1;
    _input?.wheel(dy: sign * delta.dy / 40, dx: -sign * delta.dx / 40);
  }

  @override
  void pinch(double scale, Offset focal, Offset focalDelta) {
    _userZoomed = true;
    _pokeMinimap();
    setState(() {
      _viewport
        ..zoomAt(scale, focal)
        ..panBy(focalDelta);
      _keepMonitor();
    });
  }

  @override
  void longPressArmed() {
    unawaited(HapticFeedback.mediumImpact());
    _loupeArmed = true;
    _showLoupe(_loupeLast);
  }

  // Magnifier ----------------------------------------------------------------

  Offset _loupeLast = Offset.zero;

  /// Pointing directly at a desktop drawn small, the finger hides what it
  /// aims at; the magnifier shows it once the finger is held there (and
  /// follows as it slides on), as the system's own does over text. Not on a
  /// plain drag, which is moving something while watching it, and not once
  /// zoomed in far enough that what's under the finger is big enough to
  /// hit (half a point a pixel: a 24-pixel button is then about a
  /// fingertip across).
  bool get _loupeWanted =>
      _touch.mode == TouchMode.direct &&
      _hasFrame &&
      _viewport.scale < 0.5 &&
      AppScope.of(context).settings.magnifier;

  void _showLoupe(Offset at) {
    if (_loupeFinger == null || !_loupeWanted) return;
    _loupeAt.value = at;
  }

  void _loupeDown(PointerDownEvent e) {
    if (_loupeFinger != null) {
      // A second finger: a pinch or a scroll, not aiming.
      _loupeFinger = null;
      _loupeAt.value = null;
      return;
    }
    _loupeFinger = e.pointer;
    _loupeLast = e.localPosition;
    _loupeArmed = false;
  }

  void _loupeMove(PointerMoveEvent e) {
    if (e.pointer != _loupeFinger) return;
    _loupeLast = e.localPosition;
    if (_loupeArmed) _showLoupe(e.localPosition);
  }

  void _loupeUp(PointerEvent e) {
    if (e.pointer != _loupeFinger) return;
    _loupeFinger = null;
    _loupeAt.value = null;
  }

  @override
  void threeFingerTap() => _toggleSoftKeyboard();

  // Keyboard -----------------------------------------------------------------

  /// Someone helped from a browser started Periscope Help: their computer,
  /// to control, is a Connect away (as the browser viewer offers it), once
  /// the server says it was handed over from this one.
  Future<void> _handedOver(int device) async {
    final scope = AppScope.of(context);
    final server = scope.server;
    if (server == null) return;
    try {
      await server.refresh();
    } on Object {
      // The list as it is.
    }
    if (!mounted) return;
    final host = server.hosts
        .where((h) => h.id == '${PeriscopeServer.hostPrefix}$device')
        .firstOrNull;
    final here = server.deviceFor(_host)?.id;
    if (host == null ||
        here == null ||
        server.deviceFor(host)?.handedFrom != here) {
      return;
    }
    _notices
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(context.l10n.sessionHandoff),
          // Until dismissed or used, as the browser viewer's card.
          duration: const Duration(hours: 1),
          showCloseIcon: true,
          action: SnackBarAction(
            label: context.l10n.commonConnect,
            onPressed: () => scope.sessions.open(host, SessionKind.desktop),
          ),
        ),
      );
  }

  /// Now that the host has answered, looks for its MAC address so it can
  /// be woken later, without asking the user for it.
  /// Connecting through the Periscope Server: the session's offer goes to
  /// it, and the computer's answer comes back to the session.
  Future<void> _carryOffer(String sdp) async {
    final id = _textureId;
    if (id == null) return;
    final server = AppScope.of(context).server;
    final device = server?.deviceFor(_host);
    try {
      if (server == null || device == null) {
        throw ServerException(tr.serverSignedOut);
      }
      final answer = await server.connect(device.id, sdp, await deviceName());
      if (_textureId == id) {
        agent.agentServerAnswer(textureId: id, answer: answer);
      }
      // Record Sessions is on, but this computer's agent can't record:
      // said once, so someone can update it.
      if (server.recordedFor(device.id) == 'older' && !_recordedSaid && mounted) {
        _recordedSaid = true;
        _notices.showSnackBar(
          SnackBar(content: Text(context.l10n.sessionRecordedOlder(_host.label))),
        );
      }
    } on ServerException catch (e) {
      if (_textureId == id) {
        agent.agentServerAnswer(textureId: id, error: e.message);
      }
    }
  }

  Future<void> _learnMac() async {
    final scope = AppScope.of(context);
    final messenger = _notices;
    final learned = await learnMacQuietly(scope, _host);
    if (learned == null) return;
    messenger.showSnackBar(
      SnackBar(content: Text(tr.wakeLearnedMac(learned.label))),
    );
  }

  /// Whether this session should have the keys the desktop keeps for itself
  /// (Alt+Tab, the Windows key), and takes or lets go of them to match; see
  /// [SystemKeyCapture]. Cheap when nothing changed, so it runs after every
  /// build as well as on focus, full screen and lifecycle changes.
  void _updateKeyCapture() {
    if (!SystemKeyCapture.supported || !mounted) return;
    final mode = AppScope.of(context).settings.systemKeys;
    final want =
        _hasFrame &&
        !_ended &&
        !_keysGivenBack &&
        // Watching (Together): the keys go nowhere there, so they stay here.
        !_watching &&
        // Small in a corner, it's there to watch, not to take the keys.
        !PictureInPicture.instance.value &&
        _focus.hasFocus &&
        isSessionVisible(context) &&
        WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed &&
        switch (mode) {
          SystemKeys.always => true,
          SystemKeys.fullScreen => FullScreen.instance.value,
          SystemKeys.never => false,
        };
    if (!want) {
      unawaited(SystemKeyCapture.instance.release(this));
      return;
    }
    unawaited(SystemKeyCapture.instance.claim(this, onKey: _onCapturedKey));
    if (!_keysHinted) {
      _keysHinted = true;
      _notices.showSnackBar(
        SnackBar(
          content: Text(context.l10n.sessionSystemKeysTaken(_host.label)),
        ),
      );
    }
  }

  /// A system key Windows would have kept (see [SystemKeyCapture]), sent as
  /// the key event it would otherwise have been.
  void _onCapturedKey(String name, bool down) {
    final input = _input;
    // Input for the app lock's idle time; nothing goes on while it's locked.
    if (!_captured.take()) return;
    if (input == null) return;
    final repeat = down && !_capturedDown.add(name);
    if (!down) _capturedDown.remove(name);
    final event = systemKeyEvent(
      name,
      down: down,
      repeat: repeat,
      timeStamp: Duration(milliseconds: DateTime.now().millisecondsSinceEpoch),
    );
    if (event == null) return;
    _logInput('system key ${_describe(event)}');
    input.keyEvent(event);
  }

  /// System keys taken on Windows that are down now, to tell a held key's
  /// repeats from a new press.
  final Set<String> _capturedDown = <String>{};

  /// The captured mouse and system keys, as the app lock sees them.
  late final CapturedInput _captured = CapturedInput(release: _releaseForLock);

  /// The app locked: the mouse is let go and the system keys go back to
  /// this computer (keys held on the computer let go), so nothing drives it
  /// behind the lock screen. They're taken again only when the person
  /// does: captures the mouse, clicks the desktop.
  void _releaseForLock() {
    if (!mounted) return;
    unawaited(_captureMouse(false));
    _keysGivenBack = true;
    _capturedDown.clear();
    _releaseHeldKeys();
    _updateKeyCapture();
  }

  static final Set<LogicalKeyboardKey> _lockKeys = <LogicalKeyboardKey>{
    LogicalKeyboardKey.numLock,
    LogicalKeyboardKey.capsLock,
    LogicalKeyboardKey.scrollLock,
  };

  /// Lets go on the remote of every key still held there; see [_heldKeys].
  void _releaseHeldKeys() {
    final input = _input;
    if (input == null || _heldKeys.isEmpty) return;
    final now = Duration(milliseconds: DateTime.now().millisecondsSinceEpoch);
    for (final MapEntry(key: physical, value: logical) in _heldKeys.entries) {
      _logInput('release ${physical.debugName} (keyboard left the session)');
      input.keyEvent(
        KeyUpEvent(physicalKey: physical, logicalKey: logical, timeStamp: now),
      );
    }
    _heldKeys.clear();
  }

  /// Ctrl+Alt+Home: the system keys go back to this computer until the
  /// remote desktop is clicked again.
  void _giveKeysBack() {
    _keysGivenBack = true;
    _updateKeyCapture();
    _notices.showSnackBar(
      SnackBar(content: Text(context.l10n.sessionSystemKeysReturned)),
    );
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    // Letting the mouse go comes first: it works with the session gone too.
    if (event is KeyDownEvent &&
        _mouseCaptured &&
        event.logicalKey == LogicalKeyboardKey.keyZ) {
      final keys = HardwareKeyboard.instance;
      if (keys.isControlPressed && keys.isAltPressed && keys.isShiftPressed) {
        _swallowUp.add(event.physicalKey);
        unawaited(_captureMouse(false));
        return KeyEventResult.handled;
      }
    }
    // A shortcut's own key let go: never the computer's, session or not
    // (a release key pressed with the session gone is let go after it).
    if (shortcutKeyEvent(_swallowUp, event)) {
      return KeyEventResult.handled;
    }
    final input = _input;
    if (input == null) return KeyEventResult.ignored;
    if (_imeFocus.hasFocus) return _onSoftKey(input, event);
    if (_drawKey(event)) return KeyEventResult.handled;
    // Computer shortcuts of Periscope's own, as Microsoft's Remote Desktop
    // has them: Ctrl+Alt+End for the Ctrl+Alt+Del no app can take from
    // Windows, and Ctrl+Alt+Home for the toolbar (its connection bar), with
    // the keyboard on it and the system keys given back. The same chord
    // opens the browser viewer's and the web console's (bar-keys.js).
    if (event is KeyDownEvent) {
      final keys = HardwareKeyboard.instance;
      final chord =
          keys.isControlPressed &&
          keys.isAltPressed &&
          !keys.isShiftPressed &&
          !keys.isMetaPressed &&
          !altGrHeld(keys.logicalKeysPressed, windows: Platform.isWindows);
      if (chord &&
          event.logicalKey == LogicalKeyboardKey.end &&
          !_isTouchPlatform) {
        _swallowUp.add(event.physicalKey);
        unawaited(_onAction(_SessionAction.ctrlAltDel));
        return KeyEventResult.handled;
      }
      // Home isn't swallowed: its release goes to the bar once focus is
      // there, or reaches [_forwardKey] unheld and is dropped.
      if (chord && event.logicalKey == LogicalKeyboardKey.home) {
        if (SystemKeyCapture.supported && !_isTouchPlatform) {
          _giveKeysBack();
        }
        _barFromKeys();
        return KeyEventResult.handled;
      }
    }
    // Flutter makes up lock-key presses to match this keyboard's Num Lock
    // and Caps Lock as it finds them; sent on, each would flip the remote's.
    if (event.synthesized && _lockKeys.contains(event.logicalKey)) {
      return KeyEventResult.ignored;
    }
    if (_holdForPaste(input, event)) return KeyEventResult.handled;
    return _forwardKey(input, event)
        ? KeyEventResult.handled
        : KeyEventResult.ignored;
  }

  /// Sends [event] to the remote; whether it could be.
  bool _forwardKey(SessionInput input, KeyEvent event) {
    // A release whose press the remote never had (Esc that put the toolbar
    // away, Home of the chord that opened it, a key held as the session
    // let go of everything): nothing to let go of there, as the browser
    // viewer and the web console drop it.
    if (releaseNotHeld(_heldKeys, event)) {
      _logInput('drop ${_describe(event)} (not held there)');
      return true;
    }
    _logInput('key ${_describe(event)}');
    final handled = input.keyEvent(event);
    if (handled && event is KeyDownEvent) {
      _heldKeys[event.physicalKey] = event.logicalKey;
    } else if (event is KeyUpEvent) {
      _heldKeys.remove(event.physicalKey);
    }
    if (handled && event is KeyDownEvent && !_isModifier(event.logicalKey)) {
      _latch.consumeOnce();
    }
    return handled;
  }

  /// Keys and mouse buttons pressed while a paste waits for the clipboard
  /// (V's release, Ctrl's, the right button's), sent after it in order;
  /// null when no paste is waiting.
  List<VoidCallback>? _afterPaste;

  /// How long the remote's programs are given to see a new clipboard
  /// before the paste: Windows Terminal, pasting at once, gets the one
  /// before.
  static const Duration _pasteSettle = Duration(milliseconds: 150);

  /// What's copied here goes to the remote first (if it's new since the
  /// last look, every 2 seconds), then [paste], then whatever was pressed
  /// meanwhile, as the browser viewer does.
  void _clipboardFirst(VoidCallback paste) {
    _afterPaste = <VoidCallback>[];
    unawaited(() async {
      try {
        if (await _clip.check()) await Future<void>.delayed(_pasteSettle);
      } catch (_) {
        // Pasted with what the remote had.
      } finally {
        final queued = _afterPaste ?? const <VoidCallback>[];
        _afterPaste = null;
        if (mounted) {
          paste();
          for (final then in queued) {
            then();
          }
        }
      }
    }());
  }

  /// Ctrl+V (Cmd+V on a Mac) pastes what's copied here, not what was
  /// copied when the clipboard was last looked at.
  bool _holdForPaste(SessionInput input, KeyEvent event) {
    final later = _afterPaste;
    if (later != null) {
      later.add(() {
        if (identical(_input, input)) _forwardKey(input, event);
      });
      return true;
    }
    final keys = HardwareKeyboard.instance;
    if (event is! KeyDownEvent ||
        event.physicalKey != PhysicalKeyboardKey.keyV ||
        _isTouchPlatform ||
        !_hasFrame ||
        !_sharingClipboard ||
        !(keys.isControlPressed || keys.isMetaPressed) ||
        keys.isAltPressed) {
      return false;
    }
    _clipboardFirst(() {
      if (identical(_input, input)) _forwardKey(input, event);
    });
    return true;
  }

  /// A right click (which pastes in Windows Terminal, and opens the menu
  /// with Paste elsewhere) sends what's copied here first, as Ctrl+V does.
  /// Mouse buttons pressed while a paste waits wait too.
  bool _holdMouseForPaste(PointerEvent e) {
    final later = _afterPaste;
    if (later != null) {
      later.add(() => _mouseButtons(e));
      return true;
    }
    if (e is! PointerDownEvent ||
        e.buttons & kSecondaryMouseButton == 0 ||
        _isTouchPlatform ||
        !_hasFrame ||
        !_sharingClipboard) {
      return false;
    }
    _clipboardFirst(() => _mouseButtons(e));
    return true;
  }

  /// A key event from the on-screen keyboard, which some keyboards (Samsung
  /// Keyboard in a password field, for one) send instead of text.
  ///
  /// Sent as a tap, press and release together, and its own release is
  /// ignored: forwarding the phone's press and release separately let a
  /// late or missing release hold the key down on the remote, which then
  /// repeated the letter. Repeats (a held Backspace) are further taps.
  /// Characters go through the text path, which types capitals with Shift.
  KeyEventResult _onSoftKey(SessionInput input, KeyEvent event) {
    _logInput('soft ${_describe(event)}');
    if (event is KeyUpEvent) return KeyEventResult.handled;
    // The keyboard's own Shift: the characters already carry their case.
    if (_isModifier(event.logicalKey)) return KeyEventResult.handled;
    final char = event.character;
    if (char != null && char.runes.length == 1 && char.runes.first >= 0x20) {
      _sendText(char);
      return KeyEventResult.handled;
    }
    if (!input.tapEvent(event)) return KeyEventResult.ignored;
    _latch.consumeOnce();
    return KeyEventResult.handled;
  }

  static String _describe(KeyEvent e) {
    final kind = switch (e) {
      KeyDownEvent() => 'down',
      KeyUpEvent() => 'up',
      _ => 'repeat',
    };
    final char = e.character;
    return '$kind ${e.logicalKey.keyLabel.isEmpty ? e.logicalKey.debugName : e.logicalKey.keyLabel}'
        '${char == null || char.isEmpty ? '' : ' "${char == '\n' ? r'\n' : char}"'}';
  }

  static final Set<LogicalKeyboardKey> _modifierKeys = <LogicalKeyboardKey>{
    LogicalKeyboardKey.control,
    LogicalKeyboardKey.shift,
    LogicalKeyboardKey.alt,
    LogicalKeyboardKey.meta,
  };

  static bool _isModifier(LogicalKeyboardKey k) =>
      LogicalKeyboardKey.collapseSynonyms(<LogicalKeyboardKey>{k})
          .any(_modifierKeys.contains);

  void _sendKey(RemoteKey key) {
    _input?.tap(key);
    _latch.consumeOnce();
  }

  void _sendChord(List<RemoteKey> modifiers, RemoteKey key) {
    _input?.chord(modifiers, key);
  }

  void _sendText(String text) {
    final input = _input;
    if (input == null) return;
    _logInput('text "$text"');
    for (final char in typedCharacters(text)) {
      // With a modifier latched the character is a shortcut, and shortcuts
      // are keys, not text: Ctrl plus a Unicode "c" does nothing on Windows.
      final key = _latch.any ? RemoteKey.forShortcutChar(char) : null;
      if (key != null) {
        input.tap(key);
        _latch.consumeOnce();
      } else {
        input.text(char);
      }
    }
  }

  bool get _softKeyboardUp =>
      _imeFocus.hasFocus && MediaQuery.viewInsetsOf(context).bottom > 0;

  void _toggleSoftKeyboard() {
    if (_softKeyboardUp) {
      _imeFocus.unfocus();
      _focus.requestFocus();
      return;
    }
    if (_imeFocus.hasFocus) {
      // Focused but dismissed with the system back gesture: ask again.
      unawaited(SystemChannels.textInput.invokeMethod<void>('TextInput.show'));
    } else {
      _imeFocus.requestFocus();
    }
    if (!_keysVisible) setState(() => _keysVisible = true);
  }

  /// Small in the corner the session is watch-only, fitted whole; back at
  /// full size it takes input again as it did.
  void _onPictureInPicture() {
    if (!mounted) return;
    final small = _inPip;
    _small = small;
    if (small) {
      _releaseHeldKeys();
      _input?.setButtons(0);
      _viewport.setZoom(1);
      _monitorShown = null;
    }
    _input?.viewOnly = small || _viewOnly;
    setState(() {});
    _updateKeyCapture();
  }

  /// Android: whether leaving the app now shrinks this session, which it
  /// does only for a live session in front, with the setting on.
  void _updatePipOffer() {
    if (!mounted || !_isTouchPlatform) return;
    final want =
        AppScope.of(context).settings.pictureInPicture &&
        _hasFrame &&
        !_ended &&
        isSessionVisible(context);
    final r = _viewport.remote;
    final offer = (want, r.width.round(), r.height.round());
    if (offer == _pipOffered) return;
    _pipOffered = offer;
    if (want) PictureInPicture.instance.onDisconnect = _disconnectFromPip;
    unawaited(
      PictureInPicture.instance.offer(want, width: offer.$2, height: offer.$3),
    );
  }

  /// Periscope's agent sends as many frames a second as this screen shows
  /// (120 on a 120 Hz phone, when the computer's monitor makes that many),
  /// and none while the session can't be seen: the app in the background
  /// or the session behind another tab. Picture-in-picture is still seen.
  void _updateAgentStream() {
    final id = _textureId;
    if (!_isAgent || id == null || _events == null || !mounted) return;
    final state = WidgetsBinding.instance.lifecycleState;
    final hidden =
        state == AppLifecycleState.hidden ||
        state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached ||
        !isSessionVisible(context);
    final display = View.of(context).display;
    final rate = display.refreshRate.round();
    // This screen in its own pixels, times how far it's zoomed in (in
    // steps, so a pinch doesn't ask for a new picture every frame): more
    // of the computer's pixels than that aren't worth sending.
    final zoom = _viewport.zoom;
    final step = zoom < 1.5 ? 1.0 : (zoom < 3 ? 2.0 : 4.0);
    final size = display.size * step;
    final told = _agentTold;
    try {
      if (told == null || told.$1 != id || told.$2 != rate) {
        if (rate > 0) agent.setAgentDisplayRate(textureId: id, rate: rate);
      }
      if ((told == null || told.$1 != id || told.$4 != size) && !size.isEmpty) {
        agent.setAgentDisplaySize(
          textureId: id,
          width: size.width.round(),
          height: size.height.round(),
        );
      }
      if (told == null || told.$1 != id || told.$3 != hidden) {
        agent.setAgentPaused(textureId: id, paused: hidden);
      }
      _agentTold = (id, rate, hidden, size);
      // Controllers go there while it's in front and in control; and
      // their first touch is said while it's in front, taken or not.
      _updateGamepads(_agentGamepads && !hidden && !_viewOnly);
      _watchPads(!hidden);
      _inFront = !hidden;
    } catch (_) {
      // Not started yet, or already over: the next build tries again.
    }
  }

  /// Turns this session's sound on or off, as [_soundOn] says.
  void _applySound() {
    final id = _textureId;
    if (id == null) return;
    try {
      rust.setSessionSound(textureId: id, enabled: _soundOn);
    } catch (_) {
      // No sound to switch; the menu doesn't offer it then.
    }
  }

  /// Sends the microphone or not, as [_micMuted] says.
  void _applyMicrophone() {
    final id = _textureId;
    if (id == null) return;
    try {
      rust.setSessionMicrophone(textureId: id, enabled: !_micMuted);
    } catch (_) {
      // Not connected yet: Connected applies it.
    }
  }

  /// Send Microphone on the bar: off and on again, live, as the web
  /// desktop page's.
  void _toggleMicrophone() {
    setState(() => _micMuted = !_micMuted);
    _applyMicrophone();
  }

  bool get _recording => _recordingSince != null;

  /// Record Session: what the session shows, into a video file saved on
  /// this device when it stops. An agent's computer is told, so whoever is
  /// at it knows.
  Future<void> _startRecording() async {
    final id = _textureId;
    // A second Record while one is starting does nothing.
    if (id == null || _recording || _recordingStart.starting) return;
    final messenger = _notices;
    final l = context.l10n;
    final settings = AppScope.of(context).settings;
    final started = DateTime.now();
    final String? path;
    try {
      // The session ending (or the screen closing) while this starts
      // wins: it never starts, or is stopped at once and its file goes,
      // nothing kept and nothing said (see _finishRecording).
      path = await _recordingStart.run<String>(
        () async {
          final dir = await getTemporaryDirectory();
          return '${dir.path}${Platform.pathSeparator}periscope-recording-${started.microsecondsSinceEpoch}.mp4';
        },
        (path) => recording.startSessionRecording(textureId: id, path: path),
        (path) async {
          try {
            await recording.stopSessionRecording(textureId: id);
          } catch (_) {}
          try {
            await File(path).delete();
          } catch (_) {}
        },
      );
    } catch (e) {
      if (mounted && !_disposed) {
        messenger.showSnackBar(
          SnackBar(content: Text(l.sessionRecordingFailed('$e'))),
        );
      }
      return;
    }
    if (path == null) return;
    _recordingMessenger = messenger;
    _recordingWords = l;
    _recordingSettings = settings;
    _recordingHost = _host.label;
    _recordingTexture = id;
    _recordingPath = path;
    _recordedFor.value = Duration.zero;
    // Set before anything can return: finishing needs it, and the screen
    // may have closed while the recording was starting.
    _recordingSince = started;
    if (!mounted || _disposed) {
      unawaited(_finishRecording());
      return;
    }
    _recordingTick = Timer.periodic(const Duration(milliseconds: 500), (_) {
      _recordedFor.value = DateTime.now().difference(started);
    });
    setState(() {});
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(
            _isAgent ? l.sessionRecordingAgent : l.sessionRecording,
          ),
        ),
      );
  }

  /// Stops a recording and keeps the file where Settings says (the Files
  /// Folder, or a place asked for with Choose Where to Save), as a
  /// screenshot is kept. [asked]: Stop Recording was pressed; otherwise it
  /// ended by itself (a drop, the screen closing) and nothing is asked. The
  /// recording is never deleted. Nothing when not recording.
  Future<void> _finishRecording({bool asked = false}) async {
    // Still starting: it gives up (see _startRecording).
    if (_recordingStart.stop()) return;
    final id = _recordingTexture;
    final path = _recordingPath;
    final started = _recordingSince;
    if (id == null || path == null || started == null) return;
    _recordingTexture = null;
    _recordingPath = null;
    _recordingSince = null;
    _recordingTick?.cancel();
    _recordingTick = null;
    if (mounted && !_disposed) setState(() {});
    final messenger = _recordingMessenger;
    final l = _recordingWords ?? tr;
    final temp = File(path);
    var kept = false;
    try {
      await recording.stopSessionRecording(textureId: id);
      final settings = _recordingSettings;
      final name = recordingName(_recordingHost, started);
      // See keepRecording: asked where only when Stop Recording was
      // pressed and Choose Where to Save is on, and kept in the Files
      // Folder if that's dismissed.
      final where = settings == null
          ? await saveDownload(temp, name)
          : await keepRecording(
              temp,
              name,
              settings: settings,
              asked: asked,
            );
      if (where != null) {
        kept = true;
        messenger?.showSnackBar(
          SnackBar(content: Text(l.sessionRecordingSaved(where))),
        );
      }
    } catch (e) {
      // Not moved to where it belongs: left where it was made, and said,
      // never deleted.
      messenger?.showSnackBar(
        SnackBar(
          content: Text(
            l.sessionRecordingNotSaved(
              temp.existsSync() ? '$e (${temp.path})' : '$e',
            ),
          ),
        ),
      );
    } finally {
      // Kept by copying rather than moving: the temporary copy goes. One
      // that wasn't kept anywhere stays.
      if (kept && temp.existsSync()) {
        unawaited(temp.delete().catchError((Object _) => temp));
      }
    }
  }

  /// Copy the Computer's Clipboard: the text last copied there, onto this
  /// device's clipboard, as the web desktop page's.
  Future<void> _copyRemoteClipboard() async {
    final text = _remoteClipboard;
    if (text == null || text.isEmpty) return;
    _clip.remoteChanged(text);
    await Clipboard.setData(ClipboardData(text: text));
    if (!mounted) return;
    _notices
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(context.l10n.sessionCopied)));
  }

  /// Frame Pacing in the menu, the next of its choices each time, as the
  /// browser viewer's; remembered on this device.
  Future<void> _cycleFramePacing() async {
    final settings = AppScope.of(context).settings;
    final next = FramePacing.parse(settings.framePacing).next;
    agent.setFramePacing(ms: next.ms);
    await settings.setFramePacing(next.name);
    if (!mounted) return;
    final l = context.l10n;
    _notices
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(
            l.sessionFramePacingNotice(next.label(l), next.about(l)),
          ),
        ),
      );
  }

  /// Video in the menu: the next codec preference, told to the computer at
  /// once, as the browser viewer's; remembered on this device.
  Future<void> _cycleVideo() async {
    // A recording keeps the pictures as they come, in one format: the
    // change waits until it's saved (the browser re-encodes, so it needn't).
    if (_recording) {
      _notices
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(content: Text(context.l10n.sessionVideoWhileRecording)),
        );
      return;
    }
    final settings = AppScope.of(context).settings;
    final next = VideoPref.parse(settings.videoCodec).next;
    agent.setVideoCodec(pref: next.name);
    await settings.setVideoCodec(next.name);
    if (!mounted) return;
    final l = context.l10n;
    _notices
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(l.sessionVideoNotice(next.label(l), next.about(l))),
        ),
      );
  }

  void _disconnectFromPip() {
    if (mounted) closeSession(context);
  }

  Future<void> _enterPictureInPicture() async {
    final r = _viewport.remote;
    PictureInPicture.instance.onDisconnect = _disconnectFromPip;
    await PictureInPicture.instance.enter(
      width: r.width.round(),
      height: r.height.round(),
    );
  }

  /// The session alone, fitted: Android draws its own small window around
  /// it; on a computer it's the whole (small, borderless) window.
  Widget _pictureInPictureView(
    BuildContext context,
    int? id,
    TouchMode touchMode,
  ) {
    final picture = ColoredBox(
      color: PsColors.of(context).surround,
      child: id == null
          ? const SizedBox.expand()
          : IgnorePointer(child: _desktop(context, id, touchMode)),
    );
    if (!hasWindowFrame) return picture;
    return _MiniWindow(
      onRestore: () => unawaited(PictureInPicture.instance.exit()),
      onDisconnect: () {
        unawaited(PictureInPicture.instance.exit());
        closeSession(context);
      },
      child: picture,
    );
  }

  /// Switches view-only mode, letting go of anything held first so the
  /// remote isn't left with a key or button down.
  void _setViewOnly(bool on, {bool quiet = false}) {
    if (on) {
      unawaited(_captureMouse(false));
      _releaseHeldKeys();
      _input?.setButtons(0);
    }
    _input?.viewOnly = on;
    setState(() => _viewOnly = on);
    // Only watching: the computer's pointer, drawn where the agent says it
    // is (RDP and VNC don't say, so none). Back in control, the mouse draws
    // it again from its next move.
    if (on && _isAgent) {
      _drawAgentPointer();
    } else {
      _mouseAt.value = null;
    }
    if (quiet) return;
    _notices
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(
            on
                ? context.l10n.sessionViewOnlyOn
                : context.l10n.sessionViewOnlyOff,
          ),
        ),
      );
  }

  Future<void> _onAction(_SessionAction action) async {
    switch (action) {
      case _SessionAction.touchMode:
        _toggleTouchMode();
      case _SessionAction.keyboard:
        _toggleSoftKeyboard();
      case _SessionAction.monitors:
        await _chooseMonitor();
      case _SessionAction.fit:
        _toggleZoom();
      case _SessionAction.fullScreen:
        unawaited(FullScreen.instance.toggle());
      case _SessionAction.chat:
        _chatButton();
      case _SessionAction.microphone:
        _toggleMicrophone();
      case _SessionAction.pictureInPicture:
        await _enterPictureInPicture();
      case _SessionAction.draw:
        _toggleDraw();
      case _SessionAction.viewOnly:
        _setViewOnly(!_viewOnly);
      case _SessionAction.gameMode:
        _setGameMode(!_gameMode);
      case _SessionAction.penPressure:
        _setPenPressure(!AppScope.of(context).settings.penPressure);
      case _SessionAction.blockInput:
        _blockInput(!_inputBlocked);
      case _SessionAction.privacy:
        await _privacy(!_privacyOn);
      case _SessionAction.lockOnLeave:
        _lockOnLeave(!(_agentLockOnLeave ?? false));
      case _SessionAction.captureMouse:
        await _captureMouse(!_mouseCaptured);
      case _SessionAction.sound:
        setState(() => _soundChoice = !_soundOn);
        _applySound();
      case _SessionAction.phoneBack:
        _phoneButton('back');
      case _SessionAction.phoneHome:
        _phoneButton('home');
      case _SessionAction.phoneRecents:
        _phoneButton('recents');
      case _SessionAction.phoneNotifications:
        _phoneButton('notifications');
      case _SessionAction.phoneQuickSettings:
        _phoneButton('quicksettings');
      case _SessionAction.ctrlAltDel:
        _sendChord(const <RemoteKey>[
          RemoteKey.control,
          RemoteKey.alt,
        ], RemoteKey.delete);
      case _SessionAction.typeClipboard:
        // For places the clipboard cannot reach, such as a login screen or
        // a password prompt: the text is typed rather than pasted.
        final text = (await Clipboard.getData(Clipboard.kTextPlain))?.text;
        if (!mounted) return;
        if (text == null || text.isEmpty) {
          _notices.showSnackBar(
            SnackBar(content: Text(context.l10n.sessionNoClipboardText)),
          );
          return;
        }
        _typeText(text);
      case _SessionAction.screenshot:
        await _saveScreenshot();
      case _SessionAction.record:
        await (_recording
            ? _finishRecording(asked: true)
            : _startRecording());
      case _SessionAction.copyRemoteClipboard:
        await _copyRemoteClipboard();
      case _SessionAction.framePacing:
        await _cycleFramePacing();
      case _SessionAction.video:
        await _cycleVideo();
      case _SessionAction.sharedFiles:
        await showSharedFiles(context);
      case _SessionAction.sendFiles:
        await _sendFiles();
      case _SessionAction.browseFiles:
        _browseFiles();
      case _SessionAction.portForwarding:
        final id = _textureId;
        if (id == null) return;
        await showPortForwarding(
          context,
          backend: AgentForwards(id),
          host: _host.label,
          computer: _host.id,
          verdict: _agentForwards,
        );
      case _SessionAction.remotePrinting:
        _setRemotePrinting(!AppScope.of(context).settings.remotePrinting);
      case _SessionAction.info:
        await _showSessionInfo();
      case _SessionAction.invite:
        await _togetherInvite();
      case _SessionAction.leaveNote:
        await _leaveNote();
      case _SessionAction.stats:
        final settings = AppScope.of(context).settings;
        await settings.setShowStats(!settings.showStats);
        if (mounted) setState(() {});
      case _SessionAction.power:
        final done = await showPower(context, _host, inSession: true);
        // Restarted through its agent: this session waits for it.
        if (_host.fromServer &&
            (done == PowerAction.restart || done == PowerAction.restartSafe)) {
          _beginRestart();
        }
      case _SessionAction.disconnect:
        // Asked first when Confirm Before Disconnecting is on, as closing
        // its tab is (and as the web console and the viewer ask).
        if (await confirmDisconnect(context, _host.label) && mounted) {
          closeSession(context);
        }
    }
  }

  // Clipboard files ----------------------------------------------------------

  /// Saves what the remote copied. A computer saves straight into the
  /// transfer folder (Downloads/Periscope unless changed); a phone stages
  /// the files and then hands each to Downloads, keeping folders.
  Future<void> _saveRemoteFiles() async {
    final id = _textureId;
    if (id == null || _transfer != null) return;
    setState(() => _remoteFilesDismissed = true);
    final Directory dir;
    if (Platform.isAndroid || Platform.isIOS) {
      dir = Directory(
        '${(await getTemporaryDirectory()).path}${Platform.pathSeparator}'
        'rdp-files-${DateTime.now().millisecondsSinceEpoch}',
      );
      _fileStaging.add(dir);
    } else {
      if (!mounted) return;
      final settings = AppScope.of(context).settings;
      // The Files Folder, or one picked now (Choose Where to Save).
      if (settings.chooseSaveFolder) {
        final picked = await leavingBriefly(getDirectoryPath);
        if (picked == null) return;
        dir = Directory(picked);
      } else {
        dir = await transferFolder(settings);
      }
    }
    debugPrint('FILES saving ${_remoteFiles.length} entries to ${dir.path}');
    rdp.saveRdpFiles(textureId: id, dir: dir.path);
  }

  Future<void> _onTransferFinished(rust.BridgeTransfer done) async {
    final messenger = _notices;
    final l = context.l10n;
    debugPrint(
      'FILES ${done.upload ? 'sent' : 'saved'} ${done.filesDone}/'
      '${done.filesTotal} error=${done.error}',
    );
    final error = done.error;
    if (error != null) {
      // Canceled here: said so, as the web console's page does.
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            error == 'Canceled' ? l.filesCanceled : l.fileClipFailed(error),
          ),
        ),
      );
      return;
    }
    if (done.upload) {
      messenger.showSnackBar(
        SnackBar(content: Text(l.fileClipSent(done.filesTotal))),
      );
      return;
    }
    final root = done.root;
    if (root == null) return;
    var where = root;
    if (Platform.isAndroid) {
      // Staged: each file goes on to Downloads, in its folder if it came
      // in one.
      try {
        for (final rel in done.saved) {
          final parts = rel.split('/');
          final name = parts.removeLast();
          if (!mounted) return;
          final saved = await keepDownload(
            File('$root/$rel'),
            name,
            settings: AppScope.of(context).settings,
            folder: parts.isEmpty ? null : parts.join('/'),
          );
          if (done.saved.length == 1 && saved != null) where = saved;
        }
        if (done.saved.length != 1) where = l.fileClipDownloads;
      } catch (e) {
        messenger.showSnackBar(SnackBar(content: Text(l.fileClipFailed('$e'))));
        return;
      } finally {
        unawaited(
          Directory(root).delete(recursive: true).catchError((Object _) {
            return Directory(root);
          }),
        );
      }
    }
    messenger.showSnackBar(
      SnackBar(
        content: Text(l.fileClipSaved(done.filesDone, where)),
        action: Platform.isAndroid
            ? null
            : SnackBarAction(
                label: l.sharedOpenFolder,
                onPressed: () => launchUrl(Uri.directory(root)),
              ),
      ),
    );
  }

  /// This machine's files over SSH, in a tab of their own beside this one,
  /// or a screen over it when this session is not a tab.
  Future<void> _browseFiles() async {
    final id = _textureId;
    if (_isAgent && _agentFiles && id != null) {
      _agentFilesScreen(id);
      return;
    }
    final scope = AppScope.of(context);
    final key = await trustedKeys();
    if (!mounted) return;
    final host = filesHostFor(scope.hosts.hosts, _host, key: key);
    if (SessionFrame.maybeOf(context) != null) {
      scope.sessions.open(host, SessionKind.files);
    } else {
      unawaited(
        Navigator.of(context).push(
          MaterialPageRoute<void>(builder: (_) => FilesScreen(host: host)),
        ),
      );
    }
  }

  /// The computer's files over this agent session, in a screen over it
  /// (the picture pauses meanwhile); [uploads] sent to its Downloads.
  void _agentFilesScreen(int id, {List<XFile> uploads = const <XFile>[]}) {
    final settings = AppScope.of(context).settings;
    final choose = settings.chooseSendFolder;
    unawaited(
      Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => FilesScreen(
            host: _host,
            agentSession: id,
            uploads: uploads,
            chooseFolder: choose && uploads.isNotEmpty,
            // Sent to the folder chosen on this computer, when there is one
            // (Send Here by Default); else its Downloads.
            initialPath: uploads.isEmpty
                ? null
                : settings.sendFolderFor(_host.id),
          ),
        ),
      ),
    );
  }

  /// The most copied files move without being asked: past it, copying
  /// says to drag them in or use Send Files instead.
  static const int _copyMost = 200 * 1024 * 1024;

  int _sizeOf(List<String> paths) {
    var total = 0;
    for (final path in paths) {
      final type = FileSystemEntity.typeSync(path, followLinks: false);
      if (type == FileSystemEntityType.file) {
        total += File(path).lengthSync();
      } else if (type == FileSystemEntityType.directory) {
        for (final e in Directory(
          path,
        ).listSync(recursive: true, followLinks: false)) {
          if (e is File) total += e.lengthSync();
          if (total > _copyMost) return total;
        }
      }
      if (total > _copyMost) return total;
    }
    return total;
  }

  /// Files copied here (in Dolphin, in Explorer) go onto the agent's
  /// computer's clipboard, as a copy there would: pasted with its own Paste,
  /// wherever.
  Future<void> _agentCopy(int id, List<String> paths) async {
    final messenger = _notices;
    final l = context.l10n;
    if (_sizeOf(paths) > _copyMost) {
      messenger.showSnackBar(
        SnackBar(content: Text(l.fileClipTooBig(_host.label))),
      );
      return;
    }
    // How far along, with Cancel, as a drop's: what's half sent goes.
    final cancel = TransferCancel();
    final notice = TransferNotice(
      messenger,
      text: l.fileClipSendingTo(paths.length, _host.label),
      cancel: cancel,
      cancelLabel: l.commonCancel,
    );
    try {
      final files = AgentFiles(id);
      await files.paste(
        await files.sendForPaste(
          paths,
          cancel: cancel,
          onProgress: (done, total) => notice.text = l.fileClipSendingPercent(
            _host.label,
            total == 0 ? 100 : done * 100 ~/ total,
          ),
        ),
      );
      debugPrint('FILES ${paths.length} copied here, ready to paste there');
      notice.end();
      messenger.showSnackBar(
        SnackBar(content: Text(l.fileClipSent(paths.length))),
      );
    } catch (e) {
      notice.end();
      messenger.showSnackBar(SnackBar(content: Text(_transferEnded(e, cancel))));
    }
  }

  /// What a transfer that didn't finish says: Canceled, stopped at the
  /// other end, or why it failed.
  String _transferEnded(Object e, TransferCancel cancel) {
    final l = tr;
    return e is TransferCancelled || cancel.cancelled
        ? l.filesCanceled
        : e is TransferStoppedThere
        ? l.filesStoppedThere
        : l.fileClipFailed('$e');
  }

  /// Files dropped on the agent's picture: sent, then pasted where they
  /// were dropped, as a drop into that folder (or the desktop) would.
  Future<void> _agentDrop(int id, List<String> paths, Offset at) async {
    final messenger = _notices;
    final l = context.l10n;
    final input = _input;
    if (input == null) return;
    // How far along, with Cancel, as the browser viewer's notice; never
    // lost to another notice while it runs.
    final cancel = TransferCancel();
    final notice = TransferNotice(
      messenger,
      text: l.fileClipSendingTo(paths.length, _host.label),
      cancel: cancel,
      cancelLabel: l.commonCancel,
    );
    try {
      final files = AgentFiles(id);
      final there = await files.sendForPaste(
        paths,
        cancel: cancel,
        onProgress: (done, total) => notice.text = l.fileClipSendingPercent(
          _host.label,
          total == 0 ? 100 : done * 100 ~/ total,
        ),
      );
      await files.paste(there);
      if (!mounted) return;
      input
        ..moveTo(_viewport.toRemote(at))
        ..click(_maskFor(kPrimaryMouseButton));
      await Future<void>.delayed(const Duration(milliseconds: 150));
      if (!mounted) return;
      final v = RemoteKey.forShortcutChar('v');
      if (v != null) _sendChord(const <RemoteKey>[RemoteKey.control], v);
      notice.end();
      messenger.showSnackBar(
        SnackBar(content: Text(l.fileClipSent(paths.length))),
      );
    } catch (e) {
      notice.end();
      messenger.showSnackBar(SnackBar(content: Text(_transferEnded(e, cancel))));
    } finally {
      notice.end();
    }
  }

  /// Files copied on the agent's computer. On a computer here, with the
  /// clipboard shared, they come over and go on this clipboard, ready to
  /// paste in a file manager, as a copy between two folders would; too big
  /// for that, or on a phone, a card offers to save them.
  List<rust.AgentCopiedFile> _agentCopied = const <rust.AgentCopiedFile>[];
  Future<void> _agentCopiedThere(List<rust.AgentCopiedFile> files) async {
    final id = _textureId;
    if (id == null || files.isEmpty || !mounted) return;
    final small =
        files.every((f) => !f.directory) &&
        files.fold<int>(0, (n, f) => n + (f.size ?? 0)) <= _copyMost;
    if (ClipboardFiles.supported && _sharingClipboard && small) {
      // Fetched with how far along and Cancel, as any transfer; stopped or
      // failed, it says so and the card offers to save them instead.
      final messenger = _notices;
      final l = context.l10n;
      final total = files.fold<int>(0, (n, f) => n + (f.size ?? 0));
      final cancel = TransferCancel();
      final notice = TransferNotice(
        messenger,
        text: l.fileClipGettingPercent(_host.label, 0),
        cancel: cancel,
        cancelLabel: l.commonCancel,
      );
      try {
        final staging = await Directory(
          '${(await getTemporaryDirectory()).path}${Platform.pathSeparator}'
          'agent-copied-${DateTime.now().millisecondsSinceEpoch}',
        ).create(recursive: true);
        _fileStaging.add(staging);
        final here = await AgentFiles(id).fetchInto(
          <String>[for (final f in files) f.path],
          staging.path,
          cancel: cancel,
          onProgress: (done) => notice.text = l.fileClipGettingPercent(
            _host.label,
            total == 0 ? 100 : (done * 100 ~/ total).clamp(0, 100),
          ),
        );
        // Not sent back: these came from there.
        _copyFolders.add(staging.path);
        notice.end();
        if (await ClipboardFiles.put(here)) {
          debugPrint('FILES ${here.length} copied there, ready to paste here');
          return;
        }
      } catch (e) {
        notice.end();
        debugPrint('FILES copied there, not fetched: $e');
        messenger.showSnackBar(
          SnackBar(content: Text(_transferEnded(e, cancel))),
        );
      } finally {
        notice.end();
      }
    }
    if (!mounted) return;
    setState(() {
      _agentCopied = files;
      _remoteFiles = <rust.BridgeRemoteFile>[
        for (final f in files)
          rust.BridgeRemoteFile(
            path: f.name,
            size: f.size == null ? null : BigInt.from(f.size!),
            directory: f.directory,
          ),
      ];
      _remoteFilesDismissed = false;
    });
  }

  /// Saves what the agent's computer copied: to Downloads, or where the
  /// user picks (Settings, Choose Where to Save).
  Future<void> _saveAgentCopied() async {
    final id = _textureId;
    final files = _agentCopied;
    if (id == null || files.isEmpty) return;
    setState(() => _remoteFilesDismissed = true);
    final messenger = _notices;
    final l = context.l10n;
    final choose = AppScope.of(context).settings.chooseSaveFolder;
    // With Cancel, as the browser viewer's notice: what's half saved goes.
    // Which file of how many is coming, as it moves on.
    final cancel = TransferCancel();
    final notice = TransferNotice(
      messenger,
      text: l.fileClipSaving(1, files.length),
      cancel: cancel,
      cancelLabel: l.commonCancel,
    );
    void onFile(int current, int total) =>
        notice.text = l.fileClipSaving(current, total);
    try {
      final agent = AgentFiles(id);
      // A computer choosing: one folder, everything in it as it was.
      if (choose && !Platform.isAndroid && !Platform.isIOS) {
        final dir = await leavingBriefly(getDirectoryPath);
        if (dir == null) {
          notice.end();
          return;
        }
        await agent.fetchInto(
          <String>[for (final f in files) f.path],
          dir,
          cancel: cancel,
          onFile: onFile,
        );
        notice.end();
        messenger.showSnackBar(SnackBar(content: Text(l.filesSaved(dir))));
        return;
      }
      // Otherwise staged, then each file kept (in its folder, in Downloads).
      final staging = await Directory(
        '${(await getTemporaryDirectory()).path}${Platform.pathSeparator}'
        'agent-save-${DateTime.now().millisecondsSinceEpoch}',
      ).create(recursive: true);
      _fileStaging.add(staging);
      await agent.fetchInto(
        <String>[for (final f in files) f.path],
        staging.path,
        cancel: cancel,
        onFile: onFile,
      );
      String? where;
      for (final e in staging.listSync(recursive: true, followLinks: false)) {
        if (e is! File) continue;
        final rel = e.path.substring(staging.path.length + 1);
        final parts = rel.split(Platform.pathSeparator);
        final name = parts.removeLast();
        if (!mounted) return;
        where = await keepDownload(
          e,
          name,
          settings: AppScope.of(context).settings,
          folder: parts.isEmpty ? null : parts.join('/'),
        );
      }
      notice.end();
      if (where != null) {
        messenger.showSnackBar(SnackBar(content: Text(l.filesSaved(where))));
      }
    } catch (e) {
      notice.end();
      messenger.showSnackBar(SnackBar(content: Text(_transferEnded(e, cancel))));
    } finally {
      notice.end();
    }
  }

  /// Puts files from this device on the remote's clipboard, then offers to
  /// paste them where the remote's focus is. To an agent, they go to its
  /// Downloads, shown arriving there.
  Future<void> _sendFiles() async {
    final id = _textureId;
    if (id == null) return;
    final picked = await leavingBriefly(() => openFiles());
    if (picked.isEmpty || !mounted) return;
    if (_isAgent) {
      _agentFilesScreen(id, uploads: picked);
      return;
    }
    final messenger = _notices;
    final l = context.l10n;
    // Picked files on a phone may be content the app can only read once
    // (not a path), so they are copied somewhere the session can reopen.
    Directory? staging;
    final paths = <String>[];
    for (final f in picked) {
      if (!Platform.isAndroid && File(f.path).existsSync()) {
        paths.add(f.path);
        continue;
      }
      staging ??= await Directory(
        '${(await getTemporaryDirectory()).path}${Platform.pathSeparator}'
        'rdp-send-${DateTime.now().millisecondsSinceEpoch}',
      ).create(recursive: true);
      final target =
          '${staging.path}${Platform.pathSeparator}${safeFileName(f.name)}';
      await f.saveTo(target);
      paths.add(target);
    }
    if (staging != null) _fileStaging.add(staging);
    if (!mounted || paths.isEmpty) return;
    debugPrint('FILES offering ${paths.length} files');
    rdp.offerRdpFiles(textureId: id, paths: paths);
    _readyToPaste(messenger, l, paths.length);
  }

  /// Says files are on the remote's clipboard, with a button that pastes
  /// them where the remote's focus is.
  void _readyToPaste(
    SessionNotices messenger,
    AppLocalizations l,
    int count,
  ) {
    messenger.showSnackBar(
      SnackBar(
        duration: const Duration(seconds: 8),
        content: Text(l.fileClipReady(count)),
        action: SnackBarAction(
          label: l.fileClipPasteNow,
          onPressed: () {
            final v = RemoteKey.forShortcutChar('v');
            if (v != null) _sendChord(const <RemoteKey>[RemoteKey.control], v);
          },
        ),
      ),
    );
  }

  /// Whether files dragged in from this computer can go to the remote: an
  /// RDP session whose server takes files over the clipboard.
  bool get _canDropFiles =>
      (_isAgent ? _agentFiles : !_isVnc && _filesSupported) &&
      _textureId != null &&
      _stage == SessionStage.live;

  /// Files dropped on the session go where Send Files sends them: onto the
  /// remote's clipboard, ready to paste.
  void _dropFiles(DropDoneDetails details) {
    setState(() => _dragging = false);
    final id = _textureId;
    final paths = <String>[
      for (final f in details.files)
        if (f.path.isNotEmpty) f.path,
    ];
    if (id == null || paths.isEmpty || !_canDropFiles) return;
    if (_isAgent) {
      unawaited(_agentDrop(id, paths, details.localPosition));
      return;
    }
    debugPrint('FILES offering ${paths.length} dropped');
    rdp.offerRdpFiles(textureId: id, paths: paths);
    // Pasted where they were dropped once the server has the list (see
    // [_filesOffered]); a server that doesn't say so leaves it to the user.
    final messenger = _notices;
    final l = context.l10n;
    _dropAt = details.localPosition;
    _dropTimeout?.cancel();
    _dropTimeout = Timer(const Duration(seconds: 4), () {
      if (_dropAt == null) return;
      _dropAt = null;
      debugPrint('FILES dropped: no word from the server; asking to paste');
      _readyToPaste(messenger, l, paths.length);
    });
  }

  /// The server has the files just offered. Dropped ones are pasted where
  /// they were dropped, as a drop into a folder would: a click there gives
  /// that window the focus (the same click the user would make), then
  /// Ctrl+V. RDP has no drag and drop of its own, so this is how a drop
  /// lands in the folder under it.
  void _filesOffered(bool ok) {
    final at = _dropAt;
    _dropAt = null;
    _dropTimeout?.cancel();
    final input = _input;
    if (at == null || input == null || !mounted) return;
    if (!ok) {
      debugPrint('FILES dropped: the server refused the list');
      final l = context.l10n;
      _notices.showSnackBar(
        SnackBar(content: Text(l.fileClipFailed(l.fileDropRefused))),
      );
      return;
    }
    debugPrint('FILES dropped: pasting at $at');
    input
      ..moveTo(_viewport.toRemote(at))
      ..click(_maskFor(kPrimaryMouseButton));
    // A moment for the click to move the focus before the paste.
    Future<void>.delayed(const Duration(milliseconds: 150), () {
      if (!mounted) return;
      final v = RemoteKey.forShortcutChar('v');
      if (v != null) _sendChord(const <RemoteKey>[RemoteKey.control], v);
    });
  }

  /// Types [text], turning line breaks and tabs into their keys so multi-line
  /// text lands as it would if typed.
  void _typeText(String text) {
    final input = _input;
    if (input == null) return;
    final buffer = StringBuffer();
    void flush() {
      if (buffer.isEmpty) return;
      input.text(buffer.toString());
      buffer.clear();
    }

    for (final rune in text.runes) {
      if (rune == 0x0A) {
        flush();
        input.tap(RemoteKey.enter);
      } else if (rune == 0x09) {
        flush();
        input.tap(RemoteKey.tab);
      } else if (rune != 0x0D) {
        buffer.writeCharCode(rune);
      }
    }
    flush();
  }

  // View ---------------------------------------------------------------------

  void _showMonitor(int? index) {
    _userZoomed = true;
    // The agent sends just the monitor asked for, rather than all of them
    // to be zoomed into: half the picture to send and decode.
    final id = _textureId;
    if (_isAgent && id != null) {
      agent.showAgentMonitor(textureId: id, index: index ?? -1);
      setState(() {
        _monitorShown = index;
        _viewport.setZoom(1);
      });
      return;
    }
    setState(() {
      _monitorShown = index;
      if (index == null) {
        _viewport.setZoom(1);
      } else {
        _viewport.showRegion(_monitors[index]);
      }
    });
  }

  void _toggleZoom() {
    _userZoomed = true;
    final dpr = MediaQuery.devicePixelRatioOf(context);
    setState(() {
      _monitorShown = null;
      if (_viewport.isFitted) {
        final actual = _viewport.actualSizeZoom(dpr);
        _viewport
          ..setMinZoom(actual)
          ..setZoom(actual);
      } else {
        _viewport.setZoom(1);
      }
    });
  }

  void _toggleTouchMode() {
    final settings = AppScope.of(context).settings;
    final next = settings.touchMode == TouchMode.trackpad
        ? TouchMode.direct
        : TouchMode.trackpad;
    unawaited(settings.setTouchMode(next));
    setState(() {
      _touch.mode = next;
      _cursorShown = next == TouchMode.trackpad;
    });
  }

  /// Shows the toolbar, and hides it again after a few idle seconds once
  /// there is a picture to give the room back to. Not while the keyboard
  /// is on it.
  void _pokeChrome() {
    if (!mounted) return;
    if (!_chromeVisible) setState(() => _chromeVisible = true);
    _barFold.later();
  }

  /// Ctrl+Alt+Home: the toolbar, with focus on its first button; Tab and
  /// the arrows move along it, Escape ([_barAway]) puts it away.
  void _barFromKeys() {
    if (!mounted || _stage != SessionStage.live) return;
    _barFold.hold();
    setState(() => _chromeVisible = true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final first = _barScope.traversalDescendants.firstOrNull;
      if (first != null) {
        first.requestFocus();
      } else {
        _barScope.requestFocus();
      }
    });
  }

  /// Escape on the toolbar: it folds away and typing goes back to the
  /// computer (and with it the system keys, as a click on it does).
  void _barAway() {
    _barFold.hold();
    setState(() => _chromeVisible = false);
    _focus.requestFocus();
    if (_keysGivenBack) {
      _keysGivenBack = false;
      _updateKeyCapture();
    }
  }

  Future<void> _saveScreenshot() async {
    final id = _textureId;
    if (id == null) return;
    final messenger = _notices;
    final l = context.l10n;
    try {
      final shot = await tex.snapshotTexture(textureId: id, maxWidth: 8192);
      if (shot == null) return;
      unawaited(HapticFeedback.lightImpact());
      if (mounted) setState(() => _flash = true);
      Future<void>.delayed(const Duration(milliseconds: 90), () {
        if (mounted) setState(() => _flash = false);
      });
      final png = await PreviewStore.encodePng(
        shot.width,
        shot.height,
        shot.rgba,
      );
      if (png == null) return;
      final dir = await getTemporaryDirectory();
      final temp = File(
        '${dir.path}${Platform.pathSeparator}periscope-shot-${DateTime.now().microsecondsSinceEpoch}.png',
      );
      await temp.writeAsBytes(png, flush: true);
      final stamp = DateTime.now()
          .toIso8601String()
          .substring(0, 19)
          .replaceAll(':', '-');
      if (!mounted) return;
      // Where Settings says, as a recording and saved files: the Files
      // Folder, or a place asked for (Choose Where to Save).
      final where = await keepDownload(
        temp,
        // One file, wherever it's saved: a Quick Connect host's label is
        // "address:port", which Windows refuses in a name.
        '${labelFileName(_host.label)} $stamp.png',
        settings: AppScope.of(context).settings,
      );
      if (where != null) {
        messenger.showSnackBar(
          SnackBar(
            content: Text(l.sessionScreenshotSaved(where)),
            // A phone's share sheet reaches messages, mail and the rest.
            action: Platform.isAndroid || Platform.isIOS
                ? SnackBarAction(
                    label: l.commonShare,
                    // Not a reason to lock the app on the way back.
                    onPressed: () => unawaited(
                      leavingBriefly(
                        () => SharePlus.instance.share(
                          ShareParams(files: <XFile>[XFile(temp.path)]),
                        ),
                      ),
                    ),
                  )
                : null,
          ),
        );
      }
    } catch (e) {
      messenger.showSnackBar(
        SnackBar(content: Text(l.sessionScreenshotFailed('$e'))),
      );
    }
  }

  /// The level's color: green, brass (needs a look) or red.
  Color _qualityColor(PsColors c, String level) => switch (level) {
    'poor' => c.danger,
    'fair' => c.accent,
    _ => c.reachable,
  };

  String _qualityLabel(AppLocalizations l, rust.BridgeEvent_AgentQuality q) {
    final level = switch (q.level) {
      'poor' => l.sessionConnectionPoor,
      'fair' => l.sessionConnectionFair,
      _ => l.sessionConnectionGood,
    };
    final rtt = q.rttMs;
    return rtt == null ? level : '$level, ${rttText(rtt)}';
  }

  String _pathLabel(AppLocalizations l, String path) => switch (path) {
    'lan' => l.sessionPathLan,
    'relay' => l.sessionPathRelay,
    'relay-web' => l.sessionPathRelayWeb,
    _ => l.sessionPathInternet,
  };

  /// A word when the picture changes to suit the network, and when it's
  /// back to all of it, so a softer picture never looks like a fault.
  void _sayQuality(
    rust.BridgeEvent_AgentQuality? was,
    rust.BridgeEvent_AgentQuality now,
  ) {
    bool held(rust.BridgeEvent_AgentQuality q) =>
        q.fps < q.fullFps || q.side != null;
    final l = context.l10n;
    String? text;
    if (held(now) &&
        (was == null ||
            !held(was) ||
            was.fps != now.fps ||
            was.side != now.side)) {
      text = now.side == null
          ? l.sessionSlowNetwork(now.fps)
          : l.sessionSlowNetworkSmaller(now.fps);
    } else if (!held(now) && was != null && held(was)) {
      text = l.sessionFullQuality;
    }
    if (text == null) return;
    _notices
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(text),
          duration: const Duration(seconds: 4),
          behavior: SnackBarBehavior.floating,
        ),
      );
  }

  Future<void> _showSessionInfo() async {
    final l = context.l10n;
    final c = PsColors.of(context);
    final host = _host;
    final hosts = AppScope.of(context).hosts.hosts;
    final jump = host.jumpHostId == null
        ? null
        : hosts.where((h) => h.id == host.jumpHostId).firstOrNull;
    final r = _viewport.remote;
    final rows = <(String, String)>[
      // The computer first, as the web's Session Info.
      (l.sessionInfoComputer, host.label),
      (l.sessionInfoProtocol, host.protocol.label),
      (l.sessionInfoAddress, host.endpoint),
      if (_isVnc && !_isAgent && _desktopName != null)
        (l.sessionInfoDesktopName, _desktopName!),
      if (_agentSystem != null) (l.sessionInfoSystem, _agentSystem!),
      if (_agentDesktop != null) (l.sessionInfoDesktopName, _agentDesktop!),
      if (_agentGpu != null) (l.sessionInfoGraphics, _agentGpu!),
      if (_agentEncoder != null) (l.sessionInfoVideo, _agentEncoder!),
      if (_quality case final q?) ...<(String, String)>[
        (l.sessionInfoConnection, _pathLabel(l, q.path)),
        if (q.rttMs case final rtt?) (l.sessionInfoRoundTrip, rttText(rtt)),
      ],
      if (jump != null) (l.sessionInfoThrough, jump.label),
      (l.sessionInfoResolution, '${r.width.round()} × ${r.height.round()}'),
      (
        l.sessionInfoZoom,
        '${(_viewport.scale * MediaQuery.devicePixelRatioOf(context) * 100).round()}%',
      ),
      (
        l.sessionInfoSecurity,
        _isAgent
            ? l.sessionInfoAgentSecurity
            : !_isVnc || _vncVerified
            ? l.sessionInfoRdpTls
            : _vncEncrypted
            ? l.sessionInfoVncAnonymousTls
            : (jump != null
                  ? l.sessionInfoVncTunnelled
                  : l.sessionInfoVncPlain),
      ),
    ];
    await showPsDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(l.sessionInfoTitle),
        content: DialogWidth(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              for (final (k, v) in rows)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      SizedBox(
                        width: 120,
                        child: Text(
                          k,
                          style: Theme.of(ctx).textTheme.bodySmall
                              ?.copyWith(color: c.textSecondary),
                        ),
                      ),
                      Expanded(
                        child: SelectableText(
                          v,
                          style:
                              k == l.sessionInfoSecurity &&
                                  _isVnc &&
                                  !_vncEncrypted &&
                                  jump == null
                              ? Theme.of(ctx).textTheme.bodyMedium
                                    ?.copyWith(color: c.accent)
                              : monoStyle(
                                  ctx,
                                  size: 12.5,
                                  color: c.textPrimary,
                                ),
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: Text(l.commonClose),
          ),
        ],
      ),
    );
  }

  List<Widget> _toolbarActions(BuildContext context, TouchMode touchMode) {
    final l = context.l10n;
    // A phone's pill has room for the name and four: the quality, one
    // button for the moment (View Only, unread chat, or the microphone),
    // Special Keys and More, which takes the rest. The web console's and
    // the browser viewer's do the same.
    final narrow = MediaQuery.sizeOf(context).width < 520;
    final quality = _quality;
    // How the connection is doing; a tap shows the numbers.
    final qualityBtn = quality == null
        ? null
        : IconButton(
            tooltip: _qualityLabel(l, quality),
            icon: Icon(switch (quality.level) {
              'poor' => PsIcons.cellSignalLow,
              'fair' => PsIcons.cellSignalMedium,
              _ => PsIcons.cellSignalHigh,
            }, color: _qualityColor(PsColors.of(context), quality.level)),
            onPressed: () {
              final settings = AppScope.of(context).settings;
              unawaited(settings.setShowStats(!settings.showStats));
            },
          );
    // Whoever's at the computer, a message away.
    final chatBtn = _isAgent && _agentChat
        ? IconButton(
            tooltip: l.sessionChat,
            isSelected: _chatShown,
            icon: ListenableBuilder(
              listenable: _chat,
              builder: (context, _) => Badge(
                isLabelVisible: _chat.unread > 0,
                label: Text(badgeText(_chat.unread)),
                child: const Icon(PsIcons.chatCircle),
              ),
            ),
            onPressed: _chatButton,
          )
        : null;
    // Always in sight while only watching, and one tap from control.
    // Watching (Together), the bar says so instead, and control is asked
    // for from the people sheet.
    final viewOnlyBtn = _viewOnly && !_controlLimited && !_watching
        ? IconButton(
            tooltip: l.sessionViewOnlyBadge,
            isSelected: true,
            icon: const Icon(PsIcons.eyeglasses),
            onPressed: () => _setViewOnly(false),
          )
        : null;
    final drawBtn = _drawButton(l);
    final touchBtn = _isTouchPlatform
        ? IconButton(
            tooltip: touchMode == TouchMode.trackpad
                ? l.sessionTouchTrackpad
                : l.sessionTouchDirect,
            icon: Icon(
              touchMode == TouchMode.trackpad ? PsIcons.mouse : PsIcons.handTap,
            ),
            onPressed: _toggleTouchMode,
          )
        : null;
    final monitorsBtn =
        _monitors.length > 1 || (_agentVirtualDisplay && !_viewOnly)
        ? PopupMenuButton<int>(
            popUpAnimationStyle: AnimationStyle.noAnimation,
            tooltip: l.sessionMonitors,
            icon: Icon(
              _monitorShown == null
                  ? PsIcons.squareSplitHorizontal
                  : _monitorShown == _virtualScreen
                  ? PsIcons.rectangleDashed
                  : PsIcons.rectangle,
            ),
            position: PopupMenuPosition.under,
            constraints: const BoxConstraints(minWidth: 250, maxWidth: 360),
            // Open, it holds the bar up, as More does.
            onOpened: () => _toolbarHovered = true,
            onCanceled: () => _toolbarHovered = false,
            onSelected: (i) {
              _toolbarHovered = false;
              _pickMonitor(i);
            },
            itemBuilder: (_) => _monitorItems(l),
          )
        : null;
    final fitBtn = IconButton(
      tooltip: _viewport.isFitted ? l.sessionActualSize : l.sessionFitToWindow,
      icon: Icon(_viewport.isFitted ? PsIcons.arrowsIn : PsIcons.frameCorners),
      onPressed: _hasFrame ? _toggleZoom : null,
    );
    // The key bar has its own keyboard button, by the keys.
    final keyboardBtn = _isTouchPlatform && !_keysVisible
        ? IconButton(
            tooltip: _softKeyboardUp
                ? l.keyBarHideKeyboard
                : l.keyBarShowKeyboard,
            icon: Icon(
              _softKeyboardUp ? PsIcons.keyboardFill : PsIcons.keyboard,
            ),
            onPressed: _toggleSoftKeyboard,
          )
        : null;
    final keysBtn = IconButton(
      tooltip: _keysVisible ? l.sessionHideKeys : l.sessionShowKeys,
      isSelected: _keysVisible,
      icon: const Icon(PsIcons.option),
      onPressed: () => setState(() => _keysVisible = !_keysVisible),
    );
    // Sent all session long (the host's Send Microphone); on and off
    // here, as the web desktop page's.
    final micBtn = !_isVnc && _micSent
        ? IconButton(
            tooltip: microphoneTooltip(l, muted: _micMuted, open: _micOpen, failed: _micFailed),
            isSelected: _micOpen && !_micMuted,
            icon: Icon(
              _micMuted || !_micOpen
                  ? PsIcons.microphoneSlash
                  : PsIcons.microphone,
            ),
            onPressed: _toggleMicrophone,
          )
        : null;
    final Widget? contextual = narrow
        ? (_draw.on ? drawBtn : null) ??
              viewOnlyBtn ??
              (_chat.unread > 0 || _chatShown ? chatBtn : null) ??
              micBtn
        : null;
    // More's rows, built when it opens (what's on changes with the session).
    List<List<_MoreRow>> moreGroups() {
        _MoreRow item(
          _SessionAction a,
          IconData icon,
          String label,
        ) => _MoreRow(a, icon, label);
        final settings = AppScope.of(context).settings;
        final privacy = _privacyMenu;
        final noteRow = noteMenu(
          agent: _isAgent && _aboutHeard,
          phone: _isPhone,
          guest: false,
          notes: _agentNotes,
        );
        // Watching (Together): what needs control is shown off, with why.
        final watchingWhy = togetherWatchingText(l, _together);
        final pen = penMenu(
          agent: _isAgent,
          phone: _isPhone,
          seen: _penSeen,
          // Until About is heard, nothing's known: not offered off.
          pen: _aboutHeard ? _agentPen : true,
          why: _penWhy,
        );
        final needsControl = watchingWhy != null;
        final printRow = printMenu(
          agent: _isAgent,
          phone: _isPhone,
          heard: _aboutHeard,
          printing: _agentPrinting,
        );
        _MoreRow control(_SessionAction a, IconData icon, String label) =>
            _MoreRow(a, icon, label, enabled: !needsControl, note: watchingWhy);
        // In groups: keys, files, what you see, the machine, and leaving.
        final groups = <List<_MoreRow>>[
          // On a phone, what the bar leaves out (it has room for the
          // quality, one button for the moment, Special Keys and More), in
          // the wide bar's order: the view, then input, then Chat. The web
          // console and the browser viewer list them the same.
          if (narrow)
            <_MoreRow>[
              if (touchBtn != null)
                item(
                  _SessionAction.touchMode,
                  touchMode == TouchMode.trackpad
                      ? PsIcons.handTap
                      : PsIcons.mouse,
                  touchMode == TouchMode.trackpad
                      ? l.sessionTouchDirect
                      : l.sessionTouchTrackpad,
                ),
              if (monitorsBtn != null)
                item(
                  _SessionAction.monitors,
                  PsIcons.televisionSimple,
                  l.sessionMonitors,
                ),
              // Fit first, then Full Screen, as the web's menus order them.
              item(
                _SessionAction.fit,
                _viewport.isFitted ? PsIcons.arrowsIn : PsIcons.frameCorners,
                _viewport.isFitted ? l.sessionActualSize : l.sessionFitToWindow,
              ),
              // A narrow window on a computer: its Full Screen is here.
              if (!_isTouchPlatform && FullScreen.supported)
                item(
                  _SessionAction.fullScreen,
                  FullScreen.instance.value
                      ? PsIcons.cornersIn
                      : PsIcons.cornersOut,
                  FullScreen.instance.value
                      ? l.fullScreenExit
                      : l.fullScreenEnter,
                ),
              if (keyboardBtn != null)
                item(
                  _SessionAction.keyboard,
                  PsIcons.keyboard,
                  _softKeyboardUp ? l.keyBarHideKeyboard : l.keyBarShowKeyboard,
                ),
              if (_pipSupported)
                item(
                  _SessionAction.pictureInPicture,
                  PsIcons.pictureInpicture,
                  l.sessionPictureInPicture,
                ),
              if (drawBtn != null && contextual != drawBtn)
                item(_SessionAction.draw, PsIcons.scribble, l.sessionDraw),
              if (chatBtn != null && contextual != chatBtn)
                item(_SessionAction.chat, PsIcons.chatCircle, l.sessionChat),
              if (micBtn != null && contextual != micBtn)
                // What it does, as the web's item says it.
                item(
                  _SessionAction.microphone,
                  _micMuted || !_micOpen
                      ? PsIcons.microphoneSlash
                      : PsIcons.microphone,
                  _micMuted
                      ? l.sessionUnmuteMicrophone
                      : l.sessionMuteMicrophone,
                ),
            ],
          // A phone's own buttons, being helped (Back, Home and Recent
          // Apps on the bar where there's room).
          if (_isPhone && !_viewOnly)
            <_MoreRow>[
              if (narrow) ...<_MoreRow>[
                item(_SessionAction.phoneBack, PsIcons.arrowLeft, l.sessionPhoneBack),
                item(_SessionAction.phoneHome, PsIcons.houseSimple, l.sessionPhoneHome),
                item(_SessionAction.phoneRecents, PsIcons.cardsThree, l.sessionPhoneRecents),
              ],
              item(_SessionAction.phoneNotifications, PsIcons.bellSimple, l.sessionPhoneNotifications),
              item(_SessionAction.phoneQuickSettings, PsIcons.fadersHorizontal, l.sessionPhoneQuickSettings),
            ],
          <_MoreRow>[
            if (!_controlLimited && !needsControl)
            item(
              _SessionAction.viewOnly,
              _viewOnly ? PsIcons.handGrabbing : PsIcons.eyeglasses,
              _viewOnly ? l.sessionTakeControl : l.sessionViewOnly,
            ),
            if (_mouseCapturable)
              item(
                _SessionAction.captureMouse,
                PsIcons.crosshair,
                _mouseCaptured ? l.sessionReleaseMouse : l.sessionCaptureMouse,
              ),
            // Keys that would go nowhere while only watching.
            if (!_viewOnly || needsControl) ...<_MoreRow>[
              // Nothing to a phone.
              if (!_isPhone)
                control(
                  _SessionAction.ctrlAltDel,
                  PsIcons.control,
                  l.sessionCtrlAltDel,
                ),
              control(
                _SessionAction.typeClipboard,
                PsIcons.clipboardText,
                l.sessionTypeClipboard,
              ),
            ],
            // Only the computer's owner or an admin, where it can; Unblock
            // while only watching too, so it's never out of reach.
            if (_isAgent &&
                ((_agentBlockInput && !_viewOnly) || _inputBlocked))
              item(
                _SessionAction.blockInput,
                PsIcons.handPalm,
                _inputBlocked ? l.sessionUnblockInput : l.sessionBlockInput,
              ),
            // Privacy Mode (privacy_logic.dart, as the viewer's menu):
            // checked while on, shown off with why where it isn't offered.
            if (privacy.show)
              _MoreRow(
                _SessionAction.privacy,
                PsIcons.detective,
                l.sessionPrivacyMode,
                checked: privacy.checked,
                enabled: privacy.enabled,
                note: privacy.why == null
                    ? null
                    : privacyWhyText(l, privacy.why, _host.label),
              ),
            // Only the computer's owner or an admin with control (the agent
            // says it to them alone): the computer locks when this leaves.
            if (_isAgent && _agentLockOnLeave != null)
              _MoreRow(
                _SessionAction.lockOnLeave,
                PsIcons.lockKey,
                l.sessionLockOnLeave,
                checked: _agentLockOnLeave == true,
              ),
            // While only watching too: it's a copy here, not input there.
            if (_remoteClipboard?.isNotEmpty ?? false)
              item(
                _SessionAction.copyRemoteClipboard,
                PsIcons.copy,
                l.sessionCopyRemoteClipboard,
              ),
          ],
          <_MoreRow>[
            if ((_isAgent ? _agentFiles : !_isVnc && _filesSupported) &&
                !_viewOnly)
              item(
                _SessionAction.sendFiles,
                PsIcons.uploadSimple,
                l.fileClipSendFiles,
              )
            // The agent offers files to whoever's in control only.
            else if (_isAgent && needsControl)
              control(
                _SessionAction.sendFiles,
                PsIcons.uploadSimple,
                l.fileClipSendFiles,
              ),
            if (_isAgent && needsControl)
              control(
                _SessionAction.browseFiles,
                PsIcons.folderOpen,
                l.hostCardBrowseFiles,
              )
            else
            item(
              _SessionAction.browseFiles,
              PsIcons.folderOpen,
              l.hostCardBrowseFiles,
            ),
            // Remote Printing (print_logic.dart), as the browser viewer's:
            // on, offered, or shown off with why.
            if (printRow.show)
              _MoreRow(
                _SessionAction.remotePrinting,
                PsIcons.printer,
                l.sessionRemotePrinting,
                checked: printRow.enabled && settings.remotePrinting,
                enabled: printRow.enabled && !needsControl,
                note: !printRow.enabled
                    ? printWhyText(l, printRow.why, _host.label)
                    : watchingWhy,
              ),
            // Port Forwarding (forward_logic.dart), as the browser viewer's
            // More (which can't open a port, and says so): offered, or shown
            // off with why; never in a help session.
            if (_isAgent &&
                _aboutHeard &&
                forwardShown(_agentForwards, osId: _agentOsId))
              _MoreRow(
                _SessionAction.portForwarding,
                PsIcons.arrowsLeftRight,
                l.sessionPortForwarding,
                enabled: forwardOffered(_agentForwards),
                note: forwardOffered(_agentForwards)
                    ? null
                    : forwardWhyText(l, _agentForwards ?? 'update', _host.label),
              ),
            // RDP's drive on the computer; an agent session sends and
            // fetches files instead (Send Files, Browse Files).
            if (!_isVnc &&
                !_isAgent &&
                rdpSharesFolder &&
                (_host.shareFolder ?? settings.shareFolder))
              item(
                _SessionAction.sharedFiles,
                PsIcons.folderUser,
                l.sessionSharedFiles,
              ),
          ],
          <_MoreRow>[
            // Pen Pressure, once a pen's been used here (pen_logic.dart).
            // Only to watch there: not offered (the viewer's too).
            if (pen.show && (!_viewOnly || needsControl) && !_controlLimited)
              _MoreRow(
                _SessionAction.penPressure,
                PsIcons.penNib,
                l.sessionPenPressure,
                checked: pen.enabled && settings.penPressure,
                enabled: pen.enabled && !needsControl,
                note: !pen.enabled
                    ? penWhyText(l, pen.why, _host.label)
                    : watchingWhy,
              ),
            if (_isAgent && _agentGameMode && (!_viewOnly || needsControl))
              // An icon like every other item, and a check while it's on.
              _MoreRow(
                _SessionAction.gameMode,
                PsIcons.joystick,
                l.sessionGameMode,
                checked: _gameMode,
                enabled: !needsControl,
                note: watchingWhy,
              ),
            if (_soundSwitchable)
              item(
                _SessionAction.sound,
                _soundOn ? PsIcons.speakerSlash : PsIcons.speakerHigh,
                _soundOn ? l.sessionMute : l.sessionUnmute,
              ),
            item(
              _SessionAction.screenshot,
              PsIcons.camera,
              l.sessionSaveScreenshot,
            ),
            item(
              _SessionAction.record,
              _recording ? PsIcons.videoCameraSlash : PsIcons.videoCamera,
              _recording ? l.sessionStopRecording : l.sessionRecordSession,
            ),
            item(
              _SessionAction.stats,
              settings.showStats
                  ? PsIcons.chartLineUpFill
                  : PsIcons.chartLineUp,
              settings.showStats ? l.statsHide : l.statsShow,
            ),
            item(_SessionAction.info, PsIcons.article, l.sessionInfoTitle),
            // Together: another person on, from here even alone (the people
            // sheet's footer has it too), as the browser viewer's More.
            if (_together != null && _inviteState != TogetherInvite.hidden)
              _MoreRow(
                _SessionAction.invite,
                PsIcons.userPlus,
                _together!.help ? l.togetherInviteHelper : l.togetherInvite,
                enabled: _inviteState == TogetherInvite.make,
                note: _inviteState == TogetherInvite.make
                    ? null
                    : (_together!.help
                          ? l.togetherInviteHelperNone
                          : l.togetherInviteNone(_host.label)),
              ),
            // Leave a Note for whoever uses the computer (note_logic.dart,
            // as the browser viewer's More): beside Invite, with the people.
            if (noteRow.show)
              _MoreRow(
                _SessionAction.leaveNote,
                PsIcons.notePencil,
                l.noteLeave,
                enabled: noteRow.enabled,
                note: noteRow.why == null
                    ? null
                    : l.noteUpdateAgent(_host.label),
              ),
          ],
          // A Periscope computer's picture: how it's paced and coded, as
          // the browser viewer's. H.265 is decoded on Android and on the
          // graphics card on Linux and Windows.
          if (_isAgent)
            <_MoreRow>[
              item(
                _SessionAction.framePacing,
                PsIcons.gauge,
                l.sessionFramePacing(
                  FramePacing.parse(settings.framePacing).label(l),
                ),
              ),
              if (Platform.isAndroid || Platform.isLinux || Platform.isWindows)
                item(
                  _SessionAction.video,
                  PsIcons.filmStrip,
                  l.sessionVideo(VideoPref.parse(settings.videoCodec).label(l)),
                ),
            ],
          // A server computer's only for whoever manages it, never a help
          // session's (the server's rule), as the card's menu.
          if (!_host.id.startsWith('quick:') &&
              (!_host.fromServer || serverPower(context, _host)))
            <_MoreRow>[
              item(_SessionAction.power, PsIcons.plugCharging, l.powerMenu),
            ],
          <_MoreRow>[
            item(_SessionAction.disconnect, PsIcons.plugs, l.commonDisconnect),
          ],
        ];
        return <List<_MoreRow>>[
          for (final g in groups)
            if (g.isNotEmpty) g,
        ];
    }
    final more = IconButton(
      key: _moreKey,
      tooltip: l.commonMore,
      icon: const Icon(PsIcons.dotsThreeVertical),
      onPressed: _hasFrame ? () => unawaited(_openMore(moreGroups())) : null,
    );
    if (narrow) return <Widget>[?qualityBtn, ?contextual, keysBtn, more];
    // One order across the app, the viewer and the web console: the signal,
    // View Only while watching, Touch Mode (touch screens), the view
    // (Monitors, Fit, Full Screen), the keyboard and Special Keys, then
    // Picture-in-Picture, Chat, the microphone and More.
    // A phone's buttons on the bar too, where there's room: helping on a
    // phone, they're how one gets around.
    final phone = _isPhone && !_viewOnly
        ? <Widget>[
            IconButton(tooltip: l.sessionPhoneBack, icon: const Icon(PsIcons.arrowLeft), onPressed: () => _phoneButton('back')),
            IconButton(tooltip: l.sessionPhoneHome, icon: const Icon(PsIcons.houseSimple), onPressed: () => _phoneButton('home')),
            IconButton(tooltip: l.sessionPhoneRecents, icon: const Icon(PsIcons.cardsThree), onPressed: () => _phoneButton('recents')),
          ]
        : const <Widget>[];
    return <Widget>[
      ?qualityBtn,
      ?viewOnlyBtn,
      ?touchBtn,
      ...phone,
      ?monitorsBtn,
      fitBtn,
      if (!_isTouchPlatform) const FullScreenButton(),
      ?keyboardBtn,
      keysBtn,
      if (_pipSupported)
        IconButton(
          tooltip: l.sessionPictureInPicture,
          icon: const Icon(PsIcons.pictureInpicture),
          onPressed: _hasFrame ? _enterPictureInPicture : null,
        ),
      ?drawBtn,
      ?chatBtn,
      ?micBtn,
      more,
    ];
  }

  /// More's button, for its menu to hang under it.
  final GlobalKey _moreKey = GlobalKey();

  /// More as a sheet on a phone, open: its rows.
  List<List<_MoreRow>>? _moreSheet;

  /// More: under its button, its right edge on the button's (as the web
  /// console's and the viewer's); on a phone, a sheet from the bottom of the
  /// picture, above the special keys.
  Future<void> _openMore(List<List<_MoreRow>> groups) async {
    if (MediaQuery.sizeOf(context).width < 520) {
      _toolbarHovered = true;
      setState(() => _moreSheet = groups);
      return;
    }
    final box = _moreKey.currentContext?.findRenderObject() as RenderBox?;
    final overlay =
        Navigator.of(context).overlay?.context.findRenderObject() as RenderBox?;
    if (box == null || overlay == null) return;
    final r = Rect.fromPoints(
      box.localToGlobal(Offset.zero, ancestor: overlay),
      box.localToGlobal(box.size.bottomRight(Offset.zero), ancestor: overlay),
    );
    final right = overlay.size.width - r.right;
    _toolbarHovered = true;
    final a = await showMenu<_SessionAction>(
      popUpAnimationStyle: AnimationStyle.noAnimation,
      context: context,
      // A left further in than the right makes the menu hang from its
      // right edge (PopupMenu's layout), whichever half the button is in.
      position: RelativeRect.fromLTRB(
        math.max(r.left, right + 1),
        r.bottom + Tk.s1,
        right,
        overlay.size.height - r.bottom,
      ),
      constraints: const BoxConstraints(minWidth: 250, maxWidth: 360),
      items: <PopupMenuEntry<_SessionAction>>[
        for (final (i, g) in groups.indexed) ...<PopupMenuEntry<_SessionAction>>[
          if (i > 0) const PopupMenuDivider(),
          for (final row in g)
            PopupMenuItem<_SessionAction>(
              value: row.action,
              enabled: row.enabled,
              height: _MoreRow.height,
              padding: EdgeInsets.symmetric(
                horizontal: Tk.s4,
                vertical: row.note == null ? 0 : Tk.s2,
              ),
              child: _MoreRowView(row: row),
            ),
        ],
      ],
    );
    _toolbarHovered = false;
    if (a != null && mounted) unawaited(_onAction(a));
  }

  void _closeMoreSheet([_SessionAction? a]) {
    _toolbarHovered = false;
    setState(() => _moreSheet = null);
    if (a != null) unawaited(_onAction(a));
  }

  /// Only watching a phone: a click or tap (not a drag or a long press)
  /// points there, a ring shown on the phone for a moment.
  void _pointIfTapped(PointerUpEvent e) {
    final from = _pointFrom;
    _pointFrom = null;
    final id = _textureId;
    if (from == null || id == null || from.$1 != e.pointer || !_viewOnly || !_phonePoints) return;
    if ((e.localPosition - from.$2).distance > 12 || DateTime.now().difference(from.$3) > const Duration(milliseconds: 600)) return;
    final remote = _viewport.toRemote(e.localPosition);
    final size = _viewport.remote;
    if (size.isEmpty) return;
    try {
      agent.agentPoint(textureId: id, x: remote.dx / size.width, y: remote.dy / size.height);
    } catch (_) {
      // The session's over.
    }
  }

  /// A phone's own button (Back, Home, Recent Apps), for one being helped.
  void _phoneButton(String button) {
    final id = _textureId;
    if (id == null || _viewOnly) return;
    try {
      agent.agentNav(textureId: id, button: button);
    } catch (_) {
      // The session's over.
    }
  }

  /// Chat: shown, or out of the way when it's beside the picture.
  void _chatButton() {
    if (_chatBeside) {
      _closeChatBeside();
    } else {
      _openChat();
    }
  }

  /// Monitors from More, on a phone: the same choices in a sheet, the
  /// same rows as the menu (icon, words, check on the right), as More's.
  Future<void> _chooseMonitor() async {
    final l = context.l10n;
    final rows = _monitorRows(l);
    final i = await showModalBottomSheet<int>(
      context: context,
      sheetAnimationStyle: psSheetStyle(context),
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              for (final row in rows)
                if (row == null)
                  // The Follow switches under the monitors, as the menu has them.
                  Divider(
                    height: Tk.s3,
                    thickness: 1,
                    color: PsColors.of(ctx).border,
                  )
                else
                  InkWell(
                    onTap: row.enabled
                        ? () => Navigator.of(ctx).pop(row.value)
                        : null,
                    child: Container(
                      constraints: const BoxConstraints(
                        minHeight: _MoreRow.height,
                      ),
                      alignment: Alignment.centerLeft,
                      padding: EdgeInsets.symmetric(
                        horizontal: Tk.s4,
                        vertical: row.note == null ? 0 : Tk.s2,
                      ),
                      child: row.view(),
                    ),
                  ),
            ],
          ),
        ),
      ),
    );
    if (i != null && mounted) _pickMonitor(i);
  }

  void _pickMonitor(int i) {
    final settings = AppScope.of(context).settings;
    switch (i) {
      case _followCursorItem:
        unawaited(
          settings.setFollowCursor(!settings.followCursor).then((_) {
            if (mounted) _followCheck();
          }),
        );
      case _followFocusItem:
        unawaited(
          settings.setFollowFocus(!settings.followFocus).then((_) {
            if (mounted) _followCheck();
          }),
        );
      default:
        // Picked by hand: following waits (see follow_logic.dart).
        _follow.picked(_followClock.elapsedMilliseconds);
        i == _virtualItem ? _pickVirtual() : _showMonitor(i < 0 ? null : i);
    }
  }

  /// Follow Remote Cursor and Follow Remote Window Focus, as this session
  /// is now: on where the setting is and the agent can say, the screen
  /// shown, the screens there are, and whether this viewer chooses what's
  /// shown (watching, whoever's in control does).
  FollowOptions _followOptions() {
    final settings = AppScope.of(context).settings;
    return FollowOptions(
      cursor: _isAgent && settings.followCursor && _followsCursor == true,
      focus: _isAgent && settings.followFocus && _followsFocus == true,
      shown: _monitorShown ?? -1,
      screens: _followScreens,
      mayPick: _choosesView,
    );
  }

  /// Shows the screen to follow to, through the same switch a pick makes
  /// (no pause: it wasn't picked by hand), or waits for a change to settle.
  void _followCheck() {
    _followTimer?.cancel();
    if (!mounted) return;
    final o = _followOptions();
    final to = _follow.decide(_followClock.elapsedMilliseconds, o);
    if (to != null) _showMonitor(to);
    final due = _follow.due(_followClock.elapsedMilliseconds, o);
    if (due != null) {
      _followTimer = Timer(Duration(milliseconds: due + 1), _followCheck);
    }
  }

  /// A Follow switch's words under the monitors: why it can't be used now
  /// (an older agent, a computer that can't say, watching, All Monitors),
  /// or null when it can.
  String? _followHint(AppLocalizations l, bool? able, {required bool cursor}) {
    if (able == null) return l.sessionFollowUpdate(_host.label);
    if (!able) {
      return cursor ? l.sessionFollowCursorCant : l.sessionFollowFocusCant;
    }
    if (!_choosesView) return togetherWatchingText(l, _together);
    return _monitorShown == null ? l.sessionFollowOneMonitor : null;
  }

  /// The screens there are to follow between: the monitors, and the
  /// virtual display once there is one.
  int get _followScreens =>
      followScreens(_monitors.length, virtual: _virtualScreen != null);

  /// The two Follow switches, under the monitors (null: the line between),
  /// where the agent's computer has more than one screen (the virtual
  /// display counts). Checked only where they're in use: watching, they're
  /// off, and say why.
  List<_MonitorRow?> _followItems(AppLocalizations l) {
    if (!_isAgent || !followRowsShown(_followScreens)) return const <_MonitorRow?>[];
    final settings = AppScope.of(context).settings;
    _MonitorRow item(int value, String label, IconData icon, bool on, bool? able) {
      final hint = _followHint(l, able, cursor: value == _followCursorItem);
      return _MonitorRow(
        value,
        icon,
        label,
        checked: on && able == true && _choosesView,
        enabled: able == true && _choosesView,
        note: hint,
      );
    }

    return <_MonitorRow?>[
      null,
      item(
        _followCursorItem,
        l.sessionFollowCursor,
        PsIcons.footprints,
        settings.followCursor,
        _followsCursor,
      ),
      item(
        _followFocusItem,
        l.sessionFollowFocus,
        PsIcons.browsers,
        settings.followFocus,
        _followsFocus,
      ),
    ];
  }

  /// All of them, each one, and a Virtual Display where the agent has one,
  /// each with its icon as the viewer's menu has them (null: a line).
  List<_MonitorRow?> _monitorRows(AppLocalizations l) => <_MonitorRow?>[
    _MonitorRow(
      -1,
      PsIcons.squareSplitHorizontal,
      l.sessionAllMonitors,
      checked: _monitorShown == null,
    ),
    for (var i = 0; i < _monitors.length; i++)
      _MonitorRow(
        i,
        PsIcons.rectangle,
        l.sessionMonitor(
          i + 1,
          '${_monitors[i].width.round()} × ${_monitors[i].height.round()}',
        ),
        checked: _monitorShown == i,
      ),
    if (_agentVirtualDisplay && !_viewOnly)
      _MonitorRow(
        _virtualItem,
        PsIcons.rectangleDashed,
        l.sessionVirtualDisplay,
        checked: _virtualScreen != null && _monitorShown == _virtualScreen,
      ),
    ..._followItems(l),
  ];

  /// The Monitors menu: [_monitorRows] as More's menu rows.
  List<PopupMenuEntry<int>> _monitorItems(AppLocalizations l) =>
      <PopupMenuEntry<int>>[
        for (final row in _monitorRows(l))
          if (row == null)
            const PopupMenuDivider()
          else
            PopupMenuItem<int>(
              value: row.value,
              enabled: row.enabled,
              height: _MoreRow.height,
              padding: EdgeInsets.symmetric(
                horizontal: Tk.s4,
                vertical: row.note == null ? 0 : Tk.s2,
              ),
              child: row.view(),
            ),
      ];

  @override
  Widget build(BuildContext context) {
    // Only watching: the computer's pointer stays over the same spot of
    // the picture as it's zoomed or moved (unchanged, nothing redraws).
    if (_viewOnly && _isAgent) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _viewOnly && _isAgent) _drawAgentPointer();
      });
    }
    // Over (ended, or failed to connect): the window comes back from
    // across the monitors.
    if (_ended && _span != null && FullScreen.instance.spanning) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (FullScreen.instance.spanning) {
          unawaited(FullScreen.instance.set(false));
        }
      });
    }
    // Focus, visibility, the picture and the setting can all change with a
    // build; the keys follow them, and so does picture-in-picture.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _updateKeyCapture();
      _updatePipOffer();
      _updateAgentStream();
    });
    final l = context.l10n;
    final id = _textureId;
    final touchMode = AppScope.of(context).settings.touchMode;
    final stage = _stage;
    final showChrome = _chromeVisible || stage != SessionStage.live;
    final top = MediaQuery.paddingOf(context).top + Tk.s2;
    final motion = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : Tk.move;
    if (_inPip) return _pictureInPictureView(context, id, touchMode);
    // A phone's bar: the More and people sheets come up from the bottom.
    final narrowBar = MediaQuery.sizeOf(context).width < 520;

    return Scaffold(
      backgroundColor: PsColors.of(context).surround,
      // Captured on a computer, the hidden pointer still moves over the
      // window: nothing here takes its clicks (the toolbar's handle, say);
      // they go to the computer through the raw input alone. Android's
      // capture sends views nothing.
      body: IgnorePointer(
        ignoring: _mouseCaptured && !Platform.isAndroid,
        child: Column(
        children: <Widget>[
          Expanded(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Expanded(
            child: DropTarget(
              enable:
                  !_isTouchPlatform && stage == SessionStage.live && !_viewOnly,
              onDragEntered: (_) => setState(() => _dragging = true),
              onDragExited: (_) => setState(() => _dragging = false),
              onDragDone: _dropFiles,
              child: Stack(
                key: _desktopStackKey,
                children: <Widget>[
                  if (id != null)
                    Positioned.fill(child: _desktop(context, id, touchMode)),
                  // A message while chat's closed: under the toolbar, with
                  // Open, for a few seconds.
                  Positioned(
                    top: top + 52,
                    left: Tk.s3,
                    right: Tk.s3,
                    child: Center(
                      child: AnimatedSwitcher(
                        duration: motion,
                        switchInCurve: Tk.ease,
                        switchOutCurve: Tk.exitReverse,
                        transitionBuilder: (child, a) => FadeTransition(
                          opacity: a,
                          child: SlideTransition(
                            position: Tween<Offset>(
                              begin: const Offset(0, -0.3),
                              end: Offset.zero,
                            ).animate(a),
                            child: child,
                          ),
                        ),
                        child: _chatPeek == null || stage != SessionStage.live
                            ? const SizedBox.shrink()
                            : ConstrainedBox(
                                key: ValueKey<String>(_chatPeek!.id),
                                constraints: const BoxConstraints(
                                  maxWidth: 360,
                                ),
                                child: ChatPreview(
                                  from: _chatPeek!.from,
                                  text: _chatPeek!.text,
                                  onOpen: _openChat,
                                ),
                              ),
                      ),
                    ),
                  ),
                  if (AppScope.of(context).settings.showInputLog)
                    Positioned(
                      left: Tk.s2,
                      top: top + 56,
                      child: IgnorePointer(
                        child: _InputLogView(log: _inputLog),
                      ),
                    ),
                  Positioned.fill(
                    // Fades away as the desktop appears, rather than
                    // vanishing.
                    child: AnimatedSwitcher(
                      duration: motion,
                      switchInCurve: Tk.ease,
                      switchOutCurve: Tk.exitReverse,
                      child: stage == SessionStage.live
                          ? const SizedBox.shrink()
                          : SessionStateOverlay(
                              backdrop: widget.host.id.startsWith('quick:')
                                  ? null
                                  : AppScope.of(context).previews
                                        .previewFor(widget.host.id),
                              os: _host.os,
                              stage: stage,
                              restartPhase: _restartWatch?.phase,
                              restartElapsed: _restartWatch?.elapsed ?? 0,
                              restartSafe: _restartWatch?.safe ?? false,
                              onStopWaiting: _stopWaitingForRestart,
                              retrying: _retrying,
                              hostLabel: _host.label,
                              endpoint: _host.endpoint,
                              detail: _status,
                              technical: _technical,
                              neverConnected: !_wasLive,
                              onWakeAndConnect: _unreachable && _host.canWake
                                  ? _wakeAndReconnect
                                  : null,
                              // Reconnect Now keeps the note, as the
                              // countdown's own retry does.
                              // Taken over by another: Connect Here takes it
                              // back, as the person says.
                              againLabel: _replaced && _ended
                                  ? context.l10n.sessionConnectHere
                                  : null,
                              onReconnect: () {
                                if ((_replaced || _removed) && _ended) _takeNext = true;
                                _replaced = false;
                                _removed = false;
                                _reconnect(retrying: _retrying && !_ended);
                              },
                              onClose: () => closeSession(context),
                              onStopRetrying: _stopRetrying,
                              onEdit:
                                  widget.host.id.isEmpty ||
                                      widget.host.id.startsWith('quick:')
                                  ? null
                                  : () async {
                                      final latest = AppScope.of(context)
                                          .hosts
                                          .hosts
                                          .where((h) => h.id == widget.host.id)
                                          .firstOrNull;
                                      if (latest != null) {
                                        await showHostEditor(
                                          context,
                                          existing: latest,
                                        );
                                      }
                                    },
                            ),
                    ),
                  ),
                  if (stage == SessionStage.live)
                    Positioned(
                      top: top,
                      left: 0,
                      right: 0,
                      child: Center(
                        child: IgnorePointer(
                          ignoring: !showChrome,
                          child: AnimatedSlide(
                            duration: motion,
                            curve: Tk.ease,
                            offset: showChrome
                                ? Offset.zero
                                : const Offset(0, -1.6),
                            child: AnimatedOpacity(
                              duration: motion,
                              curve: Tk.ease,
                              opacity: showChrome ? 1 : 0,
                              child: MouseRegion(
                                key: _barKey,
                                onEnter: (_) {
                                  _toolbarHovered = true;
                                  _barFold.hold();
                                },
                                onHover: _edgeOverBar,
                                onExit: (_) {
                                  _toolbarHovered = false;
                                  // Back on the desktop, its own hover
                                  // takes the edge up again.
                                  _edgeAt = null;
                                  _pokeChrome();
                                },
                                child: SessionToolbar(
                                  hostLabel: _host.label,
                                  badge: _sessionBadges(),
                                  live: _hasFrame,
                                  touch: _isTouchPlatform,
                                  focus: _barScope,
                                  onEscape: _barAway,
                                  actions: _toolbarActions(context, touchMode),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  // Said in the middle of the picture, which is frozen on
                  // what was there before (the browser viewer says the same).
                  if (stage == SessionStage.live && _signInOutOfReach)
                    Positioned.fill(
                      child: IgnorePointer(
                        child: Center(
                          child: Padding(
                            padding: const EdgeInsets.all(Tk.s4),
                            child: Card(
                              child: Padding(
                                padding: const EdgeInsets.all(Tk.s4),
                                child: ConstrainedBox(
                                  constraints: const BoxConstraints(
                                    maxWidth: 420,
                                  ),
                                  child: Row(
                                    children: <Widget>[
                                      const Icon(PsIcons.eyeClosed),
                                      const SizedBox(width: Tk.s3),
                                      Expanded(
                                        child: Text(
                                          tr.sessionSignInOutOfReach(
                                            _host.label,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  if (stage == SessionStage.live &&
                      !_isVnc &&
                      (_transfer != null ||
                          (_remoteFiles.isNotEmpty && !_remoteFilesDismissed)))
                    Positioned(
                      left: Tk.s4,
                      right: Tk.s4,
                      bottom: Tk.s4,
                      child: Center(
                        child: FileClipCard(
                          hostLabel: _host.label,
                          remoteFiles: _remoteFiles,
                          transfer: _transfer,
                          onSave: () => unawaited(
                            _isAgent ? _saveAgentCopied() : _saveRemoteFiles(),
                          ),
                          onDismiss: () =>
                              setState(() => _remoteFilesDismissed = true),
                          onCancel: () {
                            final id = _textureId;
                            if (id != null) rdp.cancelRdpFiles(textureId: id);
                          },
                        ),
                      ),
                    ),
                  // A printout from the computer (Remote Printing): the
                  // oldest, above the copied files' card when both are up.
                  if (stage == SessionStage.live && _printouts.isNotEmpty)
                    Positioned(
                      left: Tk.s4,
                      right: Tk.s4,
                      bottom:
                          (_transfer != null ||
                              (_remoteFiles.isNotEmpty &&
                                  !_remoteFilesDismissed))
                          ? Tk.s4 + 88
                          : Tk.s4,
                      child: Center(
                        child: PrintedCard(
                          hostLabel: _host.label,
                          printout: _printouts.first,
                          waiting: _printouts.length - 1,
                          onPrint: () => unawaited(_printPrintout()),
                          // Print opens the PDF app off Android: no
                          // second button for the same thing.
                          onOpen: Platform.isAndroid
                              ? () => unawaited(_openPrintout())
                              : null,
                          printTooltip: Platform.isAndroid
                              ? null
                              : context.l10n.printedPrintOpensTip,
                          onSave: () => unawaited(_savePrintout()),
                          onDismiss: _printoutDone,
                        ),
                      ),
                    ),
                  // A handle says where the toolbar went, on every session
                  // and every screen: the browsers' tab, a quiet band at the
                  // top edge that drops a little under the pointer.
                  if (stage == SessionStage.live && !showChrome)
                    Positioned(
                      top: MediaQuery.paddingOf(context).top,
                      left: 0,
                      right: 0,
                      child: Center(
                        child: SessionBarTab(
                          key: _barHandleKey,
                          label: l.sessionShowToolbar,
                          touch: _isTouchPlatform,
                          onOpen: _pokeChrome,
                          onHover: _edgeOverBar,
                          onExit: (_) => _edgeAt = null,
                        ),
                      ),
                    ),
                  // Connecting again in place: the last picture stays, grayed
                  // and softened, under the browsers' card (Cancel gives up,
                  // as theirs does).
                  if (_resuming && stage == SessionStage.live)
                    Positioned.fill(
                      child: BackdropFilter(
                        filter: ui.ImageFilter.compose(
                          outer: ui.ImageFilter.blur(sigmaX: 4, sigmaY: 4),
                          inner: const ColorFilter.matrix(<double>[
                            0.106, 0.358, 0.036, 0, 0, //
                            0.106, 0.358, 0.036, 0, 0, //
                            0.106, 0.358, 0.036, 0, 0, //
                            0, 0, 0, 1, 0,
                          ]),
                        ),
                        child: Center(
                          child: ReconnectingCard(
                            key: const ValueKey<String>('agent-resuming'),
                            text: l.sessionConnectionLostReconnecting,
                            onCancel: _stopRetrying,
                          ),
                        ),
                      ),
                    ),
                  ..._drawOverlays(
                    context,
                    top: top,
                    chrome: showChrome,
                    live: stage == SessionStage.live,
                  ),
                  // What the session says, below the toolbar; someone's ask
                  // for control above it (full width on a phone).
                  Positioned(
                    top: top + 60,
                    left: Tk.s4,
                    right: Tk.s4,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        if (stage == SessionStage.live)
                          if (_togetherAskCard(narrow: narrowBar)
                              case final ask?) ...<Widget>[
                            Center(child: ask),
                            const SizedBox(height: Tk.s2),
                          ],
                        Align(
                          alignment: Alignment.topCenter,
                          child: SessionNoticeView(notices: _notices),
                        ),
                      ],
                    ),
                  ),
                  if (_moreSheet case final groups?)
                    Positioned.fill(
                      child: PopScope(
                        canPop: false,
                        onPopInvokedWithResult: (popped, _) {
                          if (!popped) _closeMoreSheet();
                        },
                        child: _MoreSheet(
                          groups: groups,
                          onPick: _closeMoreSheet,
                          onClose: _closeMoreSheet,
                          bottomInset: _keysVisible
                              ? 0
                              : MediaQuery.paddingOf(context).bottom,
                        ),
                      ),
                    ),
                  ?_peopleOverlay(
                    narrow: narrowBar,
                    bottomInset: _keysVisible
                        ? 0
                        : MediaQuery.paddingOf(context).bottom,
                  ),
                  if (_dragging)
                    Positioned.fill(
                      child: IgnorePointer(
                        child: _DropOverlay(
                          hostLabel: _host.label,
                          accepted: _canDropFiles,
                          toDownloads: _isAgent,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
                // The chat, beside the picture on a wide window: the
                // picture gives up its room rather than hiding under it.
                if (_chatBeside) _chatSide(context),
              ],
            ),
          ),
          if (_keysVisible && id != null && stage == SessionStage.live)
            KeyBar(
              latch: _latch,
              onKey: _sendKey,
              onChord: _sendChord,
              onToggleKeyboard: _toggleSoftKeyboard,
              keyboardVisible: _softKeyboardUp,
              // As the computer calls it, once it's known what it runs.
              metaLabel: switch (_host.os?.id) {
                'windows' => 'Win',
                'macos' => 'Cmd',
                null => _isVnc ? 'Super' : 'Win',
                _ => 'Super',
              },
            ),
        ],
      ),
      ),
    );
  }

  Widget _desktop(BuildContext context, int id, TouchMode touchMode) {
    // The picture straight from the graphics card while it comes from there.
    final pictureId = _picturesOnCard ? (_cardTextureId ?? id) : id;
    return LayoutBuilder(
      builder: (context, constraints) {
        _viewport.resize(area: constraints.biggest);
        // Turning the phone re-decides the default, until the user has
        // zoomed or panned for themselves.
        final portrait = constraints.maxHeight > constraints.maxWidth;
        if (_areaPortrait != null &&
            portrait != _areaPortrait &&
            _scalingApplied &&
            !_userZoomed) {
          WidgetsBinding.instance.addPostFrameCallback(
            (_) => _applyDefaultScaling(),
          );
        }
        if (_areaPortrait != null && portrait != _areaPortrait) {
          WidgetsBinding.instance.addPostFrameCallback(
            (_) => _followScreenForVirtual(),
          );
        }
        _areaPortrait = portrait;
        // Keep the chosen monitor framed as the window changes size (the
        // agent's picture is the monitor itself: nothing to frame).
        final region = _edgeWithin;
        final frame = region == null
            ? null
            : (_viewport.area, _viewport.remote, region);
        if (frame != null && frame != _framedFor) _viewport.showRegion(region!);
        _framedFor = frame;
        final rect = _viewport.contentRect;
        final showCursor =
            _hasFrame &&
            _cursorShown &&
            touchMode == TouchMode.trackpad &&
            _isTouchPlatform &&
            !_viewOnly;
        final cursorAt = _viewport.toScreen(_cursor);
        final unscaled = (_viewport.scale - 1).abs() < 0.001;

        return Focus(
          focusNode: _focus,
          autofocus: true,
          onKeyEvent: _onKey,
          child: ListenableBuilder(
            listenable: _remoteCursor,
            builder: (context, child) => MouseRegion(
              // The remote pointer is drawn by us; showing the system one as
              // well would put two pointers on screen.
              // Only watching, this mouse is a plain arrow: never
              // invisible, and never taken for the computer's pointer.
              cursor: _drawCursor ??
                  (_viewOnly || _remoteCursor.mode == RemoteCursorMode.system
                      ? SystemMouseCursors.basic
                      : SystemMouseCursors.none),
              // Captured or only watching, the pointer's drawn where the
              // computer has it.
              onExit: (e) {
                // A pen leaving the picture (or the screen): out of range.
                if (penKind(e.kind) && _penNear) _penTakes(e, gone: true);
                // Past the edge, [_edgeBeyond] keeps it going.
                if (!_overBar(e.position) && !_beyondDesktop(e.position)) {
                  _edgeAt = null;
                }
                if (!_mouseCaptured && !_viewOnly) _mouseAt.value = null;
                _togetherPointGone();
              },
              child: child,
            ),
            child: Listener(
              key: _desktopKey,
              behavior: HitTestBehavior.opaque,
              onPointerDown: (e) {
                if (_overlayPointers.contains(e.pointer)) return;
                if (_drawPointerEvent(e)) return;
                if (_penTakes(e)) {
                  if (!_imeFocus.hasFocus) _focus.requestFocus();
                  return;
                }
                // Captured on a computer, the mouse speaks through its raw
                // input alone (Android's never reaches here).
                if (_mouseCaptured && !_isTouch(e)) return;
                _pointFrom = _viewOnly && _phonePoints ? (e.pointer, e.localPosition, DateTime.now()) : null;
                if (!_imeFocus.hasFocus) _focus.requestFocus();
                // A click on the remote takes the system keys again.
                if (_keysGivenBack) {
                  _keysGivenBack = false;
                  _updateKeyCapture();
                }
                if (_isTouch(e)) {
                  _loupeDown(e);
                  _touchDown(e);
                } else if (!_holdMouseForPaste(e)) {
                  _mouseButtons(e);
                }
              },
              onPointerMove: (e) {
                if (_overlayPointers.contains(e.pointer)) return;
                _togetherPoint(e.localPosition);
                if (_drawPointerEvent(e)) return;
                if (_penTakes(e)) return;
                if (_mouseCaptured && !_isTouch(e)) return;
                if (_isTouch(e)) {
                  _touch.move(e.pointer, e.localPosition);
                  _loupeMove(e);
                } else {
                  _mouseMove(e.localPosition);
                }
              },
              onPointerUp: (e) {
                if (_overlayPointers.remove(e.pointer)) return;
                if (_drawPointerEvent(e)) return;
                if (_penTakes(e)) return;
                if (_mouseCaptured && !_isTouch(e)) return;
                _pointIfTapped(e);
                if (_isTouch(e)) {
                  _touch.up(e.pointer);
                  _loupeUp(e);
                } else if (!_holdMouseForPaste(e)) {
                  _mouseButtons(e);
                }
              },
              onPointerCancel: (e) {
                if (_overlayPointers.remove(e.pointer)) return;
                if (_drawPointerEvent(e)) return;
                if (_penTakes(e, gone: true)) return;
                if (_isTouch(e)) {
                  _touch.cancel(e.pointer);
                  _loupeUp(e);
                }
              },
              onPointerHover: (e) {
                _togetherPoint(e.localPosition);
                if (_drawPointerEvent(e)) return;
                if (_penTakes(e)) return;
                if (!_mouseCaptured) {
                  _mouseMove(
                    e.localPosition,
                    pen: !DesktopView.pointsAsMouse(e.kind),
                  );
                }
              },
              onPointerSignal: (e) {
                if (_drawSignal()) return;
                if (e is PointerScrollEvent && !_mouseCaptured) _onScroll(e);
              },
              onPointerPanZoomStart: (e) {
                if (!_mouseCaptured) _onPanZoomStart(e);
              },
              // A trackpad's scroll goes as the wheel, already, while it's
              // captured; and the view stays as it is.
              onPointerPanZoomUpdate: (e) {
                if (_drawPanZoom(e)) return;
                if (!_mouseCaptured) _onPanZoomUpdate(e);
              },
              child: ClipRect(
                child: Stack(
                  children: <Widget>[
                    Positioned.fromRect(
                      rect: rect,
                      child: Texture(
                        textureId: pictureId,
                        // Smooth when scaled, sharp at actual size.
                        filterQuality: unscaled
                            ? FilterQuality.none
                            : FilterQuality.medium,
                      ),
                    ),
                    ?_drawLayer(rect),
                    ?_togetherPointersLayer(rect),
                    if (showCursor)
                      Positioned.fill(
                        child: RemoteCursorView.at(
                          cursor: _remoteCursor,
                          at: cursorAt,
                          // A touch cursor has to be seen from arm's length.
                          scale: 1,
                          fallback: const _TrackpadCursor(),
                        ),
                      )
                    else if (_hasFrame)
                      Positioned.fill(
                        child: RemoteCursorView(
                          cursor: _remoteCursor,
                          position: _mouseAt,
                          // Physical size, like any other pointer on screen.
                          scale: 1 / MediaQuery.devicePixelRatioOf(context),
                        ),
                      ),
                    Positioned.fill(
                      child: ValueListenableBuilder<Offset?>(
                        valueListenable: _loupeAt,
                        builder: (context, at, _) => Stack(
                          children: <Widget>[
                            if (at != null)
                              MagnifierLoupe(
                                desktop: Texture(
                                  textureId: pictureId,
                                  filterQuality: FilterQuality.none,
                                ),
                                contentRect: _viewport.contentRect,
                                at: at,
                                area: constraints.biggest,
                                scale: _viewport.scale,
                              ),
                          ],
                        ),
                      ),
                    ),
                    Positioned.fill(
                      child: IgnorePointer(
                        child: AnimatedOpacity(
                          // No flash with less motion (the toast still
                          // says it was saved).
                          opacity: _flash &&
                                  !MediaQuery.disableAnimationsOf(context)
                              ? 0.55
                              : 0,
                          duration: Duration(milliseconds: _flash ? 60 : 260),
                          child: const ColoredBox(color: Colors.white),
                        ),
                      ),
                    ),
                    // Recording: a badge in the corner, below the toolbar;
                    // Recorded (kept on the server) under it, as the
                    // browser viewer stacks them.
                    if (_recording)
                      Positioned(
                        left: Tk.s3,
                        top: MediaQuery.paddingOf(context).top + 68,
                        child: IgnorePointer(
                          child: ValueListenableBuilder<Duration>(
                            valueListenable: _recordedFor,
                            builder: (_, elapsed, _) =>
                                RecordingBadge(elapsed: elapsed),
                          ),
                        ),
                      ),
                    if (_serverRecorded)
                      Positioned(
                        left: Tk.s3,
                        top:
                            MediaQuery.paddingOf(context).top +
                            68 +
                            (_recording ? 36 : 0),
                        child: const RecordedBadge(),
                      ),
                    if (_hasFrame && AppScope.of(context).settings.showStats)
                      Positioned(
                        left: Tk.s3,
                        // Below the toolbar, which sits below the status
                        // bar, and below the recording badge.
                        top:
                            MediaQuery.paddingOf(context).top +
                            68 +
                            (_recording ? 36 : 0) +
                            (_serverRecorded ? 36 : 0),
                        child: IgnorePointer(
                          child: StatsOverlay(history: _stats),
                        ),
                      ),
                    if (_hasFrame && _viewport.overflows)
                      Positioned(
                        right: Tk.s3,
                        // Below the toolbar, which sits below the status bar.
                        top: MediaQuery.paddingOf(context).top + 68,
                        child: AnimatedOpacity(
                          opacity: _minimapShown ? 1 : 0,
                          duration: MediaQuery.disableAnimationsOf(context)
                              ? Duration.zero
                              : Tk.move,
                          curve: Tk.ease,
                          child: IgnorePointer(
                            ignoring: !_minimapShown,
                            child: Listener(
                              // Its own drags aren't the desktop's.
                              onPointerDown: (e) {
                                _overlayPointers.add(e.pointer);
                                _pokeMinimap();
                              },
                              onPointerMove: (_) => _pokeMinimap(),
                              child: DesktopMinimap(
                                desktop: Texture(
                                  textureId: pictureId,
                                  filterQuality: FilterQuality.medium,
                                ),
                                view: _viewport,
                                maxWidth: constraints.maxWidth >= 600
                                    ? 200
                                    : 140,
                                onMove: (p) {
                                  _userZoomed = true;
                                  setState(() {
                                    _viewport.centerOn(p);
                                    _keepMonitor();
                                  });
                                },
                              ),
                            ),
                          ),
                        ),
                      ),
                    Positioned(
                      left: 0,
                      bottom: 0,
                      child: SoftKeyboardCapture(
                        focusNode: _imeFocus,
                        onText: _sendText,
                        onBackspace: () {
                          _logInput('text backspace');
                          _sendKey(RemoteKey.backspace);
                        },
                        onEnter: () {
                          _logInput('text enter');
                          _sendKey(RemoteKey.enter);
                        },
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  /// Converts Flutter's pointer button bits to the RFB/RDP convention:
  /// bit 0 left, bit 1 middle, bit 2 right, bit 7 back, bit 8 forward.
  static int _maskFor(int flutterButtons) => Keysym.buttonMask(
    left: flutterButtons & kPrimaryMouseButton != 0,
    middle: flutterButtons & kMiddleMouseButton != 0,
    right: flutterButtons & kSecondaryMouseButton != 0,
    back: flutterButtons & kBackMouseButton != 0,
    forward: flutterButtons & kForwardMouseButton != 0,
  );
}

/// The arrow drawn for trackpad mode and a captured mouse when the computer
/// hasn't sent its pointer's picture: one shape on every side
/// (design/cursor.json), its tip at [cursorArrowHotspot].
class _TrackpadCursor extends StatelessWidget {
  const _TrackpadCursor();

  @override
  Widget build(BuildContext context) {
    return const CustomPaint(size: cursorArrowSize, painter: _ArrowPainter());
  }
}

class _ArrowPainter extends CustomPainter {
  const _ArrowPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final path = cursorArrowPath();
    canvas
      ..drawShadow(path, Colors.black, 2, false)
      ..drawPath(path, Paint()..color = cursorArrowFill)
      ..drawPath(
        path,
        Paint()
          ..color = cursorArrowEdge
          ..style = PaintingStyle.stroke
          ..strokeWidth = cursorArrowEdgeWidth
          ..strokeJoin = StrokeJoin.round,
      );
  }

  @override
  bool shouldRepaint(_ArrowPainter oldDelegate) => false;
}

/// A row of More: what it does, its icon and words, and a check when it's
/// a choice that's on.
class _MoreRow {
  const _MoreRow(
    this.action,
    this.icon,
    this.label, {
    this.checked = false,
    this.enabled = true,
    this.note,
  });

  final _SessionAction action;
  final IconData icon;
  final String label;
  final bool checked;

  /// Shown but not offered here (why under it: [note]).
  final bool enabled;
  final String? note;

  /// 44 px rows, 20 px icons, 15 px words, on every side.
  static const double height = 44;
}

/// A row of the Monitors menu and sheet: what picking it does ([value]: a
/// monitor's index, -1 for All Monitors, or one of the Virtual Display
/// and Follow items), laid out as More's rows.
class _MonitorRow {
  const _MonitorRow(
    this.value,
    this.icon,
    this.label, {
    this.checked = false,
    this.enabled = true,
    this.note,
  });

  final int value;
  final IconData icon;
  final String label;
  final bool checked;
  final bool enabled;
  final String? note;

  Widget view() => _MenuRowView(
    icon: icon,
    label: label,
    checked: checked,
    enabled: enabled,
    note: note,
  );
}

class _MoreRowView extends StatelessWidget {
  const _MoreRowView({required this.row});

  final _MoreRow row;

  @override
  Widget build(BuildContext context) => _MenuRowView(
    icon: row.icon,
    label: row.label,
    checked: row.checked,
    enabled: row.enabled,
    note: row.note,
  );
}

/// One menu row as the viewer's: its icon, its words (and why it isn't
/// offered, under them), and a check on the right when it's on.
class _MenuRowView extends StatelessWidget {
  const _MenuRowView({
    required this.icon,
    required this.label,
    required this.checked,
    required this.enabled,
    this.note,
  });

  final IconData icon;
  final String label;
  final bool checked;
  final bool enabled;
  final String? note;

  @override
  Widget build(BuildContext context) {
    final c = PsColors.of(context);
    final color = enabled ? c.textPrimary : c.textFaint;
    final note = this.note;
    return Row(
      crossAxisAlignment: note == null
          ? CrossAxisAlignment.center
          : CrossAxisAlignment.start,
      children: <Widget>[
        Padding(
          padding: EdgeInsets.only(top: note == null ? 0 : 1),
          child: Icon(icon, size: 20, color: color),
        ),
        const SizedBox(width: 14),
        Expanded(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                label,
                style: TextStyle(fontSize: 15, height: 22 / 15, color: color),
              ),
              // Why it isn't offered here, as the viewer's menu says it.
              if (note != null)
                Text(
                  note,
                  style: TextStyle(
                    fontSize: 13,
                    height: 18 / 13,
                    color: c.textSecondary,
                  ),
                ),
            ],
          ),
        ),
        if (checked) ...<Widget>[
          const SizedBox(width: Tk.s3),
          Icon(PsIcons.check, size: 20, color: c.accent),
        ],
      ],
    );
  }
}

/// More on a phone: a sheet up from the bottom of the picture (the special
/// keys stay below it), its rows in groups, a scrim over the rest.
class _MoreSheet extends StatelessWidget {
  const _MoreSheet({
    required this.groups,
    required this.onPick,
    required this.onClose,
    required this.bottomInset,
  });

  final List<List<_MoreRow>> groups;
  final ValueChanged<_SessionAction> onPick;
  final VoidCallback onClose;
  final double bottomInset;

  @override
  Widget build(BuildContext context) {
    final c = PsColors.of(context);
    final motion = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : Tk.move;
    return TweenAnimationBuilder<double>(
      tween: Tween<double>(begin: 0, end: 1),
      duration: motion,
      curve: Tk.ease,
      builder: (context, t, child) => Stack(
        children: <Widget>[
          Positioned.fill(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: onClose,
              child: ColoredBox(color: Colors.black.withValues(alpha: 0.5 * t)),
            ),
          ),
          Align(
            alignment: Alignment.bottomCenter,
            child: FractionalTranslation(
              translation: Offset(0, 1 - t),
              child: child,
            ),
          ),
        ],
      ),
      child: LayoutBuilder(
        builder: (context, box) => ConstrainedBox(
          constraints: BoxConstraints(maxHeight: box.maxHeight * 0.8),
          child: Material(
            key: const ValueKey<String>('session-more-sheet'),
            color: c.surfaceRaised,
            shape: RoundedRectangleBorder(
              borderRadius: const BorderRadius.vertical(
                top: Radius.circular(Tk.radiusLg),
              ),
              side: BorderSide(color: c.borderStrong),
            ),
            clipBehavior: Clip.antiAlias,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Padding(
                  padding: const EdgeInsets.only(top: Tk.s2, bottom: Tk.s1),
                  child: Container(
                    width: 36,
                    height: 4,
                    decoration: BoxDecoration(
                      color: c.borderStrong,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
                Flexible(
                  child: ListView(
                    shrinkWrap: true,
                    padding: EdgeInsets.only(bottom: Tk.s2 + bottomInset),
                    children: <Widget>[
                      for (final (i, g) in groups.indexed) ...<Widget>[
                        if (i > 0)
                          Divider(height: Tk.s3, thickness: 1, color: c.border),
                        for (final row in g)
                          InkWell(
                            onTap: row.enabled
                                ? () => onPick(row.action)
                                : null,
                            child: Container(
                              constraints: const BoxConstraints(
                                minHeight: _MoreRow.height,
                              ),
                              alignment: Alignment.centerLeft,
                              padding: EdgeInsets.symmetric(
                                horizontal: Tk.s4,
                                vertical: row.note == null ? 0 : Tk.s2,
                              ),
                              child: _MoreRowView(row: row),
                            ),
                          ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

enum _SessionAction {
  touchMode,
  fullScreen,
  keyboard,
  monitors,
  fit,
  chat,
  microphone,
  pictureInPicture,
  draw,
  viewOnly,
  phoneBack,
  phoneHome,
  phoneRecents,
  phoneNotifications,
  phoneQuickSettings,
  captureMouse,
  penPressure,
  gameMode,
  blockInput,
  privacy,
  lockOnLeave,
  sound,
  ctrlAltDel,
  typeClipboard,
  copyRemoteClipboard,
  screenshot,
  record,
  framePacing,
  video,
  sendFiles,
  browseFiles,
  portForwarding,
  remotePrinting,
  sharedFiles,
  info,
  invite,
  leaveNote,
  stats,
  power,
  disconnect,
}

/// The input log overlay: small, translucent, and out of the way of taps.
class _InputLogView extends StatelessWidget {
  const _InputLogView({required this.log});

  final ValueListenable<List<String>> log;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<List<String>>(
      valueListenable: log,
      builder: (context, lines, _) => Container(
        constraints: const BoxConstraints(maxWidth: 340),
        padding: const EdgeInsets.all(Tk.s2),
        decoration: BoxDecoration(
          color: Colors.black.withValues(alpha: 0.7),
          borderRadius: BorderRadius.circular(Tk.radius),
        ),
        child: Text(
          lines.isEmpty ? context.l10n.sessionInputLogEmpty : lines.join('\n'),
          style: monoStyle(context, size: 12, color: Colors.white),
        ),
      ),
    );
  }
}

/// Over the session while files are dragged across it: where they will go
/// when dropped, or why they can't.
class _DropOverlay extends StatelessWidget {
  const _DropOverlay({
    required this.hostLabel,
    required this.accepted,
    this.toDownloads = false,
  });

  final String hostLabel;
  final bool accepted;

  /// Sent to the computer's Downloads (an agent), not pasted where dropped.
  final bool toDownloads;

  @override
  Widget build(BuildContext context) {
    final c = PsColors.of(context);
    final l = context.l10n;
    final accent = accepted ? c.accent : c.textSecondary;
    return Container(
      margin: const EdgeInsets.all(Tk.s3),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.55),
        borderRadius: BorderRadius.circular(Tk.radius),
        border: Border.all(color: accent, width: 2),
      ),
      alignment: Alignment.center,
      padding: const EdgeInsets.all(Tk.s5),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Icon(
            accepted ? PsIcons.uploadSimple : PsIcons.prohibit,
            size: 48,
            color: accent,
          ),
          const SizedBox(height: Tk.s3),
          Text(
            accepted ? l.fileDropSend(hostLabel) : l.fileDropUnsupported,
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.titleMedium
                ?.copyWith(color: Colors.white),
          ),
          if (accepted) ...<Widget>[
            const SizedBox(height: Tk.s1),
            Text(
              toDownloads ? l.fileDropToDownloads : l.fileDropHint,
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodyMedium
                  ?.copyWith(color: Colors.white70),
            ),
          ],
        ],
      ),
    );
  }
}

/// Picture-in-picture on a computer: the session with nothing around it,
/// dragged anywhere, double-clicked back to full size; hovering shows the way
/// back and Disconnect, and a corner to resize it by.
class _MiniWindow extends StatefulWidget {
  const _MiniWindow({
    required this.onRestore,
    required this.onDisconnect,
    required this.child,
  });

  final VoidCallback onRestore;
  final VoidCallback onDisconnect;
  final Widget child;

  @override
  State<_MiniWindow> createState() => _MiniWindowState();
}

class _MiniWindowState extends State<_MiniWindow> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    return MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: Stack(
        children: <Widget>[
          Positioned.fill(child: widget.child),
          Positioned.fill(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onPanStart: (_) => unawaited(windowManager.startDragging()),
              onDoubleTap: widget.onRestore,
            ),
          ),
          if (_hovered) ...<Widget>[
            Positioned(
              top: Tk.s2,
              right: Tk.s2,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  IconButton.filledTonal(
                    tooltip: l.sessionBackToFullSize,
                    icon: const Icon(PsIcons.arrowsOut, size: 18),
                    onPressed: widget.onRestore,
                  ),
                  const SizedBox(width: Tk.s1),
                  IconButton.filledTonal(
                    tooltip: l.commonDisconnect,
                    icon: const Icon(PsIcons.plugs, size: 18),
                    onPressed: widget.onDisconnect,
                  ),
                ],
              ),
            ),
            Positioned(
              right: 0,
              bottom: 0,
              child: MouseRegion(
                cursor: SystemMouseCursors.resizeDownRight,
                child: GestureDetector(
                  onPanStart: (_) => unawaited(
                    windowManager.startResizing(ResizeEdge.bottomRight),
                  ),
                  child: const Padding(
                    padding: EdgeInsets.all(Tk.s1),
                    child: Icon(
                      PsIcons.arrowDownRight,
                      size: 16,
                      color: Colors.white70,
                    ),
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// More's rows as a session shows them, for tests and screenshots: its
/// menu's rows (as under the More button) or a phone's sheet ([sheet]),
/// each row an icon, words, checked, offered or not, and why not.
@visibleForTesting
Widget moreRowsPreview(
  List<
    List<
      ({IconData icon, String label, bool checked, bool enabled, String? note})
    >
  >
  groups, {
  bool sheet = false,
  ValueChanged<int>? onPick,
}) {
  var n = 0;
  final rows = <List<_MoreRow>>[
    for (final g in groups)
      <_MoreRow>[
        for (final r in g)
          _MoreRow(
            _SessionAction.values[n++ % _SessionAction.values.length],
            r.icon,
            r.label,
            checked: r.checked,
            enabled: r.enabled,
            note: r.note,
          ),
      ],
  ];
  if (sheet) {
    return _MoreSheet(
      groups: rows,
      onPick: (a) => onPick?.call(a.index),
      onClose: () {},
      bottomInset: 0,
    );
  }
  return Builder(
    builder: (context) {
      final c = PsColors.of(context);
      return Material(
        color: Theme.of(context).popupMenuTheme.color ?? c.surfaceRaised,
        shape: Theme.of(context).popupMenuTheme.shape,
        elevation: 8,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minWidth: 250, maxWidth: 360),
          child: IntrinsicWidth(
            // A menu's items, as showMenu's are.
            child: Semantics(
              role: ui.SemanticsRole.menu,
              explicitChildNodes: true,
              child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                for (final (i, g) in rows.indexed) ...<Widget>[
                  if (i > 0) const PopupMenuDivider(),
                  for (final row in g)
                    PopupMenuItem<_SessionAction>(
                      value: row.action,
                      enabled: row.enabled,
                      height: _MoreRow.height,
                      onTap: () => onPick?.call(row.action.index),
                      padding: EdgeInsets.symmetric(
                        horizontal: Tk.s4,
                        vertical: row.note == null ? 0 : Tk.s2,
                      ),
                      child: _MoreRowView(row: row),
                    ),
                ],
              ],
            ),
            ),
          ),
        ),
      );
    },
  );
}

/// A Follow switch in the Monitors menu: its name, and under it why it
/// can't be used now, in the menu's hint style.
