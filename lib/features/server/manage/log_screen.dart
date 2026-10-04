import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../../../app/app_scope.dart';
import '../../../core/file_names.dart';
import '../../../core/platform/save_file.dart';
import '../../../core/theme/theme.dart';
import '../../../core/theme/tokens.dart';
import '../../../l10n/l10n.dart';
import '../../lock/app_lock.dart';
import '../periscope_server.dart';
import 'manage_common.dart';

/// A log read from the server, newest at the bottom: fetched once when it
/// opens (and again with Refresh), with a filter box, and Copy, Share or
/// Save from that same text. The Server Log and a computer's Agent Log; the
/// web console has the same (its Server Log card, and a computer's Agent
/// Log dialog).
class LogScreen extends StatefulWidget {
  const LogScreen({
    required this.title,
    required this.intro,
    required this.fetch,
    required this.fileName,
    required this.empty,
    this.wakeOnlyFilter = false,
    this.extension = 'txt',
    this.fileType,
    super.key,
  });

  final String title;
  final String intro;

  /// Reads the log (only the wakes, with [wakeOnly]).
  final Future<String> Function(bool wakeOnly) fetch;

  /// The saved file's name, without its extension.
  final String Function() fileName;

  /// What's said when there's nothing (and no filter is typed).
  final String Function(bool wakeOnly) empty;

  /// Offers Wake Only (the server's `wake:` lines).
  final bool wakeOnlyFilter;
  final String extension;
  final String? fileType;

  @override
  State<LogScreen> createState() => _LogScreenState();
}

/// A computer's agent log (its page, Diagnostics): what its agent logged in
/// the last day, fetched from it through the server while it's online.
class AgentLogScreen extends StatelessWidget {
  const AgentLogScreen({
    required this.id,
    required this.name,
    this.fetch,
    super.key,
  });

  final int id;
  final String name;

  /// Reads the log; the server's, unless a test stands in.
  final Future<String> Function()? fetch;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final server = AppScope.of(context).server;
    return LogScreen(
      title: l.agentLogTitle,
      intro: l.agentLogIntro(name),
      fetch: (_) async {
        final read = fetch;
        if (read != null) return read();
        final bytes = await server!.apiBytes('/devices/$id/logs');
        return utf8.decode(bytes, allowMalformed: true);
      },
      fileName: () =>
          '$name-periscope-agent-'
          '${DateFormat('yyyy-MM-dd').format(DateTime.now())}',
      extension: 'log',
      fileType: l.deviceLogFileType,
      empty: (_) => l.agentLogNone,
    );
  }
}

