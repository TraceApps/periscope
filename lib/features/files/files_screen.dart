import 'package:periscope/core/theme/ps_icons.g.dart';

import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:dartssh2/dartssh2.dart';
import 'package:desktop_drop/desktop_drop.dart';
import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../app/app_scope.dart';
import '../../l10n/l10n.dart';
import '../../core/widgets/adaptive.dart';
import '../../core/widgets/toast.dart';
import '../../core/widgets/dashed_border.dart';
import '../../core/theme/theme.dart';
import '../../core/theme/tokens.dart';
import '../hosts/model/host.dart';
import '../sessions/session_manager.dart';
import '../terminal/ssh_connect_flow.dart';
import '../transfer/transfer_folder.dart';
import 'downloads.dart';
import 'local_browser.dart';
import 'agent_files.dart';
import '../../core/format.dart';
import 'sftp_browser.dart';
import 'transfer_cancel.dart';
import 'transfer_row.dart';
import 'file_rows.dart';
import 'upload_conflicts.dart';
import '../lock/app_lock.dart';
import '../../core/file_names.dart';
import '../../core/widgets/spinner.dart';
import '../../core/widgets/loading_bar.dart';
import '../../core/widgets/dialog_motion.dart';

/// Browses an SSH host's files over SFTP.
///
/// On a wide screen (an unfolded foldable, a tablet, a computer) this
/// device's files sit beside the host's, as in FileZilla: tapping a file, or
/// dragging it across, copies it to the folder open on the other side. On a
/// phone it is the host's files alone, and a tapped file is saved to
/// Downloads.
class FilesScreen extends StatefulWidget {
  const FilesScreen({
    required this.host,
    this.initialPath,
    this.pathRequest = 0,
    this.agentSession,
    this.uploads = const <XFile>[],
    this.chooseFolder = false,
    @visibleForTesting this.localStart,
    @visibleForTesting this.testFiles,
    super.key,
  });

  /// A computer's files for tests, browsed as an agent session's are.
  final AgentFiles? testFiles;

  /// Where this device's side starts, for tests (the home folder otherwise).
  final String? localStart;

  final Host host;

  /// A live Periscope Agent session's texture: its files are browsed over
  /// it, with no SSH.
  final int? agentSession;

  /// Files to send as soon as it's open: to [initialPath], or to the
  /// computer's Downloads (an agent session's Send Files, or a drop).
  final List<XFile> uploads;

  /// [uploads] wait for a folder to be picked (Send Here), starting at
  /// Downloads (Settings, Choose Where to Send).
  final bool chooseFolder;

  /// The folder to show first, instead of the home folder; see
  /// [OpenSession.path].
  final String? initialPath;
  final int pathRequest;

  @override
  State<FilesScreen> createState() => _FilesScreenState();
}

/// Width from which both panes show: the same point the side rail appears.
const double _twoPaneWidth = 600;

/// A list this wide or wider has columns (Name, Size, Modified); a pane
/// this wide or wider has its buttons' words. The web console's and the
/// viewer's are the same.
const double _columnsFrom = 420;
const double _labelsFrom = 600;

class _Transfer {
  _Transfer({required this.name, required this.upload, required this.total});

  final String name;
  final bool upload;
  int? total;
  int done = 0;
  String? error;
  bool finished = false;

  /// A folder being copied, as one row: how many files are in it (null for
  /// a single file), how many are through, and whether they're still being
  /// counted. Its Cancel stops the whole folder.
  int? files;
  int filesDone = 0;
  bool counting = false;

  /// Some of a folder's files couldn't be copied ([error] names them);
  /// the rest were.
  bool partial = false;

  /// Cancel on its row stops it; [cancelled] once it has.
  final TransferCancel cancel = TransferCancel();
  bool cancelled = false;

  /// Stopped by the person at the other end (a phone being helped).
  bool stoppedThere = false;

  /// An upload's place (the folder and the name it goes under), from when
  /// it's listed until it's through or given up.
  (String, String)? target;

  /// Queued behind another upload, not started yet (listed all the same,
  /// with its Cancel, as the browser's rows).
  bool waiting = false;

  bool get settled => finished || cancelled || stoppedThere || error != null;

  /// How it ended, from what was thrown: stopped by the person here or
  /// there, or failed.
  void ended(Object e) {
    if (e is TransferCancelled || cancel.cancelled) {
      cancelled = true;
    } else if (e is TransferStoppedThere) {
      stoppedThere = true;
    } else {
      error = '$e';
    }
  }
}

enum _EntryAction { download, upload, open, saveToDownloads, rename, delete }

/// Which pane something came from.
enum _Side { local, remote }

/// An entry being dragged between panes.
class _Dragged {
  const _Dragged(this.side, this.entry);
  final _Side side;
  final RemoteEntry entry;
}

class _FilesScreenState extends State<FilesScreen> {
  SSHClient? _client;
  RemoteFiles? _browser;
  String _path = '/';
  List<RemoteEntry> _entries = const <RemoteEntry>[];
  bool _loading = true;
  String? _error;

  LocalBrowser? _local;
  String _localPath = '';

  /// The folders that last failed to open, which Try Again tries again
  /// (the path shown stays the last one that opened).
  String? _failedPath;
  String? _localFailedPath;
  List<RemoteEntry> _localEntries = const <RemoteEntry>[];
  bool _localLoading = false;
  String? _localError;

  final List<_Transfer> _transfers = <_Transfer>[];

  /// Files waiting for a folder to be picked for them (Send Here).
  List<XFile> _waiting = const <XFile>[];

  /// Uploads waiting their turn, each with where it goes: the folder open
  /// when it was picked (as the browser viewer and the web console), under
  /// the name settled on there. And whether one is going.
  final List<(_Transfer, XFile, String)> _queue =
      <(_Transfer, XFile, String)>[];
  bool _pumping = false;

  /// Files dragged over from this computer's desktop.
  bool _dropping = false;

  /// Leaving was asked about and agreed to (transfers stop).
  bool _leaving = false;

  /// The SSH connection is gone (it dropped, or never came up): said in
  /// place of the list with Reconnect, which signs in again and comes back
  /// to the folder that was open, as the web console's file browser does.
  bool _lost = false;

  /// A folder has opened on this connection or one before it.
  bool _opened = false;

  bool get _going => _transfers.any((t) => !t.settled);

  /// How both panes order a folder, kept as the web console keeps it.
  FileSort get _sort => FileSort.parse(AppScope.of(context).settings.filesSort);
  void _sortBy(FileSortKey key) {
    unawaited(AppScope.of(context).settings.setFilesSort(_sort.next(key).text));
    setState(() {});
  }

