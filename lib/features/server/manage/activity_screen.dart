import 'package:periscope/core/theme/ps_icons.g.dart';

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../../app/app_scope.dart';
import '../../../core/format.dart';
import '../../../core/theme/tokens.dart';
import '../../../core/widgets/adaptive.dart';
import '../../../core/widgets/page_parts.dart';
import '../../../core/widgets/pill_choice.dart';
import '../../../core/widgets/settings_widgets.dart';
import '../../../l10n/l10n.dart';
import '../periscope_server.dart';
import 'activity_export.dart';
import 'activity_export_dialog.dart';
import 'admin_words.dart';
import 'events.dart';
import 'help_report.dart' show hasReport;
import 'recordings.dart' show hasRecording;
import 'recordings_screen.dart' show openRecordings;
import 'help_reports_screen.dart';
import 'manage_common.dart';
import '../../../core/widgets/spinner.dart';
import '../../../core/widgets/loading_bar.dart';
import '../../../core/widgets/dialog_motion.dart';

/// What happened on the server, newest first, narrowed to a kind of thing or
/// to a name. Admins only. The same entries, worded the same, as the web
/// console's Activity page.
class ActivityScreen extends StatefulWidget {
  const ActivityScreen({this.person, this.personName, super.key});

  /// Only what this person did, from their page's See All Activity; the
  /// filter shows as a chip that clears it.
  final int? person;
  final String? personName;

  @override
  State<ActivityScreen> createState() => _ActivityScreenState();
}

const Map<String, List<String>> _filters = <String, List<String>>{
  'all': <String>[],
  'connections': <String>[
    'connect',
    'connect_failed',
    'session_start',
    'session_end',
    'session_ended',
    'session_joined',
    'control_asked',
    'control_given',
    'control_taken',
    'control_released',
    'viewer_removed',
    'help_link_made',
    'helper_invited',
    'helper_invite_used',
    'handed_over',
    'help_link_canceled',
    'help_started',
    'help_ended',
    'input_blocked',
    'input_unblocked',
    'privacy_started',
    'privacy_ended',
    'computer_locked',
    'forward_started',
    'forward_stopped',
    'recording_saved',
    'recording_missed',
    'printed',
  ],
  'sign-ins': <String>[
    'sign_in',
    'sign_in_failed',
    'sign_out',
    'device_signed_out',
    'devices_signed_out',
    'password_changed',
    'password_set',
    'password_reset',
    'email_changed',
    'two_step_on',
    'two_step_off',
    'two_step_reset',
    'recovery_codes',
    'sso_provider_added',
    'sso_provider_changed',
    'sso_provider_removed',
    'sso_linked',
    'sso_unlinked',
    'password_login_on',
    'password_login_off',
    'reset_link_emailed',
  ],
  'computers': <String>[
    'device_added',
    'device_rejoined',
    'device_removed',
    'device_left',
    'device_shared',
    'device_changed',
    'wake_sent',
    'host_wake_sent',
    'host_power',
    'computer_power',
    'computer_power_failed',
    'command_run',
    'diagnostics_on',
    'diagnostics_off',
    'connection_notices',
    'lock_on_disconnect',
    'note_left',
    'note_read',
    'logs_fetched',
    'install_link_made',
    'deploy_key_made',
    'deploy_key_revoked',
    'agent_update',
    'agent_updated',
    'agent_update_failed',
    'controller_support',
    'controller_support_done',
    'controller_support_failed',
    'display_support',
    'display_support_done',
    'display_support_failed',
    'share_link_made',
    'share_link_revoked',
    'file_downloaded',
    'file_uploaded',
    'folder_made',
    'file_renamed',
    'file_deleted',
    'recording_viewed',
    'recording_downloaded',
    'recording_deleted',
  ],
  'people': <String>[
    'setup',
    'server_renamed',
    'password_policy',
    'pictures_on',
    'pictures_off',
    'backup_made',
    'backup_schedule',
    'backup_deleted',
    'backup_downloaded',
    'backup_restored',
    'backup_token_made',
    'backup_token_off',
    'backup_pulled',
    'web_terminal_on',
    'web_terminal_off',
    'block_input_on',
    'block_input_off',
    'privacy_mode_on',
    'privacy_mode_off',
    'run_command_on',
    'run_command_off',
    'recording_on',
    'recording_off',
    'recordings_kept',
    'recordings_pruned',
    'terminal_opened',
    'files_opened',
    'remote_desktop_opened',
    'email_settings_changed',
    'email_test_sent',
    'invite_made',
    'invite_canceled',
    'person_joined',
    'person_removed',
    'role_changed',
    'reset_link_made',
    'renamed',
  ],
};

