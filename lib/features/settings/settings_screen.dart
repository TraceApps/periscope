import 'package:flutter/material.dart';

import '../../app/app_scope.dart';
import '../../core/theme/theme.dart';
import '../../core/theme/tokens.dart';
import '../keys/keys_screen.dart';
import '../session/input/touch_interpreter.dart';
import '../../src/rust/api/session.dart' as rust;
import '../diagnostics/pipeline_test_screen.dart';

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final scope = AppScope.of(context);
    final settings = scope.settings;

    return Scaffold(
      appBar: AppBar(title: const Text('Settings')),
      body: ListenableBuilder(
        listenable: Listenable.merge(<Listenable>[settings, scope.keys]),
        builder: (context, _) {
          return ListView(
            padding: const EdgeInsets.fromLTRB(Tk.s4, 0, Tk.s4, Tk.s6),
            children: <Widget>[
              const _Section(title: 'Appearance'),
              _Card(
                child: Column(
                  children: <Widget>[
                    _RowLabel(
                      title: 'Theme',
                      subtitle: 'Follows the system by default',
                      trailing: SegmentedButton<ThemeMode>(
                        segments: const <ButtonSegment<ThemeMode>>[
                          ButtonSegment<ThemeMode>(
                            value: ThemeMode.system,
                            label: Text('Auto'),
                          ),
                          ButtonSegment<ThemeMode>(
                            value: ThemeMode.light,
                            label: Text('Light'),
                          ),
                          ButtonSegment<ThemeMode>(
                            value: ThemeMode.dark,
                            label: Text('Dark'),
                          ),
                        ],
                        selected: <ThemeMode>{settings.themeMode},
                        showSelectedIcon: false,
                        onSelectionChanged: (s) =>
                            settings.setThemeMode(s.first),
                      ),
                    ),
                  ],
                ),
              ),
              const _Section(title: 'Behaviour'),
              _Card(
                child: Column(
                  children: <Widget>[
                    SwitchListTile(
                      value: settings.probeOnLaunch,
                      onChanged: settings.setProbeOnLaunch,
                      title: const Text('Check Hosts on Launch'),
                      subtitle: const Text(
                        'Opens a brief connection to each host to see if it '
                        'is up. Turn off on metered connections.',
                      ),
                      contentPadding: EdgeInsets.zero,
                    ),
                    const Divider(),
                    SwitchListTile(
                      value: settings.playAudio,
                      onChanged: settings.setPlayAudio,
                      title: const Text('Play Remote Audio'),
                      subtitle: const Text(
                        'Sound from RDP hosts plays on this device. Takes '
                        'effect on the next connection.',
                      ),
                      contentPadding: EdgeInsets.zero,
                    ),
                    const Divider(),
                    SwitchListTile(
                      value: settings.shareClipboard,
                      onChanged: settings.setShareClipboard,
                      title: const Text('Share Clipboard'),
                      subtitle: const Text(
                        'Text copied on either side can be pasted on the '
                        'other. Turn off to keep this device\'s clipboard '
                        'private from remote hosts.',
                      ),
                      contentPadding: EdgeInsets.zero,
                    ),
                    const Divider(),
                    SwitchListTile(
                      value: settings.wakeOnConnect,
                      onChanged: settings.setWakeOnConnect,
                      title: const Text('Wake Before Connecting'),
                      subtitle: const Text(
                        'Connecting to a sleeping host with a MAC address '
                        'wakes it and waits until it answers.',
                      ),
                      contentPadding: EdgeInsets.zero,
                    ),
                    const Divider(),
                    SwitchListTile(
                      value: settings.confirmBeforeWake,
                      onChanged: settings.setConfirmBeforeWake,
                      title: const Text('Confirm Before Waking'),
                      subtitle: const Text(
                        'Asks before sending a magic packet.',
                      ),
                      contentPadding: EdgeInsets.zero,
                    ),
                  ],
                ),
              ),
              const _Section(title: 'Security'),
              _Card(
                child: ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.vpn_key_outlined),
                  title: const Text('SSH Keys'),
                  subtitle: Text(switch (scope.keys.keys.length) {
                    0 => 'Sign in without passwords',
                    1 => '1 key',
                    final n => '$n keys',
                  }),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(builder: (_) => const KeysScreen()),
                  ),
                ),
              ),
              const _Section(title: 'Touch'),
              _Card(
                child: Column(
                  children: <Widget>[
                    _RowLabel(
                      title: 'Touch Mode',
                      subtitle: settings.touchMode == TouchMode.trackpad
                          ? 'Drag to move a cursor, tap to click where it is.'
                          : 'Tap exactly where you want to click.',
                      trailing: SegmentedButton<TouchMode>(
                        segments: const <ButtonSegment<TouchMode>>[
                          ButtonSegment<TouchMode>(
                            value: TouchMode.trackpad,
                            label: Text('Trackpad'),
                          ),
                          ButtonSegment<TouchMode>(
                            value: TouchMode.direct,
                            label: Text('Direct'),
                          ),
                        ],
                        selected: <TouchMode>{settings.touchMode},
                        showSelectedIcon: false,
                        onSelectionChanged: (s) =>
                            settings.setTouchMode(s.first),
                      ),
                    ),
                  ],
                ),
              ),
              const _Section(title: 'Protocol Engine'),
              const _Card(child: _EngineStatus()),
              const _Section(title: 'About'),
              _Card(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    const _RowLabel(
                      title: 'Periscope',
                      subtitle:
                          'Remote access for Android, Linux and Windows. '
                          'SSH and Wake-on-LAN work today; VNC and RDP are '
                          'still being built.',
                    ),
                    const SizedBox(height: Tk.s3),
                    Text(
                      'Passwords are stored in the system keychain, never in '
                      'the host list file.',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _Section extends StatelessWidget {
  const _Section({required this.title});

  final String title;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(Tk.s1, Tk.s5, 0, Tk.s2),
    child: Text(
      title.toUpperCase(),
      style: Theme.of(context).textTheme.labelSmall,
    ),
  );
}

class _Card extends StatelessWidget {
  const _Card({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final c = PsColors.of(context);
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(Tk.s4),
      decoration: BoxDecoration(
        color: c.surface,
        borderRadius: BorderRadius.circular(Tk.radius),
        border: Border.all(color: c.border),
      ),
      child: child,
    );
  }
}

class _RowLabel extends StatelessWidget {
  const _RowLabel({required this.title, this.subtitle, this.trailing});

  final String title;
  final String? subtitle;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final label = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(title, style: text.titleMedium),
        if (subtitle != null) ...<Widget>[
          const SizedBox(height: Tk.s1),
          Text(subtitle!, style: text.bodySmall),
        ],
      ],
    );

    if (trailing == null) return label;

    // Wrap so the control drops below the label on a phone rather than
    // squeezing both into one cramped row.
    return Wrap(
      alignment: WrapAlignment.spaceBetween,
      crossAxisAlignment: WrapCrossAlignment.center,
      runSpacing: Tk.s3,
      spacing: Tk.s4,
      children: <Widget>[
        ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 320),
          child: label,
        ),
        trailing!,
      ],
    );
  }
}