  bool get _phone => Platform.isAndroid || Platform.isIOS;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      unawaited(_connect());
      unawaited(_startLocal());
    });
  }

  @override
  void didUpdateWidget(FilesScreen old) {
    super.didUpdateWidget(old);
    final path = widget.initialPath;
    if (path != null && widget.pathRequest != old.pathRequest) {
      unawaited(_open(path));
    }
  }

  @override
  void dispose() {
    // Nothing carries on unseen: what's going stops (the other end drops
    // what it half wrote, a half download here goes), and the SSH
    // connection closes once they've tidied up.
    final going = _transfers.where((t) => !t.settled).toList();
    for (final t in going) {
      t.cancel.cancel();
      if (t.waiting) t.cancelled = true;
    }
    _queue.clear();
    final client = _client;
    if (client != null) unawaited(_closeWhenSettled(client, going));
    super.dispose();
  }

  static Future<void> _closeWhenSettled(
    SSHClient client,
    List<_Transfer> going,
  ) async {
    final until = DateTime.now().add(const Duration(seconds: 10));
    while (going.any((t) => !t.settled) && DateTime.now().isBefore(until)) {
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
    client.close();
  }

  /// Leaving with transfers going: asked first, as the web console asks.
  Future<void> _askToLeave() async {
    final leave = await showPsDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(ctx.l10n.filesLeaveTitle),
        content: Text(ctx.l10n.filesLeaveBody),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(ctx.l10n.commonCancel),
          ),
          FilledButton(
            style: dangerButtonStyle(ctx),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(ctx.l10n.filesLeave),
          ),
        ],
      ),
    );
    if (leave != true || !mounted) return;
    setState(() => _leaving = true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(Navigator.of(context).maybePop());
    });
  }

  // Remote ---------------------------------------------------------------------

  /// [reopen]: the folder to come back to (Reconnect).
  Future<void> _connect({String? reopen}) async {
    final session = widget.agentSession;
    if (session != null || widget.testFiles != null) {
      return _connectAgent(session ?? 0);
    }
    final client = await openSshClient(context, widget.host);
    if (!mounted) {
      client?.close();
      return;
    }
    if (client == null) {
      setState(() {
        _loading = false;
        _lost = true;
        _error = reopen == null
            ? tr.filesNotConnected
            : tr.sessionConnectionLost;
      });
      return;
    }
    try {
      final browser = SftpBrowser(await client.sftp());
      final home = await browser.home();
      if (!mounted) {
        client.close();
        return;
      }
      _client = client;
      _browser = browser;
      _lost = false;
      // Gone later (sleep, a network change, the server restarting): said,
      // with Reconnect, rather than every folder failing to open.
      unawaited(
        client.done
            .then((_) {}, onError: (_) {})
            .whenComplete(() => _connectionLost(client)),
      );
      final first = reopen ?? widget.initialPath;
      await _open(first ?? home);
      // A folder that has gone, or can't be read: home instead.
      if (_error != null && first != null && !_lost) await _open(home);
    } catch (e) {
      client.close();
      if (mounted) {
        setState(() {
          _loading = false;
          _lost = true;
          _error = tr.filesNoSftp('$e');
        });
      }
    }
  }

  /// [client]'s connection ended while this was open.
  void _connectionLost(SSHClient client) {
    if (!mounted || !identical(client, _client)) return;
    // Uploads still waiting can't go: said as failed, with why.
    for (final (transfer, _, _) in _queue) {
      transfer
        ..waiting = false
        ..error = tr.sessionConnectionLost;
    }
    _queue.clear();
    setState(() {
      _client = null;
      _browser = null;
      _lost = true;
      _loading = false;
      _failedPath = null;
      _error = tr.sessionConnectionLost;
    });
  }

  /// Reconnect: signs in again and opens the folder that was open.
  Future<void> _reconnect() async {
    setState(() {
      _error = null;
      _loading = true;
    });
    await _connect(reopen: _opened ? _path : null);
  }

  /// Over the agent session: its home, or its Downloads for files sent
  /// there, which then go.
  Future<void> _connectAgent(int session) async {
    final browser = widget.testFiles ?? AgentFiles(session);
    try {
      final start =
          widget.initialPath ??
          (widget.uploads.isEmpty
              ? await browser.home()
              : await browser.downloads());
      if (!mounted) return;
      _browser = browser;
      await _open(start);
      // The folder chosen for sending is gone: Downloads, as before it was.
      if (_error != null &&
          widget.initialPath != null &&
          widget.uploads.isNotEmpty) {
        await _open(await browser.downloads());
      }
      if (widget.uploads.isNotEmpty && _error == null) {
        if (widget.chooseFolder) {
          setState(() => _waiting = widget.uploads);
        } else {
          await _sendAll(widget.uploads);
        }
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _loading = false;
          _error = tr.filesOpenFailed(widget.initialPath ?? '~', '$e');
        });
      }
    }
  }

  Future<void> _open(String path) async {
    final browser = _browser;
    if (browser == null) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final entries = await browser.list(path);
      if (!mounted) return;
      setState(() {
        _path = path;
        _opened = true;
        _failedPath = null;
        _entries = entries;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _failedPath = path;
        _error = tr.filesOpenFailed(path, '$e');
      });
    }
  }

  // Local ----------------------------------------------------------------------

  /// A phone browses Periscope's transfer folder and no higher; a computer
  /// starts in the home folder.
  Future<void> _startLocal() async {
    final LocalBrowser local;
    if (_phone) {
      final dir = await transferFolder(AppScope.of(context).settings);
      local = LocalBrowser(start: dir.path, root: dir.path);
    } else {
      final home =
          widget.localStart ??
          Platform.environment['HOME'] ??
          Platform.environment['USERPROFILE'] ??
          (await getApplicationDocumentsDirectory()).path;
      local = LocalBrowser(start: home);
    }
    if (!mounted) return;
    _local = local;
    await _openLocal(local.start);
  }

  Future<void> _openLocal(String path) async {
    final local = _local;
    if (local == null) return;
    setState(() {
      _localLoading = true;
      _localError = null;
    });
    try {
      final entries = await local.list(path);
      if (!mounted) return;
      setState(() {
        _localPath = path;
        _localFailedPath = null;
        _localEntries = entries;
        _localLoading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _localLoading = false;
        _localFailedPath = path;
        _localError = tr.filesOpenFailed(path, '$e');
      });
    }
  }

  void _toast(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showPsSnackBar(SnackBar(content: Text(message)));
  }

  // Transfers ------------------------------------------------------------------

  _Transfer _track(String name, {required bool upload, int? total}) {
    final t = _Transfer(name: name, upload: upload, total: total);
    setState(() => _transfers.add(t));
    return t;
  }

  /// Files picked from anywhere on this device, sent to the remote folder.
  Future<void> _upload() async {
    if (_browser == null) return;
    await _sendAll(await leavingBriefly(openFiles));
  }

  /// The names in the remote [folder] as it is now (asked again: the list
  /// on screen may be old), with what's already on its way there, for
  /// telling what a file sent there would replace.
  Future<FolderNames> _namesIn(String folder) async {
    var entries = folder == _path ? _entries : const <RemoteEntry>[];
    try {
      entries = await _browser!.list(folder);
    } catch (_) {
      // What's on screen will do; the upload itself says what's wrong.
    }
    final names = FolderNames(
      entries.map((e) => (e.name, e.isDirectory)),
      caseless: SftpBrowser.isWindowsPath(folder),
    );
    for (final t in _transfers) {
      if (!t.settled && t.target?.$1 == folder) names.add(t.target!.$2);
    }
    return names;
  }

  /// Where uploads go is settled one send at a time (a second pick, tap or
  /// drop made meanwhile waits its turn): each sees what the one before it
  /// put on its way, so the same new name sent twice is asked about, and
  /// only one question is ever open.
  Future<void> _placing = Future<void>.value();
  Future<T> _oneAtATime<T>(Future<T> Function() place) {
    final placed = _placing.then((_) => place());
    _placing = placed.then<void>((_) {}, onError: (_) {});
    return placed;
  }

  /// One send's answers about names already taken: asked here, never
  /// replaced unasked.
  UploadConflicts _conflicts() => UploadConflicts(({
    required String name,
    required String other,
    required bool canReplace,
    required bool more,
  }) async {
    if (!mounted) return null;
    return askUploadConflict(
      context,
      host: widget.host.label,
      name: name,
      other: other,
      canReplace: canReplace,
      more: more,
    );
  });

  /// [files] sent to the remote folder open now, one after another: all
  /// listed at once, and a later pick waits its turn, still going to the
  /// folder open when it was picked. One that would replace a file there
  /// is asked about first (Replace, Keep Both or Skip). Said when all are
  /// through, as the web console says it.
  Future<void> _sendAll(List<XFile> files) async {
    if (_browser == null || files.isEmpty) return;
    final folder = _path;
    final pumps = <Future<void>>[];
    await _oneAtATime(() async {
      if (_browser == null || !mounted) return;
      final taken = await _namesIn(folder);
      final conflicts = _conflicts();
      for (var i = 0; i < files.length; i++) {
        final file = files[i];
        final name = await conflicts.nameFor(
          file.name,
          taken,
          more: files.skip(i + 1).any((f) => taken.has(f.name)),
        );
        if (!mounted) return;
        if (name == null) continue;
        final size = await file.length();
        if (!mounted) return;
        final transfer = _track(name, upload: true, total: size)
          ..waiting = true
          ..target = (folder, name);
        _queue.add((transfer, file, SftpBrowser.join(folder, name)));
        pumps.add(_pump());
      }
      if (conflicts.skipped > 0) _toast(tr.filesSkipped(conflicts.skipped));
    });
    await Future.wait(pumps);
  }

  /// Sends what waits in the queue, one after another, until it's empty.
  Future<void> _pump() async {
    if (_pumping) return;
    _pumping = true;
    var sent = 0;
    String? first;
    try {
      while (_queue.isNotEmpty) {
        final (transfer, file, to) = _queue.removeAt(0);
        final browser = _browser;
        if (transfer.cancel.cancelled || browser == null || !mounted) {
          transfer
            ..waiting = false
            ..cancelled = true;
          continue;
        }
        setState(() => transfer.waiting = false);
        try {
          await browser.upload(
            file.openRead(),
            to,
            size: transfer.total,
            onProgress: (n) {
              if (mounted) setState(() => transfer.done = n);
            },
            cancel: transfer.cancel,
          );
          transfer.finished = true;
          sent++;
          first ??= transfer.name;
        } catch (e) {
          transfer.ended(e);
        }
        if (mounted) setState(() {});
      }
    } finally {
      _pumping = false;
    }
    if (!mounted) return;
    _toastSent(sent, first);
    await _open(_path);
  }

  /// "report.pdf sent to Desk." or "3 files sent", as the web console.
  void _toastSent(int sent, String? first) {
    if (sent == 1 && first != null) {
      _toast(tr.filesSentTo(first, widget.host.label));
    } else if (sent > 1) {
      _toast(tr.fileClipSent(sent));
    }
  }

  /// Files dropped from this computer's desktop: sent to the folder open,
  /// as the web console's drop. A folder can't be sent as one, so it's
  /// left out, and said.
  void _dropped(DropDoneDetails details) {
    setState(() => _dropping = false);
    if (_browser == null) return;
    final files = <XFile>[];
    var folders = false;
    for (final f in details.files) {
      if (f is DropItemDirectory ||
          (f.path.isNotEmpty && FileSystemEntity.isDirectorySync(f.path))) {
        folders = true;
      } else {
        files.add(f);
      }
    }
    if (folders) _toast(tr.filesFoldersSkipped);
    unawaited(_sendAll(files));
  }

  /// On a phone without the local pane: a remote file saved to Downloads.
  Future<void> _download(RemoteEntry entry) async {
    final browser = _browser;
    if (browser == null) return;
    final transfer = _track(entry.name, upload: false, total: entry.size);
    final dir = await getTemporaryDirectory();
    final temp = File(
      '${dir.path}${Platform.pathSeparator}periscope-${DateTime.now().microsecondsSinceEpoch}',
    );
    try {
      final sink = temp.openWrite();
      try {
        await browser.download(
          entry.path,
          sink,
          onProgress: (n) {
            if (mounted) setState(() => transfer.done = n);
          },
          cancel: transfer.cancel,
        );
      } finally {
        await sink.close();
      }
      if (!mounted) return;
      final where = await keepDownload(
        temp,
        safeFileName(entry.name),
        settings: AppScope.of(context).settings,
      );
      transfer.finished = true;
      if (where != null) _toast(tr.filesSaved(where));
    } catch (e) {
      transfer.ended(e);
      if (!transfer.cancelled && !transfer.stoppedThere) {
        _toast(tr.filesDownloadFailed('$e'));
      }
    } finally {
      if (temp.existsSync()) await temp.delete();
      if (mounted) setState(() {});
    }
  }

  /// Copies a remote file into the local folder [dir], never replacing
  /// what is there. The server's name is made safe first: a name like
  /// `../x` from it must not land outside [dir].
  Future<void> _copyToLocal(RemoteEntry entry, String dir) async {
    final browser = _browser;
    final local = _local;
    if (browser == null || local == null) return;
    final name = safeFileName(entry.name);
    final target = local.join(dir, LocalBrowser.freeName(dir, name));
    final transfer = _track(entry.name, upload: false, total: entry.size);
    final file = File(target);
    try {
      final sink = file.openWrite();
      try {
        await browser.download(
          entry.path,
          sink,
          onProgress: (n) {
            if (mounted) setState(() => transfer.done = n);
          },
          cancel: transfer.cancel,
        );
      } finally {
        await sink.close();
      }
      transfer.finished = true;
    } catch (e) {
      // Stopped or failed: nothing half-written is left behind.
      transfer.ended(e);
      if (file.existsSync()) await file.delete();
    }
    if (mounted) setState(() {});
  }

  /// Copies a local file into the remote folder [dir]; the name it was
  /// sent under, null when it wasn't.
  Future<String?> _copyToRemote(RemoteEntry entry, String dir) async {
    final browser = _browser;
    if (browser == null) return null;
    // A file there by its name already (or on its way there): asked about,
    // never replaced by the tap or the drag alone.
    final transfer = await _oneAtATime(() async {
      if (_browser == null || !mounted) return null;
      final name = await _conflicts().nameFor(
        entry.name,
        await _namesIn(dir),
        more: false,
      );
      if (!mounted) return null;
      if (name == null) {
        _toast(tr.filesSkipped(1));
        return null;
      }
      return _track(name, upload: true, total: entry.size)
        ..target = (dir, name);
    });
    if (transfer == null) return null;
    final name = transfer.name;
    try {
      await browser.upload(
        _read(entry.path),
        SftpBrowser.join(dir, name),
        // Told, as every upload tells it: the computer's tray says "of N"
        // and checks all of it came.
        size: entry.size,
        onProgress: (n) {
          if (mounted) setState(() => transfer.done = n);
        },
        cancel: transfer.cancel,
      );
      transfer.finished = true;
    } catch (e) {
      transfer.ended(e);
    }
    if (mounted) setState(() {});
    return transfer.finished ? name : null;
  }

  static Stream<Uint8List> _read(String path) => File(path)
      .openRead()
      .map((chunk) => chunk is Uint8List ? chunk : Uint8List.fromList(chunk));

  /// Copies a folder with everything in it across, as one transfer: one
  /// row that counts its files ("214 of 2,000"), and one Cancel that stops
  /// all of it, not only the file going. Files that couldn't be copied are
  /// named at the end; the rest still go. Links to folders inside it are
  /// left out, since one pointing back up would never end.
  ///
  /// To this device it never replaces anything (the folder gets a number
  /// if its name is taken). To the remote it goes into a folder already
  /// there by its name, and a file that would replace one in it is asked
  /// about.
  Future<void> _copyFolder(_Side from, RemoteEntry entry, String dir) async {
    final browser = _browser;
    final local = _local;
    if (browser == null || local == null) return;
    final upload = from == _Side.local;
    final transfer = _track(entry.name, upload: upload)
      ..files = 0
      ..counting = true;
    final cancel = transfer.cancel;
    final failed = <String>[];
    final conflicts = _conflicts();
    void show() {
      if (mounted) setState(() {});
    }

    // The connection this copy began on is gone: nothing more of it can go,
    // so it stops there with the one reason, not a failure per file.
    bool gone() =>
        !identical(_browser, browser) || (_client?.isClosed ?? false);
    // The folder made on this device for a download, and how many files
    // reached it: stopped before any did, it goes again.
    String? made;
    var arrived = 0;

    try {
      // What's in it first: the folders to make and the files to copy,
      // each with where it goes.
      final folders = <String>[];
      final files = <(RemoteEntry, String)>[];
      var bytes = 0;
      Future<void> walk(RemoteEntry folder, String target, int depth) async {
        cancel.check();
        folders.add(target);
        // Made as they're found here, so each can take a free name.
        if (!upload) {
          made ??= target;
          await Directory(target).create(recursive: true);
        }
        final children = upload
            ? await local.list(folder.path)
            : await browser.list(folder.path);
        for (final child in children) {
          if (child.isDirectory) {
            if (child.isLink || depth >= 64) continue;
            await walk(
              child,
              upload
                  ? SftpBrowser.join(target, child.name)
                  : local.join(
                      target,
                      LocalBrowser.freeName(target, safeFileName(child.name)),
                    ),
              depth + 1,
            );
          } else {
            files.add((child, target));
            bytes += child.size ?? 0;
            transfer.files = files.length;
            show();
          }
        }
      }

      await walk(
        entry,
        upload
            ? SftpBrowser.join(dir, entry.name)
            : local.join(
                dir,
                LocalBrowser.freeName(dir, safeFileName(entry.name)),
              ),
        0,
      );
      transfer
        ..counting = false
        ..total = bytes;
      show();

      // The remote's folders: one already there is gone into, and what it
      // holds is asked for when a file is about to go in.
      final there = <String>{};
      if (upload) {
        for (final folder in folders) {
          cancel.check();
          try {
            await browser.mkdir(folder);
          } catch (_) {
            // Already there, if it can be listed: files go into it. If it
            // can't because the connection went, nothing more can go: the
            // copy ends here, with why. Couldn't be made (no permission),
            // its files are named among those that failed.
            try {
              await browser.list(folder);
              there.add(folder);
            } catch (_) {
              if (gone()) rethrow;
            }
          }
        }
      }
      final names = <String, FolderNames>{};
      var before = 0;
      for (var i = 0; i < files.length; i++) {
        cancel.check();
        final (child, target) = files[i];
        void progress(int n) {
          transfer.done = before + n;
          show();
        }

        if (upload) {
          var name = child.name;
          if (there.contains(target)) {
            final taken = names[target] ??= await _namesIn(target);
            final picked = await _oneAtATime(
              () => conflicts.nameFor(name, taken, more: i < files.length - 1),
            );
            cancel.check();
            if (picked != null) name = picked;
            if (picked == null) {
              before += child.size ?? 0;
              transfer
                ..done = before
                ..filesDone = i + 1;
              show();
              continue;
            }
          }
          try {
            await browser.upload(
              _read(child.path),
              SftpBrowser.join(target, name),
              size: child.size,
              onProgress: progress,
              cancel: cancel,
            );
          } on TransferStoppedThere {
            rethrow;
          } catch (e) {
            if (e is TransferCancelled || cancel.cancelled || gone()) rethrow;
            failed.add(child.name);
          }
        } else {
          final file = File(
            local.join(
              target,
              LocalBrowser.freeName(target, safeFileName(child.name)),
            ),
          );
          try {
            final sink = file.openWrite();
            try {
              await browser.download(
                child.path,
                sink,
                onProgress: progress,
                cancel: cancel,
              );
            } finally {
              await sink.close();
            }
            arrived++;
          } catch (e) {
            // Stopped or failed: nothing half-written is left behind.
            if (file.existsSync()) await file.delete();
            if (e is TransferCancelled ||
                e is TransferStoppedThere ||
                cancel.cancelled ||
                gone()) {
              rethrow;
            }
            failed.add(child.name);
          }
        }
        before += child.size ?? 0;
        transfer
          ..done = before
          ..filesDone = i + 1;
        show();
      }
      if (failed.isEmpty) {
        transfer.finished = true;
      } else {
        // Which ones, on the row (its Failed says so when pointed at) and
        // said once, since a row among many is easy to miss.
        const most = 5;
        final named = <String>[
          ...failed.take(most),
          if (failed.length > most) '…',
        ].join(', ');
        transfer
          ..partial = true
          ..error = tr.filesSomeFailed(failed.length, entry.name, named);
        _toast(transfer.error!);
      }
      final copied = files.length - failed.length - conflicts.skipped;
      if (conflicts.skipped > 0) {
        _toast(tr.filesSkipped(conflicts.skipped));
      } else if (upload && failed.isEmpty && copied > 0) {
        _toast(tr.fileClipSent(copied));
      }
    } catch (e) {
      transfer.ended(e);
      // The connection went under it: said once, in those words.
      if (transfer.error != null && gone()) {
        transfer.error = tr.sessionConnectionLost;
      }
      // A download stopped before any file arrived (while counting, say)
      // leaves no empty folders behind.
      final empty = made;
      if (!upload && arrived == 0 && empty != null) {
        try {
          await Directory(empty).delete(recursive: true);
        } catch (_) {
          // Gone already, or not ours to remove: left as it is.
        }
      }
    }
    show();
  }

  Future<void> _send(_Side from, RemoteEntry entry) async {
    if (entry.isDirectory) {
      await _copyFolder(from, entry, from == _Side.remote ? _localPath : _path);
      if (!mounted) return;
      await (from == _Side.remote ? _openLocal(_localPath) : _open(_path));
    } else if (from == _Side.remote) {
      await _copyToLocal(entry, _localPath);
      await _openLocal(_localPath);
    } else {
      final sent = await _copyToRemote(entry, _path);
      if (!mounted) return;
      if (sent != null) _toastSent(1, sent);
      await _open(_path);
    }
  }

  /// Files picked on the phone, copied into the local pane's folder.
  Future<void> _addLocal() async {
    final picked = await leavingBriefly(openFiles);
    final local = _local;
    if (picked.isEmpty || local == null) return;
    for (final f in picked) {
      await f.saveTo(
        local.join(
          _localPath,
          LocalBrowser.freeName(_localPath, safeFileName(f.name)),
        ),
      );
    }
    await _openLocal(_localPath);
  }

  Future<void> _saveLocalToDownloads(RemoteEntry entry) async {
    // saveDownload moves what it is given; the copy here stays.
    final temp = await File(entry.path).copy(
      '${(await getTemporaryDirectory()).path}${Platform.pathSeparator}${entry.name}',
    );
    final where = await saveDownload(temp, entry.name);
    if (where != null) _toast(tr.filesSaved(where));
  }

  // Dialogs and actions --------------------------------------------------------

  /// [taken]: the names already in the folder; one of them is refused in
  /// the dialog (a rename onto it would replace that file, or fail in the
  /// server's own words), as the web console and the viewer refuse it.
  Future<String?> _askName({
    required String title,
    required String initial,
    required String confirm,
    required FolderNames taken,
  }) => showPsDialog<String>(
    context: context,
    builder: (_) => _NameDialog(
      title: title,
      initial: initial,
      confirm: confirm,
      taken: taken,
    ),
  );

  /// The names listed on [side] now.
  FolderNames _shownNames(_Side side) => FolderNames(
    (side == _Side.remote ? _entries : _localEntries).map(
      (e) => (e.name, e.isDirectory),
    ),
    caseless: side == _Side.remote
        ? SftpBrowser.isWindowsPath(_path)
        : LocalBrowser.caseless,
  );

  Future<void> _newFolder(_Side side) async {
    final name = await _askName(
      title: context.l10n.filesNewFolder,
      initial: '',
      confirm: context.l10n.filesCreate,
      taken: _shownNames(side),
    );
    if (name == null) return;
    try {
      if (side == _Side.remote) {
        await _browser?.mkdir(SftpBrowser.join(_path, name));
        await _open(_path);
      } else {
        final local = _local;
        if (local == null) return;
        await local.mkdir(local.join(_localPath, name));
        await _openLocal(_localPath);
      }
    } catch (e) {
      _toast(tr.filesMkdirFailed('$e'));
    }
  }

  Future<bool> _confirmDelete(RemoteEntry entry, String where) async {
    final go = await showPsDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(
          entry.isDirectory
              ? context.l10n.filesDeleteFolderTitle
              : context.l10n.filesDeleteFileTitle,
        ),
        content: Text(
          entry.isDirectory && !entry.isLink
              ? context.l10n.filesDeleteFolderBody(entry.name, where)
              : context.l10n.filesDeleteFileBody(entry.name, where),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(context.l10n.commonCancel),
          ),
          FilledButton(
            style: dangerButtonStyle(ctx),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(context.l10n.commonDelete),
          ),
        ],
      ),
    );
    return go == true;
  }

  Future<void> _act(_Side side, RemoteEntry entry, _EntryAction action) async {
    final browser = _browser;
    final local = _local;
    switch (action) {
      case _EntryAction.download:
        if (_twoPane) {
          await _send(_Side.remote, entry);
        } else {
          await _download(entry);
        }
      case _EntryAction.upload:
        await _send(_Side.local, entry);
      case _EntryAction.open:
        await launchUrl(Uri.file(entry.path));
      case _EntryAction.saveToDownloads:
        await _saveLocalToDownloads(entry);
      case _EntryAction.rename:
        final name = await _askName(
          title: context.l10n.filesRename,
          initial: entry.name,
          confirm: context.l10n.filesRename,
          taken: _shownNames(side),
        );
        if (name == null || name == entry.name) return;
        try {
          if (side == _Side.remote && browser != null) {
            await browser.rename(entry.path, SftpBrowser.join(_path, name));
            await _open(_path);
          } else if (local != null) {
            await local.rename(entry.path, local.join(_localPath, name));
            await _openLocal(_localPath);
          }
        } on NameTaken {
          _toast(tr.filesNameTaken);
        } catch (e) {
          _toast(tr.filesRenameFailed('$e'));
        }
      case _EntryAction.delete:
        final where = side == _Side.remote
            ? widget.host.label
            : context.l10n.filesThisDevice;
        if (!await _confirmDelete(entry, where)) return;
        try {
          if (side == _Side.remote && browser != null) {
            await browser.delete(entry);
            await _open(_path);
          } else if (local != null) {
            await local.delete(entry);
            await _openLocal(_localPath);
          }
          // Said, as the web console's file browser says it.
          _toast(tr.computersHostDeleted(entry.name));
        } catch (e) {
          _toast(tr.filesDeleteFailed('$e'));
        }
    }
  }

  List<_EntryAction> _actionsFor(_Side side, RemoteEntry e) {
    if (side == _Side.remote) {
      return <_EntryAction>[
        if (!e.isDirectory || _twoPane) _EntryAction.download,
        _EntryAction.rename,
        _EntryAction.delete,
      ];
    }
    return <_EntryAction>[
      _EntryAction.upload,
      if (!e.isDirectory && !_phone) _EntryAction.open,
      if (!e.isDirectory && Platform.isAndroid) _EntryAction.saveToDownloads,
      _EntryAction.rename,
      _EntryAction.delete,
    ];
  }

  String _actionLabel(_EntryAction a) {
    final l = context.l10n;
    return switch (a) {
      _EntryAction.download =>
        _twoPane ? l.filesCopyHere(_localName) : l.filesDownload,
      _EntryAction.upload => l.filesCopyHere(widget.host.label),
      _EntryAction.open => l.filesOpen,
      _EntryAction.saveToDownloads => l.filesSaveToDownloads,
      _EntryAction.rename => l.filesRename,
      _EntryAction.delete => l.commonDelete,
    };
  }

  String get _localName =>
      _phone ? context.l10n.filesThisPhone : context.l10n.filesThisComputer;

  // Layout ---------------------------------------------------------------------

  bool _twoPane = false;

  @override
  Widget build(BuildContext context) {
    final ready = _browser != null;
    return LayoutBuilder(
      builder: (context, constraints) {
        _twoPane = constraints.maxWidth >= _twoPaneWidth;
        final remoteAtRoot = SftpBrowser.atTop(_path);
        final localAtRoot = _local?.isRoot(_localPath) ?? true;
        return PopScope(
          // Back goes up a directory before it leaves the screen, as in any
          // file manager. A tab in the background must not swallow back
          // presses meant for the one in front.
          // And never a trap: when the way up is itself what wouldn't open,
          // back leaves rather than trying it again; when a folder below this
          // one didn't open, back just clears that and stays.
          // Transfers going: leaving is asked about first (they stop).
          canPop:
              !isSessionVisible(context) ||
              ((!_going || _leaving) &&
                  (remoteAtRoot ||
                      !ready ||
                      (_failedPath != null &&
                          _failedPath == SftpBrowser.parent(_path)))),
          onPopInvokedWithResult: (didPop, _) {
            if (didPop) return;
            final leavingNow =
                remoteAtRoot ||
                !ready ||
                (_failedPath != null &&
                    _failedPath == SftpBrowser.parent(_path));
            if (leavingNow && _going && !_leaving) {
              unawaited(_askToLeave());
              return;
            }
            final up = SftpBrowser.parent(_path);
            if (_failedPath != null && _failedPath != up) {
              setState(() {
                _failedPath = null;
                _error = null;
              });
            } else {
              unawaited(_open(up));
            }
          },
          child: Scaffold(
            appBar: AppBar(
              title: Text(
                context.l10n.filesTitle(widget.host.label),
                overflow: TextOverflow.ellipsis,
              ),
              // A phone: where it is, as steps that open, under the title,
              // with Sort at its end (a wide pane has them in its header).
              bottom: _twoPane
                  ? null
                  : PreferredSize(
                      preferredSize: const Size.fromHeight(40),
                      child: Padding(
                        padding: const EdgeInsets.only(
                          left: Tk.s3,
                          right: Tk.s1,
                        ),
                        child: Row(
                          children: <Widget>[
                            Expanded(
                              child: _Breadcrumbs(path: _path, onOpen: _open),
                            ),
                            _SortButton(sort: _sort, onSort: _sortBy),
                          ],
                        ),
                      ),
                    ),
              actions: <Widget>[
                // Two panes: the host's buttons are on its pane.
                if (!_twoPane) ...<Widget>[
                  IconButton(
                    tooltip: context.l10n.filesUpload,
                    icon: const Icon(PsIcons.uploadSimple),
                    onPressed: ready ? _upload : null,
                  ),
                  IconButton(
                    tooltip: context.l10n.filesNewFolder,
                    icon: const Icon(PsIcons.folderPlus),
                    onPressed: ready ? () => _newFolder(_Side.remote) : null,
                  ),
                  IconButton(
                    tooltip: context.l10n.filesRefresh,
                    icon: const Icon(PsIcons.arrowClockwise),
                    onPressed: ready ? () => _open(_path) : null,
                  ),
                ],
                // A computer with Periscope Agent: Send Files can go to the
                // folder open here, from now on.
                if (widget.agentSession != null && ready)
                  PopupMenuButton<void>(
                    popUpAnimationStyle: AnimationStyle.noAnimation,
                    icon: const Icon(PsIcons.dotsThreeVertical),
                    tooltip: context.l10n.commonMore,
                    itemBuilder: (context) {
                      final settings = AppScope.of(context).settings;
                      final chosen = settings.sendFolderFor(widget.host.id);
                      return <PopupMenuEntry<void>>[
                        CheckedPopupMenuItem<void>(
                          checked: chosen == _path,
                          onTap: () => unawaited(
                            settings.setSendFolder(
                              widget.host.id,
                              chosen == _path ? null : _path,
                            ),
                          ),
                          child: Text(context.l10n.filesSendHereByDefault),
                        ),
                      ];
                    },
                  ),
                const SizedBox(width: Tk.s1),
              ],
            ),
            body: Column(
              children: <Widget>[
                Expanded(
                  // Files dropped from this computer's desktop go to the
                  // folder open on the remote, as the web console's drop.
                  child: DropTarget(
                    enable: !_phone && ready,
                    onDragEntered: (_) => setState(() => _dropping = true),
                    onDragExited: (_) => setState(() => _dropping = false),
                    onDragDone: _dropped,
                    child: Stack(
                      children: <Widget>[
                        Positioned.fill(
                          child: _panes(constraints, localAtRoot, remoteAtRoot),
                        ),
                        if (_dropping)
                          Positioned.fill(
                            child: IgnorePointer(
                              child: _DropHere(host: widget.host.label),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
                if (_waiting.isNotEmpty)
                  _PickBar(
                    text: _waiting.length == 1
                        ? context.l10n.filesChooseFolderFor(_waiting.first.name)
                        : context.l10n.filesChooseFolderForMany(
                            _waiting.length,
                          ),
                    onCancel: () => setState(() => _waiting = const <XFile>[]),
                    onSend: () {
                      final files = _waiting;
                      setState(() => _waiting = const <XFile>[]);
                      unawaited(_sendAll(files));
                    },
                  ),
                if (_transfers.isNotEmpty)
                  _TransferPanel(
                    transfers: _transfers,
                    onClear: () => setState(
                      () => _transfers.removeWhere((t) => t.settled),
                    ),
                    onCancel: (t) => setState(() {
                      t.cancel.cancel();
                      // Not started: it won't, and says Canceled now.
                      if (t.waiting) {
                        t
                          ..waiting = false
                          ..cancelled = true;
                      }
                    }),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }

  /// Both sides on a wide screen, the remote's alone on a narrow one.
  Widget _panes(
    BoxConstraints constraints,
    bool localAtRoot,
    bool remoteAtRoot,
  ) {
    final c = PsColors.of(context);
    if (!_twoPane) return _remotePane(remoteAtRoot);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        // Halves, or split on a foldable's crease.
        SizedBox(
          width: listPaneWidth(
            context,
            constraints.maxWidth,
            preferred: (constraints.maxWidth - 1) / 2,
            minDetail: 260,
          ),
          child: _localPane(localAtRoot),
        ),
        VerticalDivider(width: 1, color: c.border),
        Expanded(child: _remotePane(remoteAtRoot)),
      ],
    );
  }

  Widget _remotePane(bool atRoot) => _Pane(
    side: _Side.remote,
    title: widget.host.label,
    icon: PsIcons.monitor,
    path: _path,
    entries: _entries,
    loading: _loading,
    error: _error,
    ready: _browser != null,
    atRoot: atRoot,
    showHeader: _twoPane,
    draggable: _twoPane,
    sort: _sort,
    onSort: _sortBy,
    onUp: () => _open(SftpBrowser.parent(_path)),
    onRefresh: () => _lost ? _reconnect() : _open(_failedPath ?? _path),
    retryLabel: _lost ? context.l10n.sessionReconnect : null,
    onOpenFolder: (e) => _open(e.path),
    onOpenPath: _open,
    onFile: (e) => _twoPane ? _send(_Side.remote, e) : _download(e),
    onDrop: (d) => _send(d.side, d.entry),
    actionsFor: (e) => _actionsFor(_Side.remote, e),
    actionLabel: _actionLabel,
    onAction: (e, a) => _act(_Side.remote, e, a),
    // The web console's order: Upload Files, New Folder, Refresh.
    headerActions: <_PaneAction>[
      _PaneAction(
        context.l10n.filesUpload,
        PsIcons.uploadSimple,
        _browser == null ? null : _upload,
      ),
      _PaneAction(
        context.l10n.filesNewFolder,
        PsIcons.folderPlus,
        _browser == null ? null : () => _newFolder(_Side.remote),
      ),
      _PaneAction(
        context.l10n.filesRefresh,
        PsIcons.arrowClockwise,
        _browser == null ? null : () => _open(_path),
      ),
    ],
  );

  Widget _localPane(bool atRoot) => _Pane(
    side: _Side.local,
    title: _localName,
    icon: _phone ? PsIcons.deviceMobile : PsIcons.laptop,
    path: _localPath,
    entries: _localEntries,
    loading: _localLoading,
    error: _localError,
    ready: _local != null,
    atRoot: atRoot,
    showHeader: true,
    draggable: true,
    sort: _sort,
    onSort: _sortBy,
    onUp: () => _openLocal(_local!.parent(_localPath)),
    onRefresh: () => _openLocal(_localFailedPath ?? _localPath),
    onOpenFolder: (e) => _openLocal(e.path),
    onOpenPath: _openLocal,
    // Not above the folder this device lets it see (a phone's storage).
    canOpenPath: (path) {
      final root = _local?.root;
      return root == null || p.isWithin(root, path) || p.equals(root, path);
    },
    onFile: (e) => _send(_Side.local, e),
    onDrop: (d) => _send(d.side, d.entry),
    actionsFor: (e) => _actionsFor(_Side.local, e),
    actionLabel: _actionLabel,
    onAction: (e, a) => _act(_Side.local, e, a),
    headerActions: <_PaneAction>[
      if (_phone)
        _PaneAction(
          context.l10n.sharedAdd,
          PsIcons.uploadSimple,
          _local == null ? null : _addLocal,
        ),
      _PaneAction(
        context.l10n.filesNewFolder,
        PsIcons.folderPlus,
        _local == null ? null : () => _newFolder(_Side.local),
      ),
      _PaneAction(
        context.l10n.filesRefresh,
        PsIcons.arrowClockwise,
        _local == null ? null : () => _openLocal(_localPath),
      ),
    ],
  );
}

/// Asks for a name (a new folder's, or a new one for a file): one with a
/// path separator, or that something there already has, is said in place.
class _NameDialog extends StatefulWidget {
  const _NameDialog({
    required this.title,
    required this.initial,
    required this.confirm,
    required this.taken,
  });

  final String title;
  final String initial;
  final String confirm;
  final FolderNames taken;

  @override
  State<_NameDialog> createState() => _NameDialogState();
}

class _NameDialogState extends State<_NameDialog> {
  // Its own, let go of with the dialog: one disposed as the dialog closed
  // was still in use while it faded out.
  late final TextEditingController _name = TextEditingController(
    text: widget.initial,
  );
  String? _problem;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _submit() {
    final v = _name.text.trim();
    if (v.isEmpty) return;
    // A path separator: said, as the web console says it.
    if (nameHasSeparator(v)) {
      setState(() => _problem = context.l10n.filesNameNoSlash);
      return;
    }
    if (widget.taken.takenBy(
      v,
      renaming: widget.initial.isEmpty ? null : widget.initial,
    )) {
      setState(() => _problem = context.l10n.filesNameTaken);
      return;
    }
    Navigator.of(context).pop(v);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.title),
      content: TextField(
        controller: _name,
        autofocus: true,
        decoration: InputDecoration(
          labelText: context.l10n.filesName,
          errorText: _problem,
        ),
        onChanged: (_) {
          if (_problem != null) setState(() => _problem = null);
        },
        onSubmitted: (_) => _submit(),
      ),
      actions: <Widget>[
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(context.l10n.commonCancel),
        ),
        FilledButton(onPressed: _submit, child: Text(widget.confirm)),
      ],
    );
  }
}

/// One side's list: a header naming it (two-pane only), Up, then its
/// folders and files. Takes drops from the other side.
///
/// Where there's room (from [_columnsFrom] wide), a row is one line of
/// columns (Name, Size, Modified) sorted by a click on a column's name; a
/// narrower one has two lines, the details under the name, and Sort in its
/// header. The web console's and the viewer's are the same (file-rows).
class _Pane extends StatelessWidget {
  const _Pane({
    required this.side,
    required this.title,
    required this.icon,
    required this.path,
    required this.entries,
    required this.loading,
    required this.error,
    required this.ready,
    required this.atRoot,
    required this.showHeader,
    required this.draggable,
    required this.sort,
    required this.onSort,
    required this.onUp,
    required this.onRefresh,
    this.retryLabel,
    required this.onOpenFolder,
    required this.onOpenPath,
    this.canOpenPath,
    required this.onFile,
    required this.onDrop,
    required this.actionsFor,
    required this.actionLabel,
    required this.onAction,
    required this.headerActions,
  });

  final _Side side;
  final String title;
  final IconData icon;
  final String path;
  final List<RemoteEntry> entries;
  final bool loading;
  final String? error;
  final bool ready;
  final bool atRoot;
  final bool showHeader;
  final bool draggable;
  final FileSort sort;
  final void Function(FileSortKey) onSort;
  final VoidCallback onUp;
  final Future<void> Function() onRefresh;

  /// What the button under an error says when it isn't Try Again
  /// (Reconnect, once the connection is gone).
  final String? retryLabel;
  final void Function(RemoteEntry) onOpenFolder;

  /// Opens a folder by its path, from a breadcrumb.
  final void Function(String) onOpenPath;

  /// Which folders a breadcrumb may open; all when null.
  final bool Function(String)? canOpenPath;
  final void Function(RemoteEntry) onFile;
  final void Function(_Dragged) onDrop;
  final List<_EntryAction> Function(RemoteEntry) actionsFor;
  final String Function(_EntryAction) actionLabel;
  final void Function(RemoteEntry, _EntryAction) onAction;

  /// The pane's buttons, labeled when [_labelsFrom] wide (else icons).
  final List<_PaneAction> headerActions;

  @override
  Widget build(BuildContext context) {
    final c = PsColors.of(context);
    final t = Theme.of(context).textTheme;
    return LayoutBuilder(
      builder: (context, box) {
        final columns = box.maxWidth >= _columnsFrom;
        final labeled = box.maxWidth >= _labelsFrom;
        return DragTarget<_Dragged>(
          onWillAcceptWithDetails: (d) => ready && d.data.side != side,
          onAcceptWithDetails: (d) => onDrop(d.data),
          builder: (context, candidates, _) => CustomPaint(
            foregroundPainter: candidates.isEmpty
                ? null
                : DashedBorderPainter(color: c.accent),
            child: ColoredBox(
              color: candidates.isEmpty
                  ? Colors.transparent
                  : c.accent.withValues(alpha: 0.08),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  if (showHeader)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(
                        Tk.s4,
                        Tk.s2,
                        Tk.s2,
                        Tk.s1,
                      ),
                      child: Row(
                        children: <Widget>[
                          Icon(icon, size: 18, color: c.accent),
                          const SizedBox(width: Tk.s2),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: <Widget>[
                                Text(
                                  title,
                                  style: t.titleSmall,
                                  overflow: TextOverflow.ellipsis,
                                ),
                                _Breadcrumbs(
                                  path: path,
                                  onOpen: onOpenPath,
                                  canOpen: canOpenPath,
                                ),
                              ],
                            ),
                          ),
                          if (!columns) _SortButton(sort: sort, onSort: onSort),
                          for (final a in headerActions)
                            labeled
                                ? Padding(
                                    padding: const EdgeInsets.only(left: Tk.s1),
                                    child: OutlinedButton.icon(
                                      onPressed: a.onPressed,
                                      icon: Icon(a.icon, size: 16),
                                      label: Text(a.label),
                                    ),
                                  )
                                : IconButton(
                                    tooltip: a.label,
                                    icon: Icon(a.icon, size: 20),
                                    onPressed: a.onPressed,
                                  ),
                        ],
                      ),
                    ),
                  if (showHeader) Divider(height: 1, color: c.border),
                  if (columns &&
                      error == null &&
                      ready &&
                      !(loading && entries.isEmpty))
                    _ColumnHeads(sort: sort, onSort: onSort),
                  // Refreshing: a thin bar over the list still shown.
                  SizedBox(
                    height: 2,
                    child: loading
                        ? const PsLoadingBar()
                        : null,
                  ),
                  Expanded(child: _list(context, columns)),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _list(BuildContext context, bool columns) {
    final c = PsColors.of(context);
    final t = Theme.of(context).textTheme;
    final l = context.l10n;
    final error = this.error;
    if (error != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(Tk.s5),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Icon(
                retryLabel == null ? PsIcons.folderDashed : PsIcons.plugs,
                size: 36,
                color: c.textFaint,
              ),
              const SizedBox(height: Tk.s3),
              Text(
                error,
                textAlign: TextAlign.center,
                style: t.bodyMedium?.copyWith(color: c.textSecondary),
              ),
              const SizedBox(height: Tk.s3),
              OutlinedButton.icon(
                onPressed: onRefresh,
                icon: const Icon(PsIcons.arrowCounterClockwise, size: 18),
                label: Text(retryLabel ?? l.commonTryAgain),
              ),
            ],
          ),
        ),
      );
    }
    // Opening: a spinner until there's a folder to show.
    if (!ready || (loading && entries.isEmpty)) {
      return const Center(child: PsSpinner());
    }
    final touch = Platform.isAndroid || Platform.isIOS;
    final rows = sortRows(entries, sort);
    return RefreshIndicator(
      onRefresh: onRefresh,
      child: ListView.builder(
        // Up one level, then the entries, or a word that there are none.
        itemCount: (rows.isEmpty ? 1 : rows.length) + (atRoot ? 0 : 1),
        itemBuilder: (context, i) {
          if (!atRoot && i == 0) {
            return _Row(
              columns: columns,
              icon: Icon(PsIcons.arrowElbowLeftUp, color: c.textSecondary),
              name: Text(
                l.filesUp,
                style: t.bodyLarge?.copyWith(color: c.textSecondary),
              ),
              onTap: onUp,
            );
          }
          if (rows.isEmpty) {
            return Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: Tk.s5,
                vertical: Tk.s7,
              ),
              child: Text(
                l.filesEmptyFolder,
                textAlign: TextAlign.center,
                style: t.bodyMedium,
              ),
            );
          }
          final e = rows[atRoot ? i : i - 1];
          String when(DateTime d) => timeAgo(d, l);
          final details = t.bodySmall?.copyWith(
            fontFeatures: const <FontFeature>[FontFeature.tabularFigures()],
          );
          final actions = actionsFor(e);
          final Widget tile = _Row(
            columns: columns,
            icon: Icon(
              e.isDirectory
                  ? (e.isLink ? PsIcons.folderStar : PsIcons.folder)
                  : fileIcon(e.name),
              color: e.isDirectory ? c.accent : c.textSecondary,
            ),
            name: Text(
              e.name,
              overflow: TextOverflow.ellipsis,
              style: t.bodyLarge,
            ),
            // "5 min ago", as the web console's list says it.
            meta: columns
                ? null
                : Text(
                    rowMeta(e, bytes: formatBytes, ago: when),
                    overflow: TextOverflow.ellipsis,
                    style: details,
                  ),
            size: columns
                ? Text(
                    e.isDirectory || e.size == null ? '' : formatBytes(e.size!),
                    textAlign: TextAlign.right,
                    style: details,
                  )
                : null,
            modified: columns
                ? Text(
                    e.modified == null ? '' : when(e.modified!),
                    overflow: TextOverflow.ellipsis,
                    style: details,
                  )
                : null,
            onTap: () => e.isDirectory ? onOpenFolder(e) : onFile(e),
            // Its menu, as the web console's: icons, Delete apart and red.
            menu: PopupMenuButton<_EntryAction>(
              popUpAnimationStyle: AnimationStyle.noAnimation,
              tooltip: l.filesActionsFor(e.name),
              icon: const Icon(PsIcons.dotsThreeVertical),
              onSelected: (a) => onAction(e, a),
              itemBuilder: (_) => <PopupMenuEntry<_EntryAction>>[
                for (final a in actions) ...<PopupMenuEntry<_EntryAction>>[
                  if (a == _EntryAction.delete) const PopupMenuDivider(),
                  PopupMenuItem(
                    value: a,
                    child: Row(
                      children: <Widget>[
                        Icon(
                          _actionIcon(a),
                          size: 20,
                          color: a == _EntryAction.delete
                              ? c.danger
                              : c.textSecondary,
                        ),
                        const SizedBox(width: Tk.s3),
                        Text(
                          actionLabel(a),
                          style: a == _EntryAction.delete
                              ? TextStyle(color: c.danger)
                              : null,
                        ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          );
          if (!draggable) return tile;
          final feedback = Material(
            color: c.surface,
            elevation: 6,
            borderRadius: BorderRadius.circular(Tk.radius),
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: Tk.s3,
                vertical: Tk.s2,
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Icon(
                    e.isDirectory ? PsIcons.folder : fileIcon(e.name),
                    size: 18,
                    color: c.accent,
                  ),
                  const SizedBox(width: Tk.s2),
                  Text(e.name, style: t.bodyLarge),
                ],
              ),
            ),
          );
          final data = _Dragged(side, e);
          final dragging = Opacity(opacity: 0.4, child: tile);
          // A touch screen needs the long press, or dragging would fight
          // scrolling.
          return touch
              ? LongPressDraggable<_Dragged>(
                  data: data,
                  feedback: feedback,
                  childWhenDragging: dragging,
                  child: tile,
                )
              : Draggable<_Dragged>(
                  data: data,
                  feedback: feedback,
                  childWhenDragging: dragging,
                  child: tile,
                );
        },
      ),
    );
  }

  static IconData _actionIcon(_EntryAction a) => switch (a) {
    _EntryAction.download => PsIcons.downloadSimple,
    _EntryAction.upload => PsIcons.uploadSimple,
    _EntryAction.open => PsIcons.arrowSquareOut,
    _EntryAction.saveToDownloads => PsIcons.downloadSimple,
    _EntryAction.rename => PsIcons.pencilSimple,
    _EntryAction.delete => PsIcons.trash,
  };
}

/// A pane's button: labeled where there's room, an icon with its name as a
/// tooltip where there isn't.
class _PaneAction {
  const _PaneAction(this.label, this.icon, this.onPressed);
  final String label;
  final IconData icon;
  final VoidCallback? onPressed;
}

/// Widths of a row's columns, the same as the web console's and the
/// viewer's.
const double _sizeColumn = 88;
const double _modifiedColumn = 120;
const double _menuColumn = 44;

/// One row of a pane: an icon and a name, then its size and when it
/// changed in columns (wide) or a line of details under the name (narrow),
/// and its menu.
class _Row extends StatelessWidget {
  const _Row({
    required this.columns,
    required this.icon,
    required this.name,
    required this.onTap,
    this.meta,
    this.size,
    this.modified,
    this.menu,
  });

  final bool columns;
  final Widget icon;
  final Widget name;
  final Widget? meta;
  final Widget? size;
  final Widget? modified;
  final Widget? menu;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = PsColors.of(context);
    return InkWell(
      onTap: onTap,
      child: Container(
        constraints: BoxConstraints(
          minHeight: columns ? 44 : (meta == null ? 52 : 60),
        ),
        padding: const EdgeInsets.only(left: Tk.s4, right: Tk.s1),
        decoration: BoxDecoration(
          border: Border(bottom: BorderSide(color: c.border, width: 0.5)),
        ),
        child: Row(
          children: <Widget>[
            IconTheme.merge(data: const IconThemeData(size: 20), child: icon),
            const SizedBox(width: Tk.s3),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  name,
                  if (meta case final m?) ...<Widget>[
                    const SizedBox(height: 2),
                    m,
                  ],
                ],
              ),
            ),
            if (columns) ...<Widget>[
              const SizedBox(width: Tk.s3),
              SizedBox(width: _sizeColumn, child: size),
              const SizedBox(width: Tk.s3),
              SizedBox(width: _modifiedColumn, child: modified),
            ],
            SizedBox(width: _menuColumn, child: menu),
          ],
        ),
      ),
    );
  }
}

/// The columns' names over a wide list, each sorting by its column when
/// clicked (again, the other way round), the one sorted by marked.
class _ColumnHeads extends StatelessWidget {
  const _ColumnHeads({required this.sort, required this.onSort});

  final FileSort sort;
  final void Function(FileSortKey) onSort;

  @override
  Widget build(BuildContext context) {
    final c = PsColors.of(context);
    final t = Theme.of(context).textTheme;
    final l = context.l10n;
    Widget head(FileSortKey key, String label, {bool end = false}) {
      final on = sort.key == key;
      return Semantics(
        sortKey: null,
        selected: on,
        child: InkWell(
          borderRadius: BorderRadius.circular(Tk.radiusSm),
          onTap: () => onSort(key),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: Tk.s2),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              mainAxisAlignment: end
                  ? MainAxisAlignment.end
                  : MainAxisAlignment.start,
              children: <Widget>[
                Text(
                  label,
                  style: t.labelMedium?.copyWith(
                    color: on ? c.textPrimary : c.textFaint,
                  ),
                ),
                if (on) ...<Widget>[
                  const SizedBox(width: 4),
                  Icon(
                    sort.ascending
                        ? PsIcons.sortAscending
                        : PsIcons.sortDescending,
                    size: 14,
                    color: c.textPrimary,
                  ),
                ],
              ],
            ),
          ),
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.only(left: Tk.s4 + 20 + Tk.s3, right: Tk.s1),
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: c.border, width: 0.5)),
      ),
      child: Row(
        children: <Widget>[
          Expanded(
            child: Align(
              alignment: Alignment.centerLeft,
              child: head(FileSortKey.name, l.filesName),
            ),
          ),
          const SizedBox(width: Tk.s3),
          SizedBox(
            width: _sizeColumn,
            child: Align(
              alignment: Alignment.centerRight,
              child: head(FileSortKey.size, l.filesSize, end: true),
            ),
          ),
          const SizedBox(width: Tk.s3),
          SizedBox(
            width: _modifiedColumn,
            child: Align(
              alignment: Alignment.centerLeft,
              child: head(FileSortKey.modified, l.filesModified),
            ),
          ),
          const SizedBox(width: _menuColumn),
        ],
      ),
    );
  }
}

