import 'package:periscope/core/theme/ps_icons.g.dart';

import 'dart:async';

import 'package:flutter/material.dart';

import '../../../app/app_scope.dart';
import '../../../core/theme/theme.dart';
import '../../../core/theme/tokens.dart';
import '../../../core/widgets/adaptive.dart';
import '../../../core/widgets/page_parts.dart';
import '../../../core/widgets/settings_widgets.dart';
import '../../../l10n/l10n.dart';
import '../periscope_server.dart';
import 'admin_words.dart';
import 'manage_common.dart';
import 'person_screen.dart';
import '../../../core/widgets/person_avatar.dart';
import '../../../core/widgets/choice_cards.dart';
import '../../../core/widgets/dialog_motion.dart';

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
    await showPsDialog<void>(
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
    final header = PageHeader(
      title: l.managePeople,
      // "3 people, 1 admin", then invites waiting, then everyone: the web
      // console's order.
      intro: p == null
          ? null
          : l.peopleSummary(
              l.healthPeople(p.people.length),
              l.peopleAdminsCount(
                p.people.where((x) => x['role'] == 'admin').length,
              ),
            ),
      actions: <PageAction>[
        PageAction(
          icon: PsIcons.userPlus,
          label: l.peopleInvite,
          primary: true,
          onPressed: () => unawaited(_invite()),
        ),
      ],
    );
    return Scaffold(
      body: AdaptivePage(
        header: header,
        children: <Widget>[
          if (p == null)
            FullWidth(
              child: LoadState(
                error: loadError,
                padded: false,
                onRetry: () => unawaited(reload()),
              ),
            )
          else ...<Widget>[
            // Invites waiting, then everyone, each the page's width: the
            // web console's order and layout.
            if (p.invites.isNotEmpty)
              FullWidth(
                child: SettingsGroup(
                  title: l.peopleInvites,
                  children: <Widget>[
                    for (final i in p.invites) _inviteRow(l, i),
                  ],
                ),
              ),
            FullWidth(
              child: LayoutBuilder(
                builder: (context, box) => box.maxWidth >= peopleTableWidth
                    ? _table(l, p.people)
                    : SettingsGroup(
                        children: <Widget>[for (final x in p.people) _row(l, x)],
                      ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  /// When they were last about, for the table: "5 min ago", "Never".
  String _lastActive(AppLocalizations l, Map<String, Object?> p) {
    final last = (p['last_active'] as num?)?.toInt();
    return last == null ? l.manageNever : agoText(context, last);
  }

  /// Their name with You and Two-step on as pills, and (on a phone) their
  /// role beside it, as the web console's list shows them.
  Widget _name(AppLocalizations l, Map<String, Object?> p, {bool role = false}) {
    final c = PsColors.of(context);
    return Wrap(
      spacing: Tk.s2,
      runSpacing: Tk.s1,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: <Widget>[
        Text('${p['name']}', style: TypeRoles.name.style(c.textPrimary)),
        if (role) RolePill(admin: p['role'] == 'admin'),
        if (p['you'] == true) Pill(l.peopleYou, accent: true),
        if (p['two_step'] == true)
          Pill(
            l.peopleTwoStep,
            icon: PsIcons.shieldCheck,
            tooltip: l.peopleTwoStepLabel,
          ),
      ],
    );
  }

  Widget _avatar(Map<String, Object?> p) => PersonAvatar(
    name: '${p['name']}',
    id: (p['id'] as num?)?.toInt(),
    picture: (p['picture'] as num?)?.toInt(),
    radius: 19,
  );

  /// A person on a phone: their initial, name with their role beside it,
  /// and their username, computers and when they were last about; their
  /// page a tap away (the web's list the same).
  Widget _row(AppLocalizations l, Map<String, Object?> p) {
    final c = PsColors.of(context);
    return InkWell(
      onTap: () => unawaited(_person(p)),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: Tk.s4, vertical: Tk.s3),
        child: Row(
          children: <Widget>[
            _avatar(p),
            const SizedBox(width: Tk.s3),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  _name(l, p, role: true),
                  const SizedBox(height: 2),
                  // Username, computers, last about ("never" when never).
                  Text(
                    personLine(l, p),
                    style: TypeRoles.meta.style(c.textSecondary),
                  ),
                ],
              ),
            ),
            const SizedBox(width: Tk.s2),
            Icon(PsIcons.caretRight, size: 18, color: c.textFaint),
          ],
        ),
      ),
    );
  }

  /// Everyone on a wide page, as the web console's table: Person, Role,
  /// Computers, Last Active, each row opening their page.
  Widget _table(AppLocalizations l, List<Map<String, Object?>> people) {
    final c = PsColors.of(context);
    Widget cells(List<Widget> four, {Widget? end}) => Row(
      children: <Widget>[
        Expanded(flex: 24, child: four[0]),
        const SizedBox(width: Tk.s4),
        Expanded(flex: 12, child: four[1]),
        const SizedBox(width: Tk.s4),
        Expanded(flex: 10, child: four[2]),
        const SizedBox(width: Tk.s4),
        Expanded(flex: 10, child: four[3]),
        SizedBox(width: 40, child: end),
      ],
    );
    final caption = TypeRoles.caption.style(c.textFaint);
    final meta = TypeRoles.meta.style(c.textSecondary);
    return Material(
      color: c.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(Tk.radius),
        side: BorderSide(color: c.border),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          ExcludeSemantics(
            child: Container(
              constraints: const BoxConstraints(minHeight: 44),
              padding: const EdgeInsets.symmetric(horizontal: 20),
              alignment: Alignment.centerLeft,
              child: cells(<Widget>[
                Text(l.peoplePerson, style: caption),
                Text(l.peopleRole, style: caption),
                Text(l.peopleComputersLabel, style: caption),
                Text(l.peopleLastActiveLabel, style: caption),
              ]),
            ),
          ),
          for (final p in people) ...<Widget>[
            Divider(height: 1, color: c.border),
            InkWell(
              onTap: () => unawaited(_person(p)),
              child: Container(
                constraints: const BoxConstraints(minHeight: 72),
                padding: const EdgeInsets.symmetric(horizontal: 20, vertical: Tk.s3),
                alignment: Alignment.centerLeft,
                child: cells(
                  <Widget>[
                    Row(
                      children: <Widget>[
                        _avatar(p),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: <Widget>[
                              _name(l, p),
                              const SizedBox(height: 2),
                              Text('${p['username']}', style: meta),
                            ],
                          ),
                        ),
                      ],
                    ),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: RolePill(admin: p['role'] == 'admin'),
                    ),
                    Semantics(
                      label: l.peopleComputersLabel,
                      child: Text('${p['computers'] ?? 0}', style: meta),
                    ),
                    Semantics(
                      label: l.peopleLastActiveLabel,
                      child: Text(_lastActive(l, p), style: meta),
                    ),
                  ],
                  end: Align(
                    alignment: Alignment.centerRight,
                    child: Icon(PsIcons.caretRight, size: 18, color: c.textFaint),
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  /// An invite still waiting: who it's for and until when, then Copy (its
  /// link, which nobody reads by eye) and Cancel Invite, labeled where
  /// there's room and icons on a phone.
  Widget _inviteRow(AppLocalizations l, Map<String, Object?> i) =>
      LayoutBuilder(
        builder: (context, box) {
          final wide = box.maxWidth >= pageHeaderCompactWidth;
          final url = '${i['url']}';
          return SettingsRow(
            icon: PsIcons.userPlus,
            title: l.peopleInviteFor(
              i['role'] == 'admin' ? l.evRoleAdmin : l.evRoleMember,
            ),
            subtitle: l.peopleInviteExpires(
              '${i['by']}',
              untilText(context, (i['expires'] as num?)?.toInt() ?? 0),
            ),
            trailing: wide
                ? Row(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      CopyButton(value: url, label: l.peopleCopyLink),
                      const SizedBox(width: Tk.s2),
                      OutlinedButton(
                        onPressed: () => unawaited(_cancelInvite(i)),
                        child: Text(l.peopleInviteCancel),
                      ),
                    ],
                  )
                : Row(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      IconButton(
                        tooltip: l.peopleCopyLink,
                        icon: const Icon(PsIcons.copy, size: 20),
                        onPressed: () => unawaited(copyText(context, url)),
                      ),
                      IconButton(
                        tooltip: l.peopleInviteCancel,
                        icon: const Icon(PsIcons.userMinus, size: 20),
                        onPressed: () => unawaited(_cancelInvite(i)),
                      ),
                    ],
                  ),
          );
        },
      );
}

/// From this width a page of people is the table (Person, Role, Computers,
/// Last Active); below it, a row per person.
const double peopleTableWidth = 720;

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
      title: DialogTitle(l.peopleInvite),
      content: DialogWidth(
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Text(l.peopleInviteBody),
              const SizedBox(height: Tk.s4),
              if (made == null) ...<Widget>[
                // Each role with what it means, both in view, as the
                // web's.
                ChoiceCards<String>(
                  legend: l.peopleRole,
                  options: <ChoiceCardOption<String>>[
                    ChoiceCardOption<String>(
                      'member',
                      l.peopleRoleMember,
                      l.peopleRoleMemberBody,
                    ),
                    ChoiceCardOption<String>(
                      'admin',
                      l.peopleRoleAdmin,
                      l.peopleRoleAdminBody,
                    ),
                  ],
                  value: _role,
                  onChanged: (v) => setState(() => _role = v),
                ),
                if (_canEmail) ...<Widget>[
                  const SizedBox(height: Tk.s3),
                  LabeledField(
                    label: l.peopleInviteEmail,
                    child: TextField(
                      controller: _email,
                      keyboardType: TextInputType.emailAddress,
                      decoration: InputDecoration(
                        helperText: l.peopleInviteEmailHint,
                      ),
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
