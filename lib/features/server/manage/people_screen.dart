import 'package:periscope/core/theme/ps_icons.g.dart';

import 'dart:async';

import 'package:flutter/material.dart';

import '../../../app/app_scope.dart';
import '../../../app/place_back.dart';
import '../../../core/theme/theme.dart';
import '../../../core/theme/tokens.dart';
import '../../../core/widgets/adaptive.dart';
import '../../../core/widgets/settings_widgets.dart';
import '../../../l10n/l10n.dart';
import '../periscope_server.dart';
import 'manage_common.dart';
import 'person_screen.dart';
import '../../../core/widgets/person_avatar.dart';

class _People {
  const _People(this.people, this.invites);
  final List<Map<String, Object?>> people;
  final List<Map<String, Object?>> invites;
}

/// Who has an account on the server, and the invites still open. Admins
/// only; the server says no to anyone else.
class PeopleScreen extends StatefulWidget {
  const PeopleScreen({super.key});

  @override
  State<PeopleScreen> createState() => _PeopleScreenState();
}

class _PeopleScreenState extends State<PeopleScreen>
    with ServerLoader<PeopleScreen, _People> {
  PeriscopeServer get _server => AppScope.of(context).server!;

  List<Map<String, Object?>> _maps(Object? list) => <Map<String, Object?>>[
    for (final e in (list as List? ?? const <Object?>[]))
      (e as Map).cast<String, Object?>(),
  ];

  @override
  Future<_People> fetch() async {
    final body = await _server.api('GET', '/people') as Map;
    return _People(_maps(body['people']), _maps(body['invites']));
  }

  Future<void> _invite() async {
    await showDialog<void>(
      context: context,
      builder: (_) => _InviteDialog(_server),
    );
    if (mounted) unawaited(reload());
  }

  Future<void> _cancelInvite(Map<String, Object?> invite) async {
    final l = context.l10n;
    if (await attempt(
      context,
      () => _server.api('DELETE', '/invites/${invite['token']}'),
      done: l.peopleInviteCanceled,
    )) {
      await reload();
    }
  }

  /// Their page: the facts, their computers and activity, and what an
  /// admin can do for them.
  Future<void> _person(Map<String, Object?> p) async {
    await Navigator.of(context).push(
      MaterialPageRoute<bool>(
        builder: (_) => PersonScreen((p['id'] as num).toInt()),
      ),
    );
    if (mounted) unawaited(reload());
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final p = data;
    return Scaffold(
      appBar: AppBar(
        leading: placeBackButton(context),
        title: Text(l.managePeople),
        actions: <Widget>[
          IconButton(
            tooltip: l.peopleInvite,
            icon: const Icon(PsIcons.userPlus),
            onPressed: () => unawaited(_invite()),
          ),
        ],
      ),
      body: p == null
          ? LoadState(error: loadError, onRetry: () => unawaited(reload()))
          : AdaptivePage(
              // "3 people, 1 admin", then invites waiting, then everyone:
              // the web console's order.
              intro: Text(
                l.peopleSummary(
                  l.healthPeople(p.people.length),
                  l.peopleAdminsCount(
                    p.people.where((x) => x['role'] == 'admin').length,
                  ),
                ),
                style: Theme.of(context).textTheme.bodyMedium,
              ),
              children: <Widget>[
                if (p.invites.isNotEmpty)
                  SettingsGroup(
                    title: l.peopleInvites,
                    children: <Widget>[
                      for (final i in p.invites) _inviteRow(l, i),
                    ],
                  ),
                SettingsGroup(
                  children: <Widget>[for (final x in p.people) _row(l, x)],
                ),
              ],
            ),
    );
  }

  /// "Just now" and "Yesterday" in lower case inside a sentence.
  static String _midSentence(AppLocalizations l, String ago) =>
      ago == l.timeJustNow || ago == l.timeYesterday ? ago.toLowerCase() : ago;

  /// A person: their initial, name and when they were last about, their
  /// role as a pill, and their page a tap away (the web's list the same).
  Widget _row(AppLocalizations l, Map<String, Object?> p) {
    final c = PsColors.of(context);
    final t = Theme.of(context).textTheme;
    final name = '${p['name']}';
    final last = (p['last_active'] as num?)?.toInt();
    return InkWell(
      onTap: () => unawaited(_person(p)),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: Tk.s4, vertical: Tk.s3),
        child: Row(
          children: <Widget>[
            PersonAvatar(
              name: name,
              id: (p['id'] as num?)?.toInt(),
              picture: (p['picture'] as num?)?.toInt(),
              radius: 19,
            ),
            const SizedBox(width: Tk.s3),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  // Their name, with You and Two-step on as pills, as the
                  // web console's list shows them.
                  Wrap(
                    spacing: Tk.s2,
                    runSpacing: Tk.s1,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: <Widget>[
                      Text(name, style: t.titleSmall),
                      if (p['you'] == true) _Pill(l.peopleYou, accent: true),
                      if (p['two_step'] == true)
                        _Pill(
                          l.peopleTwoStep,
                          icon: PsIcons.shieldCheck,
                          tooltip: l.peopleTwoStepLabel,
                        ),
                    ],
                  ),
                  // Username, computers, last about ("Never" when never).
                  Text(
                    <String>[
                      '${p['username']}',
                      l.hostsCount((p['computers'] as num?)?.toInt() ?? 0),
                      if (last == null)
                        l.peopleLastActive(l.manageNever.toLowerCase())
                      else
                        l.peopleLastActive(
                          _midSentence(l, agoText(context, last)),
                        ),
                    ].join(', '),
                    style: t.bodySmall?.copyWith(color: c.textSecondary),
                  ),
                ],
              ),
            ),
            RolePill(admin: p['role'] == 'admin'),
            const SizedBox(width: Tk.s2),
            Icon(PsIcons.caretRight, size: 18, color: c.textFaint),
          ],
        ),
      ),
    );
  }

  Widget _inviteRow(AppLocalizations l, Map<String, Object?> i) => SettingsRow(
    icon: PsIcons.userPlus,
    title: l.peopleInviteFor(
      i['role'] == 'admin' ? l.evRoleAdmin : l.evRoleMember,
    ),
    subtitle: l.peopleInviteExpires(
      '${i['by']}',
      untilText(context, (i['expires'] as num?)?.toInt() ?? 0),
    ),
    trailing: Row(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        IconButton(
          tooltip: l.manageCopy,
          icon: const Icon(PsIcons.copy, size: 20),
          onPressed: () => unawaited(copyText(context, '${i['url']}')),
        ),
        IconButton(
          tooltip: l.peopleInviteCancel,
          icon: const Icon(PsIcons.userMinus, size: 20),
          onPressed: () => unawaited(_cancelInvite(i)),
        ),
      ],
    ),
  );
}

