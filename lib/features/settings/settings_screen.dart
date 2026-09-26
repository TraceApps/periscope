import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';

import '../../app/app_scope.dart';
import '../../core/settings/settings_store.dart';
import '../../core/theme/theme.dart';
import '../../core/theme/tokens.dart';
import '../../core/widgets/periscope_mark.dart';
import '../../core/widgets/settings_widgets.dart';
import '../../src/rust/api/session.dart' as rust;
import '../diagnostics/diagnostics_screen.dart';
import '../hosts/ui/host_editor.dart';
import '../wake/wake_router.dart';
import '../diagnostics/pipeline_test_screen.dart';
import '../backup/backup_settings.dart';
import '../keys/keys_screen.dart';
import '../shortcuts/launcher_shortcuts.dart';
import '../lock/app_lock.dart';
import '../lock/app_lock_settings.dart';
import '../session/input/touch_interpreter.dart';
import '../session/keyboard_layouts.dart';
import '../session/layout_names.dart';
import '../terminal/snippets_sheet.dart';
import '../terminal/terminal_themes.dart';
import '../../l10n/l10n.dart';
import '../updates/updates_screen.dart';
import 'trusted_identities_screen.dart';

/// The version shown before the running one has been read.
const String _fallbackVersion = '1.0.0';

enum _Section {
  appearance,
  connections,
  wake,
  desktop,
  input,
  terminal,
  security,
  backup,
  updates,
  about;

  IconData get icon => switch (this) {
    appearance => Icons.palette_outlined,
    connections => Icons.cable_outlined,
    wake => Icons.bolt_outlined,
    desktop => Icons.desktop_windows_outlined,
    input => Icons.touch_app_outlined,
    terminal => Icons.terminal_rounded,
    security => Icons.shield_outlined,
    backup => Icons.settings_backup_restore_rounded,
    updates => Icons.system_update_alt_rounded,
    about => Icons.info_outline,
  };

  String title(AppLocalizations l) => switch (this) {
    appearance => l.settingsAppearance,
    connections => l.settingsConnections,
    wake => l.hostsPointWakeTitle,
    desktop => l.settingsRemoteDesktop,
    input => l.settingsTouchInput,
    terminal => l.settingsTerminal,
    security => l.settingsSecurity,
    backup => l.settingsBackup,
    updates => l.updatesTitle,
    about => l.settingsAbout,
  };

  String summary(AppLocalizations l) => switch (this) {
    appearance => l.settingsAppearanceSummary,
    connections => l.settingsConnectionsSummary,
    wake => l.settingsWakeSummary,
    desktop => l.settingsRemoteDesktopSummary,
    input => l.settingsTouchInputSummary,
    terminal => l.settingsTerminalSummary,
    security => l.settingsSecuritySummary,
    backup => l.settingsBackupSummary,
    updates => l.updatesSummary,
    about => l.settingsAboutSummary,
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

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        // Two panes from 720: an unfolded foldable on its side has room.
        final wide = constraints.maxWidth >= 720;
        if (!wide) return _SectionList(onOpen: (s) => _push(context, s));
        final c = PsColors.of(context);
        return Scaffold(
          body: SafeArea(
            child: Row(
              children: <Widget>[
                SizedBox(
                  width: 280,
                  child: _SectionList(
                    selected: _selected,
                    onOpen: (s) => setState(() => _selected = s),
                    embedded: true,
                  ),
                ),
                VerticalDivider(width: 1, color: c.border),
                Expanded(
                  child: AnimatedSwitcher(
                    duration: Tk.medium,
                    child: KeyedSubtree(
                      key: ValueKey<_Section>(_selected),
                      child: _SectionBody(section: _selected, showTitle: true),
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  void _push(BuildContext context, _Section s) => Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => Scaffold(
        appBar: AppBar(title: Text(s.title(context.l10n))),
        body: _SectionBody(section: s),
      ),
    ),
  );
}

class _SectionList extends StatelessWidget {
  const _SectionList({
    required this.onOpen,
    this.selected,
    this.embedded = false,
  });

  final ValueChanged<_Section> onOpen;
  final _Section? selected;
  final bool embedded;

  @override
  Widget build(BuildContext context) {
    final c = PsColors.of(context);
    final t = Theme.of(context).textTheme;
    final list = ListView(
      padding: const EdgeInsets.fromLTRB(Tk.s3, Tk.s4, Tk.s3, Tk.s6),
      children: <Widget>[
        Padding(
          padding: const EdgeInsets.fromLTRB(Tk.s2, 0, Tk.s2, Tk.s4),
          child: Text(
            context.l10n.navSettings,
            style: embedded ? t.headlineSmall : t.headlineMedium,
          ),
        ),
        for (final s in _Section.values)
          Padding(
            padding: const EdgeInsets.only(bottom: 2),
            child: Material(
              color: s == selected ? c.accentMuted : Colors.transparent,
              borderRadius: BorderRadius.circular(Tk.radius),
              child: InkWell(
                borderRadius: BorderRadius.circular(Tk.radius),
                onTap: () => onOpen(s),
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
                            Text(s.title(context.l10n), style: t.titleSmall),
                            if (!embedded) ...<Widget>[
                              const SizedBox(height: 2),
                              Text(s.summary(context.l10n), style: t.bodySmall),
                            ],
                          ],
                        ),
                      ),
                      if (!embedded)
                        Icon(Icons.chevron_right, color: c.textFaint),
                    ],
                  ),
                ),
              ),
            ),
          ),
      ],
    );
    return embedded
        ? list
        : Scaffold(body: SafeArea(bottom: false, child: list));
  }
}

