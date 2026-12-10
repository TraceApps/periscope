import 'package:periscope/core/theme/ps_icons.g.dart';

import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../app/app_scope.dart';
import '../../core/format.dart';
import '../../core/theme/theme.dart';
import '../../core/theme/tokens.dart';
import '../../l10n/l10n.dart';
import '../files/downloads.dart';
import '../files/file_rows.dart' show fileIcon;
import '../files/transfer_row.dart';
import '../files/transfer_cancel.dart';
import '../files/upload_conflicts.dart';
import '../lock/app_lock.dart';
import 'transfer_folder.dart';
import '../../core/file_names.dart';
import '../../core/widgets/dialog_motion.dart';
import '../../core/widgets/toast.dart';

/// Puts [file] in [dir] as [name], copied a piece at a time (a big file
/// never whole in memory) beside it first, so a copy that fails or is
/// canceled leaves nothing half-written under the name, nor the file it
/// replaces harmed. [onProgress] hears the bytes copied so far.
@visibleForTesting
Future<void> addShared(
  XFile file,
  Directory dir,
  String name, {
  void Function(int done)? onProgress,
  TransferCancel? cancel,
}) async {
  final target = p.join(dir.path, name);
  final part = p.join(dir.path, '.$name.part');
  try {
    cancel?.check();
    final sink = File(part).openWrite();
    try {
      var done = 0;
      var unwritten = 0;
      await for (final chunk in file.openRead()) {
        cancel?.check();
        sink.add(chunk);
        done += chunk.length;
        onProgress?.call(done);
        // What waits to be written stays small.
        unwritten += chunk.length;
        if (unwritten >= 4 << 20) {
          await sink.flush();
          unwritten = 0;
        }
      }
    } finally {
      await sink.close();
    }
    cancel?.check();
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

/// Items done one after another by one loop, whatever adds to [waiting]
/// meanwhile: a [drain] asked for while one runs (even while it's between
/// items) leaves them to it, so two never go at once.
@visibleForTesting
class OneAtATime<T> {
  final List<T> waiting = <T>[];
  bool _running = false;

  /// Whether a loop is running.
  bool get running => _running;

  /// [step] on each waiting item in turn until none waits; false, at once,
  /// when a loop already runs (it takes what waits).
  Future<bool> drain(Future<void> Function(T item) step) async {
    if (_running) return false;
    _running = true;
    try {
      while (waiting.isNotEmpty) {
        await step(waiting.removeAt(0));
      }
    } finally {
      _running = false;
    }
    return true;
  }
}

/// The transfer folder, from inside a session: what is in it, a way to add
/// files for the remote to pick up, and a way to keep files it left there.
Future<void> showSharedFiles(BuildContext context) =>
    showModalBottomSheet<void>(
      context: context,
      sheetAnimationStyle: psSheetStyle(context),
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

/// A file on its way into the folder, or waiting its turn.
class _Sending {
  _Sending(this.file, this.name, this.total);

  final XFile file;
  final String name;
  final int total;
  int done = 0;
  final TransferCancel cancel = TransferCancel();
}

class _SharedFilesState extends State<_SharedFiles> {
  Directory? _dir;
  List<File> _files = const <File>[];

  /// A same-named file being asked about: Add waits until it's answered.
  bool _asking = false;

  /// Files go in one after another, as the web console's Send Files: the
  /// one going, and those waiting their turn (each with its Cancel).
  _Sending? _current;
  final OneAtATime<_Sending> _queue = OneAtATime<_Sending>();
  List<_Sending> get _waiting => _queue.waiting;

  @override
  void dispose() {
    // Closed: what's on its way stops, and nothing half-copied stays.
    _waiting.clear();
    _current?.cancel.cancel();
    super.dispose();
  }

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
    setState(() => _asking = true);
    final going = <_Sending>[];
    try {
      // A file of the same name already there is asked about, as every
      // other place files are sent (Replace, Keep Both or Skip): the
      // computer may have put it there. So is one already on its way.
      final taken = FolderNames(
        dir.listSync().map(
          (e) => (p.basename(e.path), e is Directory),
        ),
        caseless: await folderIgnoresCase(dir),
      );
      for (final s in <_Sending>[?_current, ..._waiting]) {
        taken.add(s.name);
      }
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
        // Do the Same for the Rest only when a later one would be asked
        // about too, as everywhere else.
        final name = await conflicts.nameFor(
          safeFileName(f.name),
          taken,
          more: picked.skip(i + 1).any((x) => taken.has(safeFileName(x.name))),
        );
        if (name == null || !mounted) continue;
        going.add(_Sending(f, name, await f.length()));
      }
      if (conflicts.skipped > 0) {
        messenger.showPsSnackBar(
          SnackBar(content: Text(l.filesSkipped(conflicts.skipped))),
        );
      }
    } finally {
      if (mounted) setState(() => _asking = false);
    }
    if (!mounted || going.isEmpty) return;
    // One loop for them all: one already going (even between files, while
    // the list is looked at again) takes these too.
    setState(() => _waiting.addAll(going));
    await _sendAll(dir, messenger, l);
  }

  /// Sends what waits, one after another; once none is left, says how many
  /// went (as the web console).
  Future<void> _sendAll(
    Directory dir,
    ScaffoldMessengerState messenger,
    AppLocalizations l,
  ) async {
    var sent = 0;
    final ran = await _queue.drain((s) async {
      if (!mounted) return;
      setState(() => _current = s);
      try {
        await addShared(
          s.file,
          dir,
          s.name,
          cancel: s.cancel,
          onProgress: (n) {
            if (mounted) setState(() => s.done = n);
          },
        );
        sent++;
      } on TransferCancelled {
        if (mounted) {
          messenger.showPsSnackBar(SnackBar(content: Text(l.filesCanceled)));
        }
      } catch (e) {
        if (mounted) {
          messenger.showPsSnackBar(
            SnackBar(content: Text(l.sharedAddFailed(s.name, '$e'))),
          );
        }
      }
      if (!mounted) return;
      setState(() => _current = null);
      await _load();
    });
    if (ran && sent > 0 && mounted) {
      messenger.showPsSnackBar(
        SnackBar(content: Text(l.sessionFilesSentToDrive(sent))),
      );
    }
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
      messenger.showPsSnackBar(SnackBar(content: Text(l.filesSaved(saved))));
    }
  }

  /// Asks first, as every other Delete of a file; says why when it can't.
  Future<void> _delete(File file) async {
    final l = context.l10n;
    final messenger = ScaffoldMessenger.of(context);
    final name = p.basename(file.path);
    final go = await showPsDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(l.filesDeleteFileTitle),
        content: Text(l.filesDeleteFileBody(name, l.sharedTitle)),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(l.commonCancel),
          ),
          FilledButton(
            style: dangerButtonStyle(ctx),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(l.commonDelete),
          ),
        ],
      ),
    );
    if (go != true) return;
    try {
      await file.delete();
    } catch (e) {
      messenger.showPsSnackBar(
        SnackBar(content: Text(l.filesDeleteFailed(_why(e)))),
      );
    }
    if (mounted) await _load();
  }

  /// What went wrong, in words: a file system error's own message.
  static String _why(Object e) =>
      e is FileSystemException ? (e.osError?.message ?? e.message) : '$e';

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
                  onPressed: _asking ? null : _add,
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
            // The one going, with how far along, then those waiting: the
            // file browser's transfer rows.
            for (final s in <_Sending>[?_current, ..._waiting])
              TransferRow(
                name: s.name,
                state: s == _current
                    ? TransferState.going
                    : TransferState.waiting,
                done: s.done,
                total: s.total,
                onCancel: () {
                  s.cancel.cancel();
                  if (s != _current) setState(() => _waiting.remove(s));
                },
              ),
            if (_current != null || _waiting.isNotEmpty)
              const SizedBox(height: Tk.s2),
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
                          leading: Icon(fileIcon(p.basename(f.path)), color: c.textSecondary),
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
