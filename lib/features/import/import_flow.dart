import 'package:periscope/core/theme/ps_icons.g.dart';
import 'package:periscope/core/widgets/adaptive.dart';

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';

import '../../app/app_scope.dart';
import '../../core/widgets/password_prompt.dart';
import '../../core/theme/tokens.dart';
import '../../l10n/l10n.dart';
import '../hosts/model/host.dart';
import '../vault/vault.dart';
import '../keys/key_store.dart';
import '../lock/app_lock.dart';
import 'importers.dart';
import '../../core/widgets/toast.dart';
import '../../core/widgets/page_parts.dart';
import '../../core/widgets/dialog_motion.dart';

/// Picks `.rdp` files, Remmina profiles, an aRDP export or a Periscope host
/// list, and offers what they hold for import.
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
    await showPsDialog<void>(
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

/// This computer's OpenSSH client config, when it has one.
File? sshConfigFile() {
  final env = Platform.environment;
  final home = env['HOME'] ?? env['USERPROFILE'];
  if (home == null || Platform.isAndroid || Platform.isIOS) return null;
  final f = File(
    '$home${Platform.pathSeparator}.ssh${Platform.pathSeparator}config',
  );
  return f.existsSync() ? f : null;
}

/// Reads the hosts in ~/.ssh/config, following its `Include`s.
Future<void> importFromSshConfig(BuildContext context) async {
  final file = sshConfigFile();
  if (file == null) return;
  final messenger = ScaffoldMessenger.of(context);
  final l = context.l10n;
  // Read as bytes and decoded as the other imports are: a file (or a
  // comment in it) in another encoding than UTF-8 is still read, and one
  // that can't be read at all is said rather than nothing happening.
  final String text;
  try {
    text = decodeText(await file.readAsBytes());
  } catch (e) {
    messenger.toast(l.importCouldntRead(file.path, '$e'), error: true);
    return;
  }
  final skipped = <String>[];
  final hosts = sshConfigHosts(
    text,
    readInclude: (pattern) => _includedFiles(file.parent, pattern, skipped),
  );
  if (!context.mounted) return;
  if (skipped.isNotEmpty) {
    messenger.toast(l.importSkippedFiles(skipped.join(', ')));
  }
  if (hosts.isEmpty) {
    await importFromBytes(context, const <(String, Uint8List)>[]);
    return;
  }
  await showImportPreview(context, hosts);
}

/// The contents of the files an `Include` names: relative to ~/.ssh, `~`
/// for home, and `*` and `?` in the file name, in name order as ssh reads
/// them.
List<String> _includedFiles(
  Directory sshDir,
  String pattern,
  List<String> skipped,
) {
  // Each file on its own: one that can't be read is named in [skipped],
  // and the rest are still read.
  String? read(File f) {
    try {
      return decodeText(f.readAsBytesSync());
    } catch (_) {
      skipped.add(f.path);
      return null;
    }
  }

  final home = sshDir.parent.path;
  var path = pattern.startsWith('~/')
      ? '$home${pattern.substring(1)}'
      : pattern;
  if (!File(path).isAbsolute) path = '${sshDir.path}/$path';
  final slash = path.lastIndexOf(RegExp(r'[/\\]'));
  final dir = Directory(path.substring(0, slash));
  final name = path.substring(slash + 1);
  if (!name.contains('*') && !name.contains('?')) {
    final f = File(path);
    final text = f.existsSync() ? read(f) : null;
    return text == null ? const <String>[] : <String>[text];
  }
  if (!dir.existsSync()) return const <String>[];
  final List<File> listed;
  try {
    listed = dir.listSync().whereType<File>().toList();
  } catch (_) {
    skipped.add(dir.path);
    return const <String>[];
  }
  final re = RegExp(
    '^${name.split('').map((c) => switch (c) {
      '*' => '.*',
      '?' => '.',
      _ => RegExp.escape(c),
    }).join()}\$',
  );
  final files =
      listed.where((f) => re.hasMatch(f.uri.pathSegments.last)).toList()
        ..sort((a, b) => a.path.compareTo(b.path));
  return <String>[
    for (final f in files)
      if (f.existsSync()) ?read(f),
  ];
}