class _SectionBody extends StatelessWidget {
  const _SectionBody({required this.section, this.showTitle = false});

  final _Section section;
  final bool showTitle;

  @override
  Widget build(BuildContext context) {
    final scope = AppScope.of(context);
    final settings = scope.settings;
    final t = Theme.of(context).textTheme;
    return ListenableBuilder(
      listenable: Listenable.merge(<Listenable>[settings, scope.keys]),
      builder: (context, _) => Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 720),
          child: ListView(
            padding: EdgeInsets.fromLTRB(
              Tk.s4,
              showTitle ? Tk.s5 : Tk.s3,
              Tk.s4,
              Tk.s7,
            ),
            children: <Widget>[
              if (showTitle) ...<Widget>[
                Text(section.title(context.l10n), style: t.headlineSmall),
                const SizedBox(height: Tk.s1),
                Text(section.summary(context.l10n), style: t.bodyMedium),
                const SizedBox(height: Tk.s5),
              ],
              ...switch (section) {
                _Section.appearance => _appearance(context, settings),
                _Section.connections => _connections(context, settings),
                _Section.wake => _wake(context, settings),
                _Section.desktop => _desktop(context, settings),
                _Section.input => _input(context, settings),
                _Section.terminal => _terminal(context, settings),
                _Section.security => _security(context),
                _Section.backup => const <Widget>[BackupSettings()],
                _Section.updates => const <Widget>[UpdatesPanel()],
                _Section.about => _about(context),
              },
            ],
          ),
        ),
      ),
    );
  }

  List<Widget> _appearance(BuildContext context, SettingsStore s) => <Widget>[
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
          icon: Icons.contrast,
          title: context.l10n.settingsPureBlack,
          subtitle: context.l10n.settingsPureBlackBody,
          value: s.amoled,
          onChanged: s.setAmoled,
        ),
      ],
    ),
    SettingsGroup(
      title: context.l10n.settingsAccent,
      footer: context.l10n.settingsAccentFooter,
      children: <Widget>[
        Padding(
          padding: const EdgeInsets.all(Tk.s4),
          child: _AccentPicker(settings: s),
        ),
      ],
    ),
    SettingsGroup(
      title: context.l10n.settingsLayoutText,
      children: <Widget>[
        SettingsSlider(
          icon: Icons.format_size,
          title: context.l10n.settingsTextSize,
          value: s.textScale,
          min: 0.85,
          max: 1.3,
          divisions: 9,
          label: (v) => '${(v * 100).round()}%',
          onChanged: s.setTextScale,
        ),
        SettingsSwitch(
          icon: Icons.density_medium,
          title: context.l10n.settingsCompact,
          subtitle: context.l10n.settingsCompactBody,
          value: s.compact,
          onChanged: s.setCompact,
        ),
        SettingsChoice<HostLayout>(
          icon: Icons.grid_view_outlined,
          title: context.l10n.settingsHostLayout,
          value: s.hostLayout,
          options: <HostLayout, String>{
            HostLayout.auto: context.l10n.commonAutomatic,
            HostLayout.grid: context.l10n.settingsGrid,
            HostLayout.list: context.l10n.settingsList,
          },
          onChanged: s.setHostLayout,
        ),
        SettingsSwitch(
          icon: Icons.preview_outlined,
          title: context.l10n.settingsPreviews,
          subtitle: context.l10n.settingsPreviewsBody,
          value: s.showPreviews,
          onChanged: s.setShowPreviews,
        ),
        SettingsSwitch(
          icon: Icons.animation,
          title: context.l10n.settingsReduceMotion,
          subtitle: context.l10n.settingsReduceMotionBody,
          value: s.reduceMotion,
          onChanged: s.setReduceMotion,
        ),
      ],
    ),
  ];

  List<Widget> _connections(BuildContext context, SettingsStore s) => <Widget>[
    SettingsGroup(
      title: context.l10n.navHosts,
      children: <Widget>[
        SettingsSwitch(
          icon: Icons.network_ping,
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
          icon: Icons.autorenew,
          title: context.l10n.settingsAutoReconnect,
          subtitle: context.l10n.settingsAutoReconnectBody,
          value: s.autoReconnect,
          onChanged: s.setAutoReconnect,
        ),
        if (Theme.of(context).platform == TargetPlatform.android)
          SettingsSwitch(
            icon: Icons.notifications_active_outlined,
            title: context.l10n.settingsStayConnected,
            subtitle: context.l10n.settingsStayConnectedBody,
            value: s.stayConnected,
            onChanged: s.setStayConnected,
          ),
        SettingsSwitch(
          icon: Icons.logout,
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
      SettingsGroup(
        title: l.settingsWakeRouter,
        footer: l.settingsWakeRouterFooter,
        children: const <Widget>[_WakeRouter()],
      ),
      SettingsGroup(
        title: l.settingsWaking,
        children: <Widget>[
          SettingsSwitch(
            icon: Icons.bolt_outlined,
            title: l.settingsWakeOnConnect,
            subtitle: l.settingsWakeOnConnectBody,
            value: s.wakeOnConnect,
            onChanged: s.setWakeOnConnect,
          ),
          SettingsSwitch(
            icon: Icons.front_hand_outlined,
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
        icon: Icons.widgets_outlined,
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
            icon: Icons.add_box_outlined,
            title: l.settingsTileAdd,
            subtitle: snap.data == true ? null : l.settingsTileAddBody,
            onTap: () async {
              if (snap.data != true ||
                  !await LauncherShortcuts.addTile(l.tileDefault)) {
                if (!context.mounted) return;
                ScaffoldMessenger.of(
                  context,
                ).showSnackBar(SnackBar(content: Text(l.settingsTileAddBody)));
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
          icon: Icons.aspect_ratio,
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
          icon: Icons.high_quality_outlined,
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
        SettingsSwitch(
          icon: Icons.insights_outlined,
          title: context.l10n.statsShow,
          subtitle: context.l10n.settingsStatsBody,
          value: s.showStats,
          onChanged: s.setShowStats,
        ),
      ],
    ),
    SettingsGroup(
      title: context.l10n.settingsSoundClipboard,
      children: <Widget>[
        SettingsSwitch(
          icon: Icons.volume_up_outlined,
          title: context.l10n.settingsPlayAudio,
          subtitle: context.l10n.settingsPlayAudioBody,
          value: s.playAudio,
          onChanged: s.setPlayAudio,
        ),
        SettingsSwitch(
          icon: Icons.content_paste,
          title: context.l10n.settingsShareClipboard,
          subtitle: context.l10n.settingsShareClipboardBody,
          value: s.shareClipboard,
          onChanged: s.setShareClipboard,
        ),
        SettingsSwitch(
          icon: Icons.folder_shared_outlined,
          title: context.l10n.settingsShareFolder,
          subtitle: context.l10n.settingsShareFolderBody,
          value: s.shareFolder,
          onChanged: s.setShareFolder,
        ),
        // A phone shares Periscope's own folder only; see transferFolder.
        if (s.shareFolder &&
            Theme.of(context).platform != TargetPlatform.android)
          SettingsLink(
            icon: Icons.folder_outlined,
            title: context.l10n.settingsSharedFolderPath,
            subtitle:
                s.sharedFolderPath ?? context.l10n.settingsSharedFolderDefault,
            onTap: () async {
              final path = await leavingBriefly(getDirectoryPath);
              if (path != null) await s.setSharedFolderPath(path);
            },
          ),
        SettingsSwitch(
          icon: Icons.mic_none_rounded,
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
          icon: Icons.crop_free_rounded,
          title: context.l10n.settingsImmersive,
          subtitle: context.l10n.settingsImmersiveBody,
          value: s.immersive,
          onChanged: s.setImmersive,
        ),
        SettingsSwitch(
          icon: Icons.light_mode_outlined,
          title: context.l10n.settingsKeepScreenOn,
          subtitle: context.l10n.settingsKeepScreenOnBody,
          value: s.keepScreenOn,
          onChanged: s.setKeepScreenOn,
        ),
      ],
    ),
  ];

  List<Widget> _input(BuildContext context, SettingsStore s) => <Widget>[
    SettingsGroup(
      title: context.l10n.settingsTouch,
      children: <Widget>[
        SettingsChoice<TouchMode>(
          icon: Icons.touch_app_outlined,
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
          icon: Icons.speed,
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
            icon: Icons.zoom_in_rounded,
            title: context.l10n.settingsMagnifier,
            subtitle: context.l10n.settingsMagnifierBody,
            value: s.magnifier,
            onChanged: s.setMagnifier,
          ),
        SettingsSwitch(
          icon: Icons.swipe_vertical_outlined,
          title: context.l10n.settingsNaturalScroll,
          subtitle: context.l10n.settingsNaturalScrollBody,
          value: s.naturalScroll,
          onChanged: s.setNaturalScroll,
        ),
        SettingsSwitch(
          icon: Icons.keyboard_command_key,
          title: context.l10n.settingsShowKeyBar,
          subtitle: context.l10n.settingsShowKeyBarBody,
          value: s.showKeyBar,
          onChanged: s.setShowKeyBar,
        ),
        SettingsSwitch(
          icon: Icons.text_fields_rounded,
          title: context.l10n.settingsTypeAsKeys,
          subtitle: context.l10n.settingsTypeAsKeysBody,
          value: s.typeTextAsKeys,
          onChanged: s.setTypeTextAsKeys,
        ),
        SettingsChoice<RemoteLayout>(
          icon: Icons.language_rounded,
          title: context.l10n.settingsRemoteLayout,
          subtitle: context.l10n.settingsRemoteLayoutBody,
          value: s.remoteLayout,
          options: layoutOptions(context.l10n),
          onChanged: s.setRemoteLayout,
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
            icon: Icons.text_snippet_outlined,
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
                          borderRadius: BorderRadius.circular(10),
                          onTap: () => s.setTerminalTheme(theme),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: <Widget>[
                              TerminalSample(
                                theme: terminalColors(theme, accent: c.accent),
                                fontSize: 10.5,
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
            icon: Icons.text_fields,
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
            icon: Icons.vpn_key_outlined,
            title: context.l10n.settingsSshKeys,
            subtitle: context.l10n.settingsSshKeysBody,
            value: keys == 0 ? null : '$keys',
            onTap: () => Navigator.of(
              context,
            ).push(MaterialPageRoute<void>(builder: (_) => const KeysScreen())),
          ),
          SettingsLink(
            icon: Icons.verified_user_outlined,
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
          SettingsRow(
            icon: Icons.lock_outline,
            title: context.l10n.settingsKeychain,
            subtitle: context.l10n.settingsKeychainBody,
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
                      const SizedBox(height: 2),
                      Text(
                        context.l10n.settingsVersion(appVersion),
                        style: monoStyle(context, size: 12),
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
          SettingsLink(
            icon: Icons.bug_report_outlined,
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
          SettingsLink(
            icon: Icons.description_outlined,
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

/// The network's designated router (Settings > Connections): waking any
/// machine on the network goes through it, with no per-host setup.
class _WakeRouter extends StatelessWidget {
  const _WakeRouter();

  @override
  Widget build(BuildContext context) {
    final scope = AppScope.of(context);
    final l = context.l10n;
    return ListenableBuilder(
      listenable: Listenable.merge(<Listenable>[scope.hosts, scope.settings]),
      builder: (context, _) {
        final router = currentWakeRouter(scope);
        if (router == null) {
          return SettingsRow(
            icon: Icons.router_outlined,
            title: l.settingsWakeRouter,
            subtitle: l.settingsWakeRouterBody,
            onTap: () => addWakeRouter(context),
          );
        }
        return SettingsRow(
          icon: Icons.router,
          title: l.settingsWakeRouter,
          subtitle: l.settingsWakeRouterSet(router.label),
          trailing: PopupMenuButton<int>(
            icon: const Icon(Icons.more_vert, size: 20),
            onSelected: (v) {
              if (v == 0) {
                showHostEditor(context, existing: router);
              } else {
                scope.settings.setWakeRouterId(null);
              }
            },
            itemBuilder: (_) => <PopupMenuEntry<int>>[
              PopupMenuItem<int>(value: 0, child: Text(l.commonEdit)),
              PopupMenuItem<int>(
                value: 1,
                child: Text(l.settingsWakeRouterClear),
              ),
            ],
          ),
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
                    color: p.accent,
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
      label: '$label theme',
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(Tk.radius),
        child: Column(
          children: <Widget>[
            AnimatedContainer(
              duration: Tk.fast,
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

class _AccentPicker extends StatelessWidget {
  const _AccentPicker({required this.settings});

  final SettingsStore settings;

  @override
  Widget build(BuildContext context) {
    final current = settings.accent ?? PsColors.accentPresets.first;
    final custom = !PsColors.accentPresets.any(
      (p) => p.toARGB32() == current.toARGB32(),
    );
    return Wrap(
      spacing: Tk.s3,
      runSpacing: Tk.s3,
      children: <Widget>[
        for (final (i, color) in PsColors.accentPresets.indexed)
          _Swatch(
            color: color,
            selected: color.toARGB32() == current.toARGB32(),
            tooltip: i == 0 ? context.l10n.settingsAccentDefault : null,
            onTap: () => settings.setAccent(i == 0 ? null : color),
          ),
        if (custom) _Swatch(color: current, selected: true, onTap: () {}),
        _Swatch(
          color: null,
          selected: false,
          tooltip: context.l10n.settingsAccentCustom,
          onTap: () async {
            final picked = await showDialog<Color>(
              context: context,
              builder: (_) => _CustomColorDialog(initial: current),
            );
            if (picked != null) await settings.setAccent(picked);
          },
        ),
      ],
    );
  }
}

class _Swatch extends StatelessWidget {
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
  Widget build(BuildContext context) {
    final c = PsColors.of(context);
    final fill = color;
    final swatch = GestureDetector(
      onTap: onTap,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        child: AnimatedContainer(
          duration: Tk.fast,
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
                ? const Icon(Icons.add, size: 18, color: Colors.white)
                : selected
                ? Icon(
                    Icons.check,
                    size: 18,
                    color: fill.computeLuminance() > 0.4
                        ? Colors.black87
                        : Colors.white,
                  )
                : null,
          ),
        ),
      ),
    );
    return tooltip == null ? swatch : Tooltip(message: tooltip, child: swatch);
  }
}

/// Picks any color by hue, saturation and brightness.
class _CustomColorDialog extends StatefulWidget {
  const _CustomColorDialog({required this.initial});

  final Color initial;

  @override
  State<_CustomColorDialog> createState() => _CustomColorDialogState();
}

class _CustomColorDialogState extends State<_CustomColorDialog> {
  late HSVColor _hsv = HSVColor.fromColor(widget.initial);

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
                  borderRadius: BorderRadius.circular(6),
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
    final hex =
        '#${(color.toARGB32() & 0xFFFFFF).toRadixString(16).padLeft(6, '0').toUpperCase()}';
    return AlertDialog(
      title: Text(context.l10n.settingsAccentCustomTitle),
      content: SizedBox(
        width: 360,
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
            ], (v) => setState(() => _hsv = _hsv.withHue(v))),
            _track(context.l10n.settingsSaturation, _hsv.saturation, 1, <Color>[
              _hsv.withSaturation(0).toColor(),
              _hsv.withSaturation(1).toColor(),
            ], (v) => setState(() => _hsv = _hsv.withSaturation(v))),
            _track(context.l10n.settingsBrightness, _hsv.value, 1, <Color>[
              Colors.black,
              _hsv.withValue(1).toColor(),
            ], (v) => setState(() => _hsv = _hsv.withValue(v.clamp(0.25, 1)))),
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
              icon: Icons.memory,
              title: context.l10n.settingsRustCore,
              subtitle: snap.hasError
                  ? context.l10n.settingsEngineUnavailable('${snap.error}')
                  : support != null
                  ? context.l10n.settingsEngineOk
                  : context.l10n.statusChecking,
              trailing: support != null
                  ? Icon(Icons.check_circle, size: 20, color: c.reachable)
                  : snap.hasError
                  ? Icon(Icons.error_outline, size: 20, color: c.danger)
                  : const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
            ),
            if (support != null)
              SettingsRow(
                icon: Icons.hub_outlined,
                title: context.l10n.settingsProtocols,
                subtitle: <String>[
                  if (support.vnc) 'VNC',
                  if (support.rdp) 'RDP',
                  'SSH',
                ].join(', '),
              ),
            SettingsLink(
              icon: Icons.speed_outlined,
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