/// Sort, where a list has no columns to click: Name, Size or Modified,
/// the one chosen again turning it around.
class _SortButton extends StatelessWidget {
  const _SortButton({required this.sort, required this.onSort});

  final FileSort sort;
  final void Function(FileSortKey) onSort;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    return PopupMenuButton<FileSortKey>(
      popUpAnimationStyle: AnimationStyle.noAnimation,
      tooltip: l.hostsSort,
      icon: Icon(
        sort.ascending ? PsIcons.sortAscending : PsIcons.sortDescending,
      ),
      onSelected: onSort,
      itemBuilder: (_) => <PopupMenuEntry<FileSortKey>>[
        for (final (key, label) in <(FileSortKey, String)>[
          (FileSortKey.name, l.filesName),
          (FileSortKey.size, l.filesSize),
          (FileSortKey.modified, l.filesModified),
        ])
          CheckedPopupMenuItem<FileSortKey>(
            value: key,
            checked: sort.key == key,
            child: Text(label),
          ),
      ],
    );
  }
}

/// Files waiting for a folder: the one open now, with Send Here.
class _PickBar extends StatelessWidget {
  const _PickBar({
    required this.text,
    required this.onCancel,
    required this.onSend,
  });

  final String text;
  final VoidCallback onCancel;
  final VoidCallback onSend;

