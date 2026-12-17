import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';

import '../../features/session/input/touch_interpreter.dart';
import '../../features/session/keyboard_layouts.dart';
import '../../features/wake/router_networks.dart';
import '../storage/json_file.dart';

/// How the host list is laid out.
enum HostLayout {
  auto,
  list,
  grid,

  /// One line per host, for long lists.
  dense,
}

/// The order of the host list, after favorites.
enum HostSort { recent, name, status, added }

/// How a remote desktop fills the window by default.
/// Where Alt+Tab, the Windows (Super) key and the like go during a remote
/// desktop, on a computer: to the remote, or to this computer as usual.
enum SystemKeys {
  /// To the remote while the session fills the screen, as Microsoft's Remote
  /// Desktop does by default: in a window, they still switch between it and
  /// the rest of this computer.
  fullScreen,

  /// To the remote whenever its session has the keyboard.
  always,

  /// Never: this computer keeps them.
  never,
}

enum ScalingMode {
  /// Fit, except where fitting leaves most of the screen empty (a wide
  /// desktop on an upright phone): then fill, and pan to see the rest.
  auto,

  /// The whole desktop, letterboxed.
  fit,

  /// The window filled, cropping what does not fit (pan to see it).
  fill,

  /// One remote pixel per screen pixel.
  actual,
}

/// The trade between picture and bandwidth for RDP.
enum QualityPreset { auto, best, balanced, bandwidth }

/// Which releases the updater offers: stable ones only, or dev test builds
/// as well.
enum UpdateChannel { stable, dev }

/// How often the automatic update check runs.
enum UpdateFrequency { launch, daily, weekly }

/// How long Periscope can sit in the background before the app lock asks
/// again.
enum LockAfter {
  immediately(Duration.zero),
  oneMinute(Duration(minutes: 1)),
  fiveMinutes(Duration(minutes: 5)),
  fifteenMinutes(Duration(minutes: 15));

  const LockAfter(this.delay);
  final Duration delay;
}

/// Colors for the SSH terminal.
enum TerminalTheme {
  periscope,
  midnight,
  solarizedDark,
  solarizedLight,
  gruvbox,
  nord,
  paper,
}

/// App preferences, kept beside the host list as plain JSON.
///
/// Small enough that a file beats a database, and readable so a setting can be
/// corrected by hand if a bad value ever wedges the UI. Values are stored by
/// key with their defaults beside the getters, so adding an option is one
/// line and an old file missing new keys simply reads the defaults.
class SettingsStore extends ChangeNotifier {
  SettingsStore({@visibleForTesting this.directoryOverride});

  static const _fileName = 'settings.json';

  @visibleForTesting
  final Directory? directoryOverride;

  Map<String, Object?> _values = <String, Object?>{};
  bool _loaded = false;

  bool get isLoaded => _loaded;

  T _get<T>(String key, T fallback) {
    final v = _values[key];
    if (v is T) return v;
    // JSON has one number type; an int written where a double is read.
    if (fallback is double && v is num) return v.toDouble() as T;
    return fallback;
  }

  E _enum<E extends Enum>(String key, List<E> values, E fallback) {
    final name = _values[key];
    return values.where((e) => e.name == name).firstOrNull ?? fallback;
  }

  /// Stores [value] unless it equals [current], the effective value now
  /// (which may be a default that was never written).
  Future<void> _set(String key, Object? value, Object? current) async {
    if (value == current) return;
    _values = <String, Object?>{
      ..._values,
      key: value,
      _changedKey: <String, Object?>{
        ..._get<Map<String, Object?>>(_changedKey, const <String, Object?>{}),
        key: DateTime.now().millisecondsSinceEpoch,
      },
    };
    notifyListeners();
    await _persist();
  }

  // Appearance ---------------------------------------------------------------

  ThemeMode get themeMode =>
      _enum('themeMode', ThemeMode.values, ThemeMode.system);
  Future<void> setThemeMode(ThemeMode v) =>
      _set('themeMode', v.name, themeMode.name);

  /// The chosen accent, or null for Periscope's own.
  Color? get accent {
    final v = _values['accent'];
    return v is int ? Color(v) : null;
  }

  Future<void> setAccent(Color? v) =>
      _set('accent', v?.toARGB32(), accent?.toARGB32());

  /// True black in dark mode.
  bool get amoled => _get('amoled', false);
  Future<void> setAmoled(bool v) => _set('amoled', v, amoled);

  /// Tighter spacing, more on screen.
  bool get compact => _get('compact', false);
  Future<void> setCompact(bool v) => _set('compact', v, compact);

  /// Text size relative to the system's, 0.85 to 1.3.
  double get textScale => _get('textScale', 1.0).clamp(0.85, 1.3);
  Future<void> setTextScale(double v) => _set('textScale', v, textScale);