/// The keys ssh tries when a host names none, as far as this computer has
/// them.
List<String> _defaultKeyFiles() {
  final env = Platform.environment;
  final home = env['HOME'] ?? env['USERPROFILE'];
  if (home == null) return const <String>[];
  return <String>[
    for (final name in <String>['id_ed25519', 'id_ecdsa', 'id_rsa'])
      '$home${Platform.pathSeparator}.ssh${Platform.pathSeparator}$name',
  ].where((p) => File(p).existsSync()).toList();
}

/// The key files [hosts] sign in with that are on this device.
List<String> _keyFilesHere(List<ImportedHost> hosts) {
  final files = <String>{};
  for (final h in hosts) {
    if (h.protocol != Protocol.ssh) continue;
    files.addAll(
      (h.keyFiles.isEmpty ? _defaultKeyFiles() : h.keyFiles).where(
        (f) => File(f).existsSync(),
      ),
    );
  }
  return files.toList();
}

/// The saved key for the private key file at [path]: one already saved (the
/// same key, found by its fingerprint), or a new one, unlocked with its
/// passphrase if it has one. Null when there is none, or the user doesn't
/// unlock it.
Future<String?> _keyFromFile(BuildContext context, String path) async {
  final store = AppScope.of(context).keys;
  final String pem;
  try {
    pem = await File(path).readAsString();
  } catch (_) {
    return null;
  }
  if (!pem.contains('PRIVATE KEY')) return null;
  final name = File(path).uri.pathSegments.last;

  // Its fingerprint from the .pub file beside it, which needs no passphrase.
  String? fingerprint;
  try {
    final pub = (await File(
      '$path.pub',
    ).readAsString()).trim().split(RegExp(r'\s+'));
    if (pub.length >= 2) {
      fingerprint = KeyStore.fingerprintOf(base64.decode(pub[1]));
    }
  } catch (_) {}
  for (final k in store.keys) {
    if (fingerprint != null && k.fingerprint == fingerprint) return k.id;
  }

  String? passphrase;
  while (context.mounted) {
    try {
      final key = await store.import(name, pem, passphrase: passphrase);
      // Found only now if there was no .pub file to compare.
      final twin = store.keys
          .where((k) => k.id != key.id && k.fingerprint == key.fingerprint)
          .firstOrNull;
      if (twin != null) {
        await store.delete(key.id);
        return twin.id;
      }
      return key.id;
    } on KeyImportException catch (e) {
      if (!e.needsPassphrase || !context.mounted) return null;
      passphrase = await promptPassword(
        context,
        title: context.l10n.keysUnlockTitle,
        message: passphrase == null
            ? context.l10n.importKeyUnlock(name)
            : context.l10n.keysUnlockWrong,
        fieldLabel: context.l10n.keysPassphrase,
        confirmLabel: context.l10n.keysUnlock,
      );
      if (passphrase == null) return null;
    }
  }
  return null;
}

