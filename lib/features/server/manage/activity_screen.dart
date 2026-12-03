import 'package:periscope/core/theme/ps_icons.g.dart';

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../../app/app_scope.dart';
import '../../../app/place_back.dart';
import '../../../core/format.dart';
import '../../../core/theme/tokens.dart';
import '../../../core/widgets/adaptive.dart';
import '../../../core/widgets/settings_widgets.dart';
import '../../../l10n/l10n.dart';
import '../periscope_server.dart';
import 'events.dart';
import 'manage_common.dart';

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
    'help_link_made',
    'help_link_canceled',
    'help_started',
    'help_ended',
    'input_blocked',
    'input_unblocked',
    'computer_locked',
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
    'two_step_on',
    'two_step_off',
    'two_step_reset',
    'recovery_codes',
    'sso_provider_added',
    'sso_provider_changed',
    'sso_provider_removed',
    'sso_linked',
    'email_changed',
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
    'diagnostics_on',
    'connection_notices',
    'lock_on_disconnect',
    'diagnostics_off',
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
    if (!await confirmAction(
      context,
      title: l.activityUndoTitle,
      body: l.activityUndoBody,
      action: l.activityUndo,
      danger: false,
    )) {
      return;
    }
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
    return Scaffold(
      appBar: AppBar(
        leading: placeBackButton(context),
        title: Text(l.manageActivity),
        bottom: _loading && events != null
            ? const PreferredSize(
                preferredSize: Size.fromHeight(2),
                child: LinearProgressIndicator(minHeight: 2),
              )
            : null,
      ),
      body: events == null
          ? LoadState(error: _error, onRetry: () => unawaited(_load()))
          : AdaptivePage(
              intro: Padding(
                padding: const EdgeInsets.only(bottom: Tk.s4),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    Text(
                      l.activityIntro,
                      style: Theme.of(context).textTheme.bodyMedium
                          ?.copyWith(color: PsColors.of(context).textSecondary),
                    ),
                    const SizedBox(height: Tk.s3),
                    TextField(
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
                    ),
                    if (_person != null) ...<Widget>[
                      const SizedBox(height: Tk.s3),
                      Align(
                        alignment: Alignment.centerLeft,
                        child: InputChip(
                          avatar: const Icon(PsIcons.user, size: 18),
                          label: Text(
                            l.activityOnlyPerson(widget.personName ?? ''),
                          ),
                          onDeleted: () {
                            setState(() => _person = null);
                            unawaited(_load());
                          },
                        ),
                      ),
                    ],
                    const SizedBox(height: Tk.s3),
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: <Widget>[
                          for (final key in _filters.keys)
                            Padding(
                              padding: const EdgeInsets.only(right: Tk.s2),
                              child: ChoiceChip(
                                label: Text(_label(l, key)),
                                selected: _filter == key,
                                onSelected: (_) {
                                  setState(() => _filter = key);
                                  unawaited(_load());
                                },
                              ),
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              children: <Widget>[
                if (events.isEmpty)
                  _empty(context, l)
                else ...<Widget>[
                  // By day, as the web console's: Today, Yesterday, then the
                  // date; a run of the same thing is one row with a count.
                  for (final d in _days(context, l, events))
                    SettingsGroup(
                      title: d.day,
                      children: <Widget>[
                        for (final r in d.rows)
                          _row(
                            context,
                            l,
                            r.e,
                            count: r.count,
                            oldest: r.oldest,
                          ),
                      ],
                    ),
                  if (_more)
                    SettingsGroup(
                      children: <Widget>[
                        SettingsLink(
                          icon: PsIcons.caretDoubleDown,
                          title: l.activityMore,
                          onTap: _loading
                              ? null
                              : () => unawaited(_load(append: true)),
                        ),
                      ],
                    ),
                ],
              ],
            ),
    );
  }

  /// Nothing yet, or nothing for this search or filter, as the web says.
  Widget _empty(BuildContext context, AppLocalizations l) {
    final filtered = _filter != 'all' || _query.text.trim().isNotEmpty;
    final c = PsColors.of(context);
    final t = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: Tk.s6),
      child: Column(
        children: <Widget>[
          Icon(
            filtered ? PsIcons.magnifyingGlass : PsIcons.clockCounterClockwise,
            size: 40,
            color: c.textFaint,
          ),
          const SizedBox(height: Tk.s3),
          Text(
            filtered ? l.activityNoMatchTitle : l.activityEmptyTitle,
            style: t.titleMedium,
          ),
          const SizedBox(height: Tk.s1),
          Text(
            filtered ? l.activityNoMatchBody : l.activityEmptyBody,
            style: t.bodyMedium?.copyWith(color: c.textSecondary),
            textAlign: TextAlign.center,
          ),
        ],
      ),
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
    final ip = e['ip'] as String?;
    final diff = diffLines(l, e);
    final at = (e['at'] as num?)?.toInt() ?? 0;
    // The time of day (the day is the group's); a run, from first to last.
    final when =
        count > 1 &&
            oldest != null &&
            clockText(context, oldest) != clockText(context, at)
        ? l.timeSpan(clockText(context, oldest), clockText(context, at))
        : clockText(context, at);
    return SettingsRow(
      icon: line.icon,
      iconColor: line.warn ? Theme.of(context).colorScheme.error : null,
      title: count > 1 ? '${line.text} · ${l.activityTimes(count)}' : line.text,
      subtitle: <String>[
        ...diff,
        <String>[
          when,
          if (ip != null && ip.isNotEmpty) l.activityFrom(ip),
          if (e['undone'] == true) l.activityUndone,
        ].join(' · '),
      ].join('\n'),
      trailing: e['undoable'] == true
          ? TextButton(
              onPressed: () => unawaited(_undo(e)),
              child: Text(l.activityUndo),
            )
          : null,
    );
  }
}
