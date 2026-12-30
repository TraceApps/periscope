import 'package:periscope/core/theme/ps_icons.g.dart';

import '../transfer/transfer_folder.dart';
import '../../core/platform/help_device.dart';
import '../help/get_help_screen.dart';

import '../files/downloads.dart';
import 'remote_access_settings.dart';

import 'dart:async';
import 'dart:ui' show DisplayFeature;

import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';

import '../../app/app_scope.dart';
import '../../app/place_back.dart';
import '../../core/platform/system_key_capture.dart';
import '../../core/settings/settings_store.dart';
import '../../core/theme/theme.dart';
import '../../core/theme/tokens.dart';
import '../../core/widgets/adaptive.dart';
import '../../core/widgets/page_parts.dart';
import '../../core/widgets/periscope_mark.dart';
import '../../core/widgets/settings_widgets.dart';
import '../../src/rust/api/session.dart' as rust;
import '../diagnostics/diagnostics_screen.dart';
import '../hosts/ui/host_editor.dart';
import '../wake/wake_router.dart';
import '../diagnostics/pipeline_test_screen.dart';
import '../backup/backup_settings.dart';
import '../import/import_flow.dart';
import '../keys/keys_screen.dart';
import '../shortcuts/launcher_shortcuts.dart';
import '../lock/app_lock.dart';
import '../lock/app_lock_settings.dart';
import '../session/input/touch_interpreter.dart';
import '../session/keyboard_layouts.dart';
import '../session/layout_names.dart';
import '../terminal/snippets_sheet.dart';
import '../terminal/terminal_themes.dart';
import '../../app/keyboard_shortcuts.dart';
import '../server/manage/manage_common.dart' show copyText;
import '../../l10n/l10n.dart';
import 'support_screen.dart';
import '../updates/app_updates.dart' show repoPublic;
import '../updates/updates_screen.dart';
import 'trusted_identities_screen.dart';
import '../../core/widgets/toast.dart';
import '../../core/widgets/spinner.dart';
import '../../core/widgets/dialog_motion.dart';

/// The version shown before the running one has been read.
const String _fallbackVersion = '1.0.0';

/// In three groups: how the app looks and reaches machines; the kinds of
/// session; keeping things safe and about the app.
enum _Section {
  appearance,
  connections,
  wake,
  desktop,
  terminal,
  input,
  thisComputer,
  security,
  backup,
  support,
  about,

  /// Not a section here: what moved to Account (signing in, sync, the
  /// server's addresses), which search still finds and goes to.
  account;

  /// The sections this device has: This Computer only where the agent runs.
  static List<_Section> get shown => <_Section>[
    for (final s in values)
      if (s != account && (s != thisComputer || RemoteAccess.supported)) s,
  ];

  /// Starts a new group in the list.
  bool get startsGroup =>
      this == desktop || this == thisComputer || this == security;

  IconData get icon => switch (this) {
    appearance => PsIcons.palette,
    connections => PsIcons.network,
    wake => PsIcons.lightning,
    desktop => PsIcons.screencast,
    input => PsIcons.handPointing,
    terminal => PsIcons.terminal,
    thisComputer => PsIcons.laptop,
    security => PsIcons.shield,
    backup => PsIcons.archive,
    support => PsIcons.handHeart,
    about => PsIcons.info,
    account => PsIcons.user,
  };

  String title(AppLocalizations l) => switch (this) {
    appearance => l.settingsAppearance,
    connections => l.settingsConnections,
    wake => l.hostsPointWakeTitle,
    desktop => l.settingsRemoteDesktop,
    input => l.settingsTouchInput,
    terminal => l.settingsTerminal,
    thisComputer => l.settingsThisComputer,
    security => l.settingsSecurity,
    backup => l.settingsBackup,
    support => l.settingsSupport,
    about => l.settingsAbout,
    account => l.manageAccount,
  };

  /// Other words people use for what's in the section, for search.
  String keywords(AppLocalizations l) => switch (this) {
    appearance => l.settingsKeywordsAppearance,
    connections => l.settingsKeywordsConnections,
    wake => l.settingsKeywordsWake,
    desktop => l.settingsKeywordsDesktop,
    input => l.settingsKeywordsInput,
    terminal => l.settingsKeywordsTerminal,
    thisComputer => l.settingsKeywordsThisComputer,
    security => l.settingsKeywordsSecurity,
    backup => l.settingsKeywordsBackup,
    support => l.settingsKeywordsSupport,
    about => l.settingsKeywordsAbout,
    account => '',
  };

  String summary(AppLocalizations l) => switch (this) {
    appearance => l.settingsAppearanceSummary,
    connections => l.settingsConnectionsSummary,
    wake => l.settingsWakeSummary,
    desktop => l.settingsRemoteDesktopSummary,
    input => l.settingsTouchInputSummary,
    terminal => l.settingsTerminalSummary,
    thisComputer => l.settingsThisComputerSummary,
    security => l.settingsSecuritySummary,
    backup => l.settingsBackupSummary,
    support => l.settingsSupportSubtitle,
    about => l.settingsAboutSummary,
    account => '',
  };
}

