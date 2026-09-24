import 'package:flutter/material.dart';

import '../../app/app_scope.dart';
import '../../core/settings/settings_store.dart';
import '../../core/theme/theme.dart';
import '../../core/theme/tokens.dart';
import '../../core/widgets/periscope_mark.dart';
import '../../core/widgets/settings_widgets.dart';
import '../../src/rust/api/session.dart' as rust;
import '../diagnostics/pipeline_test_screen.dart';
import '../discovery/discovery_screen.dart';
import '../keys/keys_screen.dart';
import '../session/input/touch_interpreter.dart';
import '../terminal/terminal_themes.dart';
import 'trusted_identities_screen.dart';

/// The app's version, shown in About. Kept in step with pubspec.yaml.
const String appVersion = '1.0.0';

enum _Section {
  appearance(
    'Appearance',
    Icons.palette_outlined,
    'Theme, accent, text size and layout',
  ),
  connections(
    'Connections',
    Icons.cable_outlined,
    'Checking, waking and reconnecting',
  ),
  desktop(
    'Remote Desktop',
    Icons.desktop_windows_outlined,
    'Scaling, quality, sound and clipboard',
  ),
  input(
    'Touch and Input',
    Icons.touch_app_outlined,
    'Trackpad, pointer speed and keys',
  ),
  terminal('Terminal', Icons.terminal_rounded, 'Colours and font size'),
  security('Security', Icons.shield_outlined, 'SSH keys and trusted servers'),
  about('About', Icons.info_outline, 'Version, engine and licences');

  const _Section(this.title, this.icon, this.summary);

