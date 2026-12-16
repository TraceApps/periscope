import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/theme/ps_icons.g.dart';
import '../../../core/theme/theme.dart';
import '../../../core/theme/tokens.dart';
import '../../../core/widgets/dialog_motion.dart';
import '../../../core/widgets/page_parts.dart';
import '../../../core/widgets/pill_choice.dart';
import '../../../core/widgets/spinner.dart';
import '../../../l10n/l10n.dart';
import '../periscope_server.dart';
import 'manage_common.dart';
import 'run_command.dart';

/// Run Command, as the web console's (RunCommand.svelte): a command for one
/// computer or several ([devices]: their id and name), run as the agent's
/// account or the person signed in, within a time limit; asked first when
/// it goes to more than one. Then each computer's result as it comes (the
/// server's word, every second while any runs): a summary, Stop, and each
/// one's output to read and copy; Run Again with the same command. [run]: a
/// run to show straight away (Recent Commands on a computer's page).
///
/// A panel from the bottom on a phone, a dialog wider up, as Power.
Future<void> showRunCommand(
  BuildContext context,
  PeriscopeServer server, {
  List<(int, String)> devices = const <(int, String)>[],
  int? run,
}) {
  final body = RunCommandPanel(server: server, devices: devices, run: run);
  if (MediaQuery.sizeOf(context).width < 600) {
    return showModalBottomSheet<void>(
      context: context,
      sheetAnimationStyle: psSheetStyle(context),
      isScrollControlled: true,
      showDragHandle: true,
      useSafeArea: true,
      constraints: const BoxConstraints(maxWidth: 760),
      builder: (_) => body,
    );
  }
  return showPsDialog<void>(
    context: context,
    builder: (_) => Dialog(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 760),
        child: body,
      ),
    ),
  );
}

/// The words run_command.dart names, by their keys (the web's WORDS).
String runWord(AppLocalizations l, String key, [int? n]) => switch (key) {
  'runStateRunning' => l.runStateRunning,
  'runStateDone' => l.runStateDone,
  'runStateFailed' => l.runStateFailed(n ?? 0),
  'runStateFailedPlain' => l.runStateFailedPlain,
  'runStateTimedOut' => l.runStateTimedOut,
  'runStateStopped' => l.runStateStopped,
  'runStateOffline' => l.runStateOffline,
  'runStateNotAllowed' => l.runStateNotAllowed,
  'runStateNoUser' => l.runStateNoUser,
  'runStateUpdate' => l.runStateUpdate,
  'runStateLost' => l.runStateLost,
  'runStateError' => l.runStateError,
  'runWhyOffline' => l.runWhyOffline,
  'runWhyNotAllowed' => l.runWhyNotAllowed,
  'runWhyNoUser' => l.runWhyNoUser,
  'runWhyUpdate' => l.runWhyUpdate,
  'runWhyLost' => l.runWhyLost,
  'runWhyTimedOut' => l.runWhyTimedOut,
  'runWhyStopped' => l.runWhyStopped,
  'runSummaryRunning' => l.runSummaryRunning(n ?? 0),
  'runSummaryDone' => l.runSummaryDone(n ?? 0),
  'runSummaryFailed' => l.runSummaryFailed(n ?? 0),
  'runSummaryTimedOut' => l.runSummaryTimedOut(n ?? 0),
  'runSummaryStopped' => l.runSummaryStopped(n ?? 0),
  'runSummaryLost' => l.runSummaryLost(n ?? 0),
  'runSummaryError' => l.runSummaryError(n ?? 0),
  'runSummaryOffline' => l.runSummaryOffline(n ?? 0),
  'runSummaryNotAllowed' => l.runSummaryNotAllowed(n ?? 0),
  'runSummaryNoUser' => l.runSummaryNoUser(n ?? 0),
  'runSummaryUpdate' => l.runSummaryUpdate(n ?? 0),
  'runCommandSeconds' => l.runCommandSeconds(n ?? 0),
  'runCommandMinutes' => l.runCommandMinutes(n ?? 0),
  _ => key,
};