  /// Fewer and shorter animations, on top of the system setting.
  bool get reduceMotion => _get('reduceMotion', false);
  Future<void> setReduceMotion(bool v) => _set('reduceMotion', v, reduceMotion);

  HostLayout get hostLayout =>
      _enum('hostLayout', HostLayout.values, HostLayout.auto);
  Future<void> setHostLayout(HostLayout v) =>
      _set('hostLayout', v.name, hostLayout.name);

  HostSort get hostSort => _enum('hostSort', HostSort.values, HostSort.recent);
  Future<void> setHostSort(HostSort v) =>
      _set('hostSort', v.name, hostSort.name);

  /// Host list groups folded shut on this device.
  Set<String> get collapsedGroups => <String>{
    ...?(_values['collapsedGroups'] as List<Object?>?)?.whereType<String>(),
  };
  Future<void> setGroupCollapsed(String group, bool collapsed) {
    final next = collapsedGroups;
    collapsed ? next.add(group) : next.remove(group);
    return _set('collapsedGroups', next.toList()..sort(), null);
  }

  /// Host cards show a picture of the desktop as it was last seen.
  /// The navigation opened out beside the app, with names, open sessions
  /// and favorites (a computer, an unfolded foldable), rather than the icon
  /// rail. Device-only: it's about this screen.
  bool get sidebarExpanded => _get('sidebarExpanded', true);
  Future<void> setSidebarExpanded(bool v) =>
      _set('sidebarExpanded', v, sidebarExpanded);

  /// The tip on an RDP or VNC host's editor (what Periscope Agent adds, with
  /// Add Agent) was dismissed; it's not shown again on this device.
  bool get agentTipDismissed => _get('agentTipDismissed', false);
  Future<void> setAgentTipDismissed(bool v) =>
      _set('agentTipDismissed', v, agentTipDismissed);

  /// The open sidebar (and a phone's menu) lists the hosts connected to
  /// lately, under the favorites.
  bool get sidebarRecent => _get('sidebarRecent', true);
  Future<void> setSidebarRecent(bool v) =>
      _set('sidebarRecent', v, sidebarRecent);

  /// Hosts in their groups, each a section; off, one list.
  bool get showGroups => _get('showGroups', true);
  Future<void> setShowGroups(bool v) => _set('showGroups', v, showGroups);

  bool get showPreviews => _get('showPreviews', true);
  Future<void> setShowPreviews(bool v) => _set('showPreviews', v, showPreviews);

  // Connections ----------------------------------------------------------------

  bool get probeOnLaunch => _get('probeOnLaunch', true);
  Future<void> setProbeOnLaunch(bool v) =>
      _set('probeOnLaunch', v, probeOnLaunch);

  /// Records a detailed log (see Diagnostics) for troubleshooting. Off by
  /// default, and never carried by a backup.
  bool get diagnosticLogging => _get('diagnosticLogging', false);
  Future<void> setDiagnosticLogging(bool v) =>
      _set('diagnosticLogging', v, diagnosticLogging);

  /// The routers (saved SSH hosts) that wake machines and look up their
  /// addresses, each for the networks it serves; the first also for
  /// machines on none of them. A host with its own Wake Through overrides
  /// them. One list per account: it syncs (and the web console's Account >
  /// Wake Routers is the same list, see web_prefs.dart), but a backup leaves
  /// it out, as it names hosts by this account's ids.
  ///
  /// The single `wakeRouterId` of earlier versions becomes the list on load.
  List<WakeRouterEntry> get wakeRouters {
    final raw = _values['wakeRouters'];
    return raw is List
        ? <WakeRouterEntry>[for (final e in raw) ?WakeRouterEntry.fromJson(e)]
        : const <WakeRouterEntry>[];
  }

  Future<void> setWakeRouters(List<WakeRouterEntry> v) =>
      _set('wakeRouters', <Object?>[for (final r in v) r.toJson()], null);

  bool get confirmBeforeWake => _get('confirmBeforeWake', false);
  Future<void> setConfirmBeforeWake(bool v) =>
      _set('confirmBeforeWake', v, confirmBeforeWake);

  /// Connecting to a sleeping host with a MAC address wakes it first and
  /// waits for it, instead of failing and leaving the user to wake it.
  bool get wakeOnConnect => _get('wakeOnConnect', true);
  Future<void> setWakeOnConnect(bool v) =>
      _set('wakeOnConnect', v, wakeOnConnect);

  /// The host the Wake-on-LAN Quick Settings tile wakes (Android).
  String? get tileHostId => _get<String?>('tileHostId', null);
  Future<void> setTileHostId(String? v) => _set('tileHostId', v, tileHostId);

