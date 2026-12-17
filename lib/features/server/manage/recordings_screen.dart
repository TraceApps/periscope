import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../app/app_scope.dart';
import '../../../core/theme/ps_icons.g.dart';
import '../../../core/theme/tokens.dart';
import '../../../core/widgets/adaptive.dart';
import '../../../core/widgets/page_parts.dart';
import '../../../core/widgets/ps_select.dart';
import '../../../core/widgets/settings_widgets.dart';
import '../../../core/widgets/spinner.dart';
import '../../../core/widgets/toast.dart';
import '../../../l10n/l10n.dart';
import '../../files/downloads.dart' show formatBytes, keepDownload;
import '../../session/session_media.dart' show recordingName;
import '../periscope_server.dart';
import 'events.dart' show eventDuration;
import 'help_reports_screen.dart' show reportWhen;
import 'manage_common.dart';
import 'recordings.dart';

/// How a recording is opened to play: the device's own video player, by a
/// link that plays it for a while without signing in. A test puts its own
/// here.
@visibleForTesting
Future<bool> Function(Uri) recordingOpener = (uri) => launchUrl(uri, mode: LaunchMode.externalApplication);

/// How a downloaded recording is kept: the Files Folder, or where the
/// person picks (Settings). A test puts its own here.
@visibleForTesting
Future<String?> Function(BuildContext, File, String) recordingKeeper = (context, temp, name) =>
    keepDownload(temp, name, settings: AppScope.of(context).settings);

/// How often a page with recordings still arriving looks again (as the
/// web's). A test makes it short.
@visibleForTesting
Duration recordingsRefresh = const Duration(seconds: 10);

/// How far a recording on its way from the computer has come, 0 to 100.
int arrivingPercent(Recording r) {
  final size = (r['size'] as num?)?.toInt() ?? 0;
  final got = (r['received'] as num?)?.toInt() ?? 0;
  if (size <= 0) return 0;
  return (got * 100 ~/ size).clamp(0, 99);
}

/// Recordings: every session recorded by its computer and kept on the
/// server, newest first, for admins and each computer's owner (the server
/// decides who sees which), as the web console's Recordings.svelte lists
/// them. Opened from Activity and from Server > Features.
class RecordingsScreen extends StatefulWidget {
  const RecordingsScreen({this.server, this.backLabel, this.device, super.key});

  /// The server (AppScope's when null).
  final PeriscopeServer? server;

  /// Where Back goes, by name ("Activity", "Server", a computer's).
  final String? backLabel;

  /// Filtered to this computer at first (from its page).
  final int? device;

  @override
  State<RecordingsScreen> createState() => _RecordingsScreenState();
}

class _RecordingsScreenState extends State<RecordingsScreen> {
  List<Recording>? _list;
  bool _more = false;
  bool _loading = false;
  String? _error;
  bool _started = false;

  /// How they're kept, as the server says: said once it has.
  int? _keepDays;
  int? _mostGb;
  bool _on = true;

  /// Some still on their way: looked at again now and then (as the web's).
  Timer? _again;
  bool _mayDelete = false;
  List<(int, String)> _computers = const <(int, String)>[];
  List<String> _people = const <String>[];
  late int? _device = widget.device;
  String? _person;

