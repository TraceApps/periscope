import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../../../app/app_scope.dart';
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
      setState(() => _text = text);
      // Newest at the bottom, in view.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_scroll.hasClients) {
          _scroll.jumpTo(_scroll.position.maxScrollExtent);
        }
      });
    } on ServerException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  List<String> get _shown {
    final lines = (_text ?? '').split('\n').where((l) => l.isNotEmpty);
    final q = _filter.text.trim().toLowerCase();
    return q.isEmpty
        ? lines.toList()
        : lines.where((l) => l.toLowerCase().contains(q)).toList();
  }

  String get _report => '${_shown.join('\n')}\n';

  String _fileName() => '${widget.fileName()}.${widget.extension}';

  Future<void> _copy() async {
    final messenger = ScaffoldMessenger.of(context);
    final l = context.l10n;
    await Clipboard.setData(ClipboardData(text: _report));
    messenger.showSnackBar(SnackBar(content: Text(l.serverLogCopied)));
  }

  Future<void> _share() async {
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
                          onChanged: (_) => setState(() {}),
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
      child: Scrollbar(
        controller: _scroll,
        child: SingleChildScrollView(
          controller: _scroll,
          padding: const EdgeInsets.symmetric(
            horizontal: Tk.s3,
            vertical: Tk.s3,
          ),
          child: SizedBox(
            width: double.infinity,
            child: shown.isEmpty
                ? Text(
                    _filter.text.trim().isNotEmpty
                        ? l.serverLogNoMatch
                        : widget.empty(_wakeOnly),
                    style: TextStyle(color: c.textFaint),
                  )
                : SelectableText(
                    shown.join('\n'),
                    style: monoStyle(context, size: 12, color: c.textPrimary),
                  ),
          ),
        ),
      ),
    );
  }
}