  /// The Periscope Server this device is signed in to (its session token is
  /// in the vault): its address, the username, and the account's name.
  String? get serverUrl => _get<String?>('serverUrl', null);
  String? get serverUsername => _get<String?>('serverUsername', null);
  String? get serverAccountName => _get<String?>('serverAccountName', null);
  Future<void> setServerAccount({
    required String? url,
    required String? username,
    required String? name,
  }) async {
    // Signing in somewhere else forgets the addresses of the last server.
    final same =
        url != null && (url == serverHomeUrl || url == serverRemoteUrl);
    _values = <String, Object?>{
      ..._values,
      'serverUrl': url,
      'serverUsername': username,
      'serverAccountName': name,
      if (!same && url != serverUrl) ...<String, Object?>{
        'serverHomeUrl': null,
        'serverRemoteUrl': null,
      },
    };
    notifyListeners();
    await _persist();
  }

  /// The server's address on the home network, and its address from anywhere
  /// else. With both set, [serverUrl] is whichever answers now (see
  /// `PeriscopeServer.resolveAddress`); with one, that is [serverUrl].
  String? get serverHomeUrl => _get<String?>('serverHomeUrl', null);
  String? get serverRemoteUrl => _get<String?>('serverRemoteUrl', null);

  /// Whether the addresses are both set, so there is a choice to make.
  bool get serverHasBothAddresses =>
      serverHomeUrl != null && serverRemoteUrl != null;

  /// Which address names the server for what is kept per server (the sync
  /// state): the same whichever one is in use.
  String get serverKey => serverRemoteUrl ?? serverHomeUrl ?? serverUrl ?? '';

  /// Sets the server's [home] and [remote] addresses (either may be null, not
  /// both) and the one in use. What was kept under the old name stays the
  /// same server's.
  Future<void> setServerAddresses({String? home, String? remote}) async {
    final oldKey = serverKey;
    final active = remote ?? home;
    if (active == null) return;
    final keep = serverUrl == home || serverUrl == remote
        ? serverUrl
        : (home != null && remote != null ? remote : active);
    _values = <String, Object?>{
      ..._values,
      'serverHomeUrl': home,
      'serverRemoteUrl': remote,
      'serverUrl': keep,
    };
    if (_get<String>('syncFor', '') == oldKey && oldKey.isNotEmpty) {
      _values = <String, Object?>{..._values, 'syncFor': serverKey};
    }
    notifyListeners();
    await _persist();
  }

  /// Switches which of the two addresses is in use.
  Future<void> setServerActiveUrl(String url) async {
    if (url == serverUrl) return;
    _values = <String, Object?>{..._values, 'serverUrl': url};
    notifyListeners();
    await _persist();
  }

  /// A dropped session reconnects by itself, a few times, before giving up.
  bool get autoReconnect => _get('autoReconnect', true);
  Future<void> setAutoReconnect(bool v) =>
      _set('autoReconnect', v, autoReconnect);

  /// Open sessions keep running while the app is in the background, with a
  /// notification saying so. Android only; elsewhere they always do.
  bool get stayConnected => _get('stayConnected', true);
  Future<void> setStayConnected(bool v) =>
      _set('stayConnected', v, stayConnected);

  /// Android: leaving the app during a live session shrinks it into
  /// picture-in-picture rather than sending it to the background.
  bool get pictureInPicture => _get('pictureInPicture', true);
  Future<void> setPictureInPicture(bool v) =>
      _set('pictureInPicture', v, pictureInPicture);

  /// Asks before closing a live session, so a stray tap does not end it.
  bool get confirmDisconnect => _get('confirmDisconnect', false);
  Future<void> setConfirmDisconnect(bool v) =>
      _set('confirmDisconnect', v, confirmDisconnect);

  // Remote desktops -------------------------------------------------------------

  /// Copying on either side makes the text available on the other.
  bool get shareClipboard => _get('shareClipboard', true);
  Future<void> setShareClipboard(bool v) =>
      _set('shareClipboard', v, shareClipboard);

  /// Files sent to a computer with Periscope Agent (Send Files) go to its
  /// Downloads folder, or to a folder picked there each time.
  bool get chooseSendFolder => _get('chooseSendFolder', false);
  Future<void> setChooseSendFolder(bool v) =>
      _set('chooseSendFolder', v, chooseSendFolder);

  /// Files saved from a remote computer go to Downloads (the transfer folder
  /// on a computer), or where the user picks each time.
  bool get chooseSaveFolder => _get('chooseSaveFolder', false);
  Future<void> setChooseSaveFolder(bool v) =>
      _set('chooseSaveFolder', v, chooseSaveFolder);

  /// Remote sound plays here. RDP only; VNC has no audio.
  bool get playAudio => _get('playAudio', true);
  Future<void> setPlayAudio(bool v) => _set('playAudio', v, playAudio);

