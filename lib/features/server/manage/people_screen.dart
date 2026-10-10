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

  Future<void> _person(Map<String, Object?> p) async {
    final l = context.l10n;
    final id = p['id'];
    final name = p['name'] as String;
    final you = p['you'] == true;
    final admin = p['role'] == 'admin';
    final action = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            ListTile(title: Text(name), subtitle: Text('${p['username']}')),
            if (!you)
              ListTile(
                leading: const Icon(PsIcons.userGear),
                title: Text(admin ? l.peopleMakeMember : l.peopleMakeAdmin),
                onTap: () => Navigator.of(ctx).pop('role'),
              ),
            ListTile(
              leading: const Icon(PsIcons.key),
              title: Text(l.peopleResetLink),
              onTap: () => Navigator.of(ctx).pop('reset'),
            ),
            if (p['two_step'] == true)
              ListTile(
                leading: const Icon(PsIcons.shieldCheck),
                title: Text(l.peopleTwoStepOff),
                onTap: () => Navigator.of(ctx).pop('twostep'),
              ),
            if (!you)
              ListTile(
                leading: Icon(
                  PsIcons.trash,
                  color: Theme.of(ctx).colorScheme.error,
                ),
                title: Text(l.peopleRemove),
                onTap: () => Navigator.of(ctx).pop('remove'),
              ),
          ],
        ),
      ),
    );
    if (action == null || !mounted) return;
    switch (action) {
      case 'role':
        // Making someone an admin hands them the whole server: asked first.
        if (!admin &&
            !await confirmAction(
              context,
              title: l.peopleMakeAdminTitle(name),
              body: l.peopleMakeAdminBody,
              action: l.peopleMakeAdmin,
              danger: false,
            )) {
          return;
        }
        if (!mounted) return;
        if (await attempt(
          context,
          () => _server.api(
            'PATCH',
            '/people/$id',
            body: <String, String>{'role': admin ? 'member' : 'admin'},
          ),
          done: l.peopleRoleChanged,
        )) {
          await reload();
        }
      case 'reset':
        Map? made;
        if (await attempt(context, () async {
              made = await _server.api('POST', '/people/$id/reset') as Map;
            }) &&
            made != null &&
            mounted) {
          await showDialog<void>(
            context: context,
            builder: (ctx) => AlertDialog(
              title: Text(l.peopleResetTitle),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(l.peopleResetBody(name)),
                  const SizedBox(height: Tk.s3),
                  SelectableText(
                    made!['url'] as String,
                    style: monoStyle(ctx, size: 12),
                  ),
                  if (made!['emailed'] == true) ...<Widget>[
                    const SizedBox(height: Tk.s3),
                    Text(l.peopleResetEmailed),
                  ],
                ],
              ),
              actions: <Widget>[
                TextButton(
                  onPressed: () =>
                      unawaited(copyText(ctx, made!['url'] as String)),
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
      case 'twostep':
        if (!await confirmAction(
          context,
          title: l.peopleTwoStepOffTitle(name),
          body: l.peopleTwoStepOffBody,
          action: l.manageTurnOff,
        )) {
          return;
        }
        if (!mounted) return;
        if (await attempt(
          context,
          () => _server.api('DELETE', '/people/$id/two-step'),
          done: l.peopleTwoStepTurnedOff,
        )) {
          await reload();
        }
      case 'remove':
        if (!await confirmAction(
          context,
          title: l.peopleRemoveTitle(name),
          body: l.peopleRemoveBody,
          action: l.manageRemove,
        )) {
          return;
        }
        if (!mounted) return;
        Map? gone;
        if (await attempt(context, () async {
              gone = await _server.api('DELETE', '/people/$id') as Map;
            }) &&
            mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                l.peopleRemoved((gone?['moved'] as num?)?.toInt() ?? 0),
              ),
            ),
          );
          await reload();
        }
    }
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
              children: <Widget>[
                SettingsGroup(
                  children: <Widget>[for (final x in p.people) _row(l, x)],
                ),
                if (p.invites.isNotEmpty)
                  SettingsGroup(
                    title: l.peopleInvites,
                    children: <Widget>[
                      for (final i in p.invites) _inviteRow(l, i),
                    ],
                  ),
              ],
            ),
    );
  }

  /// "Just now" and "Yesterday" in lower case inside a sentence.
  static String _midSentence(AppLocalizations l, String ago) =>
      ago == l.timeJustNow || ago == l.timeYesterday ? ago.toLowerCase() : ago;

  Widget _row(AppLocalizations l, Map<String, Object?> p) {
    final bits = <String>[
      '${p['username']}',
      p['role'] == 'admin' ? l.peopleRoleAdmin : l.peopleRoleMember,
      l.peopleComputers((p['computers'] as num?)?.toInt() ?? 0),
      if (p['two_step'] == true) l.peopleTwoStep,
      if (p['last_active'] != null)
        l.peopleLastActive(
          _midSentence(l, agoText(context, (p['last_active'] as num).toInt())),
        ),
    ];
    return SettingsRow(
      icon: p['role'] == 'admin' ? PsIcons.userGear : PsIcons.user,
      title: p['you'] == true
          ? '${p['name']} (${l.peopleYou})'
          : '${p['name']}',
      subtitle: bits.join(' · '),
      onTap: () => unawaited(_person(p)),
    );
  }

  Widget _inviteRow(AppLocalizations l, Map<String, Object?> i) => SettingsRow(
    icon: PsIcons.envelopeSimple,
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
          icon: const Icon(PsIcons.x, size: 20),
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
      content: SizedBox(
        width: 420,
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
                const SizedBox(height: Tk.s3),
                TextField(
                  controller: _email,
                  keyboardType: TextInputType.emailAddress,
                  decoration: InputDecoration(
                    labelText: l.peopleInviteEmail,
                    helperText: l.peopleInviteEmailHint,
                  ),
                ),
              ] else ...<Widget>[
                Text(
                  l.peopleInviteLink,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                SelectableText(
                  made['url'] as String,
                  style: monoStyle(context, size: 12),
                ),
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
        FilledButton(
          onPressed: _busy
              ? null
              : made == null
              ? () => unawaited(_make())
              : () => Navigator.of(context).pop(),
          child: Text(made == null ? l.peopleInviteMake : l.manageDone),
        ),
      ],
    );
  }
}
