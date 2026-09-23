import 'package:flutter/material.dart';

import '../../app/app_scope.dart';
import '../../core/theme/tokens.dart';

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final settings = AppScope.of(context).settings;

    return Scaffold(
      appBar: AppBar(title: const Text('Settings')),
      body: ListenableBuilder(
        listenable: settings,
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
