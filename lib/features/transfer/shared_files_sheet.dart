import 'package:periscope/core/theme/ps_icons.g.dart';
import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../app/app_scope.dart';
import '../../core/format.dart';
import '../../core/theme/tokens.dart';
import '../../l10n/l10n.dart';
import '../files/downloads.dart';
import '../files/upload_conflicts.dart';
import '../lock/app_lock.dart';
import 'transfer_folder.dart';
import '../../core/file_names.dart';

/// Puts [file] in [dir] as [name], copied a piece at a time (a big file
/// never whole in memory) beside it first, so a copy that fails leaves
/// nothing half-written under the name, nor the file it replaces harmed.
@visibleForTesting
Future<void> addShared(XFile file, Directory dir, String name) async {
  final target = p.join(dir.path, name);
  final part = p.join(dir.path, '.$name.part');
  try {
    await file.saveTo(part);
    await replaceWith(File(part), target);
  } catch (_) {
    try {
      await File(part).delete();
    } catch (_) {}
    rethrow;
  }
}

/// [from] moved to [target], over a file there: one rename where the system
/// replaces in one step (Linux, macOS, Android), so the file there is never
/// gone in between. Where a rename won't replace (Windows), the one there is
/// moved aside first and put back if the rename fails.
@visibleForTesting
Future<void> replaceWith(File from, String target) async {
  try {
    await from.rename(target);
    return;
  } on FileSystemException {
    if (FileSystemEntity.typeSync(target) != FileSystemEntityType.file) {
      rethrow;
    }
  }
  final aside = File(
    p.join(p.dirname(target), '.${p.basename(target)}.replaced'),
  );
  await File(target).rename(aside.path);
  try {
    await from.rename(target);
  } catch (_) {
    await aside.rename(target);
    rethrow;
  }
  try {
    await aside.delete();
  } catch (_) {}
}

/// Whether [dir] holds `Report.pdf` and `report.pdf` as one file (macOS,
/// Windows, Android's shared storage): found out there, with a file made
/// and looked for in other capitals, rather than guessed from the system.
Future<bool> folderIgnoresCase(Directory dir) async {
  final probe = File(p.join(dir.path, '.periscope-case-probe'));
  try {
    await probe.writeAsString('');
    return File(
      p.join(dir.path, '.PERISCOPE-CASE-PROBE'),
    ).existsSync();
  } catch (_) {
    return Platform.isMacOS || Platform.isWindows;
  } finally {
    try {
      await probe.delete();
    } catch (_) {}
  }
}

/// The transfer folder, from inside a session: what is in it, a way to add
/// files for the remote to pick up, and a way to keep files it left there.
Future<void> showSharedFiles(BuildContext context) =>
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      useSafeArea: true,
      constraints: const BoxConstraints(maxWidth: 640),
      builder: (_) => const _SharedFiles(),
    );

class _SharedFiles extends StatefulWidget {
  const _SharedFiles();

  @override
  State<_SharedFiles> createState() => _SharedFilesState();
}