/// A computer's state as a label.
String runStateWord(AppLocalizations l, String state, Object? exit) {
  final (key, n) = runStateLabel(state, (exit as num?)?.toInt());
  return runWord(l, key, n);
}

enum _Stage { compose, confirm, results }

class RunCommandPanel extends StatefulWidget {
  const RunCommandPanel({
    required this.server,
    this.devices = const <(int, String)>[],
    this.run,
    super.key,
  });

  final PeriscopeServer server;
  final List<(int, String)> devices;
  final int? run;

  @override
  State<RunCommandPanel> createState() => _RunCommandPanelState();
}

class _RunCommandPanelState extends State<RunCommandPanel> {
  late _Stage _stage = widget.run == null ? _Stage.compose : _Stage.results;
  late List<(int, String)> _devices = widget.devices;
  final _command = TextEditingController();
  String _runAs = 'agent';
  int _timeout = runTimeoutDefault;
  bool _busy = false;
  String? _error;
  late int? _runId = widget.run;
  Map<String, Object?>? _result;
  String? _loadError;
  final Set<int> _open = <int>{};
  bool _stopping = false;
  Timer? _poll;
  bool _shownAgain = false;

  /// The run isn't there any more (404: forgotten): no more asking.
  bool _gone = false;

  /// Each ask numbered: an answer to anything but the newest is dropped
  /// (one asked before Stop mustn't show Running again after it).
  int _asked = 0;

  @override
  void initState() {
    super.initState();
    _command.addListener(() => setState(() {}));
    if (_runId != null) {
      _shownAgain = true;
      unawaited(_load());
    }
  }

  @override
  void dispose() {
    _poll?.cancel();
    _command.dispose();
    super.dispose();
  }

  List<Map<String, Object?>> get _rows => <Map<String, Object?>>[
    for (final r in (_result?['results'] as List?) ?? const <Object?>[])
      (r as Map).cast<String, Object?>(),
  ];

  List<String> get _states => <String>[for (final r in _rows) '${r['state']}'];

  void _runKey() {
    if (!_busy) _ask();
  }

  void _ask() {
    setState(() => _error = null);
    if (_command.text.trim().isEmpty) return;
    if (runConfirm(_devices.length)) {
      setState(() => _stage = _Stage.confirm);
    } else {
      unawaited(_go());
    }
  }