  @override
  Widget build(BuildContext context) {
    final c = PsColors.of(context);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: c.surface,
        border: Border(top: BorderSide(color: c.border)),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(Tk.s4, Tk.s2, Tk.s2, Tk.s2),
          child: Row(
            children: <Widget>[
              Expanded(
                child: Text(text, maxLines: 2, overflow: TextOverflow.ellipsis),
              ),
              TextButton(
                onPressed: onCancel,
                child: Text(context.l10n.commonCancel),
              ),
              const SizedBox(width: Tk.s1),
              FilledButton(
                onPressed: onSend,
                child: Text(context.l10n.filesSendHere),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _TransferPanel extends StatelessWidget {
  const _TransferPanel({
    required this.transfers,
    required this.onClear,
    required this.onCancel,
  });

  final List<_Transfer> transfers;
  final VoidCallback onClear;
  final void Function(_Transfer) onCancel;

  @override
  Widget build(BuildContext context) {
    final c = PsColors.of(context);
    final t = Theme.of(context).textTheme;
    final settled = transfers.every((x) => x.settled);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: c.surface,
        border: Border(top: BorderSide(color: c.border)),
      ),
      child: SafeArea(
        top: false,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxHeight: 180),
          child: ListView(
            shrinkWrap: true,
            padding: const EdgeInsets.fromLTRB(Tk.s4, Tk.s2, Tk.s4, Tk.s2),
            children: <Widget>[
              Row(
                children: <Widget>[
                  Expanded(
                    child: Text(
                      context.l10n.filesTransfers,
                      style: t.labelLarge,
                    ),
                  ),
                  if (settled)
                    TextButton(
                      onPressed: onClear,
                      child: Text(context.l10n.commonClear),
                    ),
                ],
              ),
              for (final x in transfers)
                TransferRow(
                  name: x.name,
                  upload: x.upload,
                  folder: x.files != null,
                  state: x.error != null
                      ? TransferState.failed
                      : x.cancelled
                      ? TransferState.canceled
                      : x.stoppedThere
                      ? TransferState.stopped
                      : x.finished
                      ? TransferState.done
                      : x.waiting
                      ? TransferState.waiting
                      : TransferState.going,
                  done: x.done,
                  total: x.total,
                  // A folder's bar counts its files until its bytes are known.
                  progress: x.files != null && x.total == 0
                      ? (x.files == 0
                            ? (x.finished ? 1.0 : 0.0)
                            : x.filesDone / x.files!)
                      : null,
                  amount: x.error != null && !x.partial
                      ? null
                      : x.counting
                      ? context.l10n.filesCounting
                      : x.files != null
                      ? context.l10n.filesCountOf(
                          formatCount(x.filesDone, context.l10n),
                          formatCount(x.files!, context.l10n),
                        )
                      : null,
                  // Who stopped it, or why it failed, as the browser's row says.
                  why: x.stoppedThere
                      ? context.l10n.filesStoppedThere
                      : x.error,
                  // While it runs: stopped here, the other end told, and
                  // nothing half-written left (as in the browser).
                  onCancel: () => onCancel(x),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Over the files while some are dragged in from the desktop: "Drop to
/// send to {host}", as the web console's.
class _DropHere extends StatelessWidget {
  const _DropHere({required this.host});

  final String host;

  @override
  Widget build(BuildContext context) {
    final c = PsColors.of(context);
    return CustomPaint(
      foregroundPainter: DashedBorderPainter(color: c.accent),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: c.surface.withValues(alpha: 0.88),
          borderRadius: BorderRadius.circular(Tk.radius),
        ),
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Icon(PsIcons.uploadSimple, size: 28, color: c.accent),
              const SizedBox(height: Tk.s2),
              Text(
                context.l10n.filesDropHere(host),
                style: TextStyle(color: c.accent, fontWeight: FontWeight.w600),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Where a folder is, as steps back to the top that open when tapped
/// (a Windows path's too, from its drive): one line that scrolls, the
/// deepest folder in sight, small and faint with the folder open plain, as
/// the web console's and the viewer's (crumbsOf, file_rows.dart).
class _Breadcrumbs extends StatefulWidget {
  const _Breadcrumbs({required this.path, required this.onOpen, this.canOpen});

  final String path;
  final void Function(String) onOpen;

  /// Folders above what may be browsed show, but don't open.
  final bool Function(String)? canOpen;

  @override
  State<_Breadcrumbs> createState() => _BreadcrumbsState();
}

class _BreadcrumbsState extends State<_Breadcrumbs> {
  /// Longer than the line: the steps scrolled off fade at its left edge.
  bool _over = false;

  @override
  Widget build(BuildContext context) {
    final path = widget.path;
    final canOpen = widget.canOpen;
    final onOpen = widget.onOpen;
    final c = PsColors.of(context);
    final style = Theme.of(context).textTheme.bodySmall!;
    final (:sep, :crumbs) = crumbsOf(path);
    final windows = sep != '/';
    Widget crumb(Crumb step, {required bool last}) => InkWell(
      borderRadius: BorderRadius.circular(4),
      onTap: last || !(canOpen?.call(step.to) ?? true)
          ? null
          : () => onOpen(step.to),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 3, vertical: 4),
        child: Text(
          step.label,
          style: last
              ? style.copyWith(
                  color: c.textPrimary,
                  fontWeight: FontWeight.w500,
                )
              : style,
        ),
      ),
    );
    final line = NotificationListener<ScrollMetricsNotification>(
      onNotification: (n) {
        final over = n.metrics.maxScrollExtent > 0;
        if (over != _over) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) setState(() => _over = over);
          });
        }
        return false;
      },
      child: LayoutBuilder(
        builder: (context, box) => SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          // The deepest folder in sight, the rest scrolled off to the left;
          // a short path starts at the left.
          reverse: true,
          child: ConstrainedBox(
            constraints: BoxConstraints(minWidth: box.maxWidth),
            child: Row(
              children: <Widget>[
                for (var i = 0; i < crumbs.length; i++) ...<Widget>[
                  if (i > 0 && !(i == 1 && !windows))
                    Text(
                      sep,
                      style: style.copyWith(
                        color: c.textFaint.withValues(alpha: 0.7),
                      ),
                    ),
                  crumb(crumbs[i], last: i == crumbs.length - 1),
                ],
              ],
            ),
          ),
        ),
      ),
    );
    // Always the same tree, so the line keeps where it's scrolled to.
    return ShaderMask(
      shaderCallback: (r) => LinearGradient(
        colors: <Color>[
          Color(_over ? 0x00000000 : 0xFF000000),
          const Color(0xFF000000),
        ],
        stops: const <double>[0, 0.06],
      ).createShader(r),
      blendMode: BlendMode.dstIn,
      child: line,
    );
  }
}
