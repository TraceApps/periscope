import 'package:periscope/core/theme/ps_icons.g.dart';

import 'dart:async';

import 'package:flutter/material.dart';

import '../../../app/app_scope.dart';
import '../../../core/theme/theme.dart';
import '../../../core/theme/tokens.dart';
import '../../../core/widgets/adaptive.dart';
import '../../../core/widgets/settings_widgets.dart';
import '../../../l10n/l10n.dart';
import '../periscope_server.dart';
import 'activity_screen.dart';
import 'computer_screen.dart' show ComputerScreen, FactSheet;
import 'events.dart';
import 'manage_common.dart';
import 'removal.dart';
import '../../../core/widgets/person_avatar.dart';

class _Person {
  const _Person(
    this.person,
    this.admins,
    this.computers,
    this.activity, {
    this.moreActivity = false,
  });
  final Map<String, Object?> person;
  final int admins;
  final List<Map<String, Object?>> computers;

  /// What they did, the same thing in a row as one line with a count.
  final List<({Map<String, Object?> e, int count})> activity;

  /// More than the page shows: folded past its few lines, or more on the
  /// server than it sent.
  final bool moreActivity;
}

/// One person, as the web console's page has them: their role, the facts
/// (computers, two-step, last active, joined), their own computers, what
/// they did lately, and what an admin can do for them as labeled buttons,
/// with Remove apart at the end.
class PersonScreen extends StatefulWidget {
  const PersonScreen(this.id, {super.key});
  final int id;

  @override
  State<PersonScreen> createState() => _PersonScreenState();
}