  /// Remote desktops see Periscope's transfer folder as a drive, for moving
  /// files either way. RDP only.
  bool get shareFolder => _get('shareFolder', true);
  Future<void> setShareFolder(bool v) => _set('shareFolder', v, shareFolder);

  /// Where Send Files puts files on a computer with Periscope Agent, when
  /// one was chosen there (Browse Files, Send Here by Default), by host id;
  /// none is its Downloads.
  String? sendFolderFor(String hostId) {
    final map = _get<Map<String, Object?>>(
      'sendFolders',
      const <String, Object?>{},
    );
    final path = map[hostId];
    return path is String ? path : null;
  }

  /// How file browsers order a folder ("size:desc"; see FileSort), as the
  /// web console and the viewer keep it in the browser.
  String get filesSort => _get('filesSort', 'name:asc');
  Future<void> setFilesSort(String v) => _set('filesSort', v, filesSort);

  /// Privacy Mode's confirm was answered Turn On on this device: it isn't
  /// asked again here (the browser viewer keeps the same in its browser).
  bool get privacyConfirmed => _get('privacyConfirmed', false);
  Future<void> setPrivacyConfirmed(bool v) =>
      _set('privacyConfirmed', v, privacyConfirmed);

  /// A pen goes as a pen at a computer whose agent can take one (Pen
  /// Pressure in a session's More), else as the mouse; the browser viewer
  /// keeps the same in its browser.
  bool get penPressure => _get('penPressure', true);
  Future<void> setPenPressure(bool v) => _set('penPressure', v, penPressure);

  /// Printouts from a computer's Periscope printer come here (Remote
  /// Printing in a session's More); the browser viewer keeps the same in
  /// its browser.
  bool get remotePrinting => _get('remotePrinting', true);
  Future<void> setRemotePrinting(bool v) =>
      _set('remotePrinting', v, remotePrinting);

  /// Draw's color picked on this device (one of the six), or null for the
  /// person's own (by their name), as the viewer keeps it in its browser.
  String? get drawColor => _get<String?>('drawColor', null);
  Future<void> setDrawColor(String? v) => _set('drawColor', v, drawColor);

  /// Computers with Periscope Agent last used in Game Mode, by host id:
  /// it's on again the next time.
  bool gameModeFor(String hostId) =>
      (_values['gameModeHosts'] as List<Object?>?)?.contains(hostId) ?? false;

  Future<void> setGameMode(String hostId, bool on) {
    final hosts = <String>{
      ...?(_values['gameModeHosts'] as List<Object?>?)?.whereType<String>(),
    };
    on ? hosts.add(hostId) : hosts.remove(hostId);
    return _set('gameModeHosts', hosts.toList()..sort(), null);
  }

  Future<void> setSendFolder(String hostId, String? path) {
    final map = <String, Object?>{
      ..._get<Map<String, Object?>>('sendFolders', const <String, Object?>{}),
    };
    if (path == null) {
      map.remove(hostId);
    } else {
      map[hostId] = path;
    }
    return _set('sendFolders', map, null);
  }

  /// A folder picked on a phone for saved files (an Android folder grant,
  /// kept across restarts), and its name to show; null is Downloads.
  String? get phoneFilesFolder => _get<String?>('phoneFilesFolder', null);
  String? get phoneFilesFolderName =>
      _get<String?>('phoneFilesFolderName', null);
  Future<void> setPhoneFilesFolder(String? uri, String? name) async {
    await _set('phoneFilesFolder', uri, phoneFilesFolder);
    await _set('phoneFilesFolderName', name, phoneFilesFolderName);
  }

  /// A folder of the user's choosing (desktop only), where saved files go
  /// and what RDP shares; null is Periscope's own folder in Downloads.
  String? get sharedFolderPath => _get<String?>('sharedFolderPath', null);
  Future<void> setSharedFolderPath(String? v) =>
      _set('sharedFolderPath', v, sharedFolderPath);

  /// This device's microphone reaches remote desktops. Off by default: a
  /// microphone should never be on without someone deciding it.
  bool get microphone => _get('microphone', false);
  Future<void> setMicrophone(bool v) => _set('microphone', v, microphone);

  SystemKeys get systemKeys =>
      _enum('systemKeys', SystemKeys.values, SystemKeys.fullScreen);
  Future<void> setSystemKeys(SystemKeys v) =>
      _set('systemKeys', v.name, systemKeys.name);

  ScalingMode get scaling =>
      _enum('scaling', ScalingMode.values, ScalingMode.auto);
  Future<void> setScaling(ScalingMode v) =>
      _set('scaling', v.name, scaling.name);

