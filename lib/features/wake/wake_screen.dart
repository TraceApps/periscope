import 'package:flutter/material.dart';

import '../../app/app_scope.dart';
import '../../core/theme/theme.dart';
import '../../core/theme/tokens.dart';
import '../../core/widgets/settings_widgets.dart';
import '../../l10n/l10n.dart';
import '../hosts/model/host.dart';
import '../hosts/ui/status_dot.dart';

/// Every host from the point of view of waking it: the ones that can be
/// woken, with a button each, and the ones that still need a MAC address,
/// with how to find one.
class WakeScreen extends StatefulWidget {
  const WakeScreen({required this.onWake, required this.onSetUp, super.key});

  final Future<void> Function(Host host) onWake;
  final Future<void> Function(Host host) onSetUp;

  @override
  State<WakeScreen> createState() => _WakeScreenState();
}

class _WakeScreenState extends State<WakeScreen> {
  final Map<String, Reachability> _status = <String, Reachability>{};

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _probe());
  }

  Future<void> _probe() async {
    final scope = AppScope.of(context);
    final results = await scope.probe.probeAll(scope.hosts.hosts);
    if (mounted) setState(() => _status.addAll(results));
  }

  @override
  Widget build(BuildContext context) {
    final scope = AppScope.of(context);
    final l = context.l10n;
    return Scaffold(
      appBar: AppBar(title: Text(l.wakeScreenTitle)),
      body: ListenableBuilder(
        listenable: scope.hosts,
        builder: (context, _) {
          final hosts = scope.hosts.hosts;
          final ready = hosts.where((h) => h.canWake).toList();
          final notSetUp = hosts.where((h) => !h.canWake).toList();
          return Align(
            alignment: Alignment.topCenter,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 720),
              child: ListView(
                padding: const EdgeInsets.fromLTRB(Tk.s4, Tk.s3, Tk.s4, Tk.s7),
                children: <Widget>[
                  Text(
                    l.wakeScreenIntro,
                    style: Theme.of(context).textTheme.bodyMedium,
                  ),
                  const SizedBox(height: Tk.s4),
                  if (ready.isNotEmpty)
                    SettingsGroup(
                      title: l.wakeReady,
                      children: <Widget>[
                        for (final h in ready) _readyRow(context, h),
                      ],
                    ),
                  if (notSetUp.isNotEmpty)
                    SettingsGroup(
                      title: l.wakeNotSetUp,
                      children: <Widget>[
                        for (final h in notSetUp)
                          SettingsRow(
                            icon: Icons.bolt_outlined,
                            title: h.label,
                            subtitle: h.endpoint,
                            trailing: TextButton(
                              onPressed: () => widget.onSetUp(h),
                              child: Text(l.wakeAddMac),
                            ),
                          ),
                      ],
                    ),
                  SettingsGroup(
                    title: l.wakeFindTitle,
                    children: <Widget>[
                      for (final line in <String>[
                        l.wakeFindAuto,
                        l.wakeFindWindows,
                        l.wakeFindLinux,
                        l.wakeFindMac,
                        l.wakeFindFirmware,
                      ])
                        Padding(
                          padding: const EdgeInsets.fromLTRB(
                            Tk.s4,
                            Tk.s3,
                            Tk.s4,
                            Tk.s1,
                          ),
                          child: Text(
                            line,
                            style: Theme.of(context).textTheme.bodyMedium,
                          ),
                        ),
                      const SizedBox(height: Tk.s3),
                    ],
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _readyRow(BuildContext context, Host h) {
    final l = context.l10n;
    final c = PsColors.of(context);
    final status = _status[h.id] ?? Reachability.unknown;
    final relay = h.wakeViaId == null
        ? null
        : AppScope.of(context).hosts.hosts
              .where((x) => x.id == h.wakeViaId)
              .firstOrNull;
    return SettingsRow(
      icon: Icons.bolt_rounded,
      title: h.label,
      below: Row(
        children: <Widget>[
          StatusDot(status: status, size: 7),
          const SizedBox(width: Tk.s2),
          Flexible(
            child: Text(
              relay == null
                  ? h.macAddress!
                  : '${h.macAddress!}  ·  ${l.wakeVia(relay.label)}',
              overflow: TextOverflow.ellipsis,
              style: monoStyle(context, size: 11.5, color: c.textFaint),
            ),
          ),
        ],
      ),
      trailing: FilledButton.tonal(
        onPressed: () async {
          await widget.onWake(h);
          await _probe();
        },
        child: Text(l.commonWake),
      ),
    );
  }
}
