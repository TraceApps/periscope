import 'package:flutter/material.dart';

import '../../app/app_scope.dart';
import '../../core/theme/theme.dart';
import '../../core/theme/tokens.dart';
import '../../l10n/l10n.dart';
import '../hosts/model/host.dart';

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
    await hosts.update(
      current.copyWith(
        macAddress: mac,
        clearMac: mac == null,
        wakeViaId: _via,
        clearWakeVia: _via == null,
      ),
    );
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
                autofocus: widget.host.macAddress == null,
                autocorrect: false,
                style: monoStyle(context, size: 15, color: c.textPrimary),
                decoration: InputDecoration(
                  labelText: l.editorMac,
                  hintText: '00:11:22:33:44:55',
                  helperText: l.editorMacHelp,
                  prefixIcon: const Icon(Icons.memory_rounded, size: 20),
                ),
                validator: (v) {
                  if (v == null || v.trim().isEmpty) return l.wakeSetupNeedsMac;
                  return normalizeMac(v) == null ? l.editorMacInvalid : null;
                },
              ),
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  onPressed: () => setState(() => _showHelp = !_showHelp),
                  icon: Icon(
                    _showHelp ? Icons.expand_less : Icons.help_outline,
                    size: 18,
                  ),
                  label: Text(l.wakeFindTitle),
                ),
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