  QualityPreset get quality =>
      _enum('quality', QualityPreset.values, QualityPreset.auto);
  Future<void> setQuality(QualityPreset v) =>
      _set('quality', v.name, quality.name);

  /// Phones hide their status and navigation bars during a session.
  bool get immersive => _get('immersive', true);
  Future<void> setImmersive(bool v) => _set('immersive', v, immersive);

  /// The screen stays on while a session is open.
  bool get keepScreenOn => _get('keepScreenOn', true);
  Future<void> setKeepScreenOn(bool v) => _set('keepScreenOn', v, keepScreenOn);

  // Input ------------------------------------------------------------------------

  /// Trackpad by default: a desktop fitted onto a phone makes targets far
  /// smaller than a fingertip, and a relative cursor is how to hit them.
  TouchMode get touchMode =>
      _enum('touchMode', TouchMode.values, TouchMode.trackpad);
  Future<void> setTouchMode(TouchMode v) =>
      _set('touchMode', v.name, touchMode.name);

  /// Trackpad cursor speed, 0.5 to 2.
  /// Let the device's video hardware decode (Android's, or the graphics card
  /// on Linux and Windows), after checking it decodes correctly and on time.
  /// Off keeps decoding on the CPU.
  bool get hardwareDecode => _get('hardwareDecode', true);
  Future<void> setHardwareDecode(bool v) =>
      _set('hardwareDecode', v, hardwareDecode);

  /// The video codec to ask a Periscope computer for: "auto" (the default,
  /// as the browser viewer's) for H.265 where this device's hardware and the
  /// computer both do it, "h264", or "h265". This device's own, as the
  /// browser viewer keeps it per browser.
  String get videoCodec {
    final v = _get('videoCodec', 'auto');
    return const <String>{'h264', 'auto', 'h265'}.contains(v) ? v : 'auto';
  }

  Future<void> setVideoCodec(String v) => _set('videoCodec', v, videoCodec);

  /// Frame Pacing for Periscope computers (see FramePacing): "lowest",
  /// "balanced" or "smooth". This device's own, as the browser viewer keeps
  /// it per browser.
  String get framePacing {
    final v = _get('framePacing', 'lowest');
    return const <String>{'lowest', 'balanced', 'smooth'}.contains(v)
        ? v
        : 'lowest';
  }

  Future<void> setFramePacing(String v) =>
      _set('framePacing', v, framePacing);

  /// The version of this person's connections on the server that this
  /// device last pushed or restored (0: none).
  int get syncVersion => _get('syncVersion', 0);
  Future<void> setSyncVersion(int v) => _set('syncVersion', v, syncVersion);

  /// Keeps the connections in step with the server by itself (the sync
  /// passphrase is kept in the vault).
  bool get syncAuto => _get('syncAuto', false);
  Future<void> setSyncAuto(bool v) => _set('syncAuto', v, syncAuto);

  /// Mirrors this device's SSH, VNC and RDP hosts (no secrets) with the
  /// server's web console, both ways.
  bool get syncWeb => _get('syncWeb', false);

  /// Whether this device has already been asked about showing its hosts in
  /// the web console (once, whatever the answer).
  bool get webHostsAsked => _get('webHostsAsked', false);
  Future<void> setWebHostsAsked(bool v) =>
      _set('webHostsAsked', v, webHostsAsked);

  Future<void> setSyncWeb(bool v) => _set('syncWeb', v, syncWeb);

  /// The server the sync state (version, base copy) belongs to.
  String get syncFor => _get('syncFor', '');
  Future<void> setSyncFor(String v) => _set('syncFor', v, syncFor);

  /// Which copy of the server's data this device last synced with (a restore
  /// from a backup gives the server a new one); null until it has seen one.
  String? get syncEpoch => _values['syncEpoch'] as String?;
  Future<void> setSyncEpoch(String? v) => _set('syncEpoch', v, syncEpoch);

  /// The server's mark of the last Delete from the Server this device knows
  /// of ('' for none); null until it has seen one. A newer one means the
  /// synced copy was deleted from another device.
  String? get syncMark => _values['syncMark'] as String?;
  Future<void> setSyncMark(String? v) => _set('syncMark', v, syncMark);

  /// What a push to the server includes: saved passwords and keys, and the
  /// app's settings.
  bool get syncSecrets => _get('syncSecrets', true);
  Future<void> setSyncSecrets(bool v) => _set('syncSecrets', v, syncSecrets);
  bool get syncSettings => _get('syncSettings', true);

  /// Keeps the app's settings the same on every device that syncs (the
  /// [synced] ones; the newest choice wins).
  bool get syncAppSettings => _get('syncAppSettings', true);
  Future<void> setSyncAppSettings(bool v) =>
      _set('syncAppSettings', v, syncAppSettings);
  Future<void> setSyncSettings(bool v) => _set('syncSettings', v, syncSettings);