class _InviteDialog extends StatefulWidget {
  const _InviteDialog(this.server);
  final PeriscopeServer server;

  @override
  State<_InviteDialog> createState() => _InviteDialogState();
}

class _InviteDialogState extends State<_InviteDialog> {
  final TextEditingController _email = TextEditingController();
  String _role = 'member';
  Map<String, Object?>? _made;
  String? _error;
  bool _busy = false;

  /// Whether the server can send email: the address field only then, as
  /// on the web.
  bool _canEmail = false;

  @override
  void initState() {
    super.initState();
    unawaited(
      widget.server
          .api('GET', '/auth/providers')
          .then((r) {
            if (mounted && r is Map) {
              setState(() => _canEmail = r['can_reset'] == true);
            }
          })
          .catchError((Object _) {}),
    );
  }

  @override
  void dispose() {
    _email.dispose();
    super.dispose();
  }

  Future<void> _make() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final body = await widget.server.api(
        'POST',
        '/invites',
        body: <String, String>{'role': _role, 'email': _email.text.trim()},
      ) as Map;
      if (mounted) {
        setState(() {
          _made = body.cast<String, Object?>();
          _busy = false;
        });
      }
    } on ServerException catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = e.message;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final made = _made;
    return AlertDialog(
      title: Text(l.peopleInvite),
      content: DialogWidth(
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Text(l.peopleInviteBody),
              const SizedBox(height: Tk.s4),
              if (made == null) ...<Widget>[
                SegmentedButton<String>(
                  segments: <ButtonSegment<String>>[
                    ButtonSegment<String>(
                      value: 'member',
                      label: Text(l.peopleRoleMember),
                    ),
                    ButtonSegment<String>(
                      value: 'admin',
                      label: Text(l.peopleRoleAdmin),
                    ),
                  ],
                  selected: <String>{_role},
                  onSelectionChanged: (v) => setState(() => _role = v.first),
                ),
                const SizedBox(height: Tk.s2),
                Text(
                  _role == 'admin'
                      ? l.peopleRoleAdminBody
                      : l.peopleRoleMemberBody,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                if (_canEmail) ...<Widget>[
                  const SizedBox(height: Tk.s3),
                  TextField(
                    controller: _email,
                    keyboardType: TextInputType.emailAddress,
                    decoration: InputDecoration(
                      labelText: l.peopleInviteEmail,
                      helperText: l.peopleInviteEmailHint,
                    ),
                  ),
                ],
              ] else ...<Widget>[
                Text(
                  l.peopleInviteLink,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                SelectableText(
                  made['url'] as String,
                  style: monoStyle(context, size: 12),
                ),
                if (made['expires'] is num) ...<Widget>[
                  const SizedBox(height: Tk.s2),
                  Text(
                    l.peopleLinkWorksOnce(
                      untilText(context, (made['expires'] as num).toInt()),
                    ),
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ],
                if (made['emailed'] == true) ...<Widget>[
                  const SizedBox(height: Tk.s3),
                  Text(l.peopleInviteEmailed),
                ],
              ],
              if (_error != null) ...<Widget>[
                const SizedBox(height: Tk.s3),
                Text(
                  _error!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ],
            ],
          ),
        ),
      ),
      actions: <Widget>[
        if (made != null)
          TextButton(
            onPressed: () =>
                unawaited(copyText(context, made['url'] as String)),
            child: Text(l.manageCopy),
          )
        else
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: Text(l.commonCancel),
          ),
        // Make Invite Link with the invite's person-plus, as the web's.
        if (made == null)
          FilledButton.icon(
            onPressed: _busy ? null : () => unawaited(_make()),
            icon: const Icon(PsIcons.userPlus, size: 18),
            label: Text(l.peopleInviteMake),
          )
        else
          FilledButton(
            onPressed: () => Navigator.of(context).pop(),
            child: Text(l.manageDone),
          ),
      ],
    );
  }
}

/// A small pill beside a person's name (You, Two-step on), as the web
/// console's tag pills.
class _Pill extends StatelessWidget {
  const _Pill(this.label, {this.accent = false, this.icon, this.tooltip});
  final String label;
  final bool accent;
  final IconData? icon;
  final String? tooltip;

  @override
  Widget build(BuildContext context) {
    final c = PsColors.of(context);
    final color = accent ? c.accent : c.textSecondary;
    final pill = Container(
      padding: const EdgeInsets.symmetric(horizontal: Tk.s2, vertical: 2),
      decoration: BoxDecoration(
        color: accent ? c.accentMuted : c.surfaceHigh,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          if (icon != null) ...<Widget>[
            Icon(icon, size: 12, color: color),
            const SizedBox(width: 4),
          ],
          Text(
            label,
            style: Theme.of(context).textTheme.labelSmall?.copyWith(
              color: color,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
    return tooltip == null ? pill : Tooltip(message: tooltip!, child: pill);
  }
}