/// Settings, in sections: a list beside the content on a wide window, a list
/// that opens pages on a phone.
class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  _Section _selected = _Section.appearance;

  /// The setting a search result pointed at, and a count so choosing the
  /// same one again shows it again.
  String? _highlight;
  int _shown = 0;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        // Two panes from 720: an unfolded foldable on its side has room.
        final wide = constraints.maxWidth >= 720;
        if (!wide) {
          return _SectionList(onOpen: (s, [h]) => _push(context, s, h));
        }
        final c = PsColors.of(context);
        return Scaffold(
          body: SafeArea(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Padding(
                  padding: const EdgeInsets.fromLTRB(Tk.s6, Tk.s5, Tk.s6, 0),
                  child: PageHeader(
                    title: context.l10n.navSettings,
                    intro: context.l10n.settingsIntro,
                  ),
                ),
                Expanded(
                  child: Row(
                    children: <Widget>[
                      SizedBox(
                        // Ending on a foldable's hinge, where it has one.
                        width: listPaneWidth(context, constraints.maxWidth),
                        child: _SectionList(
                          selected: _selected,
                          onOpen: (s, [h]) => setState(() {
                            _selected = s;
                            _highlight = h;
                            _shown++;
                          }),
                          embedded: true,
                        ),
                      ),
                      VerticalDivider(width: 1, color: c.border),
                      Expanded(
                        child: AnimatedSwitcher(
                          duration: MediaQuery.disableAnimationsOf(context)
                              ? Duration.zero
                              : Tk.move,
                          switchInCurve: Tk.ease,
                          switchOutCurve: Tk.exitReverse,
                          child: _Pane(
                            key: ValueKey<String>('$_selected $_shown'),
                            child: _SectionBody(
                              section: _selected,
                              showTitle: true,
                              highlight: _highlight,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  void _push(BuildContext context, _Section s, [String? highlight]) =>
      Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => Scaffold(
            appBar: AppBar(title: Text(s.title(context.l10n))),
            body: _SectionBody(section: s, highlight: highlight),
          ),
        ),
      );
}

/// The Settings pane's navigator, while one is on screen, so the shell's
/// back can close a page open in it before leaving Settings.
final ValueNotifier<GlobalKey<NavigatorState>?> _settingsPane =
    ValueNotifier<GlobalKey<NavigatorState>?>(null);

/// Closes the page open in the Settings pane, if there is one; true if it
/// did. For the shell's back.
bool popSettingsPane() {
  final navigator = _settingsPane.value?.currentState;
  if (navigator == null || !navigator.canPop()) return false;
  navigator.pop();
  return true;
}

/// The content pane beside the section list, with its own navigator: a
/// page a section opens (SSH Keys, Diagnostics) opens in the pane, with the
/// list still beside it, and back closes it there.
class _Pane extends StatefulWidget {
  const _Pane({required this.child, super.key});

  final Widget child;

  @override
  State<_Pane> createState() => _PaneState();
}

class _PaneState extends State<_Pane> {
  final GlobalKey<NavigatorState> _navigator = GlobalKey<NavigatorState>();

  @override
  void initState() {
    super.initState();
    _settingsPane.value = _navigator;
  }

  @override
  void dispose() {
    if (identical(_settingsPane.value, _navigator)) _settingsPane.value = null;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // Menus in the pane place themselves in its coordinates, which a
    // foldable's crease, given in the window's, would throw off; the pane
    // sits on one side of it anyway.
    return MediaQuery(
      data: MediaQuery.of(context)
          .copyWith(displayFeatures: const <DisplayFeature>[]),
      child: Navigator(
        key: _navigator,
        onGenerateRoute: (settings) => PageRouteBuilder<void>(
          settings: settings,
          pageBuilder: (_, _, _) => widget.child,
        ),
      ),
    );
  }
}

/// A setting as search finds it: where it lives and what it says.
class _Entry {
  const _Entry(this.section, this.title, [this.body, this.show]);

  final _Section section;
  final String title;
  final String? body;

  /// The row to light up, when the setting itself sits a page further in
  /// (Diagnostics' own switches, say). Defaults to [title].
  final String? show;
}

/// What App Lock shows on this device: whether it can lock at all, whether
/// it's on, and whether the device has a fingerprint or face to unlock with.
/// Search finds only the rows the Security page shows.
typedef LockShown = ({bool can, bool on, bool biometrics});

/// The titles search can find, for tests.
@visibleForTesting
List<String> settingsSearchTitles(
  AppLocalizations l,
  TargetPlatform platform,
  LockShown lock, {
  bool? signedIn,
  bool directTouch = true,
}) => _searchIndex(
  l,
  platform,
  lock,
  signedIn: signedIn,
  directTouch: directTouch,
).map((e) => e.title).toList();

/// Every setting, for search. New settings are added here as well as to
/// their section, so search never misses one.
List<_Entry> _searchIndex(
  AppLocalizations l,
  TargetPlatform platform,
  LockShown lock, {
  bool? signedIn,
  bool directTouch = true,
}) {
  final android = platform == TargetPlatform.android;
  return <_Entry>[
    // In Account, where there's a way there: signing in, or what you have
    // there once you are.
    if (signedIn == false) _Entry(_Section.account, l.navSignIn),
    if (signedIn == true) ...<_Entry>[
      _Entry(_Section.account, l.serverAddressesTitle, l.serverAddressHelp),
      _Entry(_Section.account, l.syncAuto, l.syncAutoBody),
      _Entry(_Section.account, l.syncAppSettings, l.syncAppSettingsBody),
      _Entry(_Section.account, l.syncWeb, l.syncWebBody),
      _Entry(_Section.account, l.syncKeyLink, l.syncKeyLinkBody),
      _Entry(_Section.account, l.mhLink, l.mhLinkBody),
      _Entry(_Section.account, l.syncBackUp, l.syncBackUpBody),
      _Entry(_Section.account, l.syncRestore, l.syncRestoreBody),
      _Entry(
        _Section.account,
        l.syncChangePassphrase,
        l.syncChangePassphraseBody,
      ),
      _Entry(_Section.account, l.syncDelete, l.syncDeleteBody),
      _Entry(_Section.account, l.serverHelpSomeone, l.serverHelpSomeoneBody),
      _Entry(
        _Section.account,
        l.serverOpenInBrowser,
        l.serverOpenInBrowserBody,
      ),
    ],
    _Entry(_Section.appearance, l.settingsTheme),
    _Entry(_Section.appearance, l.settingsPureBlack, l.settingsPureBlackBody),
    _Entry(_Section.appearance, l.settingsAccent, l.settingsAccentFooter),
    _Entry(_Section.appearance, l.settingsTextSize),
    _Entry(_Section.appearance, l.settingsCompact, l.settingsCompactBody),
    _Entry(_Section.appearance, l.settingsHostLayout),
    _Entry(_Section.appearance, l.settingsShowGroups, l.settingsShowGroupsBody),
    _Entry(_Section.appearance, l.settingsSidebar, l.settingsSidebarBody),
    _Entry(
      _Section.appearance,
      l.settingsSidebarRecent,
      l.settingsSidebarRecentBody,
    ),
    _Entry(_Section.appearance, l.settingsPreviews, l.settingsPreviewsBody),
    _Entry(
      _Section.appearance,
      l.settingsReduceMotion,
      l.settingsReduceMotionBody,
    ),
    _Entry(_Section.connections, l.settingsProbe, l.settingsProbeBody),
    _Entry(
      _Section.connections,
      l.settingsAutoReconnect,
      l.settingsAutoReconnectBody,
    ),
    if (android) ...<_Entry>[
      _Entry(
        _Section.connections,
        l.settingsStayConnected,
        l.settingsStayConnectedBody,
      ),
    ],
    _Entry(
      _Section.connections,
      l.settingsConfirmDisconnect,
      l.settingsConfirmDisconnectBody,
    ),
    // Its page's own row for the first router is there only until there is
    // one; the group's name always is.
    _Entry(
      _Section.wake,
      l.settingsWakeRouters,
      '${l.settingsWakeRouter} ${l.settingsWakeRouterBody} ${l.settingsWakeRoutersInAccount}',
    ),
    _Entry(_Section.wake, l.settingsWakeOnConnect, l.settingsWakeOnConnectBody),
    _Entry(_Section.wake, l.settingsConfirmWake, l.settingsConfirmWakeBody),
    if (android) ...<_Entry>[
      _Entry(_Section.wake, l.settingsTile, l.settingsTileBody),
      _Entry(_Section.wake, l.settingsWakeShortcuts, l.settingsWidgetHint),
    ],
    _Entry(_Section.desktop, l.settingsScaling),
    _Entry(_Section.desktop, l.settingsQuality),
    if (_decodesVideo(platform))
      _Entry(
        _Section.desktop,
        l.settingsHardwareDecode,
        l.settingsHardwareDecodeBody,
      ),
    if (_decodesVideo(platform))
      _Entry(_Section.desktop, l.settingsVideoCodec, l.settingsVideoCodecBody),
    _Entry(_Section.desktop, l.statsShow, l.settingsStatsBody),
    _Entry(
      _Section.desktop,
      l.sessionFollowCursor,
      l.settingsFollowCursorBody,
    ),
    _Entry(_Section.desktop, l.sessionFollowFocus, l.settingsFollowFocusBody),
    _Entry(_Section.desktop, l.settingsPlayAudio, l.settingsPlayAudioBody),
    _Entry(
      _Section.desktop,
      l.settingsShareClipboard,
      l.settingsShareClipboardBody,
    ),
    _Entry(_Section.desktop, l.settingsShareFolder, l.settingsShareFolderBody),
    _Entry(_Section.desktop, l.settingsFilesFolder),
    _Entry(
      _Section.desktop,
      l.settingsChooseSendFolder,
      l.settingsChooseSendFolderBody,
    ),
    _Entry(
      _Section.desktop,
      l.settingsChooseSaveFolder,
      l.settingsChooseSaveFolderBody,
    ),
    _Entry(_Section.desktop, l.settingsMicrophone, l.settingsMicrophoneBody),
    _Entry(_Section.desktop, l.settingsImmersive, l.settingsImmersiveBody),
    if (android)
      _Entry(
        _Section.desktop,
        l.settingsPictureInPicture,
        l.settingsPictureInPictureBody,
      ),
    _Entry(
      _Section.desktop,
      l.settingsKeepScreenOn,
      l.settingsKeepScreenOnBody,
    ),
    _Entry(_Section.input, l.settingsTouchMode),
    _Entry(_Section.input, l.settingsPointerSpeed, l.settingsPointerSpeedBody),
    if (directTouch)
      _Entry(_Section.input, l.settingsMagnifier, l.settingsMagnifierBody),
    _Entry(
      _Section.input,
      l.settingsNaturalScroll,
      l.settingsNaturalScrollBody,
    ),
    _Entry(_Section.input, l.settingsShowKeyBar, l.settingsShowKeyBarBody),
    _Entry(_Section.input, l.settingsTypeAsKeys, l.settingsTypeAsKeysBody),
    _Entry(_Section.input, l.settingsRemoteLayout, l.settingsRemoteLayoutBody),
    if (SystemKeyCapture.supported) ...<_Entry>[
      _Entry(_Section.input, l.settingsSystemKeys, l.settingsSystemKeysBody),
      _Entry(_Section.input, l.shortcutsTitle, l.settingsShortcutsBody),
    ],
    _Entry(_Section.terminal, l.settingsSnippets, l.settingsSnippetsBody),
    _Entry(_Section.terminal, l.settingsColors),
    _Entry(_Section.terminal, l.settingsFontSize),
    if (lock.can)
      _Entry(_Section.security, l.settingsAppLock, l.settingsAppLockBody),
    if (lock.can && lock.on) ...<_Entry>[
      if (lock.biometrics)
        _Entry(
          _Section.security,
          l.settingsLockBiometric,
          l.settingsLockBiometricBody,
        ),
      _Entry(_Section.security, l.settingsLockAfter, l.settingsLockAfterBody),
      _Entry(_Section.security, l.settingsChangePin),
      _Entry(_Section.security, l.settingsLockNow),
    ],
    if (RemoteAccess.supported) ...<_Entry>[
      _Entry(
        _Section.thisComputer,
        l.remoteAccessAllow,
        l.remoteAccessAllowBody,
      ),
      _Entry(
        _Section.thisComputer,
        l.remoteAccessManage,
        l.remoteAccessManageBody,
      ),
    ],
    _Entry(_Section.security, l.settingsSshKeys, l.settingsSshKeysBody),
    _Entry(
      _Section.security,
      l.settingsTrustedServers,
      l.settingsTrustedServersBody,
    ),
    _Entry(_Section.security, l.settingsKeychain, l.settingsKeychainBody),
    _Entry(_Section.backup, l.backupCreate, l.backupCreateBody),
    _Entry(_Section.backup, l.backupRestore, l.backupRestoreBody),
    _Entry(_Section.backup, l.importFiles, l.importFilesBody),
    if (sshConfigFile() != null)
      _Entry(_Section.backup, l.importSshConfig, l.importSshConfigBody),
    if (remminaDirectories().isNotEmpty)
      _Entry(_Section.backup, l.importRemmina, l.importRemminaBody),
    _Entry(_Section.backup, l.exportHosts, l.exportHostsSubtitle),
    _Entry(_Section.about, l.updateCheckNow),
    _Entry(_Section.about, l.updateChannel, l.updateChannelHelp),
    _Entry(_Section.about, l.updateAutoCheck),
    _Entry(_Section.about, l.updateFrequency),
    if (!repoPublic)
      _Entry(_Section.about, l.updateToken, l.updatePrivateReleases),
    _Entry(_Section.about, l.diagnosticsTitle, l.diagnosticsSubtitle),
    _Entry(
      _Section.about,
      l.diagnosticsLogging,
      l.diagnosticsLoggingBody,
      l.diagnosticsTitle,
    ),
    _Entry(
      _Section.about,
      l.settingsInputLog,
      l.settingsInputLogBody,
      l.diagnosticsTitle,
    ),
    _Entry(_Section.about, l.settingsEngine, null, l.diagnosticsTitle),
    if (HelpDevice.supported)
      _Entry(_Section.about, l.helpGetHelpTitle, l.getHelpEntryBody),
    _Entry(_Section.support, l.settingsSupport, l.settingsSupportSubtitle),
    _Entry(_Section.about, l.settingsLicenses),
  ];
}

/// Whether every word of [query] starts a word somewhere in [text].
bool _matchesWords(List<String> query, String text) {
  final words = text.toLowerCase().split(
    RegExp(r'[^\p{L}\p{N}]+', unicode: true),
  );
  return query.every((q) => words.any((w) => w.startsWith(q)));
}

List<String> _queryWords(String query) => query
    .toLowerCase()
    .split(RegExp(r'\s+'))
    .where((w) => w.isNotEmpty)
    .toList();

/// The settings that match [query], best first: title matches before
/// matches in the explanation.
List<_Entry> _search(List<_Entry> index, String query) {
  final q = _queryWords(query);
  if (q.isEmpty) return const <_Entry>[];
  return <_Entry>[
    ...index.where((e) => _matchesWords(q, e.title)),
    ...index.where(
      (e) => !_matchesWords(q, e.title) && _matchesWords(q, e.body ?? ''),
    ),
  ];
}

/// Sections whose name or other words match [query], for a search that
/// names an area ("keyboard", "security") rather than one setting.
List<_Section> _searchSections(String query, AppLocalizations l) {
  final q = _queryWords(query);
  if (q.isEmpty) return const <_Section>[];
  return <_Section>[
    for (final s in _Section.shown)
      if (_matchesWords(q, '${s.title(l)} ${s.keywords(l)}')) s,
  ];
}

class _SectionList extends StatefulWidget {
  const _SectionList({
    required this.onOpen,
    this.selected,
    this.embedded = false,
  });

  /// Opens a section, and with a setting's title, shows that setting.
  final void Function(_Section section, [String? highlight]) onOpen;
  final _Section? selected;
  final bool embedded;

  @override
  State<_SectionList> createState() => _SectionListState();
}

class _SectionListState extends State<_SectionList> {
  final TextEditingController _query = TextEditingController();

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = PsColors.of(context);
    final t = Theme.of(context).textTheme;
    final l = context.l10n;
    final selected = widget.selected;
    final embedded = widget.embedded;
    final lock = AppScope.of(context).lock;
    final server = AppScope.of(context).server;
    final results = _search(
      _searchIndex(
        l,
        Theme.of(context).platform,
        (
          can: lock != null,
          on: lock != null && AppScope.of(context).settings.appLock,
          biometrics: lock?.biometricsAvailable ?? false,
        ),
        directTouch:
            AppScope.of(context).settings.touchMode == TouchMode.direct,
        signedIn: server == null || AccountLink.of(context) == null
            ? null
            : server.signedIn,
      ),
      _query.text,
    );
    final sections = _searchSections(_query.text, l);
    final searching = _query.text.trim().isNotEmpty;

    final list = ListView(
      padding: const EdgeInsets.fromLTRB(Tk.s3, Tk.s4, Tk.s3, Tk.s6),
      children: <Widget>[
        // Its header, on a phone (beside the pane, it's across the top).
        if (!embedded)
          Padding(
            padding: EdgeInsets.fromLTRB(
              Tk.s1,
              MediaQuery.paddingOf(context).top,
              Tk.s1,
              0,
            ),
            child: PageHeader(title: l.navSettings, intro: l.settingsIntro),
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(Tk.s1, 0, Tk.s1, Tk.s3),
          child: TextField(
            controller: _query,
            onChanged: (_) => setState(() {}),
            textInputAction: TextInputAction.search,
            onSubmitted: (_) {
              if (results.isNotEmpty) {
                _open(results.first);
              } else if (sections.isNotEmpty) {
                widget.onOpen(sections.first);
              }
            },
            decoration: InputDecoration(
              hintText: l.settingsSearchHint,
              prefixIcon: Icon(
                PsIcons.magnifyingGlass,
                size: 19,
                color: c.textFaint,
              ),
              suffixIcon: _query.text.isEmpty
                  ? null
                  : IconButton(
                      tooltip: l.commonClear,
                      icon: const Icon(PsIcons.xCircle, size: 16),
                      onPressed: () => setState(_query.clear),
                    ),
            ),
          ),
        ),
        if (searching && results.isEmpty && sections.isEmpty)
          Padding(
            padding: const EdgeInsets.all(Tk.s5),
            child: Text(
              l.settingsSearchNone,
              textAlign: TextAlign.center,
              style: t.bodyMedium?.copyWith(color: c.textSecondary),
            ),
          )
        else if (searching) ...<Widget>[
          for (final e in results) _Result(entry: e, onTap: () => _open(e)),
          for (final sec in sections)
            _Result(section: sec, onTap: () => widget.onOpen(sec)),
        ] else
          for (final s in _Section.shown) ...<Widget>[
            if (s.startsGroup)
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: Tk.s3,
                  vertical: Tk.s2,
                ),
                child: Divider(height: 1, color: c.border),
              ),
            Padding(
              padding: const EdgeInsets.only(bottom: 2),
              child: Material(
                color: s == selected ? c.accentMuted : Colors.transparent,
                borderRadius: BorderRadius.circular(Tk.radius),
                child: InkWell(
                  borderRadius: BorderRadius.circular(Tk.radius),
                  onTap: () => widget.onOpen(s),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: Tk.s3,
                      vertical: Tk.s3,
                    ),
                    child: Row(
                      children: <Widget>[
                        Icon(
                          s.icon,
                          size: 20,
                          color: s == selected ? c.accent : c.textSecondary,
                        ),
                        const SizedBox(width: Tk.s3),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: <Widget>[
                              Text(s.title(l), style: t.titleSmall),
                              if (!embedded) ...<Widget>[
                                const SizedBox(height: 2),
                                Text(s.summary(l), style: t.bodySmall),
                              ],
                            ],
                          ),
                        ),
                        if (!embedded)
                          Icon(PsIcons.caretRight, color: c.textFaint),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ],
      ],
    );
    return embedded
        ? list
        : Scaffold(body: SafeArea(bottom: false, child: list));
  }

  void _open(_Entry e) => e.section == _Section.account
      ? AccountLink.of(context)?.call()
      : widget.onOpen(e.section, e.show ?? e.title);
}

/// A search result: a setting and the section it's in, or a whole section.
class _Result extends StatelessWidget {
  const _Result({required this.onTap, this.entry, this.section});

  final _Entry? entry;
  final _Section? section;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = PsColors.of(context);
    final t = Theme.of(context).textTheme;
    final l = context.l10n;
    final sec = entry?.section ?? section!;
    return InkWell(
      borderRadius: BorderRadius.circular(Tk.radius),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: Tk.s3, vertical: Tk.s3),
        child: Row(
          children: <Widget>[
            Icon(sec.icon, size: 20, color: c.textSecondary),
            const SizedBox(width: Tk.s3),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(entry?.title ?? sec.title(l), style: t.titleSmall),
                  const SizedBox(height: 2),
                  Text(
                    entry == null ? sec.summary(l) : sec.title(l),
                    style: t.bodySmall?.copyWith(color: c.textFaint),
                  ),
                ],
              ),
            ),
            Icon(PsIcons.caretRight, color: c.textFaint),
          ],
        ),
      ),
    );
  }
}