  /// The performance overlay on remote desktops.
  bool get showStats => _get('showStats', false);
  Future<void> setShowStats(bool v) => _set('showStats', v, showStats);

  /// Follow Remote Cursor: with one of a computer's monitors shown, show
  /// the one its pointer moves to (see follow_logic.dart). Off unless asked
  /// for, as AnyDesk and RustDesk have it.
  bool get followCursor => _get('followCursor', false);
  Future<void> setFollowCursor(bool v) =>
      _set('followCursor', v, followCursor);

  /// Follow Remote Window Focus: show the monitor the window in use is on.
  bool get followFocus => _get('followFocus', false);
  Future<void> setFollowFocus(bool v) => _set('followFocus', v, followFocus);

  /// A magnifier under the finger while pointing directly at a desktop too
  /// small to aim at.
  bool get magnifier => _get('magnifier', true);
  Future<void> setMagnifier(bool v) => _set('magnifier', v, magnifier);

  double get pointerSpeed => _get('pointerSpeed', 1.0).clamp(0.5, 2.0);
  Future<void> setPointerSpeed(double v) =>
      _set('pointerSpeed', v, pointerSpeed);

  /// Two-finger scrolling moves the content with the fingers, as on a phone.
  bool get naturalScroll => _get('naturalScroll', true);
  Future<void> setNaturalScroll(bool v) =>
      _set('naturalScroll', v, naturalScroll);

  /// Soft keyboard text reaches RDP hosts as key presses on a US layout,
  /// as other clients send it. Off sends characters instead, which suits a
  /// non-US remote layout on a server that handles them (krdp does not).
  bool get typeTextAsKeys => _get('typeTextAsKeys', true);
  Future<void> setTypeTextAsKeys(bool v) =>
      _set('typeTextAsKeys', v, typeTextAsKeys);

  /// The keyboard layout remote desktops use, unless a host says otherwise.
  /// Unset, it is guessed from this device's language and region.
  RemoteLayout get remoteLayout =>
      RemoteLayout.fromName(_values['remoteLayout'] as String?) ??
      RemoteLayout.guessFor(WidgetsBinding.instance.platformDispatcher.locale);
  Future<void> setRemoteLayout(RemoteLayout v) =>
      _set('remoteLayout', v.name, _values['remoteLayout']);

  /// Shows what each key press sends, over the remote desktop. For
  /// working out why a keyboard misbehaves.
  bool get showInputLog => _get('showInputLog', false);
  Future<void> setShowInputLog(bool v) => _set('showInputLog', v, showInputLog);

  /// The special-keys bar shows by default on touch screens.
  bool get showKeyBar => _get('showKeyBar', true);
  Future<void> setShowKeyBar(bool v) => _set('showKeyBar', v, showKeyBar);

  // Updates ----------------------------------------------------------------------

  UpdateChannel get updateChannel =>
      _enum('updateChannel', UpdateChannel.values, UpdateChannel.stable);
  Future<void> setUpdateChannel(UpdateChannel v) => _set(
    'updateChannel',
    v.name,
    _values.containsKey('updateChannel') ? updateChannel.name : null,
  );

  /// The channel in effect for an app running [running]: the one chosen, or,
  /// until one is, Dev for a pre-release build (`1.0.0-dev17`) and Stable
  /// otherwise. A dev build left on Stable would never be offered anything
  /// while every release is a pre-release.
  UpdateChannel updateChannelFor(String? running) {
    if (_values.containsKey('updateChannel')) return updateChannel;
    return running != null && running.contains('-')
        ? UpdateChannel.dev
        : UpdateChannel.stable;
  }

  /// Look for updates on their own, as often as [updateFrequency] says.
  bool get updateAutoCheck => _get('updateAutoCheck', true);
  Future<void> setUpdateAutoCheck(bool v) =>
      _set('updateAutoCheck', v, updateAutoCheck);

  UpdateFrequency get updateFrequency =>
      _enum('updateFrequency', UpdateFrequency.values, UpdateFrequency.launch);
  Future<void> setUpdateFrequency(UpdateFrequency v) =>
      _set('updateFrequency', v.name, updateFrequency.name);

  /// When the last update check ran, in milliseconds since the epoch.
  int get updateLastCheck => _get('updateLastCheck', 0);
  Future<void> setUpdateLastCheck(int v) =>
      _set('updateLastCheck', v, updateLastCheck);

  /// The version whose update banner was closed, so it stays closed.
  String? get updateBannerDismissed =>
      _get<String?>('updateBannerDismissed', null);
  Future<void> setUpdateBannerDismissed(String v) =>
      _set('updateBannerDismissed', v, updateBannerDismissed);