  Future<void> _go() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final r =
          await widget.server.api(
                'POST',
                '/commands',
                body: <String, Object>{
                  'devices': <int>[for (final d in _devices) d.$1],
                  'command': _command.text,
                  'run_as': _runAs,
                  'timeout': _timeout,
                },
              )
              as Map;
      if (!mounted) return;
      setState(() {
        _runId = (r['id'] as num).toInt();
        _result = null;
        _gone = false;
        _open
          ..clear()
          ..addAll(_devices.length == 1 ? <int>[_devices.first.$1] : <int>[]);
        _stage = _Stage.results;
      });
      await _load();
    } on ServerException catch (e) {
      if (mounted) {
        setState(() {
          _error = e.message;
          _stage = _Stage.compose;
        });
      }
    }
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _load() async {
    final id = _runId;
    if (id == null) return;
    final ask = ++_asked;
    try {
      final r = await widget.server.api('GET', '/commands/$id') as Map;
      if (!mounted || ask != _asked) return;
      setState(() {
        _result = r.cast<String, Object?>();
        _gone = false;
        _loadError = null;
        // Shown again (Recent Commands): one computer's output open at once.
        if (_shownAgain && _open.isEmpty && _rows.length == 1) {
          _open.add((_rows.first['device']! as num).toInt());
        }
        _shownAgain = false;
      });
    } on ServerException catch (e) {
      if (!mounted || ask != _asked) return;
      setState(() {
        _gone = e.status == 404;
        _loadError = e.message;
      });
    }
    _schedule();
  }

  /// The server's word each second while anything runs, as a computer's
  /// page is kept current; not once the run isn't there any more.
  void _schedule() {
    _poll?.cancel();
    if (!mounted || _stage != _Stage.results || _gone) return;
    if (_result != null && !runGoing(_states)) return;
    _poll = Timer(const Duration(seconds: 1), () {
      final state = WidgetsBinding.instance.lifecycleState;
      if (state == null || state == AppLifecycleState.resumed) {
        unawaited(_load());
      } else {
        _schedule();
      }
    });
  }

  Future<void> _stop() async {
    setState(() => _stopping = true);
    try {
      await widget.server.api('POST', '/commands/$_runId/stop');
      await _load();
    } on ServerException catch (e) {
      if (mounted) setState(() => _loadError = e.message);
    }
    if (mounted) setState(() => _stopping = false);
  }

  /// Run Again: the same command, as the same account, on the same computers.
  void _again() {
    final r = _result!;
    _poll?.cancel();
    setState(() {
      _command.text = '${r['command']}';
      _runAs = '${r['run_as']}';
      _timeout = (r['timeout'] as num?)?.toInt() ?? runTimeoutDefault;
      _devices = <(int, String)>[
        for (final row in _rows)
          ((row['device']! as num).toInt(), '${row['name']}'),
      ];
      _stage = _Stage.compose;
    });
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final title = switch (_stage) {
      _Stage.confirm => l.runCommandConfirmTitle(_devices.length),
      _Stage.results => l.runCommandResultsTitle,
      _Stage.compose =>
        _devices.length == 1
            ? l.runCommandTitleOne(_devices.first.$2)
            : l.runCommandTitleMany(_devices.length),
    };
    final going = runGoing(_states);
    final actions = <Widget>[
      switch (_stage) {
        _Stage.compose => TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l.commonCancel),
        ),
        _Stage.confirm => TextButton(
          onPressed: () => setState(() => _stage = _Stage.compose),
          child: Text(l.commonCancel),
        ),
        _Stage.results => TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l.commonClose),
        ),
      },
      switch (_stage) {
        _Stage.compose => FilledButton.icon(
          onPressed: _busy || _command.text.trim().isEmpty ? null : _ask,
          icon: const Icon(PsIcons.codeBlock, size: 18),
          label: Text(l.runCommandRun),
        ),
        _Stage.confirm => FilledButton(
          onPressed: _busy ? null : () => unawaited(_go()),
          child: Text(l.runCommandRun),
        ),
        _Stage.results => FilledButton.icon(
          onPressed: _result == null || going ? null : _again,
          icon: const Icon(PsIcons.arrowCounterClockwise, size: 18),
          label: Text(l.runAgain),
        ),
      },
    ];
    return Padding(
      padding: EdgeInsets.only(
        bottom: MediaQuery.viewInsetsOf(context).bottom,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.fromLTRB(Tk.s5, Tk.s5, Tk.s5, Tk.s3),
            // As a dialog's title, in a sheet too (DialogTitle takes its
            // look from AlertDialog's).
            child: DefaultTextStyle.merge(
              style: Theme.of(context).dialogTheme.titleTextStyle ??
                  Theme.of(context).textTheme.titleLarge,
              child: DialogTitle(title),
            ),
          ),
          Flexible(
            child: SingleChildScrollView(
              padding: const EdgeInsets.symmetric(horizontal: Tk.s5),
              child: switch (_stage) {
                _Stage.compose => _compose(l),
                _Stage.confirm => _confirm(l),
                _Stage.results => _results(l),
              },
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(Tk.s5),
            child: Wrap(
              alignment: WrapAlignment.end,
              spacing: Tk.s3,
              runSpacing: Tk.s2,
              children: actions,
            ),
          ),
        ],
      ),
    );
  }

  Widget _label(String text) => Padding(
    padding: const EdgeInsets.only(bottom: Tk.s2),
    child: Text(text, style: Theme.of(context).textTheme.labelLarge),
  );

  Widget _hint(String text) {
    final c = PsColors.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: Tk.s2),
      child: Text(text, style: TypeRoles.meta.style(c.textFaint)),
    );
  }

  Widget _compose(AppLocalizations l) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: <Widget>[
      _label(l.runCommandField),
      // Ctrl+Enter (Cmd+Enter) runs it, as the web's; Enter is a new line.
      CallbackShortcuts(
        bindings: <ShortcutActivator, VoidCallback>{
          const SingleActivator(LogicalKeyboardKey.enter, control: true): _runKey,
          const SingleActivator(LogicalKeyboardKey.enter, meta: true): _runKey,
        },
        child: TextField(
          key: const ValueKey('run-command-field'),
          controller: _command,
          autofocus: true,
          minLines: 4,
          maxLines: 10,
          maxLength: 16384,
          buildCounter:
              (_, {required currentLength, required isFocused, maxLength}) =>
                  null,
          keyboardType: TextInputType.multiline,
          autocorrect: false,
          enableSuggestions: false,
          style: monoStyle(context, color: PsColors.of(context).textPrimary),
        ),
      ),
      _hint('${l.runCommandFieldHint} ${l.runCommandShellHint}'),
      const SizedBox(height: Tk.s4),
      _label(l.runCommandAs),
      PillChoice<String>(
        label: l.runCommandAs,
        fill: true,
        value: _runAs,
        onChanged: (v) => setState(() => _runAs = v),
        options: <PillOption<String>>[
          PillOption('agent', l.runCommandAsAgent),
          PillOption('user', l.runCommandAsUser),
        ],
      ),
      _hint(
        _runAs == 'agent' ? l.runCommandAsAgentHint : l.runCommandAsUserHint,
      ),
      const SizedBox(height: Tk.s4),
      _label(l.runCommandTimeout),
      PillChoice<int>(
        label: l.runCommandTimeout,
        fill: true,
        value: _timeout,
        onChanged: (v) => setState(() => _timeout = v),
        options: <PillOption<int>>[
          for (final s in runTimeouts)
            PillOption(s, runWord(l, runTimeoutLabel(s).$1, runTimeoutLabel(s).$2)),
        ],
      ),
      if (_error case final e?)
        Padding(
          padding: const EdgeInsets.only(top: Tk.s4),
          child: Text(
            e,
            style: TypeRoles.body.style(PsColors.of(context).danger),
          ),
        ),
    ],
  );

  Widget _confirm(AppLocalizations l) {
    final c = PsColors.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Text(l.runCommandConfirmBody),
        const SizedBox(height: Tk.s3),
        Container(
          padding: const EdgeInsets.all(Tk.s3),
          decoration: BoxDecoration(
            color: c.mono,
            borderRadius: BorderRadius.circular(Tk.radiusSm),
            border: Border.all(color: c.border),
          ),
          child: Text(
            runFirstLine(_command.text),
            style: monoStyle(context, color: c.textPrimary),
          ),
        ),
      ],
    );
  }

  Widget _results(AppLocalizations l) {
    final c = PsColors.of(context);
    final result = _result;
    if (result == null) {
      if (_loadError case final e?) {
        return LoadErrorBanner(error: e, onRetry: () => unawaited(_load()));
      }
      return const Padding(
        padding: EdgeInsets.all(Tk.s6),
        child: Center(child: PsSpinner()),
      );
    }
    final going = runGoing(_states);
    final summary = runSummary(_states).map((e) => runWord(l, e.$1, e.$2)).join(', ');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Row(
          children: <Widget>[
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    runFirstLine('${result['command']}'),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: monoStyle(context, color: c.textPrimary),
                  ),
                  const SizedBox(height: 2),
                  Semantics(
                    liveRegion: true,
                    child: Text(
                      summary,
                      style: TypeRoles.meta.style(c.textSecondary),
                    ),
                  ),
                ],
              ),
            ),
            if (going)
              TextButton.icon(
                style: TextButton.styleFrom(foregroundColor: c.danger),
                onPressed: _stopping ? null : () => unawaited(_stop()),
                icon: const Icon(PsIcons.stopCircle, size: 18),
                label: Text(l.runStop),
              ),
          ],
        ),
        const SizedBox(height: Tk.s3),
        if (_loadError case final e?)
          LoadErrorBanner(error: e, onRetry: () => unawaited(_load())),
        DecoratedBox(
          decoration: BoxDecoration(
            border: Border.all(color: c.border),
            borderRadius: BorderRadius.circular(Tk.radius),
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(Tk.radius),
            child: Column(
              children: <Widget>[
                for (final (i, r) in _rows.indexed) ...<Widget>[
                  if (i > 0) Divider(height: 1, color: c.border),
                  _row(l, r),
                ],
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _row(AppLocalizations l, Map<String, Object?> r) {
    final c = PsColors.of(context);
    final state = '${r['state']}';
    final tone = runTone(state);
    final why = runWhy(state);
    final ran = runRan(state);
    final id = (r['device']! as num).toInt();
    final open = _open.contains(id);
    final output = '${r['output'] ?? ''}';
    final narrow = MediaQuery.sizeOf(context).width < 560;
    final (Color mark, Color word) = switch (tone) {
      RunTone.ok => (c.reachable, c.textSecondary),
      RunTone.bad => (c.danger, c.danger),
      RunTone.off => (c.textFaint, c.textSecondary),
      RunTone.busy => (c.accent, c.accent),
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        InkWell(
          onTap: ran
              ? () => setState(() => open ? _open.remove(id) : _open.add(id))
              : null,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48),
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: Tk.s4,
                vertical: Tk.s2,
              ),
              child: Row(
                children: <Widget>[
                  SizedBox(
                    width: 18,
                    child: tone == RunTone.busy
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: PsSpinner(strokeWidth: 2),
                          )
                        : Icon(
                            switch (tone) {
                              RunTone.ok => PsIcons.checkCircle,
                              RunTone.bad => PsIcons.warningCircle,
                              _ => PsIcons.prohibit,
                            },
                            size: 18,
                            color: mark,
                          ),
                  ),
                  const SizedBox(width: Tk.s3),
                  // The name (and account) take the room; the state sits
                  // at the end.
                  Expanded(
                    child: Row(
                      children: <Widget>[
                        Flexible(
                          child: Text(
                            '${r['name']}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TypeRoles.name.style(c.textPrimary),
                          ),
                        ),
                        if (r['account'] case final String a when a.isNotEmpty && !narrow) ...<Widget>[
                          const SizedBox(width: Tk.s3),
                          Text(
                            l.runCommandAsAccount(a),
                            style: TypeRoles.meta.style(c.textSecondary),
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(width: Tk.s3),
                  Text(
                    runStateWord(l, state, r['exit']),
                    style: TypeRoles.meta.style(word),
                  ),
                  if (ran) ...<Widget>[
                    const SizedBox(width: Tk.s2),
                    AnimatedRotation(
                      turns: open ? 0.5 : 0,
                      duration: MediaQuery.disableAnimationsOf(context)
                          ? Duration.zero
                          : Tk.quick,
                      child: Icon(
                        PsIcons.caretDown,
                        size: 16,
                        color: c.textFaint,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
        if (why != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(
              Tk.s4 + 18 + Tk.s3,
              0,
              Tk.s4,
              Tk.s2,
            ),
            child: Text(
              runWord(l, why),
              style: TypeRoles.meta.style(c.textSecondary),
            ),
          ),
        if (ran && open)
          Padding(
            padding: const EdgeInsets.fromLTRB(Tk.s4, 0, Tk.s4, Tk.s3),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                if (output.isNotEmpty)
                  Container(
                    constraints: const BoxConstraints(maxHeight: 320),
                    decoration: BoxDecoration(
                      color: c.mono,
                      borderRadius: BorderRadius.circular(Tk.radiusSm),
                      border: Border.all(color: c.border),
                    ),
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.all(Tk.s3),
                      child: SelectableText(
                        output,
                        style: monoStyle(context, color: c.textPrimary),
                      ),
                    ),
                  )
                else
                  Text(
                    tone == RunTone.busy ? l.runOutputWaiting : l.runOutputNone,
                    style: TypeRoles.meta.style(c.textSecondary),
                  ),
                Row(
                  children: <Widget>[
                    if (r['cut'] == true)
                      Expanded(
                        child: Text(
                          l.runOutputCut,
                          style: TypeRoles.meta.style(c.textSecondary),
                        ),
                      )
                    else
                      const Spacer(),
                    if (output.isNotEmpty) CopyButton(value: output),
                  ],
                ),
              ],
            ),
          ),
      ],
    );
  }
}