class _SectionBody extends StatelessWidget {
  const _SectionBody({
    required this.section,
    this.showTitle = false,
    this.highlight,
  });

  final _Section section;
  final bool showTitle;

  /// A setting to scroll to and light up, from search.
  final String? highlight;

  @override
  Widget build(BuildContext context) {
    final scope = AppScope.of(context);
    final settings = scope.settings;
    final t = Theme.of(context).textTheme;
    return ListenableBuilder(
      listenable: Listenable.merge(<Listenable>[settings, scope.keys]),
      // Built all at once, not lazily, so a setting found by search is there
      // to scroll to however far down it sits. On a wide window the groups
      // stand side by side, as many columns as fit, rather than one column
      // lost in the middle of the screen.
      // From the top, wherever the page switcher would put a short page.
      builder: (context, _) => Align(
        alignment: Alignment.topLeft,
        child: SettingsHighlight(
          title: highlight,
          child: SingleChildScrollView(
            padding: EdgeInsets.fromLTRB(
              Tk.s4,
              showTitle ? Tk.s5 : Tk.s3,
              Tk.s5,
              Tk.s7,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                if (showTitle) ...<Widget>[
                  Text(section.title(context.l10n), style: t.headlineSmall),
                  const SizedBox(height: Tk.s1),
                  Text(section.summary(context.l10n), style: t.bodyMedium),
                  const SizedBox(height: Tk.s5),
                ],
                switch (section) {
                  // Their own columns, their own groups.
                  _Section.backup => const BackupSettings(),
                  _ => BalancedColumns(
                    minColumnWidth: pageColumnWidth,
                    runSpacing: 0,
                    children: switch (section) {
                      _Section.appearance => _appearance(context, settings),
                      _Section.connections => _connections(context, settings),
                      _Section.wake => _wake(context, settings),
                      _Section.desktop => _desktop(context, settings),
                      _Section.input => _input(context, settings),
                      _Section.terminal => _terminal(context, settings),
                      _Section.thisComputer => const <Widget>[
                        RemoteAccessSettings(),
                      ],
                      _Section.security => _security(context),
                      _Section.support => SupportSettings.groups(context),
                      _Section.about => _about(context),
                      _Section.backup || _Section.account => const <Widget>[],
                    },
                  ),
                },
              ],
            ),
          ),
        ),
      ),
    );
  }

  List<Widget> _appearance(BuildContext context, SettingsStore s) => <Widget>[
    // Signed in to a server, the look goes with the account: said once, at
    // the top, as the web console's Settings says it.
    if (AppScope.of(context).server?.signedIn ?? false)
      Padding(
        padding: const EdgeInsets.only(bottom: Tk.s3),
        child: Text(
          context.l10n.settingsAppearanceFollows,
          style: Theme.of(context).textTheme.bodyMedium
              ?.copyWith(color: PsColors.of(context).textSecondary),
        ),
      ),
    SettingsGroup(
      title: context.l10n.settingsTheme,
      children: <Widget>[
        Padding(
          padding: const EdgeInsets.all(Tk.s4),
          child: Row(
            children: <Widget>[
              for (final m in <ThemeMode>[
                ThemeMode.system,
                ThemeMode.light,
                ThemeMode.dark,
              ]) ...<Widget>[
                if (m != ThemeMode.system) const SizedBox(width: Tk.s3),
                Expanded(
                  child: _ThemeTile(
                    mode: m,
                    selected: s.themeMode == m,
                    onTap: () => s.setThemeMode(m),
                    accent: s.accent,
                  ),
                ),
              ],
            ],
          ),
        ),
        SettingsSwitch(
          icon: PsIcons.circleHalf,
          title: context.l10n.settingsPureBlack,
          subtitle: context.l10n.settingsPureBlackBody,
          value: s.amoled,
          // Only while it's dark (chosen, or the system's), as the web
          // console's: black is a dark theme's.
          onChanged: Theme.of(context).brightness == Brightness.dark
              ? s.setAmoled
              : null,
        ),
      ],
    ),
    SettingsGroup(
      title: context.l10n.settingsAccent,
      footer: context.l10n.settingsAccentFooter,
      children: <Widget>[
        Padding(
          padding: const EdgeInsets.all(Tk.s4),
          child: AccentPicker(settings: s),
        ),
      ],
    ),
    SettingsGroup(
      title: context.l10n.settingsLayoutText,
      children: <Widget>[
        SettingsSlider(
          icon: PsIcons.textH,
          title: context.l10n.settingsTextSize,
          value: s.textScale,
          min: 0.85,
          max: 1.3,
          divisions: 9,
          label: (v) => '${(v * 100).round()}%',
          onChanged: s.setTextScale,
        ),
        SettingsSwitch(
          icon: PsIcons.arrowsInLineVertical,
          title: context.l10n.settingsCompact,
          subtitle: context.l10n.settingsCompactBody,
          value: s.compact,
          onChanged: s.setCompact,
        ),
        SettingsChoice<HostLayout>(
          icon: PsIcons.layout,
          title: context.l10n.settingsHostLayout,
          value: s.hostLayout,
          options: <HostLayout, String>{
            HostLayout.auto: context.l10n.commonAutomatic,
            HostLayout.grid: context.l10n.settingsGrid,
            HostLayout.list: context.l10n.settingsList,
            HostLayout.dense: context.l10n.settingsListDense,
          },
          onChanged: s.setHostLayout,
        ),
        SettingsSwitch(
          icon: PsIcons.squaresFour,
          title: context.l10n.settingsShowGroups,
          subtitle: context.l10n.settingsShowGroupsBody,
          value: s.showGroups,
          onChanged: s.setShowGroups,
        ),
        SettingsSwitch(
          icon: PsIcons.image,
          title: context.l10n.settingsPreviews,
          subtitle: context.l10n.settingsPreviewsBody,
          value: s.showPreviews,
          onChanged: s.setShowPreviews,
        ),
        SettingsSwitch(
          icon: PsIcons.waveSine,
          title: context.l10n.settingsReduceMotion,
          subtitle: context.l10n.settingsReduceMotionBody,
          value: s.reduceMotion,
          onChanged: s.setReduceMotion,
        ),
      ],
    ),
    // How you get around: the sidebar (computers, tablets, an unfolded
    // foldable) and a phone's bottom bar. The sidebar's own button and
    // Ctrl+B change the same setting.
    SettingsGroup(
      title: context.l10n.settingsNavigation,
      children: <Widget>[
        SettingsChoice<bool>(
          icon: PsIcons.textOutdent,
          title: context.l10n.settingsSidebar,
          subtitle: context.l10n.settingsSidebarBody,
          value: s.sidebarExpanded,
          options: <bool, String>{
            false: context.l10n.settingsSidebarSlim,
            true: context.l10n.settingsSidebarOpen,
          },
          onChanged: s.setSidebarExpanded,
        ),
        SettingsSwitch(
          icon: PsIcons.clock,
          title: context.l10n.settingsSidebarRecent,
          subtitle: context.l10n.settingsSidebarRecentBody,
          value: s.sidebarRecent,
          onChanged: s.setSidebarRecent,
        ),
      ],
    ),
  ];

  List<Widget> _connections(BuildContext context, SettingsStore s) => <Widget>[
    SettingsGroup(
      title: context.l10n.navHosts,
      children: <Widget>[
        SettingsSwitch(
          icon: PsIcons.pulse,
          title: context.l10n.settingsProbe,
          subtitle: context.l10n.settingsProbeBody,
          value: s.probeOnLaunch,
          onChanged: s.setProbeOnLaunch,
        ),
      ],
    ),
    SettingsGroup(
      title: context.l10n.navSessions,
      children: <Widget>[
        SettingsSwitch(
          icon: PsIcons.arrowCounterClockwise,
          title: context.l10n.settingsAutoReconnect,
          subtitle: context.l10n.settingsAutoReconnectBody,
          value: s.autoReconnect,
          onChanged: s.setAutoReconnect,
        ),
        if (Theme.of(context).platform == TargetPlatform.android)
          SettingsSwitch(
            icon: PsIcons.notification,
            title: context.l10n.settingsStayConnected,
            subtitle: context.l10n.settingsStayConnectedBody,
            value: s.stayConnected,
            onChanged: s.setStayConnected,
          ),
        SettingsSwitch(
          icon: PsIcons.hand,
          title: context.l10n.settingsConfirmDisconnect,
          subtitle: context.l10n.settingsConfirmDisconnectBody,
          value: s.confirmDisconnect,
          onChanged: s.setConfirmDisconnect,
        ),
      ],
    ),
  ];

  /// Wake-on-LAN, in one place: the router that wakes the whole network,
  /// how waking behaves, and the ways to wake from outside the app.
  List<Widget> _wake(BuildContext context, SettingsStore s) {
    final l = context.l10n;
    final android = Theme.of(context).platform == TargetPlatform.android;
    return <Widget>[
      // Signed in, they go with the account: one home, Account > Your Data
      // (the web console's too), and a way there from here.
      if (AppScope.of(context).server?.signedIn == true &&
          AccountLink.of(context) != null)
        SettingsGroup(
          title: l.settingsWakeRouters,
          children: <Widget>[
            SettingsLink(
              icon: PsIcons.wifiHigh,
              title: l.settingsWakeRouters,
              subtitle: l.settingsWakeRoutersInAccount,
              onTap: () => AccountLink.of(context)?.call(),
            ),
          ],
        )
      else
        SettingsGroup(
          title: l.settingsWakeRouters,
          footer: l.settingsWakeRouterFooter,
          children: const <Widget>[WakeRouterList()],
        ),
      SettingsGroup(
        title: l.settingsWaking,
        children: <Widget>[
          SettingsSwitch(
            icon: PsIcons.lightning,
            title: l.settingsWakeOnConnect,
            subtitle: l.settingsWakeOnConnectBody,
            value: s.wakeOnConnect,
            onChanged: s.setWakeOnConnect,
          ),
          SettingsSwitch(
            icon: PsIcons.hand,
            title: l.settingsConfirmWake,
            subtitle: l.settingsConfirmWakeBody,
            value: s.confirmBeforeWake,
            onChanged: s.setConfirmBeforeWake,
          ),
        ],
      ),
      if (android)
        SettingsGroup(
          title: l.settingsWakeShortcuts,
          footer: l.settingsWidgetHint,
          children: _tileSettings(context, s),
        ),
    ];
  }

  /// The Wake-on-LAN Quick Settings tile: which host it wakes, and a way to
  /// add it on Android 13 and later.
  List<Widget> _tileSettings(BuildContext context, SettingsStore s) {
    final l = context.l10n;
    final wakeable = AppScope.of(context).hosts.hosts
        .where((h) => h.canWake)
        .toList();
    final current = wakeable.any((h) => h.id == s.tileHostId)
        ? s.tileHostId!
        : '';
    return <Widget>[
      SettingsChoice<String>(
        icon: PsIcons.gridNine,
        title: l.settingsTile,
        subtitle: l.settingsTileBody,
        value: current,
        options: <String, String>{
          '': l.settingsTileNone,
          for (final h in wakeable) h.id: h.label,
        },
        onChanged: (id) => s.setTileHostId(id.isEmpty ? null : id),
      ),
      if (current.isNotEmpty)
        FutureBuilder<bool>(
          future: LauncherShortcuts.canAddTile(),
          builder: (context, snap) => SettingsLink(
            icon: PsIcons.plus,
            title: l.settingsTileAdd,
            subtitle: snap.data == true ? null : l.settingsTileAddBody,
            onTap: () async {
              if (snap.data != true ||
                  !await LauncherShortcuts.addTile(l.tileDefault)) {
                if (!context.mounted) return;
                ScaffoldMessenger.of(context).toast(l.settingsTileAddBody);
              }
            },
          ),
        ),
    ];
  }

  List<Widget> _desktop(BuildContext context, SettingsStore s) => <Widget>[
    SettingsGroup(
      title: context.l10n.settingsDisplay,
      footer: context.l10n.settingsDisplayFooter,
      children: <Widget>[
        SettingsChoice<ScalingMode>(
          icon: PsIcons.resize,
          title: context.l10n.settingsScaling,
          subtitle: switch (s.scaling) {
            ScalingMode.auto => context.l10n.settingsScalingAutoBody,
            ScalingMode.fit => context.l10n.settingsScalingFitBody,
            ScalingMode.fill => context.l10n.settingsScalingFillBody,
            ScalingMode.actual => context.l10n.settingsScalingActualBody,
          },
          value: s.scaling,
          options: <ScalingMode, String>{
            ScalingMode.auto: context.l10n.settingsScalingAuto,
            ScalingMode.fit: context.l10n.settingsScalingFit,
            ScalingMode.fill: context.l10n.settingsScalingFill,
            ScalingMode.actual: context.l10n.settingsScalingActual,
          },
          onChanged: s.setScaling,
        ),
        SettingsChoice<QualityPreset>(
          icon: PsIcons.highDefinition,
          title: context.l10n.settingsQuality,
          subtitle: switch (s.quality) {
            QualityPreset.auto => context.l10n.settingsQualityAutoBody,
            QualityPreset.best => context.l10n.settingsQualityBestBody,
            QualityPreset.balanced => context.l10n.settingsQualityBalancedBody,
            QualityPreset.bandwidth =>
              context.l10n.settingsQualityBandwidthBody,
          },
          value: s.quality,
          options: <QualityPreset, String>{
            QualityPreset.auto: context.l10n.commonAutomatic,
            QualityPreset.best: context.l10n.settingsQualityBest,
            QualityPreset.balanced: context.l10n.settingsQualityBalanced,
            QualityPreset.bandwidth: context.l10n.settingsQualityBandwidth,
          },
          onChanged: s.setQuality,
        ),
        if (_decodesVideo(Theme.of(context).platform))
          SettingsSwitch(
            icon: PsIcons.filmSlate,
            title: context.l10n.settingsHardwareDecode,
            subtitle: context.l10n.settingsHardwareDecodeBody,
            value: s.hardwareDecode,
            onChanged: s.setHardwareDecode,
          ),
        if (_decodesVideo(Theme.of(context).platform))
          SettingsChoice<String>(
            icon: PsIcons.filmStrip,
            title: context.l10n.settingsVideoCodec,
            subtitle: context.l10n.settingsVideoCodecBody,
            value: s.videoCodec,
            // Automatic first, as the session's Video menu and the
            // browser's settings order them.
            options: <String, String>{
              'auto': context.l10n.settingsVideoCodecAuto,
              'h264': context.l10n.settingsVideoCodecH264,
              'h265': context.l10n.settingsVideoCodecH265,
            },
            onChanged: s.setVideoCodec,
          ),
        SettingsSwitch(
          icon: PsIcons.chartLineUp,
          title: context.l10n.statsShow,
          subtitle: context.l10n.settingsStatsBody,
          value: s.showStats,
          onChanged: s.setShowStats,
        ),
        // A computer with several monitors, one shown: the session goes to
        // the one its pointer or its window in use goes to (the session's
        // Monitors menu turns them on and off too).
        SettingsSwitch(
          icon: PsIcons.footprints,
          title: context.l10n.sessionFollowCursor,
          subtitle: context.l10n.settingsFollowCursorBody,
          value: s.followCursor,
          onChanged: s.setFollowCursor,
        ),
        SettingsSwitch(
          icon: PsIcons.browsers,
          title: context.l10n.sessionFollowFocus,
          subtitle: context.l10n.settingsFollowFocusBody,
          value: s.followFocus,
          onChanged: s.setFollowFocus,
        ),
      ],
    ),
    SettingsGroup(
      title: context.l10n.settingsSoundClipboard,
      children: <Widget>[
        SettingsSwitch(
          icon: PsIcons.speakerHigh,
          title: context.l10n.settingsPlayAudio,
          subtitle: context.l10n.settingsPlayAudioBody,
          value: s.playAudio,
          onChanged: s.setPlayAudio,
        ),
        SettingsSwitch(
          icon: PsIcons.clipboard,
          title: context.l10n.settingsShareClipboard,
          subtitle: context.l10n.settingsShareClipboardBody,
          value: s.shareClipboard,
          onChanged: s.setShareClipboard,
        ),
        // Off, and said why, where RDP can't share a folder (Windows).
        SettingsSwitch(
          icon: PsIcons.folderUser,
          title: context.l10n.settingsShareFolder,
          subtitle: rdpSharesFolder
              ? context.l10n.settingsShareFolderBody
              : context.l10n.settingsShareFolderWindows,
          value: rdpSharesFolder && s.shareFolder,
          onChanged: rdpSharesFolder ? s.setShareFolder : null,
        ),
        // Where saved files go: on a computer, the folder RDP shares too;
        // on a phone, one picked once (Periscope's own folder is what a
        // phone shares; see transferFolder).
        if (Theme.of(context).platform == TargetPlatform.android)
          SettingsLink(
            icon: PsIcons.floppyDisk,
            title: context.l10n.settingsFilesFolder,
            subtitle:
                s.phoneFilesFolderName ??
                context.l10n.settingsFilesFolderPhoneDefault,
            onTap: () => pickPhoneFilesFolder(s),
          )
        else
          SettingsLink(
            icon: PsIcons.floppyDisk,
            title: context.l10n.settingsFilesFolder,
            subtitle:
                s.sharedFolderPath ?? context.l10n.settingsSharedFolderDefault,
            onTap: () async {
              final path = await leavingBriefly(getDirectoryPath);
              if (path != null) await s.setSharedFolderPath(path);
            },
          ),
        SettingsSwitch(
          icon: PsIcons.target,
          title: context.l10n.settingsChooseSendFolder,
          subtitle: context.l10n.settingsChooseSendFolderBody,
          value: s.chooseSendFolder,
          onChanged: s.setChooseSendFolder,
        ),
        SettingsSwitch(
          icon: PsIcons.floppyDisk,
          title: context.l10n.settingsChooseSaveFolder,
          subtitle: context.l10n.settingsChooseSaveFolderBody,
          value: s.chooseSaveFolder,
          onChanged: s.setChooseSaveFolder,
        ),
        SettingsSwitch(
          icon: PsIcons.microphone,
          title: context.l10n.settingsMicrophone,
          subtitle: context.l10n.settingsMicrophoneBody,
          value: s.microphone,
          onChanged: s.setMicrophone,
        ),
      ],
    ),
    SettingsGroup(
      title: context.l10n.settingsScreen,
      children: <Widget>[
        SettingsSwitch(
          icon: PsIcons.cornersOut,
          title: context.l10n.settingsImmersive,
          subtitle: context.l10n.settingsImmersiveBody,
          value: s.immersive,
          onChanged: s.setImmersive,
        ),
        SettingsSwitch(
          icon: PsIcons.sun,
          title: context.l10n.settingsKeepScreenOn,
          subtitle: context.l10n.settingsKeepScreenOnBody,
          value: s.keepScreenOn,
          onChanged: s.setKeepScreenOn,
        ),
        if (Theme.of(context).platform == TargetPlatform.android)
          SettingsSwitch(
            icon: PsIcons.pictureInpicture,
            title: context.l10n.settingsPictureInPicture,
            subtitle: context.l10n.settingsPictureInPictureBody,
            value: s.pictureInPicture,
            onChanged: s.setPictureInPicture,
          ),
      ],
    ),
  ];

  List<Widget> _input(BuildContext context, SettingsStore s) => <Widget>[
    SettingsGroup(
      title: context.l10n.settingsTouch,
      children: <Widget>[
        SettingsChoice<TouchMode>(
          icon: PsIcons.handTap,
          title: context.l10n.settingsTouchMode,
          subtitle: s.touchMode == TouchMode.trackpad
              ? context.l10n.settingsTouchTrackpadBody
              : context.l10n.settingsTouchDirectBody,
          value: s.touchMode,
          options: <TouchMode, String>{
            TouchMode.trackpad: context.l10n.settingsTouchTrackpad,
            TouchMode.direct: context.l10n.settingsTouchDirect,
          },
          onChanged: s.setTouchMode,
        ),
        SettingsSlider(
          icon: PsIcons.cursor,
          title: context.l10n.settingsPointerSpeed,
          subtitle: context.l10n.settingsPointerSpeedBody,
          value: s.pointerSpeed,
          min: 0.5,
          max: 2,
          divisions: 15,
          label: (v) => '${v.toStringAsFixed(1)}×',
          onChanged: s.setPointerSpeed,
        ),
        if (s.touchMode == TouchMode.direct)
          SettingsSwitch(
            icon: PsIcons.magnifyingGlassPlus,
            title: context.l10n.settingsMagnifier,
            subtitle: context.l10n.settingsMagnifierBody,
            value: s.magnifier,
            onChanged: s.setMagnifier,
          ),
        SettingsSwitch(
          icon: PsIcons.arrowsVertical,
          title: context.l10n.settingsNaturalScroll,
          subtitle: context.l10n.settingsNaturalScrollBody,
          value: s.naturalScroll,
          onChanged: s.setNaturalScroll,
        ),
        SettingsSwitch(
          icon: PsIcons.option,
          title: context.l10n.settingsShowKeyBar,
          subtitle: context.l10n.settingsShowKeyBarBody,
          value: s.showKeyBar,
          onChanged: s.setShowKeyBar,
        ),
      ],
    ),
    SettingsGroup(
      title: context.l10n.settingsKeyboard,
      children: <Widget>[
        SettingsSwitch(
          icon: PsIcons.cursorText,
          title: context.l10n.settingsTypeAsKeys,
          subtitle: context.l10n.settingsTypeAsKeysBody,
          value: s.typeTextAsKeys,
          onChanged: s.setTypeTextAsKeys,
        ),
        SettingsChoice<RemoteLayout>(
          icon: PsIcons.flag,
          title: context.l10n.settingsRemoteLayout,
          subtitle: context.l10n.settingsRemoteLayoutBody,
          value: s.remoteLayout,
          options: layoutOptions(context.l10n),
          onChanged: s.setRemoteLayout,
        ),
        if (SystemKeyCapture.supported)
          SettingsChoice<SystemKeys>(
            icon: PsIcons.magnet,
            title: context.l10n.settingsSystemKeys,
            subtitle: context.l10n.settingsSystemKeysBody,
            value: s.systemKeys,
            options: <SystemKeys, String>{
              SystemKeys.fullScreen: context.l10n.settingsSystemKeysFullScreen,
              SystemKeys.always: context.l10n.settingsSystemKeysAlways,
              SystemKeys.never: context.l10n.settingsSystemKeysNever,
            },
            onChanged: s.setSystemKeys,
          ),
        // Computers only, as the system keys: shortcuts need a keyboard.
        if (SystemKeyCapture.supported)
          SettingsLink(
            icon: PsIcons.command,
            title: context.l10n.shortcutsTitle,
            subtitle: context.l10n.settingsShortcutsBody,
            onTap: () => showKeyboardShortcuts(context),
          ),
      ],
    ),
  ];

  List<Widget> _terminal(BuildContext context, SettingsStore s) {
    final c = PsColors.of(context);
    return <Widget>[
      SettingsGroup(
        children: <Widget>[
          SettingsLink(
            icon: PsIcons.notepad,
            title: context.l10n.settingsSnippets,
            subtitle: context.l10n.settingsSnippetsBody,
            value: '${AppScope.of(context).snippets?.snippets.length ?? 0}',
            onTap: () => showSnippets(context),
          ),
        ],
      ),
      SettingsGroup(
        title: context.l10n.settingsColors,
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.all(Tk.s4),
            child: LayoutBuilder(
              builder: (context, box) {
                final columns = box.maxWidth >= 520 ? 3 : 2;
                final w = (box.maxWidth - (columns - 1) * Tk.s3) / columns;
                return Wrap(
                  spacing: Tk.s3,
                  runSpacing: Tk.s3,
                  children: <Widget>[
                    for (final theme in TerminalTheme.values)
                      SizedBox(
                        width: w,
                        child: InkWell(
                          borderRadius: BorderRadius.circular(Tk.radius),
                          onTap: () => s.setTerminalTheme(theme),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: <Widget>[
                              TerminalSample(
                                theme: terminalColors(theme, accent: c.accent),
                                fontSize: 12,
                                selected: s.terminalTheme == theme,
                              ),
                              const SizedBox(height: 6),
                              Text(
                                terminalThemeName(theme),
                                style: Theme.of(context).textTheme.labelMedium
                                    ?.copyWith(
                                      color: s.terminalTheme == theme
                                          ? c.accent
                                          : null,
                                    ),
                              ),
                            ],
                          ),
                        ),
                      ),
                  ],
                );
              },
            ),
          ),
        ],
      ),
      SettingsGroup(
        title: context.l10n.settingsText,
        footer: context.l10n.settingsTerminalFooter,
        children: <Widget>[
          SettingsSlider(
            icon: PsIcons.textH,
            title: context.l10n.settingsFontSize,
            value: s.terminalFontSize,
            min: 8,
            max: 24,
            divisions: 16,
            label: (v) => '${v.round()} pt',
            onChanged: s.setTerminalFontSize,
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(Tk.s4, 0, Tk.s4, Tk.s4),
            child: TerminalSample(
              theme: terminalColors(s.terminalTheme, accent: c.accent),
              fontSize: s.terminalFontSize,
            ),
          ),
        ],
      ),
    ];
  }

  List<Widget> _security(BuildContext context) {
    final keys = AppScope.of(context).keys.keys.length;
    return <Widget>[
      const AppLockSettings(),
      SettingsGroup(
        children: <Widget>[
          SettingsLink(
            icon: PsIcons.key,
            title: context.l10n.settingsSshKeys,
            subtitle: context.l10n.settingsSshKeysBody,
            value: keys == 0 ? null : '$keys',
            onTap: () => Navigator.of(
              context,
            ).push(MaterialPageRoute<void>(builder: (_) => const KeysScreen())),
          ),
          SettingsLink(
            icon: PsIcons.handshake,
            title: context.l10n.settingsTrustedServers,
            subtitle: context.l10n.settingsTrustedServersBody,
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => const TrustedIdentitiesScreen(),
              ),
            ),
          ),
        ],
      ),
      SettingsGroup(
        title: context.l10n.settingsSecretsTitle,
        children: <Widget>[
          // Said when there's no keychain to keep them in (Linux with no
          // Secret Service, or a locked one), rather than promised.
          FutureBuilder<bool>(
            future: AppScope.of(context).vault.available(),
            builder: (context, available) => SettingsRow(
              icon: PsIcons.vault,
              title: context.l10n.settingsKeychain,
              subtitle: available.data == false
                  ? context.l10n.keychainUnavailableSettings
                  : context.l10n.settingsKeychainBody,
            ),
          ),
        ],
      ),
    ];
  }

  List<Widget> _about(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final appVersion =
        AppScope.of(context).updates?.displayVersion ?? _fallbackVersion;
    return <Widget>[
      SettingsGroup(
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.all(Tk.s5),
            child: Row(
              children: <Widget>[
                const PeriscopeMark(size: 64),
                const SizedBox(width: Tk.s4),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text('Periscope', style: t.headlineSmall),
                      // Who makes it, as a byline, as the web console's
                      // About has it.
                      Semantics(
                        link: true,
                        child: InkWell(
                          onTap: SupportSettings.openTraceApps,
                          borderRadius: BorderRadius.circular(Tk.radiusSm),
                          child: Text(
                            context.l10n.settingsFromTraceApps,
                            style: t.bodySmall?.copyWith(
                              color: PsColors.of(context).textSecondary,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        context.l10n.settingsVersion(appVersion),
                        style: t.bodySmall,
                      ),
                      const SizedBox(height: Tk.s1),
                      Text(
                        context.l10n.settingsAboutTagline,
                        style: t.bodySmall,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          // Whether this is the latest, and Check Now.
          const UpdateCheck(),
        ],
      ),
      const UpdateOptions(),
      // Only while the repository was private (see repoPublic).
      if (!repoPublic) const UpdateTokenGroup(),
      SettingsGroup(
        title: context.l10n.settingsHelp,
        children: <Widget>[
          SettingsLink(
            icon: PsIcons.stethoscope,
            title: context.l10n.diagnosticsTitle,
            subtitle: context.l10n.diagnosticsSubtitle,
            value: AppScope.of(context).settings.diagnosticLogging
                ? context.l10n.diagnosticsOn
                : null,
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => const DiagnosticsScreen(),
              ),
            ),
          ),
          // This phone shared with someone helping (Android only).
          if (HelpDevice.supported)
            SettingsLink(
              icon: PsIcons.headset,
              title: context.l10n.helpGetHelpTitle,
              subtitle: context.l10n.getHelpEntryBody,
              onTap: () => unawaited(showGetHelp(context)),
            ),
          SettingsLink(
            icon: PsIcons.fileText,
            title: context.l10n.settingsLicenses,
            onTap: () => showLicensePage(
              context: context,
              applicationName: 'Periscope',
              applicationVersion: appVersion,
              applicationIcon: const Padding(
                padding: EdgeInsets.all(Tk.s3),
                child: PeriscopeMark(size: 56),
              ),
            ),
          ),
        ],
      ),
    ];
  }
}

/// The routers machines wake through, each for the networks it serves,
/// with no per-host setup; the first also for machines on none of them.
/// Kept with your account when signed in to a server (Account > Your Data,
/// as the web console's Account), in Settings > Wake when not.
class WakeRouterList extends StatelessWidget {
  const WakeRouterList({super.key});

  @override
  Widget build(BuildContext context) {
    final scope = AppScope.of(context);
    final l = context.l10n;
    return ListenableBuilder(
      listenable: Listenable.merge(<Listenable>[scope.hosts, scope.settings]),
      builder: (context, _) {
        final routers = currentWakeRouters(scope);
        return Column(
          children: <Widget>[
            for (final (i, (entry, router)) in routers.indexed)
              SettingsRow(
                icon: PsIcons.wifiHigh,
                title: routers.length > 1 && i == 0
                    ? l.wakeRouterDefault(router.label)
                    : router.label,
                subtitle: entry.networks.isEmpty
                    ? l.wakeRouterGuessed(
                        entry.servedNetworks(router.address).join(', '),
                      )
                    : entry.networks.join(', '),
                trailing: PopupMenuButton<int>(
                  popUpAnimationStyle: AnimationStyle.noAnimation,
                  icon: const Icon(PsIcons.dotsThreeVertical, size: 20),
                  tooltip: l.commonMore,
                  onSelected: (v) => switch (v) {
                    0 => showHostEditor(context, existing: router),
                    1 => detectRouterNetworks(context, router),
                    2 => editRouterNetworks(context, entry, router),
                    3 => makeDefaultRouter(scope.settings, entry.id),
                    _ => removeRouter(scope.settings, entry.id),
                  },
                  itemBuilder: (_) => <PopupMenuEntry<int>>[
                    PopupMenuItem<int>(value: 0, child: Text(l.commonEdit)),
                    PopupMenuItem<int>(
                      value: 1,
                      child: Text(l.wakeRouterDetect),
                    ),
                    PopupMenuItem<int>(
                      value: 2,
                      child: Text(l.wakeRouterEditNetworks),
                    ),
                    if (i > 0)
                      PopupMenuItem<int>(
                        value: 3,
                        child: Text(l.wakeRouterMakeDefault),
                      ),
                    PopupMenuItem<int>(
                      value: 4,
                      child: Text(l.settingsWakeRouterClear),
                    ),
                  ],
                ),
              ),
            SettingsRow(
              icon: routers.isEmpty ? PsIcons.wifiHigh : PsIcons.plus,
              title: routers.isEmpty ? l.settingsWakeRouter : l.wakeRouterAdd,
              subtitle: routers.isEmpty ? l.settingsWakeRouterBody : null,
              onTap: () => addWakeRouter(context),
            ),
          ],
        );
      },
    );
  }
}

/// A miniature of the app in a theme, to choose between them by sight.
class _ThemeTile extends StatelessWidget {
  const _ThemeTile({
    required this.mode,
    required this.selected,
    required this.onTap,
    this.accent,
  });

  final ThemeMode mode;
  final bool selected;
  final VoidCallback onTap;
  final Color? accent;

  @override
  Widget build(BuildContext context) {
    final c = PsColors.of(context);
    final label = switch (mode) {
      ThemeMode.system => context.l10n.settingsThemeSystem,
      ThemeMode.light => context.l10n.settingsThemeLight,
      ThemeMode.dark => context.l10n.settingsThemeDark,
    };
    Widget mini(Brightness b) {
      final p = PsColors.resolve(brightness: b, accent: accent);
      Widget bar(double w, Color color) => Container(
        width: w,
        height: 5,
        decoration: BoxDecoration(
          color: color,
          borderRadius: BorderRadius.circular(3),
        ),
      );
      return ColoredBox(
        color: p.canvas,
        child: Padding(
          padding: const EdgeInsets.all(8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Row(
                children: <Widget>[
                  Container(
                    width: 12,
                    height: 12,
                    decoration: BoxDecoration(
                      gradient: p.brand,
                      borderRadius: BorderRadius.circular(3),
                    ),
                  ),
                  const SizedBox(width: 5),
                  bar(30, p.textPrimary.withValues(alpha: 0.7)),
                ],
              ),
              const SizedBox(height: 8),
              for (var i = 0; i < 2; i++) ...<Widget>[
                Container(
                  height: 16,
                  decoration: BoxDecoration(
                    color: p.surface,
                    borderRadius: BorderRadius.circular(4),
                    border: Border.all(color: p.border),
                  ),
                  child: Row(
                    children: <Widget>[
                      const SizedBox(width: 5),
                      Container(
                        width: 5,
                        height: 5,
                        decoration: BoxDecoration(
                          color: i == 0 ? p.reachable : p.sleeping,
                          shape: BoxShape.circle,
                        ),
                      ),
                      const SizedBox(width: 4),
                      bar(26, p.textSecondary.withValues(alpha: 0.5)),
                    ],
                  ),
                ),
                const SizedBox(height: 4),
              ],
              Align(
                alignment: Alignment.centerRight,
                child: Container(
                  width: 22,
                  height: 8,
                  decoration: BoxDecoration(
                    color: p.accentFill,
                    borderRadius: BorderRadius.circular(3),
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    }

    final preview = switch (mode) {
      ThemeMode.light => mini(Brightness.light),
      ThemeMode.dark => mini(Brightness.dark),
      ThemeMode.system => Stack(
        fit: StackFit.expand,
        children: <Widget>[
          mini(Brightness.light),
          ClipPath(clipper: _Diagonal(), child: mini(Brightness.dark)),
        ],
      ),
    };

    return Semantics(
      button: true,
      selected: selected,
      label: context.l10n.settingsThemeChoice(label),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(Tk.radius),
        child: Column(
          children: <Widget>[
            AnimatedContainer(
              duration: MediaQuery.disableAnimationsOf(context)
                  ? Duration.zero
                  : Tk.quick,
              curve: Tk.ease,
              height: 96,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(Tk.radius),
                border: Border.all(
                  color: selected ? c.accent : c.border,
                  width: selected ? 2 : 1,
                ),
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(Tk.radius - 2),
                child: preview,
              ),
            ),
            const SizedBox(height: Tk.s2),
            Text(
              label,
              style: Theme.of(context).textTheme.labelLarge
                  ?.copyWith(color: selected ? c.accent : c.textSecondary),
            ),
          ],
        ),
      ),
    );
  }
}

class _Diagonal extends CustomClipper<Path> {
  @override
  Path getClip(Size size) => Path()
    ..moveTo(size.width, 0)
    ..lineTo(size.width, size.height)
    ..lineTo(0, size.height)
    ..close();

  @override
  bool shouldReclip(_Diagonal oldClipper) => false;
}

/// A preset accent's name in [l]'s language, from its name in
/// design/tokens.json (the web console shows that one).
String accentName(AppLocalizations l, String name) => switch (name) {
  'Brass' => l.settingsAccentDefault,
  'Mint' => l.settingsAccentMint,
  'Blue' => l.settingsAccentBlue,
  'Red' => l.settingsAccentRed,
  'Purple' => l.settingsAccentPurple,
  'Orange' => l.settingsAccentOrange,
  'Teal' => l.settingsAccentTeal,
  'Pink' => l.settingsAccentPink,
  'Yellow' => l.settingsAccentYellow,
  'Indigo' => l.settingsAccentIndigo,
  'Lime' => l.settingsAccentLime,
  'Rose' => l.settingsAccentRose,
  'Cyan' => l.settingsAccentCyan,
  'Graphite' => l.settingsAccentGraphite,
  _ => name,
};

/// The accent colors, one swatch each, then Custom Accent.
class AccentPicker extends StatelessWidget {
  const AccentPicker({required this.settings, super.key});

  final SettingsStore settings;

  @override
  Widget build(BuildContext context) {
    final current = settings.accent ?? PsColors.accentPresets.first;
    final custom = !PsColors.accentPresets.any(
      (p) => p.toARGB32() == current.toARGB32(),
    );
    final l = context.l10n;
    final names = <String>[
      for (final (name, _) in PsColors.accentPresetNames) accentName(l, name),
    ];
    return Wrap(
      spacing: Tk.s3,
      runSpacing: Tk.s3,
      children: <Widget>[
        for (final (i, color) in PsColors.accentPresets.indexed)
          _Swatch(
            color: color,
            selected: color.toARGB32() == current.toARGB32(),
            tooltip: i < names.length ? names[i] : null,
            onTap: () => settings.setAccent(i == 0 ? null : color),
          ),
        if (custom)
          _Swatch(
            color: current,
            selected: true,
            tooltip: l.settingsAccentCustom,
            onTap: () {},
          ),
        _Swatch(
          color: null,
          selected: false,
          tooltip: context.l10n.settingsAccentCustom,
          onTap: () async {
            final picked = await showPsDialog<Color>(
              context: context,
              builder: (_) => CustomColorDialog(initial: current),
            );
            if (picked != null) await settings.setAccent(picked);
          },
        ),
      ],
    );
  }
}

class _Swatch extends StatefulWidget {
  const _Swatch({
    required this.color,
    required this.selected,
    required this.onTap,
    this.tooltip,
  });

  /// Null draws the rainbow "custom" swatch.
  final Color? color;
  final bool selected;
  final VoidCallback onTap;
  final String? tooltip;

  @override
  State<_Swatch> createState() => _SwatchState();
}

class _SwatchState extends State<_Swatch> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final c = PsColors.of(context);
    final fill = widget.color;
    final selected = widget.selected;
    // Reached with Tab and chosen with Enter or Space, an accent ring round
    // it while it has the keyboard, as the web console's swatches.
    final swatch = InkWell(
      onTap: widget.onTap,
      onFocusChange: (f) => setState(() => _focused = f),
      customBorder: const CircleBorder(),
      focusColor: Colors.transparent,
      child: DecoratedBox(
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          border: Border.all(
            color: _focused ? c.accent : Colors.transparent,
            width: 2,
          ),
        ),
        // A 44px hit target around the 38px swatch (the design system's minTap).
        child: SizedBox(
          width: Tk.minTap,
          height: Tk.minTap,
          child: Center(
            child: AnimatedContainer(
              duration: MediaQuery.disableAnimationsOf(context)
                  ? Duration.zero
                  : Tk.quick,
              curve: Tk.ease,
              width: 38,
              height: 38,
              padding: const EdgeInsets.all(3),
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(
                  color: selected ? c.textPrimary : Colors.transparent,
                  width: 2,
                ),
              ),
              child: DecoratedBox(
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: fill,
                  gradient: fill == null
                      ? const SweepGradient(
                          colors: <Color>[
                            Color(0xFFFF5E5E),
                            Color(0xFFFFD447),
                            Color(0xFF5EE07A),
                            Color(0xFF45D6C6),
                            Color(0xFF5A8CFF),
                            Color(0xFFD55EFF),
                            Color(0xFFFF5E5E),
                          ],
                        )
                      : null,
                ),
                child: fill == null
                    ? const Icon(
                        PsIcons.eyedropper,
                        size: 18,
                        color: Colors.white,
                      )
                    : selected
                    ? Icon(
                        PsIcons.check,
                        size: 18,
                        color: fill.computeLuminance() > 0.4
                            ? Colors.black87
                            : Colors.white,
                      )
                    : null,
              ),
            ),
          ),
        ),
      ),
    );
    // A screen reader hears the color's name (the tooltip), that it is a
    // button, and which one is chosen.
    final tooltip = widget.tooltip;
    return Semantics(
      button: true,
      selected: selected,
      child: tooltip == null
          ? swatch
          : Tooltip(message: tooltip, child: swatch),
    );
  }
}

/// Picks any color by hue, saturation and brightness, or typed as a hex
/// code or red, green and blue, each kept in step with the others (the web
/// console's Custom Accent, and the Trace apps', are the same).
class CustomColorDialog extends StatefulWidget {
  const CustomColorDialog({required this.initial, super.key});

  final Color initial;

  @override
  State<CustomColorDialog> createState() => _CustomColorDialogState();
}

class _CustomColorDialogState extends State<CustomColorDialog> {
  late HSVColor _hsv = HSVColor.fromColor(widget.initial);
  final TextEditingController _hex = TextEditingController();
  final List<TextEditingController> _rgb = <TextEditingController>[
    TextEditingController(),
    TextEditingController(),
    TextEditingController(),
  ];

  @override
  void initState() {
    super.initState();
    _show(_hsv.toColor());
  }

  @override
  void dispose() {
    _hex.dispose();
    for (final c in _rgb) {
      c.dispose();
    }
    super.dispose();
  }

  static String _hexOf(Color c) =>
      '#${(c.toARGB32() & 0xFFFFFF).toRadixString(16).padLeft(6, '0').toUpperCase()}';

  static List<int> _channels(Color c) {
    final v = c.toARGB32();
    return <int>[(v >> 16) & 255, (v >> 8) & 255, v & 255];
  }

  /// The typed fields show [c], leaving [except] (being typed in) alone.
  void _show(Color c, {TextEditingController? except}) {
    if (!identical(except, _hex)) _hex.text = _hexOf(c);
    for (final (i, v) in _channels(c).indexed) {
      if (!identical(except, _rgb[i])) _rgb[i].text = '$v';
    }
  }

  void _slid(HSVColor hsv) {
    setState(() => _hsv = hsv);
    _show(hsv.toColor());
  }

  void _typedHex(String text) {
    final m = RegExp(r'^#?([0-9a-fA-F]{6})$').firstMatch(text.trim());
    if (m == null) return;
    final c = Color(0xFF000000 | int.parse(m[1]!, radix: 16));
    setState(() => _hsv = HSVColor.fromColor(c));
    _show(c, except: _hex);
  }

  void _typedChannel(int i, String text) {
    final n = int.tryParse(text.trim());
    if (n == null) return;
    final rgb = _channels(_hsv.toColor())..[i] = n.clamp(0, 255);
    final c = Color.fromARGB(255, rgb[0], rgb[1], rgb[2]);
    setState(() => _hsv = HSVColor.fromColor(c));
    _show(c, except: _rgb[i]);
  }

  Widget _track(
    String label,
    double value,
    double max,
    List<Color> colors,
    ValueChanged<double> onChanged,
  ) {
    final t = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(label, style: t.labelMedium),
        const SizedBox(height: 6),
        SizedBox(
          height: 28,
          child: Stack(
            alignment: Alignment.center,
            children: <Widget>[
              Container(
                height: 12,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(Tk.radiusSm),
                  gradient: LinearGradient(colors: colors),
                ),
              ),
              SliderTheme(
                data: SliderTheme.of(context).copyWith(
                  activeTrackColor: Colors.transparent,
                  inactiveTrackColor: Colors.transparent,
                  thumbColor: Colors.white,
                  overlayShape: SliderComponentShape.noOverlay,
                ),
                child: Slider(value: value, max: max, onChanged: onChanged),
              ),
            ],
          ),
        ),
        const SizedBox(height: Tk.s3),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final color = _hsv.toColor();
    final hex = _hexOf(color);
    final l = context.l10n;
    return AlertDialog(
      title: DialogTitle(context.l10n.settingsAccentCustomTitle),
      content: DialogWidth(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              children: <Widget>[
                Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(
                    color: color,
                    borderRadius: BorderRadius.circular(Tk.radius),
                  ),
                ),
                const SizedBox(width: Tk.s3),
                Text(
                  hex,
                  style: monoStyle(context, size: 15, weight: FontWeight.w600),
                ),
              ],
            ),
            const SizedBox(height: Tk.s4),
            _track(context.l10n.settingsHue, _hsv.hue, 360, <Color>[
              for (var h = 0; h <= 360; h += 60)
                HSVColor.fromAHSV(1, h.toDouble(), 1, 1).toColor(),
            ], (v) => _slid(_hsv.withHue(v))),
            _track(context.l10n.settingsSaturation, _hsv.saturation, 1, <Color>[
              _hsv.withSaturation(0).toColor(),
              _hsv.withSaturation(1).toColor(),
            ], (v) => _slid(_hsv.withSaturation(v))),
            _track(context.l10n.settingsBrightness, _hsv.value, 1, <Color>[
              Colors.black,
              _hsv.withValue(1).toColor(),
            ], (v) => _slid(_hsv.withValue(v.clamp(0.25, 1)))),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Expanded(
                  flex: 5,
                  child: LabeledField(
                    label: l.settingsHex,
                    child: TextField(
                      controller: _hex,
                      maxLength: 7,
                      autocorrect: false,
                      style: monoStyle(context, size: 14),
                      decoration: InputDecoration(
                        counterText: '',
                        hintText: '#RRGGBB',
                      ),
                      onChanged: _typedHex,
                    ),
                  ),
                ),
                const SizedBox(width: Tk.s3),
                for (final (i, name) in const <String>[
                  'R',
                  'G',
                  'B',
                ].indexed) ...<Widget>[
                  if (i > 0) const SizedBox(width: Tk.s2),
                  Expanded(
                    flex: 3,
                    child: LabeledField(
                      label: i == 0 ? '${l.settingsRgb} $name' : name,
                      child: TextField(
                        controller: _rgb[i],
                        keyboardType: TextInputType.number,
                        textAlign: TextAlign.center,
                        maxLength: 3,
                        decoration: InputDecoration(counterText: ''),
                        onChanged: (v) => _typedChannel(i, v),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ],
        ),
      ),
      actions: <Widget>[
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(context.l10n.commonCancel),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(color),
          child: Text(context.l10n.settingsUseColor),
        ),
      ],
    );
  }
}

