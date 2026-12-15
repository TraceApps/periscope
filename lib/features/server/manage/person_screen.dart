import 'package:periscope/core/theme/ps_icons.g.dart';

import 'dart:async';

import 'package:flutter/material.dart';

import '../../../app/app_scope.dart';
import '../../../core/theme/theme.dart';
import '../../../core/theme/tokens.dart';
import '../../../core/widgets/settings_widgets.dart';
import '../../../l10n/l10n.dart';
import '../periscope_server.dart';
import 'activity_export.dart';
import 'activity_export_dialog.dart';
import 'activity_screen.dart';
import 'computer_screen.dart' show ComputerScreen;
import '../../hosts/model/host.dart' show Reachability;
import '../../hosts/ui/status_dot.dart';
import 'events.dart';
import 'manage_common.dart';
import 'removal.dart';
import '../../../core/widgets/person_avatar.dart';
import '../../../core/widgets/toast.dart';
import '../../../core/widgets/page_parts.dart';
import '../../../core/widgets/dialog_motion.dart';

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
        messenger.toast(l.peopleMadeMember(name), action: SnackBarAction(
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
                      messenger.showPsSnackBar(
                        SnackBar(
                          content: Text(
                            e is ServerException ? e.message : '$e',
                          ),
                        ),
                      );
                    }),
              ),
            ));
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
    await showPsDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: DialogTitle(l.peopleResetTitle),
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
      ScaffoldMessenger.of(context).toast(l.peopleRemoved((gone?['moved'] as num?)?.toInt() ?? 0));
      Navigator.of(context).pop(true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final d = data;
    // Back to People, above the title, as every sub-page has it; the
    // sidebar stays (G5).
    final back = BackLink(
      label: l.managePeople,
      onTap: () => Navigator.of(context).maybePop(),
    );
    return Scaffold(
      body: LayoutBuilder(
        builder: (context, box) => Align(
          alignment: Alignment.topLeft,
          child: SingleChildScrollView(
            padding: pagePadding(context, box.maxWidth),
            child: d == null
                ? Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: <Widget>[
                      back,
                      const SizedBox(height: Tk.s4),
                      LoadState(
                        error: loadError,
                        padded: false,
                        onRetry: () => unawaited(reload()),
                      ),
                    ],
                  )
                : _page(context, l, d, back, box.maxWidth),
          ),
        ),
      ),
    );
  }

  /// From this width (the page's content) the page is two columns: their
  /// computers and activity, and beside them the facts and what can be done.
  static const double _twoColumns = 960;

  Widget _page(
    BuildContext context,
    AppLocalizations l,
    _Person d,
    BackLink back,
    double width,
  ) {
    final c = PsColors.of(context);
    final p = d.person;
    final you = p['you'] == true;
    final admin = p['role'] == 'admin';
    final onlyAdmin = admin && d.admins <= 1;
    final twoStep = p['two_step'] == true;
    final last = (p['last_active'] as num?)?.toInt();
    final joined = (p['created'] as num?)?.toInt();
    final header = PageHeader(
      back: back,
      leading: PersonAvatar(
        name: _name,
        id: widget.id,
        picture: (p['picture'] as num?)?.toInt(),
        radius: 28,
      ),
      title: you ? '$_name (${l.peopleYou})' : _name,
      intro: '${p['username']}',
      trailing: RolePill(admin: admin),
    );
    final facts = _Facts(<(String, String)>[
      (l.peopleRole, admin ? l.peopleRoleAdmin : l.peopleRoleMember),
      (l.peopleComputersLabel, '${p['computers'] ?? 0}'),
      (l.peopleTwoStepLabel, twoStep ? l.peopleOn : l.peopleOff),
      (l.peopleLastActiveLabel, agoText(context, last)),
      if (joined != null) (l.peopleJoined, agoText(context, joined)),
    ]);
    final computers = SettingsGroup(
      title: l.personComputers,
      empty: EmptyCard(
        compact: true,
        icon: PsIcons.monitor,
        title: l.personNoComputers,
      ),
      children: <Widget>[
        for (final pc in d.computers) _computer(context, l, pc),
      ],
    );
    final activity = SettingsGroup(
      title: l.personActivity,
      empty: EmptyCard(
        compact: true,
        icon: PsIcons.clockCounterClockwise,
        title: l.personNoActivity,
      ),
      children: <Widget>[
        for (final a in d.activity)
          SettingsRow(
            icon: describeEvent(l, a.e).icon,
            title: a.count > 1
                ? '${describeEvent(l, a.e).text}, ${l.activityTimes(a.count)}'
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
        // All of it as a file, kept to this person.
        if (d.activity.isNotEmpty)
          SettingsLink(
            icon: PsIcons.trayArrowUp,
            title: l.activityExportTitle,
            onTap: () => unawaited(
              showExportActivity(
                context,
                filter: ExportFilter(person: widget.id),
                person: '${d.person['name'] ?? ''}',
              ),
            ),
          ),
      ],
    );
    // What an admin can do for them, as labeled buttons.
    final actions = Padding(
      padding: const EdgeInsets.only(bottom: Tk.s5),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Wrap(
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
          if (onlyAdmin) ...<Widget>[
            const SizedBox(height: Tk.s2),
            Text(
              l.peopleOnlyAdmin,
              style: TypeRoles.meta.style(c.textSecondary),
            ),
          ],
        ],
      ),
    );
    final remove = you
        ? null
        : SettingsGroup(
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
          );
    const gap = SizedBox(height: Tk.s5);
    if (width < _twoColumns) {
      // One column, in the web console's order.
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          header,
          facts,
          gap,
          computers,
          activity,
          actions,
          ?remove,
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        header,
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Expanded(
              flex: 3,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[computers, activity],
              ),
            ),
            const SizedBox(width: Tk.s5),
            Expanded(
              flex: 2,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  // Level with the first card beside it, under its
                  // heading.
                  const SizedBox(height: 26),
                  facts,
                  gap,
                  actions,
                  ?remove,
                ],
              ),
            ),
          ],
        ),
      ],
    );
  }

  /// One of their computers: its status as a dot and a word (Online,
  /// Asleep, Offline), as the web's, and its page a tap away.
  Widget _computer(
    BuildContext context,
    AppLocalizations l,
    Map<String, Object?> pc,
  ) {
    final c = PsColors.of(context);
    final status = pc['online'] == true
        ? Reachability.reachable
        : pc['can_wake'] == true
        ? Reachability.sleeping
        : Reachability.unreachable;
    final word = switch (status) {
      Reachability.reachable => l.statusOnline,
      Reachability.sleeping => l.statusAsleep,
      _ => l.statusOffline,
    };
    return InkWell(
      onTap: () => unawaited(
        Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) => ComputerScreen((pc['id'] as num).toInt()),
          ),
        ),
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 52),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: Tk.s4, vertical: Tk.s3),
          child: Row(
            children: <Widget>[
              SizedBox(
                width: 30,
                child: Center(child: StatusDot(status: status, announce: false)),
              ),
              const SizedBox(width: Tk.s3),
              Expanded(
                child: Text(
                  '${pc['name']}',
                  style: TypeRoles.body.style(
                    c.textPrimary,
                    weight: FontWeight.w500,
                  ),
                ),
              ),
              const SizedBox(width: Tk.s3),
              Text(word, style: TypeRoles.meta.style(c.textSecondary)),
              const SizedBox(width: Tk.s2),
              Icon(PsIcons.caretRight, size: 18, color: c.textFaint),
            ],
          ),
        ),
      ),
    );
  }
}

/// A person's facts as a card of label and value lines, as the web's.
class _Facts extends StatelessWidget {
  const _Facts(this.facts);
  final List<(String, String)> facts;

  @override
  Widget build(BuildContext context) {
    final c = PsColors.of(context);
    return Container(
      decoration: BoxDecoration(
        color: c.surface,
        borderRadius: BorderRadius.circular(Tk.radius),
        border: Border.all(color: c.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          for (final (i, (label, value)) in facts.indexed) ...<Widget>[
            if (i > 0) Divider(height: 1, color: c.border),
            MergeSemantics(
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: Tk.s4,
                  vertical: Tk.s3,
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    SizedBox(
                      width: 160,
                      child: Text(
                        label,
                        style: TypeRoles.body.style(c.textSecondary),
                      ),
                    ),
                    const SizedBox(width: Tk.s3),
                    Expanded(
                      child: Text(
                        value,
                        style: TypeRoles.body.style(c.textPrimary),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ],
      ),
    );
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