class _PersonScreenState extends State<PersonScreen>
    with ServerLoader<PersonScreen, _Person> {
  PeriscopeServer get _server => AppScope.of(context).server!;

  List<Map<String, Object?>> _maps(Object? list) => <Map<String, Object?>>[
    for (final e in (list as List? ?? const <Object?>[]))
      (e as Map).cast<String, Object?>(),
  ];

  @override
  Future<_Person> fetch() async {
    // Read before any wait: the page may be gone by the end of one.
    final server = _server;
    final l = context.l10n;
    final people = _maps((await server.api('GET', '/people') as Map)['people']);
    final person = people.firstWhere(
      (p) => p['id'] == widget.id,
      orElse: () => throw ServerException(l.personGone),
    );
    final devices = _maps(
      (await server.api('GET', '/devices') as Map)['devices'],
    ).where((d) => d['owner_id'] == widget.id && d['temporary'] != true);
    final answer = await server.api(
      'GET',
      '/activity',
      query: <String, String>{'person': '${widget.id}'},
    ) as Map;
    // Only when the server says it's theirs: an older one answers with
    // everyone's.
    final activity = answer['person'] == widget.id
        ? _maps(answer['events'])
        : const <Map<String, Object?>>[];
    final folded = <({Map<String, Object?> e, int count})>[];
    for (final e in activity) {
      if (folded.isNotEmpty &&
          describeEvent(l, folded.last.e).text == describeEvent(l, e).text) {
        final last = folded.removeLast();
        folded.add((e: last.e, count: last.count + 1));
      } else {
        folded.add((e: e, count: 1));
      }
    }
    return _Person(
      person,
      people.where((p) => p['role'] == 'admin').length,
      devices.toList(),
      folded.take(8).toList(),
      moreActivity:
          folded.length > 8 ||
          (answer['person'] == widget.id && answer['more'] == true),
    );
  }

  String get _name => data!.person['name'] as String;

  Future<void> _role() async {
    final l = context.l10n;
    final admin = data!.person['role'] == 'admin';
    // Making someone an admin hands them the whole server: asked first.
    if (!admin &&
        !await confirmAction(
          context,
          title: l.peopleMakeAdminTitle(_name),
          body: l.peopleMakeAdminBody,
          action: l.peopleMakeAdmin,
          danger: false,
        )) {
      return;
    }
    if (!mounted) return;
    final name = _name;
    // Held now: the note's Undo can come after this page has closed.
    final server = _server;
    final messenger = ScaffoldMessenger.of(context);
    if (await attempt(
      context,
      () => _server.api(
        'PATCH',
        '/people/${widget.id}',
        body: <String, String>{'role': admin ? 'member' : 'admin'},
      ),
      done: admin ? null : l.peopleRoleChanged,
    )) {
      // Stepping down applies at once, with a way back.
      if (admin && mounted) {
        messenger.showSnackBar(
          SnackBar(
            content: Text(l.peopleMadeMember(name)),
            action: SnackBarAction(
              label: l.activityUndo,
              onPressed: () => unawaited(
                server
                    .api(
                      'PATCH',
                      '/people/${widget.id}',
                      body: const <String, String>{'role': 'admin'},
                    )
                    .then((_) {
                      if (mounted) unawaited(reload());
                    })
                    .catchError((Object e) {
                      messenger.showSnackBar(
                        SnackBar(
                          content: Text(
                            e is ServerException ? e.message : '$e',
                          ),
                        ),
                      );
                    }),
              ),
            ),
          ),
        );
      }
      await reload();
    }
  }

  Future<void> _reset() async {
    final l = context.l10n;
    Map? made;
    if (!await attempt(context, () async {
          made = await _server.api('POST', '/people/${widget.id}/reset') as Map;
        }) ||
        made == null ||
        !mounted) {
      return;
    }
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(l.peopleResetTitle),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(l.peopleResetBody(_name)),
            const SizedBox(height: Tk.s3),
            SelectableText(
              made!['url'] as String,
              style: monoStyle(ctx, size: 12),
            ),
            // When it stops working, as the web says it.
            if (made!['expires'] is num) ...<Widget>[
              const SizedBox(height: Tk.s2),
              Text(
                l.peopleLinkWorksOnce(
                  untilText(ctx, (made!['expires'] as num).toInt()),
                ),
                style: Theme.of(ctx).textTheme.bodySmall,
              ),
            ],
            if (made!['emailed'] == true) ...<Widget>[
              const SizedBox(height: Tk.s3),
              Text(l.peopleResetEmailed),
            ],
          ],
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => unawaited(copyText(ctx, made!['url'] as String)),
            child: Text(l.manageCopy),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: Text(l.manageDone),
          ),
        ],
      ),
    );
  }

  Future<void> _twoStepOff() async {
    final l = context.l10n;
    if (!await confirmAction(
      context,
      title: l.peopleTwoStepOffTitle(_name),
      body: l.peopleTwoStepOffBody,
      action: l.manageTurnOff,
    )) {
      return;
    }
    if (!mounted) return;
    if (await attempt(
      context,
      () => _server.api('DELETE', '/people/${widget.id}/two-step'),
      done: l.peopleTwoStepTurnedOff,
    )) {
      await reload();
    }
  }

  Future<void> _remove() async {
    final l = context.l10n;
    // What goes with them, counted by the server, said before asking.
    Map<String, Object?>? counts;
    if (!await attempt(context, () async {
      try {
        counts = (await _server.api('GET', '/people/${widget.id}/removal')
                as Map)
            .cast<String, Object?>();
      } on ServerException catch (e) {
        // An older server: the general sentence.
        if (!e.missing) rethrow;
      }
    })) {
      return;
    }
    if (!mounted) return;
    if (!await confirmAction(
      context,
      title: l.peopleRemoveTitle(_name),
      body: removalLines(l, counts).join('\n\n'),
      action: l.manageRemove,
    )) {
      return;
    }
    if (!mounted) return;
    Map? gone;
    if (await attempt(context, () async {
          gone = await _server.api('DELETE', '/people/${widget.id}') as Map;
        }) &&
        mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            l.peopleRemoved((gone?['moved'] as num?)?.toInt() ?? 0),
          ),
        ),
      );
      Navigator.of(context).pop(true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final d = data;
    return Scaffold(
      appBar: AppBar(title: Text(d == null ? l.managePeople : _name)),
      body: d == null
          ? LoadState(error: loadError, onRetry: () => unawaited(reload()))
          : AdaptivePage(children: _body(context, l, d)),
    );
  }

  List<Widget> _body(BuildContext context, AppLocalizations l, _Person d) {
    final c = PsColors.of(context);
    final t = Theme.of(context).textTheme;
    final p = d.person;
    final you = p['you'] == true;
    final admin = p['role'] == 'admin';
    final onlyAdmin = admin && d.admins <= 1;
    final twoStep = p['two_step'] == true;
    final last = (p['last_active'] as num?)?.toInt();
    final joined = (p['created'] as num?)?.toInt();
    return <Widget>[
      // Who they are: their initial, name, username and role.
      Padding(
        padding: const EdgeInsets.only(bottom: Tk.s5),
        child: Row(
          children: <Widget>[
            PersonAvatar(
              name: _name,
              id: widget.id,
              picture: (data!.person['picture'] as num?)?.toInt(),
              radius: 28,
            ),
            const SizedBox(width: Tk.s4),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    you ? '$_name (${l.peopleYou})' : _name,
                    style: t.headlineSmall,
                  ),
                  Text(
                    '${p['username']}',
                    style: t.bodyMedium?.copyWith(color: c.textSecondary),
                  ),
                ],
              ),
            ),
            RolePill(admin: admin),
          ],
        ),
      ),
      FactSheet(
        facts: <(String, String, double?)>[
          (l.peopleRole, admin ? l.peopleRoleAdmin : l.peopleRoleMember, null),
          (l.peopleComputersLabel, '${p['computers'] ?? 0}', null),
          (l.peopleTwoStepLabel, twoStep ? l.peopleOn : l.peopleOff, null),
          (l.peopleLastActiveLabel, agoText(context, last), null),
          if (joined != null) (l.peopleJoined, agoText(context, joined), null),
        ],
      ),
      const SizedBox(height: Tk.s4),
      SettingsGroup(
        title: l.personComputers,
        children: <Widget>[
          if (d.computers.isEmpty)
            SettingsRow(icon: PsIcons.monitor, title: l.personNoComputers)
          else
            for (final pc in d.computers)
              SettingsLink(
                icon: PsIcons.monitor,
                title: '${pc['name']}',
                value: pc['online'] == true
                    ? l.computerOnline
                    : l.computerOffline,
                onTap: () => unawaited(
                  Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => ComputerScreen((pc['id'] as num).toInt()),
                    ),
                  ),
                ),
              ),
        ],
      ),
      SettingsGroup(
        title: l.personActivity,
        children: <Widget>[
          if (d.activity.isEmpty)
            SettingsRow(
              icon: PsIcons.clockCounterClockwise,
              title: l.personNoActivity,
            )
          else
            for (final a in d.activity)
              SettingsRow(
                icon: describeEvent(l, a.e).icon,
                title: a.count > 1
                    ? '${describeEvent(l, a.e).text} · ${l.activityTimes(a.count)}'
                    : describeEvent(l, a.e).text,
                subtitle: agoText(context, (a.e['at'] as num?)?.toInt()),
              ),
          // The page shows the latest few; the rest are in Activity, kept
          // to this person.
          if (d.moreActivity)
            SettingsLink(
              icon: PsIcons.clockCounterClockwise,
              title: l.personSeeAllActivity,
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => ActivityScreen(
                    person: widget.id,
                    personName: '${d.person['name'] ?? ''}',
                  ),
                ),
              ),
            ),
        ],
      ),
      // What an admin can do for them, as labeled buttons.
      Padding(
        padding: const EdgeInsets.symmetric(vertical: Tk.s3),
        child: Wrap(
          spacing: Tk.s2,
          runSpacing: Tk.s2,
          children: <Widget>[
            if (!you)
              OutlinedButton.icon(
                onPressed: onlyAdmin ? null : () => unawaited(_role()),
                icon: const Icon(PsIcons.userGear, size: 18),
                label: Text(admin ? l.peopleMakeMember : l.peopleMakeAdmin),
              ),
            OutlinedButton.icon(
              onPressed: () => unawaited(_reset()),
              icon: const Icon(PsIcons.lockOpen, size: 18),
              label: Text(l.peopleResetLink),
            ),
            if (twoStep && !you)
              OutlinedButton.icon(
                onPressed: () => unawaited(_twoStepOff()),
                icon: const Icon(PsIcons.shieldSlash, size: 18),
                label: Text(l.peopleTwoStepOff),
              ),
          ],
        ),
      ),
      if (onlyAdmin)
        Text(
          l.peopleOnlyAdmin,
          style: t.bodySmall?.copyWith(color: c.textSecondary),
        ),
      if (!you)
        SettingsGroup(
          title: l.peopleRemove,
          children: <Widget>[
            SettingsRow(
              icon: PsIcons.minusCircle,
              iconColor: c.danger,
              title: l.peopleRemoveBody,
              trailing: FilledButton(
                style: dangerButtonStyle(context),
                onPressed: () => unawaited(_remove()),
                child: Text(l.manageRemove),
              ),
            ),
          ],
        ),
    ];
  }
}

/// Admin or Member, as a small pill (the web's the same).
class RolePill extends StatelessWidget {
  const RolePill({required this.admin, super.key});
  final bool admin;

  @override
  Widget build(BuildContext context) {
    final c = PsColors.of(context);
    final l = context.l10n;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: Tk.s2, vertical: 3),
      decoration: BoxDecoration(
        color: admin ? c.accentMuted : c.surfaceHigh,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        admin ? l.peopleRoleAdmin : l.peopleRoleMember,
        style: Theme.of(context).textTheme.labelMedium?.copyWith(
          color: admin ? c.accent : c.textSecondary,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}
