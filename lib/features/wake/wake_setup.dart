import 'package:flutter/material.dart';

import '../../app/app_scope.dart';
import '../../core/theme/theme.dart';
import '../../core/theme/tokens.dart';
import '../../l10n/l10n.dart';
import '../hosts/model/host.dart';
import 'mac_finder.dart';
import 'mac_learning.dart';
import '../hosts/ui/host_editor.dart';

/// What the Wake-on-LAN setup ended with.
enum WakeSetupResult { canceled, saved, savedAndWake }

/// Wake-on-LAN for one host, and nothing else: its MAC address, what sends
/// the packet, where to find the address, and a way to try it at once.
///
/// The same fields are in Edit Host, under Network, but that is a long form
/// to hunt through for the one thing this needs.
Future<WakeSetupResult> showWakeSetup(BuildContext context, Host host) async {
  final result = await showModalBottomSheet<WakeSetupResult>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    useSafeArea: true,
    constraints: const BoxConstraints(maxWidth: 640),
    builder: (_) => _WakeSetup(host: host),
  );
  return result ?? WakeSetupResult.canceled;
}

class _WakeSetup extends StatefulWidget {
  const _WakeSetup({required this.host});

  final Host host;

  @override
  State<_WakeSetup> createState() => _WakeSetupState();
}