  PeriscopeServer get _server => widget.server ?? AppScope.of(context).server!;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    unawaited(_load());
  }

  @override
  void dispose() {
    _again?.cancel();
    super.dispose();
  }

  /// While any is still arriving, the list is looked at again every 10
  /// seconds, while it's the page in view, for how far along they are.
  void _watch() {
    final arriving = _list?.any((r) => r['state'] == 'arriving') ?? false;
    if (!arriving) {
      _again?.cancel();
      _again = null;
    } else {
      _again ??= Timer.periodic(recordingsRefresh, (_) {
        if (mounted && !_loading && (ModalRoute.of(context)?.isCurrent ?? true)) unawaited(_load());
      });
    }
  }

  Future<void> _load({bool append = false}) async {
    setState(() => _loading = true);
    try {
      final body = await _server.recordings(
        before: append && (_list?.isNotEmpty ?? false) ? (_list!.last['id']! as num).toInt() : null,
        device: _device,
        person: _person,
      );
      final got = <Recording>[
        for (final r in (body['recordings'] as List?) ?? const <Object?>[]) (r as Map).cast<String, Object?>(),
      ];
      if (!mounted) return;
      setState(() {
        _list = append ? <Recording>[...?_list, ...got] : got;
        _more = body['more'] == true;
        _keepDays = (body['keep_days'] as num?)?.toInt() ?? _keepDays;
        _mostGb = (body['most_gb'] as num?)?.toInt() ?? _mostGb;
        _on = body['on'] != false;
        _mayDelete = body['may_delete'] == true;
        _computers = <(int, String)>[
          for (final c in (body['computers'] as List?) ?? const <Object?>[])
            if (c is Map && c['id'] is num) ((c['id']! as num).toInt(), '${c['name'] ?? ''}'),
        ];
        _people = <String>[
          for (final p in (body['people'] as List?) ?? const <Object?>[])
            if (p is String) p,
        ];
        _error = null;
        _loading = false;
      });
      _watch();
    } on ServerException catch (e) {
      if (mounted) {
        setState(() {
          _error = e.message;
          _loading = false;
        });
      }
    }
  }

  void _filter({int? device, String? person}) {
    setState(() {
      _device = device;
      _person = person;
    });
    unawaited(_load());
  }

  Future<void> _open(Recording r) async {
    final gone = await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        builder: (_) => RecordingScreen(
          id: (r['id']! as num).toInt(),
          recording: r,
          mayDelete: _mayDelete,
          server: widget.server,
        ),
      ),
    );
    if (gone == true && mounted) {
      setState(() => _list?.removeWhere((x) => x['id'] == r['id']));
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final c = PsColors.of(context);
    final list = _list;
    final filtered = _device != null || _person != null;
    final showFilters = _computers.length > 1 || _people.length > 1 || filtered;
    return Scaffold(
      body: AdaptivePage(
        header: PageHeader(
          back: widget.backLabel == null
              ? null
              : BackLink(label: widget.backLabel!, onTap: () => Navigator.of(context).maybePop()),
          title: l.recordingsTitle,
          intro: _keepDays == null || _mostGb == null ? null : l.recordingsIntro(_keepDays!, '$_mostGb GB'),
        ),
        children: <Widget>[
          if (list == null)
            FullWidth(child: LoadState(error: _error, padded: false, onRetry: () => unawaited(_load())))
          else ...<Widget>[
            if (!_on)
              FullWidth(
                child: _Note(l.recordingsOff),
              ),
            if (showFilters)
              FullWidth(
                child: Padding(
                  padding: const EdgeInsets.only(bottom: Tk.s4),
                  child: Wrap(
                    spacing: Tk.s3,
                    runSpacing: Tk.s3,
                    children: <Widget>[
                      SizedBox(
                        width: 240,
                        child: PsSelect<int?>(
                          key: const ValueKey<String>('recordings-computer'),
                          value: _device,
                          options: <(int?, String)>[(null, l.recordingsAllComputers), ..._computers],
                          onChanged: (v) => _filter(device: v, person: _person),
                          decoration: InputDecoration(labelText: l.recordingsComputer),
                        ),
                      ),
                      SizedBox(
                        width: 240,
                        child: PsSelect<String?>(
                          key: const ValueKey<String>('recordings-person'),
                          value: _person,
                          options: <(String?, String)>[
                            (null, l.recordingsEveryone),
                            for (final p in _people) (p, p),
                          ],
                          onChanged: (v) => _filter(device: _device, person: v),
                          decoration: InputDecoration(labelText: l.recordingsPerson),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            if (_error != null)
              FullWidth(child: LoadErrorBanner(error: _error!, onRetry: () => unawaited(_load()))),
            if (list.isEmpty && filtered)
              FullWidth(
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: Tk.s4),
                  child: Text(l.recordingsNoMatch, style: TypeRoles.body.style(c.textSecondary)),
                ),
              )
            else if (list.isEmpty)
              FullWidth(
                child: EmptyCard(icon: PsIcons.videoCamera, title: l.recordingsEmptyTitle, body: l.recordingsEmptyBody),
              )
            else
              FullWidth(
                child: SettingsGroup(
                  children: <Widget>[
                    for (final r in list) _RecordingRow(r: r, onTap: () => unawaited(_open(r))),
                  ],
                ),
              ),
            if (_more)
              FullWidth(
                child: Center(
                  child: OutlinedButton(
                    onPressed: _loading ? null : () => unawaited(_load(append: true)),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        if (_loading) ...<Widget>[
                          Builder(
                            builder: (context) => SizedBox.square(
                              dimension: 16,
                              child: PsSpinner(strokeWidth: 2, color: IconTheme.of(context).color),
                            ),
                          ),
                          const SizedBox(width: Tk.s2),
                        ],
                        Text(l.activityMore),
                      ],
                    ),
                  ),
                ),
              ),
          ],
        ],
      ),
    );
  }
}

/// One recording in the list: the computer and its system, who was in it,
/// its part, how far it's come or why it was cut short, then when, how long
/// and how big (beside it on a wide page, under it on a phone), as the
/// web's row.
class _RecordingRow extends StatelessWidget {
  const _RecordingRow({required this.r, required this.onTap});

  final Recording r;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final c = PsColors.of(context);
    final empty = r['state'] == 'empty';
    final cut = recordingNoteKeys(r).isNotEmpty;
    final arriving = r['state'] == 'arriving';
    final part = (r['part'] as num?)?.toInt() ?? 1;
    final when = reportWhen(context, (r['started'] as num?)?.toInt() ?? 0);
    // How long and how big, where there's something to say (no "0 B").
    final seconds = (r['seconds'] as num?)?.toInt() ?? 0;
    final bytes = (r['size'] as num?)?.toInt() ?? 0;
    final facts = <String>[
      if (seconds > 0) eventDuration(l, seconds),
      if (bytes > 0) formatBytes(bytes),
    ].join(', ');
    final meta = TypeRoles.meta.style(c.textSecondary);
    final os = r['os'] is String ? r['os']! as String : null;
    final people = recordingPeople(l, r);
    return InkWell(
      onTap: onTap,
      child: LayoutBuilder(
        builder: (context, box) {
          final wide = box.maxWidth >= 560;
          return ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 64),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: Tk.s4, vertical: Tk.s3),
              child: Row(
                children: <Widget>[
                  Container(
                    width: 30,
                    height: 30,
                    decoration: BoxDecoration(
                      color: empty || cut ? c.dangerMuted : c.surfaceHigh,
                      borderRadius: BorderRadius.circular(Tk.radiusSm),
                    ),
                    child: Icon(
                      empty ? PsIcons.videoCameraSlash : PsIcons.videoCamera,
                      size: 17,
                      color: empty || cut ? c.danger : c.textSecondary,
                    ),
                  ),
                  const SizedBox(width: Tk.s3),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Wrap(
                          spacing: Tk.s2,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: <Widget>[
                            Text.rich(
                              TextSpan(
                                text: '${r['computer'] ?? ''}',
                                style: TypeRoles.body.style(c.textPrimary).copyWith(fontWeight: FontWeight.w600),
                                children: <InlineSpan>[
                                  if (os != null) TextSpan(text: '  $os', style: TypeRoles.meta.style(c.textFaint)),
                                ],
                              ),
                            ),
                            if (part > 1) _Pill(l.recordingPart('$part')),
                          ],
                        ),
                        if (people.isNotEmpty) Text(people, style: meta),
                        if (arriving) Text(l.recordingArriving('${arrivingPercent(r)}'), style: TypeRoles.meta.style(c.accent)),
                        for (final n in recordingNotes(l, r)) Text(n, style: TypeRoles.meta.style(c.danger)),
                        if (!wide) Text(<String>[when, if (facts.isNotEmpty) facts].join(', '), style: meta),
                      ],
                    ),
                  ),
                  if (wide) ...<Widget>[
                    const SizedBox(width: Tk.s3),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: <Widget>[
                        Text(when, style: meta.copyWith(fontFeatures: const <FontFeature>[FontFeature.tabularFigures()])),
                        if (facts.isNotEmpty) Text(facts, style: meta),
                      ],
                    ),
                  ],
                  const SizedBox(width: Tk.s2),
                  Icon(PsIcons.caretRight, size: 18, color: c.textFaint),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

/// One recording, as the web console's Recording.svelte shows it: Download
/// and (an admin) Delete at the top, what's said about it, Play (the
/// device's own player), then its facts. Gone (deleted, or past how long
/// they're kept): said so, with nothing to try again. Pops true once it's
/// deleted.
class RecordingScreen extends StatefulWidget {
  const RecordingScreen({required this.id, this.recording, this.mayDelete, this.server, super.key});

  final int id;

  /// As the list had it; looked up by [id] when null (from Activity).
  final Recording? recording;

  /// Whether this account may delete it; asked of the server when null.
  final bool? mayDelete;
  final PeriscopeServer? server;

  @override
  State<RecordingScreen> createState() => _RecordingScreenState();
}

class _RecordingScreenState extends State<RecordingScreen> {
  Recording? _r;
  late bool _mayDelete = widget.mayDelete ?? false;
  String? _error;
  bool _started = false;
  bool _notFound = false;
  bool _playing = false;
  String? _playError;
  bool _deleting = false;

  /// Still on its way: looked at again now and then (as the web's).
  Timer? _again;

  /// A download going: how far (0 to 1, null before its size is known).
  bool _downloading = false;
  double? _progress;
  bool _cancel = false;

  PeriscopeServer get _server => widget.server ?? AppScope.of(context).server!;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    _r = widget.recording;
    if (_r == null) unawaited(_find());
    _watch();
  }

  @override
  void dispose() {
    _cancel = true;
    _again?.cancel();
    super.dispose();
  }

  /// While it's arriving, it's looked at again every 10 seconds while it's
  /// the page in view, for how far along it is.
  void _watch() {
    if (_r?['state'] != 'arriving') {
      _again?.cancel();
      _again = null;
    } else {
      _again ??= Timer.periodic(recordingsRefresh, (_) {
        if (mounted && (ModalRoute.of(context)?.isCurrent ?? true)) unawaited(_find(quiet: true));
      });
    }
  }

  Future<void> _find({bool quiet = false}) async {
    if (!quiet) {
      setState(() {
        _error = null;
        _notFound = false;
      });
    }
    try {
      final hit = await _server.recording(widget.id);
      if (!mounted) return;
      setState(() {
        _r = hit;
        _mayDelete = widget.mayDelete ?? hit['may_delete'] == true;
      });
    } on ServerException catch (e) {
      if (!mounted) return;
      // Gone (deleted, or past how long they're kept): said as not found.
      setState(() {
        if (e.status == 404) {
          _notFound = true;
          _r = null;
        } else if (!quiet) {
          _error = e.message;
        }
      });
    }
    _watch();
  }

  /// Play: the server says in Activity who watched it, and gives a link
  /// the device's player opens (it works while the player keeps asking
  /// for it). Why it couldn't is said under the player, as the web's.
  Future<void> _play() async {
    final l = context.l10n;
    setState(() {
      _playing = true;
      _playError = null;
    });
    String? why;
    try {
      final link = await _server.recordingLink(widget.id);
      final opened = await recordingOpener(Uri.parse(link));
      if (!opened) why = l.recordingPlayFailed(l.recordingPlayApp);
    } on ServerException catch (e) {
      why = l.recordingPlayFailed(e.message);
    } on Object catch (e) {
      why = l.recordingPlayFailed('$e');
    }
    if (mounted) {
      setState(() {
        _playing = false;
        _playError = why;
      });
    }
  }

  Future<void> _download() async {
    final l = context.l10n;
    final messenger = ScaffoldMessenger.of(context);
    final r = _r!;
    final name = recordingName(
      '${r['computer'] ?? ''}',
      DateTime.fromMillisecondsSinceEpoch(((r['started'] as num?)?.toInt() ?? 0) * 1000),
    );
    setState(() {
      _downloading = true;
      _progress = null;
      _cancel = false;
    });
    Directory? dir;
    try {
      dir = await Directory.systemTemp.createTemp('periscope-recording');
      final temp = File('${dir.path}/$name');
      await _server.downloadRecording(
        widget.id,
        temp,
        progress: (got, total) {
          if (mounted && total > 0) setState(() => _progress = got / total);
        },
        canceled: () => _cancel,
      );
      if (!mounted) return;
      final where = await recordingKeeper(context, temp, name);
      if (where != null) messenger.toast(l.sessionRecordingSaved(where));
    } on RecordingCanceled {
      // Stopped by Cancel: nothing to say.
    } on ServerException catch (e) {
      messenger.toast(l.sessionRecordingNotSaved(e.message), error: true);
    } on Object catch (e) {
      messenger.toast(l.sessionRecordingNotSaved('$e'), error: true);
    } finally {
      if (dir != null) {
        try {
          await dir.delete(recursive: true);
        } on Object {
          // Gone already, or the system clears it.
        }
      }
      if (mounted) setState(() => _downloading = false);
    }
  }

  Future<void> _delete() async {
    final l = context.l10n;
    final r = _r!;
    final nav = Navigator.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final go = await confirmAction(
      context,
      title: l.recordingDeleteTitle,
      body: l.recordingDeleteBody('${r['computer'] ?? ''}', reportWhen(context, (r['started'] as num?)?.toInt() ?? 0)),
      action: l.recordingDelete,
    );
    if (!go || !mounted) return;
    setState(() => _deleting = true);
    try {
      await _server.deleteRecording(widget.id);
      messenger.toast(l.recordingDeleted);
      nav.pop(true);
    } on ServerException catch (e) {
      messenger.toast(e.message, error: true);
      if (mounted) setState(() => _deleting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final c = PsColors.of(context);
    final r = _r;
    final back = BackLink(label: l.recordingsTitle, onTap: () => Navigator.of(context).maybePop());
    if (r == null) {
      return Scaffold(
        body: AdaptivePage(
          header: PageHeader(back: back, title: l.recordingTitle),
          children: <Widget>[
            FullWidth(
              child: _notFound
                  ? EmptyCard(icon: PsIcons.videoCameraSlash, title: l.recordingGoneTitle, body: l.recordingGoneBody)
                  : LoadState(error: _error, padded: false, onRetry: () => unawaited(_find())),
            ),
          ],
        ),
      );
    }
    final started = (r['started'] as num?)?.toInt() ?? 0;
    final kept = r['state'] == 'kept';
    final arriving = r['state'] == 'arriving';
    final part = (r['part'] as num?)?.toInt() ?? 1;
    final people = r['people'] is List ? r['people']! as List : null;
    final unconfirmed = anyUnconfirmed(people, r['vouched'] is List ? r['vouched']! as List : null);
    // Only the facts it has (factKeys, as the web's).
    final facts = <(String, String, String?)>[
      for (final k in factKeys(r))
        switch (k) {
          'recordingPeople' => (l.recordingPeople, recordingPeople(l, r), unconfirmed ? l.recordingPeopleUnconfirmedHint : null),
          'recordingStarted' => (l.recordingStarted, reportWhen(context, started), null),
          'recordingLength' => (l.recordingLength, eventDuration(l, (r['seconds'] as num?)?.toInt() ?? 0), null),
          'recordingSize' => (l.recordingSize, formatBytes((r['size'] as num?)?.toInt() ?? 0), null),
          'recordingPicture' => (l.recordingPicture, pictureLine(l, r), null),
          _ => (l.recordingSound, r['sound'] == true ? l.recordingSoundYes : l.recordingSoundNo, null),
        },
    ];
    final busy = _playing || _downloading || _deleting;
    return Scaffold(
      body: AdaptivePage(
        header: PageHeader(
          back: back,
          title: '${r['computer'] ?? ''}',
          intro: <String>[
            '${l.recordingTitle}, ${reportWhen(context, started)}',
            if (part > 1) l.recordingPart('$part'),
          ].join(', '),
          // As the web's: Download, then Delete (danger last).
          actions: <PageAction>[
            if (kept)
              PageAction(
                icon: PsIcons.downloadSimple,
                label: l.recordingDownload,
                busy: _downloading,
                onPressed: busy ? null : () => unawaited(_download()),
              ),
            if (_mayDelete && !arriving)
              PageAction(
                icon: PsIcons.trash,
                label: l.recordingDelete,
                danger: true,
                busy: _deleting,
                onPressed: busy ? null : () => unawaited(_delete()),
              ),
          ],
        ),
        children: <Widget>[
          if (arriving) FullWidth(child: _Note(l.recordingArriving('${arrivingPercent(r)}'))),
          for (final n in recordingNotes(l, r)) FullWidth(child: _Note(n, warn: true)),
          if (_downloading)
            FullWidth(
              child: Padding(
                padding: const EdgeInsets.only(bottom: Tk.s4),
                child: Row(
                  children: <Widget>[
                    Expanded(
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(999),
                        child: LinearProgressIndicator(value: _progress, minHeight: 6),
                      ),
                    ),
                    const SizedBox(width: Tk.s3),
                    if (_progress != null)
                      Text('${((_progress ?? 0) * 100).floor()}%', style: TypeRoles.meta.style(c.textSecondary)),
                    const SizedBox(width: Tk.s2),
                    TextButton(
                      onPressed: () => setState(() => _cancel = true),
                      child: Text(l.commonCancel),
                    ),
                  ],
                ),
              ),
            ),
          if (kept)
            FullWidth(
              child: Padding(
                padding: const EdgeInsets.only(bottom: Tk.s4),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    _PlayBox(playing: _playing, onPlay: busy ? null : () => unawaited(_play())),
                    const SizedBox(height: Tk.s2),
                    Text(l.recordingPlayApp, style: TypeRoles.meta.style(c.textSecondary)),
                    if (_playError != null) ...<Widget>[
                      const SizedBox(height: Tk.s2),
                      Semantics(
                        liveRegion: true,
                        child: Text(_playError!, style: TypeRoles.body.style(c.danger)),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          FullWidth(
            child: Padding(
              padding: const EdgeInsets.only(bottom: Tk.s5),
              child: SettingsGroup(
                children: <Widget>[for (final (label, value, hint) in facts) _Fact(label, value, hint: hint)],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Play, as the web's player before it starts: a dark 16:9 box with the
/// play disc in the accent (a spinner while the link is asked for).
class _PlayBox extends StatelessWidget {
  const _PlayBox({required this.playing, required this.onPlay});

  final bool playing;
  final VoidCallback? onPlay;

  @override
  Widget build(BuildContext context) {
    final c = PsColors.of(context);
    final l = context.l10n;
    return ClipRRect(
      borderRadius: BorderRadius.circular(Tk.radius),
      child: AspectRatio(
        aspectRatio: 16 / 9,
        child: Material(
          color: Colors.black,
          child: InkWell(
            key: const ValueKey<String>('recording-play'),
            onTap: onPlay,
            child: Semantics(
              button: true,
              label: l.recordingPlay,
              excludeSemantics: true,
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: <Widget>[
                  Container(
                    width: 64,
                    height: 64,
                    decoration: BoxDecoration(color: c.accentFill, shape: BoxShape.circle),
                    alignment: Alignment.center,
                    child: playing
                        ? SizedBox.square(dimension: 26, child: PsSpinner(strokeWidth: 2.5, color: c.onAccent))
                        : Icon(PsIcons.play, size: 28, color: c.onAccent),
                  ),
                  const SizedBox(height: Tk.s2),
                  Text(
                    l.recordingPlay,
                    style: TypeRoles.body.style(Colors.white).copyWith(fontWeight: FontWeight.w600),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// What's said about a recording above it: on its way (the accent), or
/// cut short (warned).
class _Note extends StatelessWidget {
  const _Note(this.text, {this.warn = false});

  final String text;
  final bool warn;

  @override
  Widget build(BuildContext context) {
    final c = PsColors.of(context);
    return Container(
      margin: const EdgeInsets.only(bottom: Tk.s4),
      padding: const EdgeInsets.symmetric(horizontal: Tk.s4, vertical: Tk.s3),
      decoration: BoxDecoration(
        color: warn ? c.dangerMuted : c.accentMuted,
        borderRadius: BorderRadius.circular(Tk.radius),
        border: Border.all(color: c.border),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Icon(warn ? PsIcons.warning : PsIcons.info, size: 18, color: warn ? c.danger : c.accent),
          ),
          const SizedBox(width: Tk.s3),
          Expanded(child: Text(text, style: TypeRoles.body.style(c.textPrimary))),
        ],
      ),
    );
  }
}

class _Pill extends StatelessWidget {
  const _Pill(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    final c = PsColors.of(context);
    // Neutral, as the web's chip: which part it is, not a call to look.
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 1),
      decoration: BoxDecoration(color: c.surfaceHigh, borderRadius: BorderRadius.circular(999)),
      child: Text(text, style: TypeRoles.meta.style(c.textSecondary).copyWith(fontWeight: FontWeight.w600)),
    );
  }
}

/// A fact: its label, then its value (beside it on a wide page, under it
/// on a phone), as Session Reports' and the web's list.
class _Fact extends StatelessWidget {
  const _Fact(this.label, this.value, {this.hint});

  final String label;
  final String value;

  /// Said under the value (who's only the computer's word).
  final String? hint;

  @override
  Widget build(BuildContext context) {
    final c = PsColors.of(context);
    final l = Text(label, style: TypeRoles.body.style(c.textSecondary));
    final said = SelectableText(value, style: TypeRoles.body.style(c.textPrimary));
    final v = hint == null
        ? said
        : Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              said,
              const SizedBox(height: 2),
              Text(hint!, style: TypeRoles.meta.style(c.textSecondary)),
            ],
          );
    return LayoutBuilder(
      builder: (context, box) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: Tk.s4, vertical: Tk.s3),
        child: box.maxWidth < 520
            ? Column(crossAxisAlignment: CrossAxisAlignment.start, children: <Widget>[l, v])
            : Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[SizedBox(width: 180, child: l), Expanded(child: v)],
              ),
      ),
    );
  }
}

/// Recordings from [context] (Activity, Server > Features): the list, or
/// one recording when [id] is given, over the list (its back link is
/// Recordings, and goes there; the list's goes back to [backLabel]).
Future<void> openRecordings(BuildContext context, {int? id, String? backLabel, PeriscopeServer? server}) {
  final nav = Navigator.of(context);
  final list = nav.push(
    MaterialPageRoute<void>(builder: (_) => RecordingsScreen(server: server, backLabel: backLabel)),
  );
  if (id == null) return list;
  unawaited(list);
  return nav.push(MaterialPageRoute<bool>(builder: (_) => RecordingScreen(id: id, server: server)));
}