/// Lists [found] with a tick each, and adds the ticked ones.
Future<void> showImportPreview(
  BuildContext context,
  List<ImportedHost> found,
) async {
  final scope = AppScope.of(context);
  final messenger = ScaffoldMessenger.of(context);
  final l = context.l10n;
  final keyFiles = _keyFilesHere(found);
  final picked = await showPsDialog<(List<ImportedHost>, bool)>(
    context: context,
    builder: (_) => _ImportDialog(
      found: found,
      existing: scope.hosts.hosts,
      keyFiles: keyFiles,
    ),
  );
  if (picked == null || picked.$1.isEmpty || !context.mounted) return;
  final (chosen, withKeys) = picked;

  // Each key file once, however many hosts use it.
  final keyIds = <String, String?>{};
  // Passwords and keys the keychain wouldn't take (none there, or locked):
  // the hosts are still added, and the summary says what wasn't kept.
  var unkept = 0;
  Future<String?> keyFor(String path) async {
    if (keyIds.containsKey(path)) return keyIds[path];
    String? id;
    try {
      id = context.mounted ? await _keyFromFile(context, path) : null;
    } on VaultUnavailable {
      unkept++;
    }
    return keyIds[path] = id;
  }

  // Hosts made here by label, for a ProxyJump naming one of them, and by the
  // id a Periscope host list gave them, for a Wake Through naming one.
  final made = <String, Host>{};
  final madeFrom = <(ImportedHost, Host)>[];
  for (final h in chosen) {
    // An SSH config's key: the first of its files that could be brought in.
    // Hosts that name none use ssh's defaults, which are saved too but not
    // picked, since Periscope offers every saved key anyway.
    String? keyId;
    if (withKeys && h.protocol == Protocol.ssh) {
      if (h.keyFiles.isEmpty) {
        for (final f in _defaultKeyFiles()) {
          await keyFor(f);
        }
      } else {
        for (final f in h.keyFiles.where((f) => File(f).existsSync())) {
          keyId ??= await keyFor(f);
        }
      }
    }
    final host = await scope.hosts.add(
      label: h.label,
      address: h.address,
      protocol: h.protocol,
      port: h.port,
      username: h.username,
      authMode: h.authMode,
      tags: h.tags,
      resolution: h.resolution,
      playAudio: h.playAudio,
      shareClipboard: h.shareClipboard,
    );
    // A Periscope host list's choices. Its Wake Through names a host by the
    // list's id, settled below.
    var full = withListOptions(host, h);
    if (h.gateway != null ||
        h.group != null ||
        keyId != null ||
        h.forwardAgent ||
        h.forwards.isNotEmpty) {
      full = full.copyWith(
        gateway: h.gateway,
        group: h.group,
        sshKeyId: keyId,
        forwardAgent: h.forwardAgent,
        forwards: h.forwards.isEmpty ? null : h.forwards,
      );
    }
    if (!identical(full, host)) await scope.hosts.update(full);
    if (h.password != null) {
      try {
        await scope.vault.setPassword(host.id, h.password);
      } on VaultUnavailable {
        unkept++;
      }
    }
    made[h.label] = host;
    for (final other in h.otherNames) {
      made[other] = host;
    }
    madeFrom.add((h, host));
  }
  // Connect Through, once every host it may name exists (see jumpHostFor).
  for (final h in chosen) {
    final via = h.jumpVia;
    final host = made[h.label];
    if (via == null || host == null) continue;
    final jump = made[via] ?? jumpHostFor(via, found, scope.hosts.hosts);
    if (jump != null && jump.id != host.id) {
      final latest =
          scope.hosts.hosts.where((s) => s.id == host.id).firstOrNull ?? host;
      await scope.hosts.update(latest.copyWith(jumpHostId: jump.id));
    }
  }
  // Wake Through, from a Periscope host list: the SSH host its id names, one
  // imported now or already saved (the same one under its id here, or the
  // same machine and account the list has under that id).
  final byExportId = <String, Host>{
    for (final (h, host) in madeFrom) ?h.exportId: host,
  };
  Host? savedAs(String id) =>
      scope.hosts.hosts.where((s) => s.id == id).firstOrNull ??
      found
          .where((f) => f.exportId == id)
          .map((f) => scope.hosts.hosts.where(f.sameAs).firstOrNull)
          .nonNulls
          .firstOrNull;
  for (final (h, host) in madeFrom) {
    final via = h.options['wake_via'];
    if (via is! String || via.isEmpty) continue;
    final waker = byExportId[via] ?? savedAs(via);
    if (waker == null ||
        waker.protocol != Protocol.ssh ||
        waker.id == host.id) {
      continue;
    }
    final latest =
        scope.hosts.hosts.where((s) => s.id == host.id).firstOrNull ?? host;
    await scope.hosts.update(latest.copyWith(wakeViaId: waker.id));
  }
  messenger.toast(
    unkept == 0
        ? l.importDone(chosen.length)
        : '${l.importDone(chosen.length)}\n'
              '${l.importPasswordsNotKept(unkept, l.keychainUnavailableWhy)}',
  );
}

/// The saved host a ProxyJump to [via] connects through, when it isn't one
/// imported now: the host the file has by that name (any of its names),
/// already saved under whatever label, or else a saved SSH host labeled so.
Host? jumpHostFor(String via, List<ImportedHost> found, List<Host> saved) {
  for (final f in found.where((f) => f.named(via))) {
    final same = saved
        .where((s) => s.protocol.overSsh && f.sameAs(s))
        .firstOrNull;
    if (same != null) return same;
  }
  return saved.where((s) => s.protocol.overSsh && s.label == via).firstOrNull;
}