/// Live status of the Rust protocol core.
///
/// Reports what the engine itself says it can do rather than what the UI
/// assumes, so a backend that failed to compile in shows as unavailable
/// instead of failing later at connect time.
class _EngineStatus extends StatefulWidget {
  const _EngineStatus();

  @override
  State<_EngineStatus> createState() => _EngineStatusState();
}

class _EngineStatusState extends State<_EngineStatus> {
  late final Future<(String, rust.BackendSupport)> _future = _load();

  Future<(String, rust.BackendSupport)> _load() async {
    final pong = await rust.bridgePing(message: 'ready');
    final support = await rust.backendSupport();
    return (pong, support);
  }

  @override
  Widget build(BuildContext context) {
    final c = PsColors.of(context);
    final text = Theme.of(context).textTheme;

    return FutureBuilder<(String, rust.BackendSupport)>(
      future: _future,
      builder: (context, snap) {
        if (snap.connectionState != ConnectionState.done) {
          return const _RowLabel(title: 'Rust Core', subtitle: 'Checking...');
        }
        if (snap.hasError) {
          return _RowLabel(
            title: 'Rust Core',
            subtitle: 'Unavailable: ${snap.error}',
          );
        }
        final (pong, support) = snap.data!;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            _RowLabel(
              title: 'Rust Core',
              subtitle: 'Loaded and responding',
              trailing: Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: c.accentMuted.withValues(alpha: 0.5),
                  borderRadius: BorderRadius.circular(4),
                ),
                child: Text(
                  'OK',
                  style: monoStyle(context, size: 11, color: c.accent),
                ),
              ),
            ),
            const SizedBox(height: Tk.s3),
            Text(pong, style: monoStyle(context, size: 11)),
            const Divider(height: Tk.s5),
            _BackendRow(label: 'VNC', available: support.vnc),
            const SizedBox(height: Tk.s2),
            _BackendRow(label: 'RDP', available: support.rdp),
            const Divider(height: Tk.s5),
            Align(
              alignment: Alignment.centerLeft,
              child: OutlinedButton.icon(
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => const PipelineTestScreen(),
                  ),
                ),
                icon: const Icon(Icons.speed_outlined, size: 16),
                label: const Text('Run Frame Pipeline Test'),
              ),
            ),
            if (support.rdpCodecs.isNotEmpty) ...<Widget>[
              const SizedBox(height: Tk.s2),
              Text(
                'RDP codecs: ${support.rdpCodecs.join(", ")}',
                style: text.bodySmall,
              ),
            ],
          ],
        );
      },
    );
  }
}

class _BackendRow extends StatelessWidget {
  const _BackendRow({required this.label, required this.available});

  final String label;
  final bool available;

  @override
  Widget build(BuildContext context) {
    final c = PsColors.of(context);
    return Row(
      children: <Widget>[
        Icon(
          available ? Icons.check_circle_outline : Icons.pending_outlined,
          size: 15,
          color: available ? c.reachable : c.textFaint,
        ),
        const SizedBox(width: Tk.s2),
        Text(label, style: Theme.of(context).textTheme.bodyLarge),
        const Spacer(),
        Text(
          available ? 'Available' : 'Not Built Yet',
          style: Theme.of(context).textTheme.bodySmall,
        ),
      ],
    );
  }
}