/// The Rust core's health and what it supports, for Diagnostics.
class EngineStatus extends StatefulWidget {
  const EngineStatus({super.key});

  @override
  State<EngineStatus> createState() => _EngineStatusState();
}

class _EngineStatusState extends State<EngineStatus> {
  late final Future<rust.BackendSupport> _future = _load();

  Future<rust.BackendSupport> _load() async {
    await rust.bridgePing(message: 'ready');
    return rust.backendSupport();
  }

  @override
  Widget build(BuildContext context) {
    final c = PsColors.of(context);
    return FutureBuilder<rust.BackendSupport>(
      future: _future,
      builder: (context, snap) {
        final support = snap.data;
        return Column(
          children: <Widget>[
            SettingsRow(
              icon: PsIcons.cpu,
              title: context.l10n.settingsRustCore,
              // In words, with the engine's own message a copy away.
              subtitle: snap.hasError
                  ? context.l10n.settingsEngineFailed
                  : support != null
                  ? context.l10n.settingsEngineOk
                  : context.l10n.statusChecking,
              trailing: support != null
                  ? Icon(PsIcons.checkCircleFill, size: 20, color: c.reachable)
                  : snap.hasError
                  ? TextButton.icon(
                      onPressed: () =>
                          unawaited(copyText(context, '${snap.error}')),
                      icon: Icon(PsIcons.copy, size: 18, color: c.danger),
                      label: Text(context.l10n.settingsEngineCopy),
                    )
                  : const SizedBox(
                      width: 18,
                      height: 18,
                      child: PsSpinner(strokeWidth: 2),
                    ),
            ),
            if (support != null)
              SettingsRow(
                icon: PsIcons.treeStructure,
                title: context.l10n.settingsProtocols,
                subtitle: <String>[
                  if (support.vnc) 'VNC',
                  if (support.rdp) 'RDP',
                  'SSH',
                ].join(', '),
              ),
            SettingsLink(
              icon: PsIcons.flask,
              title: context.l10n.settingsPipelineTest,
              subtitle: context.l10n.settingsPipelineTestBody,
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => const PipelineTestScreen(),
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

/// Where the app decodes a Periscope computer's picture on the device's own
/// hardware (and so where H.265 can be chosen): Android, and the graphics
/// card on Linux and Windows.
bool _decodesVideo(TargetPlatform p) =>
    p == TargetPlatform.android ||
    p == TargetPlatform.linux ||
    p == TargetPlatform.windows;
