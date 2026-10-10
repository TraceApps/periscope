import 'package:periscope/core/theme/ps_icons.g.dart';

import 'dart:async';

import 'package:flutter/material.dart';

import '../../../app/app_scope.dart';
import '../../../app/place_back.dart';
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
  const ActivityScreen({super.key});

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
    'help_started',
    'help_ended',
  ],
  'sign-ins': <String>[
    'sign_in',
    'sign_in_failed',
    'sign_out',
    'password_changed',
    'password_reset',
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
    'diagnostics_on',
    'connection_notices',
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
    'backup_restored',
    'web_terminal_on',
    'web_terminal_off',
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

  Future<void> _load({bool append = false}) async {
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
          if (append && (_events?.isNotEmpty ?? false))
            'before': '${_events!.last['id']}',
        },
      ) as Map;
      final got = <Map<String, Object?>>[
        for (final e in body['events'] as List)
          (e as Map).cast<String, Object?>(),
      ];
      if (!mounted) return;
      setState(() {
        _events = append ? <Map<String, Object?>>[...?_events, ...got] : got;
        _more = body['more'] == true;
        _error = null;
        _loading = false;
      });
    } on ServerException catch (e) {
      if (mounted) {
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
      done: l.manageSaved,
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
      ),
      body: events == null
          ? LoadState(error: _error, onRetry: () => unawaited(_load()))
          : AdaptivePage(
              intro: Padding(
                padding: const EdgeInsets.only(bottom: Tk.s4),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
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
                  SettingsGroup(
                    children: <Widget>[
                      SettingsRow(
                        icon: PsIcons.clockCounterClockwise,
                        title: l.activityNone,
                      ),
                    ],
                  )
                else
                  SettingsGroup(
                    children: <Widget>[
                      for (final e in events) _row(context, l, e),
                      if (_more)
                        SettingsLink(
                          icon: PsIcons.caretDown,
                          title: l.activityMore,
                          onTap: _loading
                              ? () {}
                              : () => unawaited(_load(append: true)),
                        ),
                    ],
                  ),
              ],
            ),
    );
  }

  Widget _row(
    BuildContext context,
    AppLocalizations l,
    Map<String, Object?> e,
  ) {
    final line = describeEvent(l, e);
    final ip = e['ip'] as String?;
    final diff = diffLines(e);
    return SettingsRow(
      icon: line.icon,
      iconColor: line.warn ? Theme.of(context).colorScheme.error : null,
      title: line.text,
      subtitle: <String>[
        ...diff,
        <String>[
          whenText(context, (e['at'] as num?)?.toInt()),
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