  // App lock ---------------------------------------------------------------------

  /// Periscope asks for a PIN (or a fingerprint) to open. The PIN's hash is
  /// in the keychain, not here.
  bool get appLock => _get('appLock', false);
  Future<void> setAppLock(bool v) => _set('appLock', v, appLock);

  /// Fingerprint or face unlock instead of typing the PIN.
  bool get lockBiometric => _get('lockBiometric', true);
  Future<void> setLockBiometric(bool v) =>
      _set('lockBiometric', v, lockBiometric);

  LockAfter get lockAfter =>
      _enum('lockAfter', LockAfter.values, LockAfter.oneMinute);
  Future<void> setLockAfter(LockAfter v) =>
      _set('lockAfter', v.name, lockAfter.name);

  /// The PIN's length, so the pad can check it as soon as it is typed.
  int get lockPinLength => _get('lockPinLength', 4).clamp(4, 8);
  Future<void> setLockPinLength(int v) =>
      _set('lockPinLength', v, lockPinLength);

  /// Wrong PINs in a row, and when the wait they earned ends (milliseconds
  /// since the epoch). Kept here so closing the app does not reset them.
  int get lockFailures => _get('lockFailures', 0);
  int get lockWaitUntil => _get('lockWaitUntil', 0);
  Future<void> setLockFailures(int failures, int waitUntil) async {
    if (failures == lockFailures && waitUntil == lockWaitUntil) return;
    _values = <String, Object?>{
      ..._values,
      'lockFailures': failures,
      'lockWaitUntil': waitUntil,
    };
    notifyListeners();
    await _persist();
  }

  // Terminal ---------------------------------------------------------------------

  TerminalTheme get terminalTheme =>
      _enum('terminalTheme', TerminalTheme.values, TerminalTheme.periscope);
  Future<void> setTerminalTheme(TerminalTheme v) =>
      _set('terminalTheme', v.name, terminalTheme.name);

  double get terminalFontSize =>
      _get('terminalFontSize', 13.0).clamp(8.0, 28.0);
  Future<void> setTerminalFontSize(double v) =>
      _set('terminalFontSize', v, terminalFontSize);

  // Backup -----------------------------------------------------------------------

  /// Settings that belong to this device and never travel in a backup: the
  /// app lock (its PIN stays behind, so its switch must too) and the
  /// updater's bookkeeping.
  static const Set<String> _deviceOnly = <String>{
    'wakeRouterId',
    'wakeRouters',
    'appLock',
    'lockBiometric',
    'lockAfter',
    'lockPinLength',
    'lockFailures',
    'lockWaitUntil',
    'updateLastCheck',
    'updateBannerDismissed',
    'diagnosticLogging',
    'syncVersion',
    'syncFor',
    'syncEpoch',
    'syncMark',
    'webHostsAsked',
    'collapsedGroups',
    'sidebarExpanded',
    // Signed in here, with a token that stays in this device's vault.
    'serverUrl',
    'serverHomeUrl',
    'serverRemoteUrl',
    'serverUsername',
    'serverAccountName',
  };

  /// When each setting was last changed here (milliseconds), kept beside the
  /// values so syncing can tell which device's choice is newer.
  static const _changedKey = '_changed';

  /// The settings that follow a person between their devices: tastes and
  /// behavior, not what depends on a device's screen, input, hardware,
  /// folders or the account signed in here (a font size, the touch aids).
  static const Set<String> synced = <String>{
    'themeMode',
    'accent',
    'amoled',
    'reduceMotion',
    'hostLayout',
    'hostSort',
    'showGroups',
    'showPreviews',
    'probeOnLaunch',
    'confirmBeforeWake',
    'wakeOnConnect',
    'wakeRouters',
    'autoReconnect',
    'stayConnected',
    'confirmDisconnect',
    'shareClipboard',
    'playAudio',
    'microphone',
    'scaling',
    'quality',
    'showStats',
    'followCursor',
    'followFocus',
    'typeTextAsKeys',
    'showInputLog',
    'terminalTheme',
  };

  /// The settings a backup carries.
  Map<String, Object?> exportable() => <String, Object?>{
    for (final e in _values.entries)
      if (!_deviceOnly.contains(e.key) && e.key != _changedKey) e.key: e.value,
  };

  /// The [synced] settings' values alone: what a change here shows in,
  /// without the times a sync keeps up to date by itself.
  String syncedValues() => jsonEncode(<String, Object?>{
    for (final k in synced)
      if (_values.containsKey(k)) k: _values[k],
  });