class _ImportDialog extends StatefulWidget {
  const _ImportDialog({
    required this.found,
    required this.existing,
    required this.keyFiles,
  });

  final List<ImportedHost> found;
  final List<Host> existing;

  /// Key files on this device the hosts sign in with, offered along.
  final List<String> keyFiles;

  @override
  State<_ImportDialog> createState() => _ImportDialogState();
}

class _ImportDialogState extends State<_ImportDialog> {
  late final List<bool> _picked = <bool>[
    for (var i = 0; i < widget.found.length; i++) !_already(i),
  ];

  bool _keys = true;

  /// Whether a ProxyJump to [label] will be set: the file's host by that
  /// name is ticked, or saved already (under any label), or a saved SSH host
  /// has that label. What the import does (jumpHostFor), so the preview
  /// never says "Connects through" for a host saved connecting directly.
  bool _canJumpThrough(String label) =>
      <int>[
        for (var i = 0; i < widget.found.length; i++)
          if (widget.found[i].named(label) && _picked[i]) i,
      ].isNotEmpty ||
      jumpHostFor(label, widget.found, widget.existing) != null;

  /// Whether the [i]th host is in the hosts already, or earlier in this
  /// import: the same machine, service and account, as the web console tells.
  bool _already(int i) {
    final h = widget.found[i];
    return widget.existing.any(h.sameAs) ||
        widget.found.take(i).any((f) => f.key == h.key);
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final c = PsColors.of(context);
    final t = Theme.of(context).textTheme;
    final count = _picked.where((p) => p).length;
    final passwords = widget.found.any((h) => h.password != null);
    return AlertDialog(
      icon: const Icon(PsIcons.trayArrowDown),
      title: DialogTitle(l.importTitle),
      content: DialogWidth(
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
                    // "SSH, root@192.0.2.10:2222, Lab", as the web's.
                    <String>[
                      h.protocol.label,
                      '${h.username == null ? '' : '${h.username}@'}'
                          '${h.port == h.protocol.defaultPort ? h.address : '${h.address}:${h.port}'}',
                      ?h.group,
                    ].join(', '),
                    if (_already(i)) l.importAlready,
                    if (h.gateway != null) l.importGateway(h.gateway!),
                    if (h.keyFiles.isNotEmpty)
                      l.importKey(
                        h.keyFiles
                            .map((f) => f.split(RegExp(r'[/\\]')).last)
                            .join(', '),
                      ),
                    if (h.forwards.isNotEmpty)
                      l.importForwards(h.forwards.length),
                    if (h.forwardAgent) l.importAgent,
                    if (h.jumpVia case final via?)
                      _canJumpThrough(via)
                          ? l.importThrough(via)
                          : l.importUnsupported('ProxyJump $via'),
                    if (h.unsupported.isNotEmpty)
                      l.importUnsupported(h.unsupported.join(', ')),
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
            if (widget.keyFiles.isNotEmpty) ...<Widget>[
              const Divider(height: Tk.s4),
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                value: _keys,
                onChanged: (v) => setState(() => _keys = v ?? false),
                title: Text(l.importKeys),
                subtitle: Text(
                  widget.keyFiles
                      .map((f) => f.split(RegExp(r'[/\\]')).last)
                      .join(', '),
                  style: t.bodySmall?.copyWith(color: c.textSecondary),
                ),
              ),
            ] else if (widget.found.any(
              (h) => h.keyFiles.isNotEmpty,
            )) ...<Widget>[
              const SizedBox(height: Tk.s2),
              Text(l.importKeysElsewhere, style: t.bodySmall),
            ],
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
              : () => Navigator.of(context).pop((
                  <ImportedHost>[
                    for (var i = 0; i < widget.found.length; i++)
                      if (_picked[i]) widget.found[i],
                  ],
                  _keys && widget.keyFiles.isNotEmpty,
                )),
          child: Text(l.importAction(count)),
        ),
      ],
    );
  }
}