class _ActivityScreenState extends State<ActivityScreen> {
  final TextEditingController _query = TextEditingController();
  List<Map<String, Object?>>? _events;
  bool _more = false;
  bool _loading = false;
  String? _error;
  String _filter = 'all';
  Timer? _typing;
  late int? _person = widget.person;

  PeriscopeServer get _server => AppScope.of(context).server!;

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
    _query.dispose();
    super.dispose();
  }

  /// Which request is the newest: an older one that answers late (a Load
  /// More from before the filter changed) is dropped.
  int _generation = 0;

  Future<void> _load({bool append = false}) async {
    final generation = ++_generation;
    setState(() => _loading = true);
    try {
      final kinds = _filters[_filter]!;
      final q = _query.text.trim();
      final body = await _server.api(
        'GET',
        '/activity',
        query: <String, String>{
          if (kinds.isNotEmpty) 'kinds': kinds.join(','),
          if (q.isNotEmpty) 'q': q,
          if (_person != null) 'person': '$_person',
          if (append && (_events?.isNotEmpty ?? false))
            'before': '${_events!.last['id']}',
        },
      ) as Map;
      final got = <Map<String, Object?>>[
        for (final e in body['events'] as List)
          (e as Map).cast<String, Object?>(),
      ];
      if (!mounted || generation != _generation) return;
      setState(() {
        _events = append ? <Map<String, Object?>>[...?_events, ...got] : got;
        _more = body['more'] == true;
        _error = null;
        _loading = false;
      });
    } on ServerException catch (e) {
      if (mounted && generation == _generation) {
        setState(() {
          _error = e.message;
          _loading = false;
        });
      }
    }
  }

  String _label(AppLocalizations l, String key) => switch (key) {
    'connections' => l.activityConnections,
    'sign-ins' => l.activitySignIns,
    'computers' => l.activityComputers,
    'people' => l.activityPeople,
    _ => l.activityAll,
  };

  Future<void> _undo(Map<String, Object?> e) async {
    final l = context.l10n;
    // What's undone, and the change, in view before saying yes (the web's).
    final go = await showPsDialog<bool>(
      context: context,
      builder: (ctx) {
        final c = PsColors.of(ctx);
        return AlertDialog(
          title: DialogTitle(l.activityUndoTitle),
          content: DialogWidth(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  describeEvent(l, e).text,
                  style: TypeRoles.body.style(c.textPrimary),
                ),
                for (final line in diffLines(l, e))
                  Text(line, style: TypeRoles.meta.style(c.textSecondary)),
                const SizedBox(height: Tk.s3),
                Text(
                  l.activityUndoBody,
                  style: TypeRoles.body.style(c.textSecondary),
                ),
              ],
            ),
          ),
          actions: <Widget>[
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: Text(l.commonCancel),
            ),
            FilledButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              child: Text(l.activityUndo),
            ),
          ],
        );
      },
    );
    if (go != true) return;
    if (!mounted) return;
    if (await attempt(
      context,
      () => _server.api('POST', '/activity/${e['id']}/undo'),
      done: l.activityUndoneToast,
    )) {
      await _load();
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final events = _events;
    final search = TextField(
      controller: _query,
      decoration: InputDecoration(
        prefixIcon: const Icon(PsIcons.magnifyingGlass),
        hintText: l.activitySearch,
      ),
      onChanged: (_) {
        _typing?.cancel();
        _typing = Timer(
          const Duration(milliseconds: 400),
          () => unawaited(_load()),
        );
      },
    );
    final choice = PillChoice<String>(
      label: l.manageActivity,
      options: <PillOption<String>>[
        for (final key in _filters.keys) PillOption<String>(key, _label(l, key)),
      ],
      value: _filter,
      onChanged: (key) {
        setState(() => _filter = key);
        unawaited(_load());
      },
    );
    final filters = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        // The search (340 wide) and the filter on one line on a wide page,
        // as the web's; stacked on a phone, or where they don't both fit.
        LayoutBuilder(
          builder: (context, box) {
            if (box.maxWidth < pageHeaderCompactWidth) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[search, const SizedBox(height: Tk.s3), choice],
              );
            }
            return Row(
              children: <Widget>[
                SizedBox(width: 340, child: search),
                const SizedBox(width: Tk.s3),
                // Beside it; where it's short of room, it scrolls sideways.
                Flexible(child: choice),
              ],
            );
          },
        ),
        if (_person != null) ...<Widget>[
          const SizedBox(height: Tk.s3),
          Align(
            alignment: Alignment.centerLeft,
            child: InputChip(
              avatar: const Icon(PsIcons.user, size: 18),
              label: Text(l.activityOnlyPerson(widget.personName ?? '')),
              onDeleted: () {
                setState(() => _person = null);
                unawaited(_load());
              },
            ),
          ),
        ],
      ],
    );
    return Scaffold(
      body: Stack(
        children: <Widget>[
          AdaptivePage(
            header: PageHeader(
              title: l.manageActivity,
              intro: l.activityIntro,
              // Export: what the page shows now (its filter, search and
              // person), all of it, not only what's loaded.
              actions: <PageAction>[
                // Every help session's report, as the web's.
                PageAction(
                  icon: PsIcons.notebook,
                  label: l.reportsTitle,
                  tooltip: l.reportsTitle,
                  onPressed: () => unawaited(
                    openHelpReports(context, backLabel: l.manageActivity),
                  ),
                ),
                // The sessions recorded on the server, as the web's (after Session
                // Reports, as there).
                PageAction(
                  icon: PsIcons.videoCamera,
                  label: l.recordingsTitle,
                  tooltip: l.recordingsTitle,
                  onPressed: () => unawaited(
                    openRecordings(context, backLabel: l.manageActivity),
                  ),
                ),
                PageAction(
                  icon: PsIcons.trayArrowUp,
                  label: l.activityExport,
                  tooltip: l.activityExportTitle,
                  onPressed: () => unawaited(
                    showExportActivity(
                      context,
                      filter: ExportFilter(
                        kinds: _filters[_filter]!,
                        q: _query.text,
                        person: _person,
                      ),
                      person: _person == null ? null : widget.personName,
                    ),
                  ),
                ),
              ],
              below: filters,
            ),
            children: <Widget>[
              if (events == null)
                FullWidth(
                  child: LoadState(
                    error: _error,
                    padded: false,
                    onRetry: () => unawaited(_load()),
                  ),
                )
              else if (events.isEmpty)
                FullWidth(child: _empty(context, l))
              else ...<Widget>[
                // A reload that failed: said over what it last had.
                if (_error != null)
                  FullWidth(
                    child: LoadErrorBanner(
                      error: _error!,
                      onRetry: () => unawaited(_load()),
                    ),
                  ),
                // One column, newest first, by day as the web console's:
                // Today, Yesterday, then the date; a run of the same thing
                // is one row with a count.
                for (final d in _days(context, l, events))
                  FullWidth(
                    child: SettingsGroup(
                      title: d.day,
                      children: <Widget>[
                        for (final r in d.rows)
                          _row(context, l, r.e, count: r.count, oldest: r.oldest),
                      ],
                    ),
                  ),
                if (_more)
                  FullWidth(
                    child: Center(
                      child: OutlinedButton(
                        onPressed: _loading
                            ? null
                            : () => unawaited(_load(append: true)),
                        // Working: a spinner beside the words, in the
                        // button's own color, as the web console's.
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: <Widget>[
                            if (_loading) ...<Widget>[
                              Builder(
                                builder: (context) => SizedBox.square(
                                  dimension: 16,
                                  child: PsSpinner(
                                    strokeWidth: 2,
                                    color: IconTheme.of(context).color,
                                  ),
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
          // Fetching again over what's shown: a thin bar along the top.
          if (_loading && events != null)
            const Positioned(
              left: 0,
              right: 0,
              top: 0,
              child: PsLoadingBar(),
            ),
        ],
      ),
    );
  }

  /// Nothing yet, or nothing for this search or filter, as the web says.
  Widget _empty(BuildContext context, AppLocalizations l) {
    final filtered = _filter != 'all' || _query.text.trim().isNotEmpty;
    return EmptyCard(
      icon: filtered ? PsIcons.magnifyingGlass : PsIcons.clockCounterClockwise,
      title: filtered ? l.activityNoMatchTitle : l.activityEmptyTitle,
      body: filtered ? l.activityNoMatchBody : l.activityEmptyBody,
      actions: <Widget>[
        if (filtered)
          OutlinedButton(
            onPressed: () {
              _query.clear();
              setState(() => _filter = 'all');
              unawaited(_load());
            },
            child: Text(l.hostsClearFilters),
          ),
      ],
    );
  }

  /// [events] by day, a run of the same plain thing folded into one row
  /// (not one that can be undone or shows what changed), as the web's.
  List<
    ({String day, List<({Map<String, Object?> e, int count, int oldest})> rows})
  >
  _days(
    BuildContext context,
    AppLocalizations l,
    List<Map<String, Object?>> events,
  ) {
    final locale = Localizations.localeOf(context).toString();
    final now = DateTime.now();
    String dayOf(int unix) {
      final at = DateTime.fromMillisecondsSinceEpoch(unix * 1000);
      final days = calendarDays(at, now);
      if (days == 0) return l.timeToday;
      if (days == 1) return l.timeYesterday;
      return DateFormat.MMMMEEEEd(locale).format(at);
    }

    final out =
        <
          ({
            String day,
            List<({Map<String, Object?> e, int count, int oldest})> rows,
          })
        >[];
    String? lastSig;
    for (final e in events) {
      final at = (e['at'] as num?)?.toInt() ?? 0;
      final day = dayOf(at);
      if (out.isEmpty || out.last.day != day) {
        out.add((
          day: day,
          rows: <({Map<String, Object?> e, int count, int oldest})>[],
        ));
        lastSig = null;
      }
      final rows = out.last.rows;
      final plain =
          e['undoable'] != true &&
          e['undone'] != true &&
          !hasReport(e) &&
          !hasRecording(e) &&
          diffLines(l, e).isEmpty;
      final sig = plain
          ? '${e['kind']}|${e['ip'] ?? ''}|${describeEvent(l, e).text}'
          : null;
      if (sig != null && sig == lastSig && rows.isNotEmpty) {
        final last = rows.removeLast();
        rows.add((e: last.e, count: last.count + 1, oldest: at));
      } else {
        rows.add((e: e, count: 1, oldest: at));
      }
      lastSig = sig;
    }
    return out;
  }

  Widget _row(
    BuildContext context,
    AppLocalizations l,
    Map<String, Object?> e, {
    int count = 1,
    int? oldest,
  }) {
    final line = describeEvent(l, e);
    final diff = diffLines(l, e);
    final at = (e['at'] as num?)?.toInt() ?? 0;
    // The time of day (the day is the group's); a run, from first to last.
    final when =
        count > 1 &&
            oldest != null &&
            clockText(context, oldest) != clockText(context, at)
        ? l.timeSpan(clockText(context, oldest), clockText(context, at))
        : clockText(context, at);
    return _ActivityRow(
      icon: line.icon,
      warn: line.warn,
      title: count > 1 ? '${line.text}, ${l.activityTimes(count)}' : line.text,
      diff: diff,
      extras: activityExtras(l, e, when),
      onUndo: e['undoable'] == true ? () => unawaited(_undo(e)) : null,
      onReport: hasReport(e)
          ? () => unawaited(
              openHelpReports(
                context,
                id: (e['device_id']! as num).toInt(),
                backLabel: l.manageActivity,
              ),
            )
          // A recording kept, still there for this reader: Play Recording.
          : hasRecording(e)
          ? () => unawaited(
              openRecordings(
                context,
                id: ((e['detail']! as Map)['recording']! as num).toInt(),
                backLabel: l.manageActivity,
              ),
            )
          : null,
      reportLabel: hasRecording(e) ? l.activityPlayRecording : null,
    );
  }
}

/// One thing that happened: its icon in a tile, what happened (and what
/// changed), then Undo, Undone, where from and when. One line on a wide
/// page with the extras at the end, as the web's; the extras on a second
/// line on a phone.
class _ActivityRow extends StatelessWidget {
  const _ActivityRow({
    required this.icon,
    required this.warn,
    required this.title,
    required this.diff,
    required this.extras,
    required this.onUndo,
    this.onReport,
    this.reportLabel,
  });

  final IconData icon;
  final bool warn;
  final String title;
  final List<String> diff;
  final List<String> extras;
  final VoidCallback? onUndo;

  /// View Report, on a help session's start and end.
  final VoidCallback? onReport;

  /// What it says (View Report; Play Recording on a recording kept).
  final String? reportLabel;

  @override
  Widget build(BuildContext context) {
    final c = PsColors.of(context);
    final l = context.l10n;
    final meta = TypeRoles.meta.style(c.textSecondary);
    final tile = Container(
      width: 30,
      height: 30,
      decoration: BoxDecoration(
        color: warn ? c.dangerMuted : c.surfaceHigh,
        borderRadius: BorderRadius.circular(Tk.radiusSm),
      ),
      child: Icon(icon, size: 17, color: warn ? c.danger : c.textSecondary),
    );
    final undo = onUndo == null
        ? null
        : OutlinedButton(
            style: OutlinedButton.styleFrom(
              visualDensity: VisualDensity.compact,
            ),
            onPressed: onUndo,
            child: Text(l.activityUndo),
          );
    final report = onReport == null
        ? null
        : OutlinedButton(
            style: OutlinedButton.styleFrom(
              visualDensity: VisualDensity.compact,
            ),
            onPressed: onReport,
            child: Text(reportLabel ?? l.reportView),
          );
    final text = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(title, style: TypeRoles.body.style(c.textPrimary)),
        for (final d in diff)
          Text(d, style: TypeRoles.meta.style(c.textFaint)),
      ],
    );
    return LayoutBuilder(
      builder: (context, box) {
        final wide = box.maxWidth >= 640;
        return ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 56),
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: Tk.s4,
              vertical: Tk.s3,
            ),
            child: Row(
              crossAxisAlignment: wide
                  ? CrossAxisAlignment.center
                  : CrossAxisAlignment.start,
              children: <Widget>[
                tile,
                const SizedBox(width: Tk.s3),
                if (wide) ...<Widget>[
                  Expanded(child: text),
                  const SizedBox(width: Tk.s4),
                  if (undo != null) ...<Widget>[
                    undo,
                    const SizedBox(width: 14),
                  ],
                  if (report != null) ...<Widget>[
                    report,
                    const SizedBox(width: 14),
                  ],
                  for (final (i, x) in extras.indexed) ...<Widget>[
                    if (i > 0) const SizedBox(width: 14),
                    Text(
                      x,
                      style: i == extras.length - 1
                          ? meta.copyWith(
                              fontFeatures: const <FontFeature>[
                                FontFeature.tabularFigures(),
                              ],
                            )
                          : TypeRoles.meta.style(c.textFaint),
                    ),
                  ],
                ] else
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        text,
                        const SizedBox(height: 2),
                        Text(extras.join(', '), style: meta),
                        if (undo != null) ...<Widget>[
                          const SizedBox(height: Tk.s2),
                          undo,
                        ],
                        if (report != null) ...<Widget>[
                          const SizedBox(height: Tk.s2),
                          report,
                        ],
                      ],
                    ),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }
}
