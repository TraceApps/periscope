import 'dart:io';
import 'dart:typed_data';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';

import '../../app/app_scope.dart';
import '../../core/theme/tokens.dart';
import '../../l10n/l10n.dart';
import '../hosts/model/host.dart';
import '../lock/app_lock.dart';
import 'importers.dart';

/// Picks `.rdp` files, Remmina profiles or an aRDP export, and offers what
/// they hold for import.
Future<void> importFromFiles(BuildContext context) async {
  final files = await leavingBriefly(() => openFiles());
  if (files.isEmpty || !context.mounted) return;
  final found = <(String, Uint8List)>[
    for (final f in files) (f.name, await f.readAsBytes()),
  ];
  if (!context.mounted) return;
  await importFromBytes(context, found);
}

/// Reads [files] (name and contents) and shows what can be imported.
Future<void> importFromBytes(
  BuildContext context,
  List<(String, Uint8List)> files,
) async {
  final hosts = <ImportedHost>[];
  for (final (name, bytes) in files) {
    final result = readImport(bytes);
    if (result == null) continue;
    hosts.addAll(
      result.source == ImportSource.rdpFile
          // A .rdp file's name is the best label it has.
          ? result.hosts.map(
              (h) => h.label == h.address
                  ? parseRdpFile(decodeText(bytes), fileName: name) ?? h
                  : h,
            )
          : result.hosts,
    );
  }
  if (!context.mounted) return;
  if (hosts.isEmpty) {
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(ctx.l10n.importNothingTitle),
        content: Text(ctx.l10n.importNothingBody),
        actions: <Widget>[
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: Text(ctx.l10n.commonClose),
          ),
        ],
      ),
    );
    return;
  }
  await showImportPreview(context, hosts);
}

/// Remmina keeps its profiles here, as a system package or a Flatpak.
List<Directory> remminaDirectories() {
  final home = Platform.environment['HOME'];
  if (home == null || !Platform.isLinux) return const <Directory>[];
  final data = Platform.environment['XDG_DATA_HOME'] ?? '$home/.local/share';
  return <Directory>[
    Directory('$data/remmina'),
    Directory('$home/.var/app/org.remmina.Remmina/data/remmina'),
  ].where((d) => d.existsSync()).toList();
}

/// Reads every Remmina profile on this computer. Linux only.
Future<void> importFromRemmina(BuildContext context) async {
  final files = <(String, Uint8List)>[];
  for (final dir in remminaDirectories()) {
    for (final f in dir.listSync().whereType<File>()) {
      if (!f.path.endsWith('.remmina')) continue;
      try {
        files.add((f.path, await f.readAsBytes()));
      } catch (_) {}
    }
  }
  if (!context.mounted) return;
  await importFromBytes(context, files);
}

/// Lists [found] with a tick each, and adds the ticked ones.
Future<void> showImportPreview(
  BuildContext context,
  List<ImportedHost> found,
) async {
  final scope = AppScope.of(context);
  final messenger = ScaffoldMessenger.of(context);
  final l = context.l10n;
  final chosen = await showDialog<List<ImportedHost>>(
    context: context,
    builder: (_) => _ImportDialog(found: found, existing: scope.hosts.hosts),
  );
  if (chosen == null || chosen.isEmpty) return;
  for (final h in chosen) {
    final host = await scope.hosts.add(
      label: h.label,
      address: h.address,
      protocol: h.protocol,
      port: h.port,
      username: h.username,
      tags: h.tags,
      resolution: h.resolution,
      playAudio: h.playAudio,
      shareClipboard: h.shareClipboard,
    );
    if (h.gateway != null || h.group != null) {
      await scope.hosts.update(
        host.copyWith(gateway: h.gateway, group: h.group),
      );
    }
    if (h.password != null) await scope.vault.setPassword(host.id, h.password);
  }
  messenger.showSnackBar(SnackBar(content: Text(l.importDone(chosen.length))));
}

class _ImportDialog extends StatefulWidget {
  const _ImportDialog({required this.found, required this.existing});

  final List<ImportedHost> found;
  final List<Host> existing;

  @override
  State<_ImportDialog> createState() => _ImportDialogState();
}

class _ImportDialogState extends State<_ImportDialog> {
  late final List<bool> _picked = <bool>[
    for (final h in widget.found) !_already(h),
  ];

  bool _already(ImportedHost h) => widget.existing.any(h.sameAs);

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final c = PsColors.of(context);
    final t = Theme.of(context).textTheme;
    final count = _picked.where((p) => p).length;
    final passwords = widget.found.any((h) => h.password != null);
    return AlertDialog(
      icon: const Icon(Icons.move_to_inbox_rounded),
      title: Text(l.importTitle),
      content: SizedBox(
        width: 480,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Text(l.importFound(widget.found.length), style: t.bodyMedium),
            if (passwords) ...<Widget>[
              const SizedBox(height: Tk.s1),
              Text(l.importPasswordsNote, style: t.bodySmall),
            ],
            const SizedBox(height: Tk.s3),
            Flexible(
              child: ListView.builder(
                shrinkWrap: true,
                itemCount: widget.found.length,
                itemBuilder: (context, i) {
                  final h = widget.found[i];
                  final notes = <String>[
                    '${h.protocol.label} · ${h.port == h.protocol.defaultPort ? h.address : '${h.address}:${h.port}'}'
                        '${h.username == null ? '' : ' · ${h.username}'}',
                    if (_already(h)) l.importAlready,
                    if (h.gateway != null) l.importGateway(h.gateway!),
                  ];
                  return CheckboxListTile(
                    contentPadding: EdgeInsets.zero,
                    value: _picked[i],
                    onChanged: (v) => setState(() => _picked[i] = v ?? false),
                    title: Text(h.label),
                    subtitle: Text(
                      notes.join('\n'),
                      style: t.bodySmall?.copyWith(color: c.textSecondary),
                    ),
                    isThreeLine: notes.length > 1,
                  );
                },
              ),
            ),
          ],
        ),
      ),
      actions: <Widget>[
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l.commonCancel),
        ),
        FilledButton(
          onPressed: count == 0
              ? null
              : () => Navigator.of(context).pop(<ImportedHost>[
                  for (var i = 0; i < widget.found.length; i++)
                    if (_picked[i]) widget.found[i],
                ]),
          child: Text(l.importAction(count)),
        ),
      ],
    );
  }
}