  /// What a sync carries: the [synced] settings that were ever chosen, with
  /// when, under `_changed`.
  Map<String, Object?> syncExport() {
    final at = _get<Map<String, Object?>>(_changedKey, const {});
    return <String, Object?>{
      for (final k in synced)
        if (_values.containsKey(k)) k: _values[k],
      _changedKey: <String, Object?>{
        for (final k in synced)
          if (_values.containsKey(k)) k: at[k] ?? 0,
      },
    };
  }

  /// Takes the newer choice of each [synced] setting from [incoming] (a
  /// [syncExport] from another device), keeping its time. A setting never
  /// changed on one side loses to one that was.
  Future<void> applySync(Map<String, Object?> incoming) async {
    final theirs = (incoming[_changedKey] as Map?)?.cast<String, Object?>();
    final mine = _get<Map<String, Object?>>(_changedKey, const {});
    final values = <String, Object?>{..._values};
    final stamps = <String, Object?>{...mine};
    var changed = false;
    for (final k in synced) {
      if (!incoming.containsKey(k)) continue;
      final remoteAt = (theirs?[k] as num?)?.toInt() ?? 0;
      final localAt = (mine[k] as num?)?.toInt() ?? 0;
      final has = values.containsKey(k);
      if (has && remoteAt <= localAt) continue;
      if (has && _sameValue(values[k], incoming[k])) {
        stamps[k] = remoteAt;
        continue;
      }
      values[k] = incoming[k];
      stamps[k] = remoteAt;
      changed = true;
    }
    if (!changed && _sameStamps(stamps, mine)) return;
    _values = <String, Object?>{...values, _changedKey: stamps};
    if (changed) notifyListeners();
    await _persist();
  }

  /// Equal settings, a list's (the routers) by what's in it rather than
  /// being the same list, so a sync that brings the same back changes
  /// nothing.
  static bool _sameValue(Object? a, Object? b) =>
      a == b ||
      ((a is List || a is Map) &&
          (b is List || b is Map) &&
          jsonEncode(a) == jsonEncode(b));

  static bool _sameStamps(Map<String, Object?> a, Map<String, Object?> b) =>
      a.length == b.length && a.entries.every((e) => b[e.key] == e.value);

  /// Takes settings from a backup, keeping this device's own. What the backup
  /// changes counts as chosen now, so a sync doesn't undo it.
  Future<void> restore(Map<String, Object?> incoming) async {
    final now = DateTime.now().millisecondsSinceEpoch;
    final stamps = <String, Object?>{
      ..._get<Map<String, Object?>>(_changedKey, const <String, Object?>{}),
    };
    for (final e in incoming.entries) {
      if (_deviceOnly.contains(e.key) || e.key == _changedKey) continue;
      if (_values[e.key] != e.value) stamps[e.key] = now;
    }
    _values = <String, Object?>{
      for (final e in incoming.entries)
        if (!_deviceOnly.contains(e.key) && e.key != _changedKey)
          e.key: e.value,
      for (final e in _values.entries)
        if (_deviceOnly.contains(e.key)) e.key: e.value,
      _changedKey: stamps,
    };
    notifyListeners();
    await _persist();
  }

  // Storage ------------------------------------------------------------------------

  Future<File> _file() async {
    final dir = directoryOverride ?? await getApplicationSupportDirectory();
    if (!dir.existsSync()) dir.createSync(recursive: true);
    return File('${dir.path}${Platform.pathSeparator}$_fileName');
  }

  late final JsonFile _json = JsonFile(_file);

  Future<void> load() async {
    try {
      final raw = await _json.read();
      _values = raw is Map<String, Object?> ? raw : <String, Object?>{};
      if (_migrateWakeRouter()) await _persist();
    } catch (_) {
      // Defaults are always usable, so a damaged file is not worth failing
      // over; it is kept aside rather than overwritten by the next change.
      await _json.setAside();
    } finally {
      _loaded = true;
      notifyListeners();
    }
  }

  Future<void> _persist() => _json.write(() => _values);

  /// The single router of earlier versions (`wakeRouterId`) as the list, so
  /// it syncs: chosen when it was (or as early as can be, so a list chosen
  /// anywhere since wins). True if it changed anything.
  bool _migrateWakeRouter() {
    final old = _values['wakeRouterId'];
    if (!_values.containsKey('wakeRouterId')) return false;
    final stamps = <String, Object?>{
      ..._get<Map<String, Object?>>(_changedKey, const <String, Object?>{}),
    };
    final at = stamps.remove('wakeRouterId');
    _values = <String, Object?>{..._values}..remove('wakeRouterId');
    if (old is String && old.isNotEmpty && _values['wakeRouters'] is! List) {
      _values['wakeRouters'] = <Object?>[WakeRouterEntry(old).toJson()];
      stamps['wakeRouters'] = at is num && at > 0 ? at.toInt() : 1;
    }
    _values[_changedKey] = stamps;
    return true;
  }
}
