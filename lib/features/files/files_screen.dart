import 'dart:async';
import 'dart:io';

import 'package:dartssh2/dartssh2.dart';
import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';

import '../../l10n/l10n.dart';
import '../../core/theme/theme.dart';
import '../../core/theme/tokens.dart';
import '../hosts/model/host.dart';
import '../sessions/session_manager.dart';
import '../terminal/ssh_connect_flow.dart';
import 'downloads.dart';
import 'sftp_browser.dart';
import '../lock/app_lock.dart';

/// Browses an SSH host's files over SFTP.
class FilesScreen extends StatefulWidget {
  const FilesScreen({
    required this.host,
    this.initialPath,
    this.pathRequest = 0,
    super.key,
  });

  final Host host;

  /// The folder to show first, instead of the home folder; see
  /// [OpenSession.path].
  final String? initialPath;
  final int pathRequest;

  @override
  State<FilesScreen> createState() => _FilesScreenState();
}

class _Transfer {
  _Transfer({required this.name, required this.upload, required this.total});

  final String name;
  final bool upload;
  final int? total;
  int done = 0;
  String? error;
  bool finished = false;
}

enum _EntryAction { download, rename, delete }

class _FilesScreenState extends State<FilesScreen> {
  SSHClient? _client;
  SftpBrowser? _browser;
  String _path = '/';
  List<RemoteEntry> _entries = const <RemoteEntry>[];
  bool _loading = true;
  String? _error;
  final List<_Transfer> _transfers = <_Transfer>[];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _connect());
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
    _client?.close();
    super.dispose();
  }

  Future<void> _connect() async {
    final client = await openSshClient(context, widget.host);
    if (!mounted) {
      client?.close();
      return;
    }
    if (client == null) {
      setState(() {
        _loading = false;
        _error = tr.filesNotConnected;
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
      await _open(widget.initialPath ?? home);
      // A folder that has gone, or can't be read: home instead.
      if (_error != null && widget.initialPath != null) await _open(home);
    } catch (e) {
      client.close();
      if (mounted) {
        setState(() {
          _loading = false;
          _error = tr.filesNoSftp('$e');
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
        _entries = entries;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = tr.filesOpenFailed(path, '$e');
      });
    }
  }

  void _toast(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _upload() async {
    final browser = _browser;
    if (browser == null) return;
    final files = await leavingBriefly(openFiles);
    for (final file in files) {
      final transfer = _Transfer(
        name: file.name,
        upload: true,
        total: await file.length(),
      );
      setState(() => _transfers.add(transfer));
      try {
        await browser.upload(
          file.openRead(),
          SftpBrowser.join(_path, file.name),
          onProgress: (n) {
            if (mounted) setState(() => transfer.done = n);
          },
        );
        transfer.finished = true;
      } catch (e) {
        transfer.error = '$e';
      }
      if (mounted) setState(() {});
    }
    if (files.isNotEmpty) await _open(_path);
  }

  Future<void> _download(RemoteEntry entry) async {
    final browser = _browser;
    if (browser == null) return;
    final transfer = _Transfer(
      name: entry.name,
      upload: false,
      total: entry.size,
    );
    setState(() => _transfers.add(transfer));
    final dir = await getTemporaryDirectory();
    final temp = File(
      '${dir.path}${Platform.pathSeparator}periscope-${DateTime.now().microsecondsSinceEpoch}',
    );
    try {
      final sink = temp.openWrite();
      await browser.download(
        entry.path,
        sink,
        onProgress: (n) {
          if (mounted) setState(() => transfer.done = n);
        },
      );
      await sink.close();
      final where = await saveDownload(temp, entry.name);
      transfer.finished = true;
      if (where != null) _toast(tr.filesSaved(where));
    } catch (e) {
      transfer.error = '$e';
      _toast(tr.filesDownloadFailed('$e'));
    } finally {
      if (temp.existsSync()) await temp.delete();
      if (mounted) setState(() {});
    }
  }

  Future<String?> _askName({
    required String title,
    required String initial,
    required String confirm,
  }) async {
    final controller = TextEditingController(text: initial);
    try {
      return await showDialog<String>(
        context: context,
        builder: (ctx) {
          void submit() {
            final v = controller.text.trim();
            if (v.isNotEmpty && !v.contains('/')) Navigator.of(ctx).pop(v);
          }

          return AlertDialog(
            title: Text(title),
            content: TextField(
              controller: controller,
              autofocus: true,
              decoration: InputDecoration(labelText: context.l10n.filesName),
              onSubmitted: (_) => submit(),
            ),
            actions: <Widget>[
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(),
                child: Text(context.l10n.commonCancel),
              ),
              FilledButton(onPressed: submit, child: Text(confirm)),
            ],
          );
        },
      );
    } finally {
      controller.dispose();
    }
  }

  Future<void> _newFolder() async {
    final name = await _askName(
      title: context.l10n.filesNewFolder,
      initial: '',
      confirm: context.l10n.filesCreate,
    );
    if (name == null) return;
    try {
      await _browser?.mkdir(SftpBrowser.join(_path, name));
      await _open(_path);
    } catch (e) {
      _toast(tr.filesMkdirFailed('$e'));
    }
  }

  Future<void> _act(RemoteEntry entry, _EntryAction action) async {
    final browser = _browser;
    if (browser == null) return;
    switch (action) {
      case _EntryAction.download:
        await _download(entry);
      case _EntryAction.rename:
        final name = await _askName(
          title: context.l10n.filesRename,
          initial: entry.name,
          confirm: context.l10n.filesRename,
        );
        if (name == null || name == entry.name) return;
        try {
          await browser.rename(entry.path, SftpBrowser.join(_path, name));
          await _open(_path);
        } catch (e) {
          _toast(tr.filesRenameFailed('$e'));
        }
      case _EntryAction.delete:
        final go = await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: Text(
              entry.isDirectory
                  ? context.l10n.filesDeleteFolderTitle
                  : context.l10n.filesDeleteFileTitle,
            ),
            content: Text(
              entry.isDirectory && !entry.isLink
                  ? context.l10n.filesDeleteFolderBody(
                      entry.name,
                      widget.host.label,
                    )
                  : context.l10n.filesDeleteFileBody(
                      entry.name,
                      widget.host.label,
                    ),
            ),
            actions: <Widget>[
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(false),
                child: Text(context.l10n.commonCancel),
              ),
              FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: PsColors.of(ctx).danger,
                ),
                onPressed: () => Navigator.of(ctx).pop(true),
                child: Text(context.l10n.commonDelete),
              ),
            ],
          ),
        );
        if (go != true) return;
        try {
          await browser.delete(entry);
          await _open(_path);
        } catch (e) {
          _toast(tr.filesDeleteFailed('$e'));
        }
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = PsColors.of(context);
    final atRoot = _path == '/';
    final ready = _browser != null;

    return PopScope(
      // Back goes up a directory before it leaves the screen, as in any file
      // manager.
      // A tab in the background must not swallow back presses meant for
      // the one in front.
      canPop: atRoot || !ready || !isSessionVisible(context),
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) unawaited(_open(SftpBrowser.parent(_path)));
      },
      child: Scaffold(
        appBar: AppBar(
          title: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                context.l10n.filesTitle(widget.host.label),
                overflow: TextOverflow.ellipsis,
              ),
              Text(
                _path,
                overflow: TextOverflow.ellipsis,
                style: monoStyle(context, size: 11, color: c.textFaint),
              ),
            ],
          ),
          actions: <Widget>[
            IconButton(
              tooltip: context.l10n.filesUpload,
              icon: const Icon(Icons.upload_outlined),
              onPressed: ready ? _upload : null,
            ),
            IconButton(
              tooltip: context.l10n.filesNewFolder,
              icon: const Icon(Icons.create_new_folder_outlined),
              onPressed: ready ? _newFolder : null,
            ),
            IconButton(
              tooltip: context.l10n.filesRefresh,
              icon: const Icon(Icons.refresh),
              onPressed: ready ? () => _open(_path) : null,
            ),
            const SizedBox(width: Tk.s1),
          ],
        ),
        body: Column(
          children: <Widget>[
            if (_loading) const LinearProgressIndicator(minHeight: 2),
            Expanded(child: _body(context)),
            if (_transfers.isNotEmpty)
              _TransferPanel(
                transfers: _transfers,
                onClear: () => setState(
                  () => _transfers.removeWhere(
                    (t) => t.finished || t.error != null,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _body(BuildContext context) {
    final c = PsColors.of(context);
    final t = Theme.of(context).textTheme;
    final error = _error;
    if (error != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(Tk.s5),
          child: Text(
            error,
            textAlign: TextAlign.center,
            style: t.bodyMedium?.copyWith(color: c.textSecondary),
          ),
        ),
      );
    }
    if (_browser == null) return const SizedBox.shrink();
    return RefreshIndicator(
      onRefresh: () => _open(_path),
      child: ListView.builder(
        itemCount: _entries.length + (_path == '/' ? 0 : 1),
        itemBuilder: (context, i) {
          if (_path != '/' && i == 0) {
            return ListTile(
              leading: Icon(
                Icons.drive_folder_upload_outlined,
                color: c.textSecondary,
              ),
              title: Text(context.l10n.filesUp),
              onTap: () => _open(SftpBrowser.parent(_path)),
            );
          }
          final e = _entries[_path == '/' ? i : i - 1];
          final meta = <String>[
            if (!e.isDirectory && e.size != null) formatBytes(e.size!),
            if (e.modified != null) _date(e.modified!),
          ].join('  ·  ');
          return ListTile(
            leading: Icon(
              e.isDirectory
                  ? (e.isLink
                        ? Icons.folder_special_outlined
                        : Icons.folder_outlined)
                  : _iconFor(e.name),
              color: e.isDirectory ? c.accent : c.textSecondary,
            ),
            title: Text(e.name, overflow: TextOverflow.ellipsis),
            subtitle: meta.isEmpty
                ? null
                : Text(
                    meta,
                    style: monoStyle(context, size: 11, color: c.textFaint),
                  ),
            onTap: () =>
                e.isDirectory ? _open(e.path) : _act(e, _EntryAction.download),
            trailing: PopupMenuButton<_EntryAction>(
              tooltip: context.l10n.filesActions,
              onSelected: (a) => _act(e, a),
              itemBuilder: (_) => <PopupMenuEntry<_EntryAction>>[
                if (!e.isDirectory)
                  PopupMenuItem(
                    value: _EntryAction.download,
                    child: Text(context.l10n.filesDownload),
                  ),
                PopupMenuItem(
                  value: _EntryAction.rename,
                  child: Text(context.l10n.filesRename),
                ),
                const PopupMenuDivider(),
                PopupMenuItem(
                  value: _EntryAction.delete,
                  child: Text(context.l10n.commonDelete),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  static String _date(DateTime d) {
    String two(int n) => n.toString().padLeft(2, '0');
    return '${d.year}-${two(d.month)}-${two(d.day)} ${two(d.hour)}:${two(d.minute)}';
  }

  static IconData _iconFor(String name) {
    final ext = name.contains('.') ? name.split('.').last.toLowerCase() : '';
    return switch (ext) {
      'png' ||
      'jpg' ||
      'jpeg' ||
      'gif' ||
      'webp' ||
      'svg' => Icons.image_outlined,
      'mp4' || 'mkv' || 'mov' || 'webm' => Icons.movie_outlined,
      'mp3' || 'flac' || 'ogg' || 'wav' || 'm4a' => Icons.audiotrack_outlined,
      'zip' ||
      'gz' ||
      'xz' ||
      'zst' ||
      'tar' ||
      '7z' => Icons.inventory_2_outlined,
      'sh' ||
      'py' ||
      'rs' ||
      'dart' ||
      'js' ||
      'ts' ||
      'c' ||
      'go' => Icons.code,
      'pdf' => Icons.picture_as_pdf_outlined,
      _ => Icons.insert_drive_file_outlined,
    };
  }
}

class _TransferPanel extends StatelessWidget {
  const _TransferPanel({required this.transfers, required this.onClear});

  final List<_Transfer> transfers;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    final c = PsColors.of(context);
    final t = Theme.of(context).textTheme;
    final settled = transfers.every((x) => x.finished || x.error != null);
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
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: Tk.s1),
                  child: Row(
                    children: <Widget>[
                      Icon(
                        x.error != null
                            ? Icons.error_outline
                            : x.finished
                            ? Icons.check_circle_outline
                            : (x.upload ? Icons.upload : Icons.download),
                        size: 18,
                        color: x.error != null
                            ? c.danger
                            : (x.finished ? c.reachable : c.accent),
                      ),
                      const SizedBox(width: Tk.s2),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            Text(
                              x.name,
                              overflow: TextOverflow.ellipsis,
                              style: t.bodySmall,
                            ),
                            const SizedBox(height: 2),
                            LinearProgressIndicator(
                              minHeight: 3,
                              value: x.total == null || x.total == 0
                                  ? (x.finished ? 1 : null)
                                  : (x.done / x.total!).clamp(0.0, 1.0),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: Tk.s2),
                      Text(
                        x.error != null
                            ? context.l10n.filesFailed
                            : formatBytes(x.done),
                        style: monoStyle(context, size: 11, color: c.textFaint),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