class _SharedFilesState extends State<_SharedFiles> {
  Directory? _dir;
  List<File> _files = const <File>[];
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    // AppScope cannot be read until the widget is in the tree.
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    final dir = await transferFolder(AppScope.of(context).settings);
    // A copy under way (or one a crash left) isn't a file to offer.
    final files = dir
        .listSync()
        .whereType<File>()
        .where((f) {
          final name = p.basename(f.path);
          return !(name.startsWith('.') &&
              (name.endsWith('.part') ||
                  name.endsWith('.replaced') ||
                  name == '.periscope-case-probe'));
        })
        .toList()
      ..sort((a, b) => b.statSync().modified.compareTo(a.statSync().modified));
    if (!mounted) return;
    setState(() {
      _dir = dir;
      _files = files;
    });
  }

  Future<void> _add() async {
    final dir = _dir;
    if (dir == null) return;
    final picked = await leavingBriefly(() => openFiles());
    if (picked.isEmpty || !mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    final l = context.l10n;
    setState(() => _busy = true);
    try {
      // A file of the same name already there is asked about, as every
      // other place files are sent (Replace, Keep Both or Skip): the
      // computer may have put it there.
      final taken = FolderNames(
        dir.listSync().map(
          (e) => (p.basename(e.path), e is Directory),
        ),
        caseless: await folderIgnoresCase(dir),
      );
      final conflicts = UploadConflicts(
        ({
          required String name,
          required String other,
          required bool canReplace,
          required bool more,
        }) => askUploadConflict(
          context,
          host: l.sharedTitle,
          name: name,
          other: other,
          canReplace: canReplace,
          more: more,
        ),
      );
      for (final (i, f) in picked.indexed) {
        final name = await conflicts.nameFor(
          safeFileName(f.name),
          taken,
          more: i < picked.length - 1,
        );
        if (name == null || !mounted) continue;
        try {
          await addShared(f, dir, name);
        } catch (e) {
          messenger.showSnackBar(
            SnackBar(content: Text(l.sharedAddFailed(name, '$e'))),
          );
        }
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
    await _load();
  }

  Future<void> _save(File file) async {
    final messenger = ScaffoldMessenger.of(context);
    final l = context.l10n;
    final name = file.uri.pathSegments.last;
    // saveDownload moves the file it is given; the shared copy stays.
    final temp = await file.copy(
      '${(await getTemporaryDirectory()).path}${Platform.pathSeparator}$name',
    );
    final saved = await saveDownload(temp, name);
    if (saved != null) {
      messenger.showSnackBar(SnackBar(content: Text(l.filesSaved(saved))));
    }
  }

  Future<void> _delete(File file) async {
    try {
      await file.delete();
    } catch (_) {}
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final c = PsColors.of(context);
    final t = Theme.of(context).textTheme;
    final desktop = !Platform.isAndroid && !Platform.isIOS;
    return SizedBox(
      height: MediaQuery.sizeOf(context).height * 0.7,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(Tk.s5, 0, Tk.s5, Tk.s4),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Row(
              children: <Widget>[
                Icon(PsIcons.folderUser, color: c.accent),
                const SizedBox(width: Tk.s2),
                Expanded(child: Text(l.sharedTitle, style: t.titleLarge)),
                IconButton(
                  tooltip: l.sharedRefresh,
                  onPressed: _load,
                  icon: const Icon(PsIcons.arrowClockwise),
                ),
              ],
            ),
            const SizedBox(height: Tk.s1),
            Text(l.sharedBody(transferDriveName), style: t.bodyMedium),
            const SizedBox(height: Tk.s3),
            Wrap(
              spacing: Tk.s2,
              runSpacing: Tk.s2,
              children: <Widget>[
                FilledButton.icon(
                  onPressed: _busy ? null : _add,
                  icon: const Icon(PsIcons.uploadSimple, size: 18),
                  label: Text(l.sharedAdd),
                ),
                if (desktop && _dir != null)
                  OutlinedButton.icon(
                    onPressed: () => launchUrl(Uri.directory(_dir!.path)),
                    icon: const Icon(PsIcons.folderUser, size: 18),
                    label: Text(l.sharedOpenFolder),
                  ),
              ],
            ),
            const SizedBox(height: Tk.s3),
            Expanded(
              child: _files.isEmpty
                  ? Center(
                      child: Text(
                        l.sharedEmpty,
                        textAlign: TextAlign.center,
                        style: t.bodyMedium?.copyWith(color: c.textSecondary),
                      ),
                    )
                  : ListView.separated(
                      itemCount: _files.length,
                      separatorBuilder: (_, _) =>
                          Divider(height: 1, color: c.border),
                      itemBuilder: (context, i) {
                        final f = _files[i];
                        final stat = f.statSync();
                        return ListTile(
                          contentPadding: EdgeInsets.zero,
                          leading: const Icon(PsIcons.file),
                          title: Text(
                            f.uri.pathSegments.last,
                            overflow: TextOverflow.ellipsis,
                          ),
                          subtitle: Text(
                            '${formatBytes(stat.size)} · ${timeAgo(stat.modified, l)}',
                          ),
                          trailing: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: <Widget>[
                              IconButton(
                                tooltip: l.sharedSave,
                                onPressed: () => _save(f),
                                icon: const Icon(PsIcons.downloadSimple),
                              ),
                              IconButton(
                                tooltip: l.commonDelete,
                                onPressed: () => _delete(f),
                                icon: const Icon(PsIcons.trash),
                              ),
                            ],
                          ),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }
}
