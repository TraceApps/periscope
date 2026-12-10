import 'package:periscope/core/theme/ps_icons.g.dart';
import 'package:flutter/material.dart';

import '../../app/app_scope.dart';
import '../../core/widgets/adaptive.dart';
import '../../core/widgets/page_parts.dart';
import '../../core/theme/theme.dart';
import '../../core/theme/tokens.dart';
import '../../core/widgets/settings_widgets.dart';
import '../../l10n/l10n.dart';
import '../hosts/model/host.dart';
import '../hosts/ui/status_dot.dart';
import 'wake_relay.dart';
import '../../core/widgets/dialog_motion.dart';

/// Wake-on-LAN, as the web console's (WakeDialog.svelte): a dialog in the
/// middle of a wide window, a page of its own on a phone.
Future<void> showWakeScreen(
  BuildContext context, {
  required Future<void> Function(Host host) onWake,
  required Future<void> Function(Host host) onSetUp,
}) {
  if (MediaQuery.sizeOf(context).width >= pageHeaderCompactWidth) {
    return showPsDialog<void>(
      context: context,
      builder: (_) =>
          WakeScreen(onWake: onWake, onSetUp: onSetUp, dialog: true),
    );
  }
  return Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => WakeScreen(onWake: onWake, onSetUp: onSetUp),
    ),
  );
}

/// Every host from the point of view of waking it: the ones that can be
/// woken, with a button each, and the ones that still need a MAC address,
/// with how to find one. [dialog]: shown as a dialog, on a wide window.
class WakeScreen extends StatefulWidget {
  const WakeScreen({
    required this.onWake,
    required this.onSetUp,
    this.dialog = false,
    super.key,
  });

  final Future<void> Function(Host host) onWake;
  final Future<void> Function(Host host) onSetUp;
  final bool dialog;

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
    final content = ListenableBuilder(
      listenable: scope.hosts,
      builder: (context, _) {
        final hosts = scope.hosts.hosts;
        // The server's computers this person may wake (it wakes them),
        // then the hosts saved here with a MAC; as the web console's.
        final server = scope.server;
        final computers = <Host>[
          for (final h in server?.hosts ?? const <Host>[])
            if (server!.deviceFor(h) case final d?
                when d.canWake && d.manage && !d.temporary)
              h,
        ];
        final ready = <Host>[...computers, ...hosts.where((h) => h.canWake)];
        final notSetUp = hosts.where((h) => !h.canWake).toList();
        final intro = Text(
          l.wakeScreenIntro,
          style: TypeRoles.body.style(PsColors.of(context).textSecondary),
        );
        final groups = <Widget>[
          if (ready.isNotEmpty)
            SettingsGroup(
              title: l.wakeReady,
              children: <Widget>[for (final h in ready) _readyRow(context, h)],
            ),
          if (notSetUp.isNotEmpty)
            SettingsGroup(
              title: l.wakeNotSetUp,
              children: <Widget>[
                for (final h in notSetUp)
                  SettingsRow(
                    icon: PsIcons.lightning,
                    title: h.label,
                    subtitle: h.endpoint,
                    trailing: TextButton(
                      onPressed: () {
                        // As the web console's: the dialog makes way.
                        if (widget.dialog) Navigator.of(context).pop();
                        widget.onSetUp(h);
                      },
                      child: Text(l.wakeAddMac),
                    ),
                  ),
              ],
            ),
          SettingsGroup(
            title: l.wakeFindTitle,
            children: <Widget>[
              for (final line in <String>[
                l.wakeFindAutoBody,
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
                  child: _HelpLine(line),
                ),
              const SizedBox(height: Tk.s3),
            ],
          ),
        ];
        if (widget.dialog) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              intro,
              const SizedBox(height: Tk.s2),
              ...groups,
            ],
          );
        }
        return AdaptivePage(intro: intro, children: groups);
      },
    );
    if (widget.dialog) {
      return AlertDialog(
        title: DialogTitle(l.wakeScreenTitle),
        content: SizedBox(
          width: 640,
          child: SingleChildScrollView(child: content),
        ),
        actions: <Widget>[
          OutlinedButton(
            onPressed: () => Navigator.of(context).pop(),
            child: Text(l.commonClose),
          ),
        ],
      );
    }
    return Scaffold(
      appBar: AppBar(title: Text(l.wakeScreenTitle)),
      body: content,
    );
  }

  Widget _readyRow(BuildContext context, Host h) {
    final l = context.l10n;
    final c = PsColors.of(context);
    final scope = AppScope.of(context);
    final status = h.fromServer
        ? (scope.server?.statusOf(h) ?? Reachability.unknown)
        : (_status[h.id] ?? Reachability.unknown);
    // A server's computer: its MAC as its agent reported it.
    final mac = h.fromServer
        ? (scope.server?.deviceFor(h)?.macs.firstOrNull ?? '')
        : h.macAddress!;
    // Through its own Wake Through, or the router serving its network.
    final relay = h.fromServer ? null : effectiveWakeRelay(scope, h);
    return SettingsRow(
      icon: PsIcons.lightning,
      title: h.label,
      below: Row(
        children: <Widget>[
          StatusDot(status: status, size: 7),
          const SizedBox(width: Tk.s2),
          Flexible(
            child: Text(
              relay == null ? mac : '$mac  ·  ${l.wakeVia(relay.label)}',
              overflow: TextOverflow.ellipsis,
              style: monoStyle(context, color: c.textFaint),
            ),
          ),
        ],
      ),
      // Awake already: nothing to do but say so.
      trailing: status == Reachability.reachable
          ? Padding(
              padding: const EdgeInsets.symmetric(horizontal: Tk.s3),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Icon(PsIcons.circleFill, size: 16, color: c.reachable),
                  const SizedBox(width: Tk.s1),
                  Text(
                    l.statusOnline,
                    style: Theme.of(context).textTheme.labelLarge
                        ?.copyWith(color: c.reachable),
                  ),
                ],
              ),
            )
          : FilledButton.tonal(
              onPressed: () async {
                // The dialog makes way for the wake's own, as the web's.
                if (widget.dialog) {
                  Navigator.of(context).pop();
                  await widget.onWake(h);
                  return;
                }
                await widget.onWake(h);
                await _probe();
              },
              child: Text(l.commonWake),
            ),
    );
  }
}

/// A line of help, its lead-in ("Windows:") in bold so each system's
/// instructions are easy to find.
class _HelpLine extends StatelessWidget {
  const _HelpLine(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    final style = Theme.of(context).textTheme.bodyMedium;
    final colon = text.indexOf(': ');
    if (colon < 0 || colon > 12) return Text(text, style: style);
    return Text.rich(
      TextSpan(
        style: style,
        children: <InlineSpan>[
          TextSpan(
            text: text.substring(0, colon + 1),
            style: const TextStyle(fontWeight: FontWeight.w600),
          ),
          TextSpan(text: text.substring(colon + 1)),
        ],
      ),
    );
  }
}