class _WakeSetupState extends State<_WakeSetup> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _mac = TextEditingController(
    text: widget.host.macAddress ?? '',
  );
  late String? _via = widget.host.wakeViaId;
  bool _showHelp = false;
  bool _finding = false;

  /// What the last search came to: found, or where to look instead.
  String? _findNote;
  bool _found = false;

  @override
  void initState() {
    super.initState();
    // Most of the time the address can be found without asking; try before
    // the user has to think about it.
    if ((widget.host.macAddress ?? '').isEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _find(ask: false));
    }
  }

  /// Looks for the MAC. [ask] is a tap on Find It Automatically, which also
  /// goes through the Wake Through host, even if that means signing in to
  /// it; opening the panel only tries what needs nothing from the user.
  Future<void> _find({required bool ask}) async {
    if (_finding) return;
    final l = context.l10n;
    final hosts = AppScope.of(context).hosts.hosts;
    final relay = hosts.where((h) => h.id == _via).firstOrNull;
    setState(() {
      _finding = true;
      _findNote = null;
    });
    final mac = ask
        ? await findMacFor(context, widget.host, relay: relay)
        : await const MacFinder().find(widget.host);
    if (!mounted) return;
    setState(() {
      _finding = false;
      _found = mac != null;
      if (mac != null) {
        _mac.text = mac;
        _findNote = l.wakeFindFound;
      } else {
        _findNote = l.wakeFindNotFound;
      }
    });
  }

  /// The router most home networks have, at .1 of the host's /24; only a
  /// guess to start the form with, so the user checks it.
  static String? _routerGuess(String address) {
    final p = address.trim().split('.');
    if (p.length != 4 || p.any((x) => int.tryParse(x) == null)) return null;
    return '${p[0]}.${p[1]}.${p[2]}.1';
  }

  /// Adds the host's router as an SSH host, chooses it to wake through, and
  /// looks the address up through it: the one-time setup that makes both
  /// finding MAC addresses and waking from away work.
  Future<void> _addRouter() async {
    final scope = AppScope.of(context);
    final l = context.l10n;
    final before = <String>{for (final h in scope.hosts.hosts) h.id};
    final added = await showHostEditor(
      context,
      template: Host(
        id: '',
        label: l.wakeRouterLabel,
        address: _routerGuess(widget.host.address) ?? '',
        protocol: Protocol.ssh,
        port: 22,
        username: 'admin',
        notes: l.wakeRouterNote,
      ),
    );
    if (!added || !mounted) return;
    final router = scope.hosts.hosts
        .where((h) => !before.contains(h.id) && h.protocol == Protocol.ssh)
        .firstOrNull;
    if (router == null) return;
    setState(() => _via = router.id);
    await _find(ask: true);
  }

  @override
  void dispose() {
    _mac.dispose();
    super.dispose();
  }

  Future<void> _save({required bool wake}) async {
    if (!_formKey.currentState!.validate()) return;
    final hosts = AppScope.of(context).hosts;
    final current =
        hosts.hosts.where((h) => h.id == widget.host.id).firstOrNull ??
        widget.host;
    final mac = normalizeMac(_mac.text);
    final updated = current.copyWith(
      macAddress: mac,
      clearMac: mac == null,
      wakeViaId: _via,
      clearWakeVia: _via == null,
    );
    await hosts.update(updated);
    if (!mounted) return;
    await shareMacWithSameMachine(AppScope.of(context), updated);
    if (!mounted) return;
    Navigator.of(context).pop(
      wake && mac != null
          ? WakeSetupResult.savedAndWake
          : WakeSetupResult.saved,
    );
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final c = PsColors.of(context);
    final t = Theme.of(context).textTheme;
    final relays = AppScope.of(context).hosts.hosts
        .where((h) => h.protocol == Protocol.ssh && h.id != widget.host.id)
        .toList();
    final via = relays.any((h) => h.id == _via) ? _via : null;
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(Tk.s5, 0, Tk.s5, Tk.s5),
        child: Form(
          key: _formKey,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Row(
                children: <Widget>[
                  Icon(Icons.bolt_rounded, color: c.accent),
                  const SizedBox(width: Tk.s2),
                  Expanded(
                    child: Text(
                      l.wakeSetupTitle(widget.host.label),
                      style: t.titleLarge,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: Tk.s2),
              Text(l.wakeSetupIntro, style: t.bodyMedium),
              const SizedBox(height: Tk.s4),
              TextFormField(
                controller: _mac,
                autocorrect: false,
                style: monoStyle(context, size: 15, color: c.textPrimary),
                decoration: InputDecoration(
                  labelText: l.editorMac,
                  hintText: '00:11:22:33:44:55',
                  helperText: _finding
                      ? l.wakeFinding
                      : _findNote ?? l.editorMacHelp,
                  helperMaxLines: 4,
                  helperStyle: _findNote != null && !_finding
                      ? t.bodySmall?.copyWith(
                          color: _found ? c.reachable : c.textSecondary,
                        )
                      : null,
                  prefixIcon: const Icon(Icons.memory_rounded, size: 20),
                  suffixIcon: _finding
                      ? const Padding(
                          padding: EdgeInsets.all(14),
                          child: SizedBox.square(
                            dimension: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          ),
                        )
                      : null,
                ),
                validator: (v) {
                  if (v == null || v.trim().isEmpty) return l.wakeSetupNeedsMac;
                  return normalizeMac(v) == null ? l.editorMacInvalid : null;
                },
              ),
              Wrap(
                spacing: Tk.s2,
                children: <Widget>[
                  TextButton.icon(
                    onPressed: _finding ? null : () => _find(ask: true),
                    icon: const Icon(Icons.travel_explore_rounded, size: 18),
                    label: Text(l.wakeFindAuto),
                  ),
                  TextButton.icon(
                    onPressed: () => setState(() => _showHelp = !_showHelp),
                    icon: Icon(
                      _showHelp ? Icons.expand_less : Icons.help_outline,
                      size: 18,
                    ),
                    label: Text(l.wakeFindYourself),
                  ),
                ],
              ),
              if (_showHelp)
                Container(
                  padding: const EdgeInsets.all(Tk.s3),
                  decoration: BoxDecoration(
                    color: c.surface,
                    borderRadius: BorderRadius.circular(Tk.radius),
                    border: Border.all(color: c.border),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      for (final line in <String>[
                        l.wakeFindWindows,
                        l.wakeFindLinux,
                        l.wakeFindMac,
                        l.wakeFindFirmware,
                      ])
                        Padding(
                          padding: const EdgeInsets.only(bottom: Tk.s2),
                          child: Text(line, style: t.bodySmall),
                        ),
                    ],
                  ),
                ),
              const SizedBox(height: Tk.s3),
              DropdownButtonFormField<String?>(
                initialValue: via,
                decoration: InputDecoration(
                  labelText: l.editorWakeThrough,
                  prefixIcon: const Icon(Icons.alt_route_rounded, size: 20),
                  helperText: relays.isEmpty
                      ? l.wakeSetupNoRelays
                      : l.editorWakeThroughHelp,
                  helperMaxLines: 5,
                ),
                items: <DropdownMenuItem<String?>>[
                  DropdownMenuItem<String?>(child: Text(l.editorWakeDirect)),
                  for (final h in relays)
                    DropdownMenuItem<String?>(
                      value: h.id,
                      child: Text(l.editorThroughItem(h.label)),
                    ),
                ],
                onChanged: (v) => setState(() => _via = v),
              ),
              // No way into this host's network yet: the router is the usual
              // one, and setting it up here saves hunting for how.
              if (via == null)
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    onPressed: _finding ? null : _addRouter,
                    icon: const Icon(Icons.router_outlined, size: 18),
                    label: Text(l.wakeAddRouter),
                  ),
                ),
              const SizedBox(height: Tk.s5),
              FilledButton.icon(
                onPressed: () => _save(wake: true),
                icon: const Icon(Icons.bolt_rounded, size: 18),
                label: Text(l.wakeSetupSaveAndWake),
              ),
              const SizedBox(height: Tk.s2),
              OutlinedButton(
                onPressed: () => _save(wake: false),
                child: Text(l.editorSave),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