class _LogScreenState extends State<LogScreen> {
  final TextEditingController _filter = TextEditingController();
  final ScrollController _scroll = ScrollController();
  String? _text;
  // The log's lines, and the same lowered, split once per log rather
  // than on every key typed in the filter; and what the filter shows.
  List<String> _lines = const <String>[];
  List<String> _lowered = const <String>[];
  List<String> _shownLines = const <String>[];
  String _shownFor = '';
  Timer? _typing;
  String? _error;
  bool _wakeOnly = false;
  bool _busy = false;
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    unawaited(_load());
  }

  @override
  void dispose() {
    _typing?.cancel();
    _filter.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final text = await widget.fetch(_wakeOnly);
      if (!mounted) return;
      final lines = text.split('\n').where((l) => l.isNotEmpty).toList();
      setState(() {
        _text = text;
        _lines = lines;
        _lowered = <String>[for (final l in lines) l.toLowerCase()];
        _shownFor = '\u0000';
      });
      // Newest at the bottom, in view (the list starts there).
      if (_scroll.hasClients) _scroll.jumpTo(0);
    } on ServerException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  List<String> get _shown {
    final q = _filter.text.trim().toLowerCase();
    if (q != _shownFor) {
      _shownFor = q;
      _shownLines = q.isEmpty
          ? _lines
          : <String>[
              for (var i = 0; i < _lines.length; i++)
                if (_lowered[i].contains(q)) _lines[i],
            ];
    }
    return _shownLines;
  }

  String get _report => '${_shown.join('\n')}\n';

  String _fileName() => safeFileName(
    '${widget.fileName().replaceAll(RegExp(r'[/\\]'), '-')}.${widget.extension}',
  );

  /// The most a phone's clipboard takes at once (Android refuses a call
  /// over about 1 MB, and the text goes as UTF-16).
  static const _clipboardMost = 400 * 1024;

  Future<void> _copy() async {
    final messenger = ScaffoldMessenger.of(context);
    final l = context.l10n;
    var text = _report;
    var part = false;
    if ((Platform.isAndroid || Platform.isIOS) && text.length > _clipboardMost) {
      // The newest lines, from a line's start.
      final from = text.indexOf('\n', text.length - _clipboardMost);
      text = text.substring(from + 1);
      part = true;
    }
    try {
      await Clipboard.setData(ClipboardData(text: text));
      messenger.showSnackBar(
        SnackBar(
          content: Text(part ? l.serverLogCopiedPart : l.serverLogCopied),
        ),
      );
    } on PlatformException {
      messenger.showSnackBar(SnackBar(content: Text(l.serverLogCopyFailed)));
    }
  }

  Future<void> _share() async {
    final messenger = ScaffoldMessenger.of(context);
    final l = context.l10n;
    try {
      final file = File(
        '${(await getTemporaryDirectory()).path}${Platform.pathSeparator}'
        '${_fileName()}',
      );
      await file.writeAsString(_report, flush: true);
      if (!mounted) return;
      final subject = widget.title;
      await leavingBriefly(
        () => SharePlus.instance.share(
          ShareParams(
            files: <XFile>[XFile(file.path, mimeType: 'text/plain')],
            subject: subject,
          ),
        ),
      );
    } catch (_) {
      messenger.showSnackBar(SnackBar(content: Text(l.serverLogShareFailed)));
    }
  }

  Future<void> _save() async {
    final messenger = ScaffoldMessenger.of(context);
    final l = context.l10n;
    try {
      final saved = await saveFileAs(
        utf8.encode(_report),
        _fileName(),
        mime: 'text/plain',
        typeLabel: widget.fileType ?? l.diagnosticsFileType,
        extension: widget.extension,
      );
      if (saved == null) return;
      messenger.showSnackBar(SnackBar(content: Text(l.serverLogSaved(saved))));
    } catch (_) {
      messenger.showSnackBar(SnackBar(content: Text(l.serverLogSaveFailed)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final c = PsColors.of(context);
    final shown = _shown;
    final mobile = Platform.isAndroid || Platform.isIOS;
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.title),
        actions: <Widget>[
          IconButton(
            tooltip: l.serverLogRefresh,
            onPressed: _busy ? null : () => unawaited(_load()),
            icon: const Icon(Icons.refresh_rounded),
          ),
        ],
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1100),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(Tk.s4, Tk.s3, Tk.s4, Tk.s4),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  Text(
                    widget.intro,
                    style: Theme.of(context).textTheme.bodyMedium
                        ?.copyWith(color: c.textSecondary),
                  ),
                  const SizedBox(height: Tk.s4),
                  Wrap(
                    spacing: Tk.s4,
                    runSpacing: Tk.s2,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: <Widget>[
                      ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 420),
                        child: TextField(
                          controller: _filter,
                          // Filtered once typing pauses, not on every key.
                          onChanged: (_) {
                            _typing?.cancel();
                            _typing = Timer(
                              const Duration(milliseconds: 150),
                              () {
                                if (mounted) setState(() {});
                              },
                            );
                          },
                          decoration: InputDecoration(
                            prefixIcon: const Icon(Icons.search_rounded),
                            hintText: l.serverLogFilter,
                            isDense: true,
                          ),
                        ),
                      ),
                      if (widget.wakeOnlyFilter)
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: <Widget>[
                            Switch(
                              value: _wakeOnly,
                              onChanged: (v) {
                                setState(() => _wakeOnly = v);
                                unawaited(_load());
                              },
                            ),
                            const SizedBox(width: Tk.s2),
                            Text(l.serverLogWakeOnly),
                          ],
                        ),
                    ],
                  ),
                  const SizedBox(height: Tk.s3),
                  Expanded(child: _body(context, shown)),
                  if (_text != null && _error == null) ...<Widget>[
                    const SizedBox(height: Tk.s2),
                    Text(
                      l.serverLogLines(shown.length),
                      style: Theme.of(context).textTheme.bodySmall
                          ?.copyWith(color: c.textFaint),
                    ),
                  ],
                  const SizedBox(height: Tk.s3),
                  Wrap(
                    alignment: WrapAlignment.end,
                    spacing: Tk.s2,
                    runSpacing: Tk.s2,
                    children: <Widget>[
                      OutlinedButton.icon(
                        onPressed: shown.isEmpty ? null : _copy,
                        icon: const Icon(Icons.content_copy_rounded, size: 18),
                        label: Text(l.serverLogCopy),
                      ),
                      if (mobile)
                        OutlinedButton.icon(
                          onPressed: shown.isEmpty
                              ? null
                              : () => unawaited(_share()),
                          icon: const Icon(Icons.share_outlined, size: 18),
                          label: Text(l.serverLogShare),
                        ),
                      FilledButton.icon(
                        onPressed: shown.isEmpty
                            ? null
                            : () => unawaited(_save()),
                        icon: const Icon(Icons.save_alt_outlined, size: 18),
                        label: Text(l.serverLogSave),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _body(BuildContext context, List<String> shown) {
    final l = context.l10n;
    final c = PsColors.of(context);
    if (_text == null || _error != null) {
      return LoadState(error: _error, onRetry: () => unawaited(_load()));
    }
    return DecoratedBox(
      decoration: BoxDecoration(
        color: c.surfaceRaised,
        border: Border.all(color: c.border),
        borderRadius: BorderRadius.circular(Tk.radius),
      ),
      child: shown.isEmpty
          ? Padding(
              padding: const EdgeInsets.all(Tk.s3),
              child: Text(
                _filter.text.trim().isNotEmpty
                    ? l.serverLogNoMatch
                    : widget.empty(_wakeOnly),
                style: TextStyle(color: c.textFaint),
              ),
            )
          // Only the lines in view are laid out (a log can be 2 MB), newest
          // at the bottom where the list starts; still selectable.
          : SelectionArea(
              child: Scrollbar(
                controller: _scroll,
                child: ListView.builder(
                  controller: _scroll,
                  reverse: true,
                  padding: const EdgeInsets.all(Tk.s3),
                  itemCount: shown.length,
                  itemBuilder: (context, i) => Text(
                    shown[shown.length - 1 - i],
                    style: monoStyle(context, size: 12, color: c.textPrimary),
                  ),
                ),
              ),
            ),
    );
  }
}