  final String title;
  final IconData icon;
  final String summary;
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
        final wide = constraints.maxWidth >= 840;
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
        appBar: AppBar(title: Text(s.title)),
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
            'Settings',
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
                            Text(s.title, style: t.titleSmall),
                            if (!embedded) ...<Widget>[
                              const SizedBox(height: 2),
                              Text(s.summary, style: t.bodySmall),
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
                Text(section.title, style: t.headlineSmall),
                const SizedBox(height: Tk.s1),
                Text(section.summary, style: t.bodyMedium),
                const SizedBox(height: Tk.s5),
              ],
              ...switch (section) {
                _Section.appearance => _appearance(context, settings),
                _Section.connections => _connections(settings),
                _Section.desktop => _desktop(settings),
                _Section.input => _input(settings),
                _Section.terminal => _terminal(context, settings),
                _Section.security => _security(context),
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
      title: 'Theme',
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
          title: 'Pure Black',
          subtitle: 'True black backgrounds in the dark theme. Easier on OLED screens and in the dark.',
          value: s.amoled,
          onChanged: s.setAmoled,
        ),
      ],
    ),
    SettingsGroup(
      title: 'Accent',
      footer:
          'Used for anything live or selected. The brand gradient follows it.',
      children: <Widget>[
        Padding(
          padding: const EdgeInsets.all(Tk.s4),
          child: _AccentPicker(settings: s),
        ),
      ],
    ),
    SettingsGroup(
      title: 'Layout and Text',
      children: <Widget>[
        SettingsSlider(
          icon: Icons.format_size,
          title: 'Text Size',
          value: s.textScale,
          min: 0.85,
          max: 1.3,
          divisions: 9,
          label: (v) => '${(v * 100).round()}%',
          onChanged: s.setTextScale,
        ),
        SettingsSwitch(
          icon: Icons.density_medium,
          title: 'Compact Layout',
          subtitle: 'Tighter spacing, more on screen at once.',
          value: s.compact,
          onChanged: s.setCompact,
        ),
        SettingsChoice<HostLayout>(
          icon: Icons.grid_view_outlined,
          title: 'Host Layout',
          value: s.hostLayout,
          options: const <HostLayout, String>{
            HostLayout.auto: 'Automatic',
            HostLayout.grid: 'Grid',
            HostLayout.list: 'List',
          },
          onChanged: s.setHostLayout,
        ),
        SettingsSwitch(
          icon: Icons.image_outlined,
          title: 'Desktop Previews',
          subtitle:
              'Host cards show each desktop as it was when you last left it.',
          value: s.showPreviews,
          onChanged: s.setShowPreviews,
        ),
        SettingsSwitch(
          icon: Icons.animation,
          title: 'Reduce Motion',
          subtitle: 'Fewer animations, whatever the system setting.',
          value: s.reduceMotion,
          onChanged: s.setReduceMotion,
        ),
      ],
    ),
  ];

  List<Widget> _connections(SettingsStore s) => <Widget>[
    SettingsGroup(
      title: 'Hosts',
      children: <Widget>[
        SettingsSwitch(
          icon: Icons.network_ping,
          title: 'Check Hosts on Launch',
          subtitle: 'A brief connection to each host to see if it is up. Turn off on metered connections.',
          value: s.probeOnLaunch,
          onChanged: s.setProbeOnLaunch,
        ),
      ],
    ),
    SettingsGroup(
      title: 'Wake on LAN',
      children: <Widget>[
        SettingsSwitch(
          icon: Icons.bolt_outlined,
          title: 'Wake Before Connecting',
          subtitle: 'Connecting to a sleeping host with a MAC address wakes it and waits until it answers.',
          value: s.wakeOnConnect,
          onChanged: s.setWakeOnConnect,
        ),
        SettingsSwitch(
          icon: Icons.help_outline,
          title: 'Confirm Before Waking',
          subtitle: 'Asks before sending a magic packet, so a machine never wakes by accident.',
          value: s.confirmBeforeWake,
          onChanged: s.setConfirmBeforeWake,
        ),
      ],
    ),
    SettingsGroup(
      title: 'Sessions',
      children: <Widget>[
        SettingsSwitch(
          icon: Icons.autorenew,
          title: 'Reconnect Automatically',
          subtitle:
              'A dropped session tries again a few times before giving up.',
          value: s.autoReconnect,
          onChanged: s.setAutoReconnect,
        ),
        SettingsSwitch(
          icon: Icons.logout,
          title: 'Confirm Before Disconnecting',
          subtitle: 'Asks before closing a live session.',
          value: s.confirmDisconnect,
          onChanged: s.setConfirmDisconnect,
        ),
      ],
    ),
  ];

  List<Widget> _desktop(SettingsStore s) => <Widget>[
    SettingsGroup(
      title: 'Display',
      footer: 'Defaults for every host. A host can set its own resolution in its settings.',
      children: <Widget>[
        SettingsChoice<ScalingMode>(
          icon: Icons.aspect_ratio,
          title: 'Scaling',
          subtitle: switch (s.scaling) {
            ScalingMode.fit =>
              'The whole desktop, with bars where the shapes differ.',
            ScalingMode.fill => 'The window filled edge to edge; move to the edges to see the rest.',
            ScalingMode.actual =>
              'One remote pixel per screen pixel, sharpest for text.',
          },
          value: s.scaling,
          options: const <ScalingMode, String>{
            ScalingMode.fit: 'Fit',
            ScalingMode.fill: 'Fill',
            ScalingMode.actual: 'Actual Size',
          },
          onChanged: s.setScaling,
        ),
        SettingsChoice<QualityPreset>(
          icon: Icons.high_quality_outlined,
          title: 'Quality',
          subtitle: switch (s.quality) {
            QualityPreset.auto => 'Chosen from the connection.',
            QualityPreset.best =>
              'Full colour and effects, for a fast network.',
            QualityPreset.balanced =>
              'Wallpaper and animations off, for everyday use.',
            QualityPreset.bandwidth =>
              'Everything cosmetic off, for mobile data and slow links.',
          },
          value: s.quality,
          options: const <QualityPreset, String>{
            QualityPreset.auto: 'Automatic',
            QualityPreset.best: 'Best',
            QualityPreset.balanced: 'Balanced',
            QualityPreset.bandwidth: 'Low Bandwidth',
          },
          onChanged: s.setQuality,
        ),
      ],
    ),
    SettingsGroup(
      title: 'Sound and Clipboard',
      children: <Widget>[
        SettingsSwitch(
          icon: Icons.volume_up_outlined,
          title: 'Play Remote Audio',
          subtitle: 'Sound from RDP hosts plays on this device. Takes effect on the next connection.',
          value: s.playAudio,
          onChanged: s.setPlayAudio,
        ),
        SettingsSwitch(
          icon: Icons.content_paste,
          title: 'Share Clipboard',
          subtitle: 'Text copied on either side can be pasted on the other.',
          value: s.shareClipboard,
          onChanged: s.setShareClipboard,
        ),
      ],
    ),
    SettingsGroup(
      title: 'Screen',
      children: <Widget>[
        SettingsSwitch(
          icon: Icons.fullscreen,
          title: 'Full Screen on Phones',
          subtitle: 'Hides the status and navigation bars during a session.',
          value: s.immersive,
          onChanged: s.setImmersive,
        ),
        SettingsSwitch(
          icon: Icons.light_mode_outlined,
          title: 'Keep Screen On',
          subtitle: 'The screen does not sleep while a session is open.',
          value: s.keepScreenOn,
          onChanged: s.setKeepScreenOn,
        ),
      ],
    ),
  ];

  List<Widget> _input(SettingsStore s) => <Widget>[
    SettingsGroup(
      title: 'Touch',
      children: <Widget>[
        SettingsChoice<TouchMode>(
          icon: Icons.touch_app_outlined,
          title: 'Touch Mode',
          subtitle: s.touchMode == TouchMode.trackpad
              ? 'Drag to move a cursor, tap to click where it is. Precise on a small screen.'
              : 'Tap exactly where you want to click.',
          value: s.touchMode,
          options: const <TouchMode, String>{
            TouchMode.trackpad: 'Trackpad',
            TouchMode.direct: 'Direct',
          },
          onChanged: s.setTouchMode,
        ),
        SettingsSlider(
          icon: Icons.speed,
          title: 'Pointer Speed',
          subtitle: 'How far the trackpad cursor moves for a swipe.',
          value: s.pointerSpeed,
          min: 0.5,
          max: 2,
          divisions: 15,
          label: (v) => '${v.toStringAsFixed(1)}×',
          onChanged: s.setPointerSpeed,
        ),
        SettingsSwitch(
          icon: Icons.swipe_vertical_outlined,
          title: 'Natural Scrolling',
          subtitle: 'Content follows your fingers, as on a phone. Off: it moves the other way, as with a wheel.',
          value: s.naturalScroll,
          onChanged: s.setNaturalScroll,
        ),
        SettingsSwitch(
          icon: Icons.keyboard_command_key,
          title: 'Show Special Keys',
          subtitle: 'The bar with Esc, Tab, Ctrl, arrows and function keys opens with each session.',
          value: s.showKeyBar,
          onChanged: s.setShowKeyBar,
        ),
      ],
    ),
  ];

  List<Widget> _terminal(BuildContext context, SettingsStore s) {
    final c = PsColors.of(context);
    return <Widget>[
      SettingsGroup(
        title: 'Colours',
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
        title: 'Text',
        footer: 'Pinch in a terminal to change it there too.',
        children: <Widget>[
          SettingsSlider(
            icon: Icons.text_fields,
            title: 'Font Size',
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
      SettingsGroup(
        children: <Widget>[
          SettingsLink(
            icon: Icons.vpn_key_outlined,
            title: 'SSH Keys',
            subtitle: 'Sign in without passwords.',
            value: keys == 0 ? null : '$keys',
            onTap: () => Navigator.of(
              context,
            ).push(MaterialPageRoute<void>(builder: (_) => const KeysScreen())),
          ),
          SettingsLink(
            icon: Icons.verified_user_outlined,
            title: 'Trusted Servers',
            subtitle: 'SSH host keys and RDP certificates you have accepted.',
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => const TrustedIdentitiesScreen(),
              ),
            ),
          ),
        ],
      ),
      const SettingsGroup(
        title: 'Where Secrets Live',
        children: <Widget>[
          SettingsRow(
            icon: Icons.lock_outline,
            title: 'System Keychain',
            subtitle:
                'Passwords, private keys and API tokens are kept by the operating system, '
                'never in Periscope\'s own files.',
          ),
        ],
      ),
    ];
  }

  List<Widget> _about(BuildContext context) {
    final t = Theme.of(context).textTheme;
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
                        'Version $appVersion',
                        style: monoStyle(context, size: 12),
                      ),
                      const SizedBox(height: Tk.s1),
                      Text(
                        'Remote desktops, terminals and files, in one place.',
                        style: t.bodySmall,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          SettingsLink(
            icon: Icons.radar,
            title: 'Find Hosts',
            subtitle: 'Look for machines on this network and your tailnet.',
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute<void>(builder: (_) => const DiscoveryScreen()),
            ),
          ),
          SettingsLink(
            icon: Icons.description_outlined,
            title: 'Open Source Licences',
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
      const SettingsGroup(
        title: 'Protocol Engine',
        children: <Widget>[_EngineStatus()],
      ),
    ];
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
      ThemeMode.system => 'System',
      ThemeMode.light => 'Light',
      ThemeMode.dark => 'Dark',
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
            tooltip: i == 0 ? 'Periscope Teal' : null,
            onTap: () => settings.setAccent(i == 0 ? null : color),
          ),
        if (custom) _Swatch(color: current, selected: true, onTap: () {}),
        _Swatch(
          color: null,
          selected: false,
          tooltip: 'Custom Colour',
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

/// Picks any colour by hue, saturation and brightness.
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
      title: const Text('Custom Accent'),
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
            _track('Hue', _hsv.hue, 360, <Color>[
              for (var h = 0; h <= 360; h += 60)
                HSVColor.fromAHSV(1, h.toDouble(), 1, 1).toColor(),
            ], (v) => setState(() => _hsv = _hsv.withHue(v))),
            _track('Saturation', _hsv.saturation, 1, <Color>[
              _hsv.withSaturation(0).toColor(),
              _hsv.withSaturation(1).toColor(),
            ], (v) => setState(() => _hsv = _hsv.withSaturation(v))),
            _track('Brightness', _hsv.value, 1, <Color>[
              Colors.black,
              _hsv.withValue(1).toColor(),
            ], (v) => setState(() => _hsv = _hsv.withValue(v.clamp(0.25, 1)))),
          ],
        ),
      ),
      actions: <Widget>[
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(color),
          child: const Text('Use Colour'),
        ),
      ],
    );
  }
}

class _EngineStatus extends StatefulWidget {
  const _EngineStatus();

  @override
  State<_EngineStatus> createState() => _EngineStatusState();
}

class _EngineStatusState extends State<_EngineStatus> {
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
              title: 'Rust Core',
              subtitle: snap.hasError
                  ? 'Unavailable: ${snap.error}'
                  : support != null
                  ? 'Loaded and responding'
                  : 'Checking',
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
                title: 'Protocols',
                subtitle: <String>[
                  if (support.vnc) 'VNC',
                  if (support.rdp) 'RDP',
                  'SSH',
                ].join(', '),
              ),
            SettingsLink(
              icon: Icons.speed_outlined,
              title: 'Frame Pipeline Test',
              subtitle:
                  'Measures how fast frames reach the screen on this device.',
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
