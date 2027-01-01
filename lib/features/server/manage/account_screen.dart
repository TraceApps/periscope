import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:periscope/core/theme/ps_icons.g.dart';

import 'package:flutter/material.dart';
import 'package:file_selector/file_selector.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../app/app_scope.dart';
import '../../../core/theme/theme.dart';
import '../../../core/theme/tokens.dart';
import '../../../core/widgets/adaptive.dart';
import '../../../core/widgets/page_parts.dart';
import '../../../core/widgets/password_field.dart';
import '../../../core/widgets/person_avatar.dart';
import '../../../core/widgets/settings_widgets.dart';
import '../../backup/backup_settings.dart';
import '../../../l10n/l10n.dart';
import '../periscope_server.dart';
import '../strength_meter.dart';
import '../provider_logo.dart';
import '../sso_flow.dart';
import '../server_settings.dart';
import '../../settings/settings_screen.dart' show WakeRouterList;
import 'manage_common.dart';
import 'signed_in.dart';
import '../../../core/widgets/toast.dart';
import '../../../core/widgets/spinner.dart';
import '../../../core/widgets/dialog_motion.dart';

class _Account {
  const _Account(this.me, this.sso, this.sessions);
  final Map<String, Object?> me;
  final Map<String, Object?> sso;

  /// Where the account is signed in (Signed-In Devices).
  final _SignIns sessions;

  _Account withSessions(_SignIns s) => _Account(me, sso, s);
}

/// Signed-In Devices as it loaded: the list, why it couldn't load (said in
/// its own group, with Try Again, as the web's section), or neither from a
/// server from before it kept them (the group is left out).
class _SignIns {
  const _SignIns({this.list, this.error});
  final List<Map<String, Object?>>? list;
  final String? error;
}

/// Your own account on the server: name, email, password, two-step
/// verification and the single sign-on accounts you can sign in with.
class AccountScreen extends StatefulWidget {
  const AccountScreen({super.key});

  @override
  State<AccountScreen> createState() => _AccountScreenState();
}

class _AccountScreenState extends State<AccountScreen>
    with ServerLoader<AccountScreen, _Account> {
  PeriscopeServer get _server => AppScope.of(context).server!;

  /// The page as last laid out: wide enough for its forms in their cards.
  bool _wide = false;

  /// Signed-In Devices past the first few, shown.
  bool _allSignIns = false;

  /// The inline Name and Email fields on a wide window, as the account
  /// last loaded them until they're edited.
  final TextEditingController _nameField = TextEditingController();
  final TextEditingController _emailField = TextEditingController();
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _nameField.addListener(() => setState(() {}));
    _emailField.addListener(() => setState(() {}));
  }

  /// What each inline field was last filled with from the server (or
  /// saved as): a field still holding it hasn't been edited, so a reload
  /// may bring the server's word; one being typed in is left alone.
  final Map<TextEditingController, String> _filled =
      <TextEditingController, String>{};

  void _fill(TextEditingController field, String value) {
    if (field.text == (_filled[field] ?? '')) field.text = value;
    _filled[field] = value;
  }

  @override
  Future<_Account> fetch() async {
    // Taken now: the page may close before the answers come.
    final server = _server;
    final me = await server.api('GET', '/me') as Map;
    final sso = await server.api('GET', '/me/sso') as Map;
    if (mounted) {
      _fill(_nameField, me['name'] as String? ?? '');
      _fill(_emailField, sso['email'] as String? ?? '');
    }
    return _Account(
      me.cast<String, Object?>(),
      sso.cast<String, Object?>(),
      await _signIns(server),
    );
  }

  /// Signed-In Devices alone: one that can't load doesn't keep the rest of
  /// Account shut.
  Future<_SignIns> _signIns([PeriscopeServer? on]) async {
    try {
      final body = await (on ?? _server).api('GET', '/me/sessions') as Map;
      return _SignIns(
        list: <Map<String, Object?>>[
          for (final s in body['sessions'] as List)
            (s as Map).cast<String, Object?>(),
        ],
      );
    } on ServerException catch (e) {
      // An older server has no such list: the group is left out.
      return _SignIns(error: e.missing ? null : e.message);
    }
  }

  /// Try Again in Signed-In Devices: that group only.
  bool _signInsLoading = false;

  Future<void> _reloadSignIns() async {
    setState(() => _signInsLoading = true);
    final got = await _signIns();
    if (!mounted) return;
    setState(() {
      _signInsLoading = false;
      if (data != null) data = data!.withSessions(got);
    });
  }

  /// One sign-in ended ([session]), or every one but this device's (null).
  Future<void> _endSignIn(Map<String, Object?>? session) async {
    final l = context.l10n;
    final name = session == null ? '' : signedInName(l, session);
    if (!await confirmAction(
      context,
      title: session == null
          ? l.accountDeviceEndAllTitle
          : l.accountDeviceEndTitle,
      body: session == null
          ? l.accountDeviceEndAllBody
          : l.accountDeviceEndBody(name),
      action: session == null ? l.accountDeviceEndAll : l.accountDeviceEnd,
    )) {
      return;
    }
    if (!mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    await attempt(context, () async {
      if (session == null) {
        final r = await _server.api('DELETE', '/me/sessions') as Map;
        messenger.toast(l.accountDevicesEnded((r['ended'] as num?)?.toInt() ?? 0));
      } else {
        await _server.api('DELETE', '/me/sessions/${session['id']}');
        messenger.toast(l.accountDeviceEnded(name));
      }
    });
    await reload();
  }

  /// Your photo: picked, cut to a square here, and kept by the server (the
  /// web console's Account does the same).
  bool _photoBusy = false;

  Future<void> _pickPhoto() async {
    final l = context.l10n;
    final file = await openFile(
      acceptedTypeGroups: <XTypeGroup>[
        XTypeGroup(
          label: l.accountPhotoFileType,
          extensions: const <String>[
            'jpg',
            'jpeg',
            'png',
            'webp',
            'gif',
            'heic',
          ],
          mimeTypes: const <String>['image/*'],
          uniformTypeIdentifiers: const <String>['public.image'],
        ),
      ],
    );
    if (file == null || !mounted) return;
    setState(() => _photoBusy = true);
    Uint8List? png;
    try {
      png = await squarePhoto(await file.readAsBytes());
    } on Object {
      // A file that can't be read: worded below, as one that isn't a picture.
    }
    if (!mounted) return;
    if (png == null) {
      setState(() => _photoBusy = false);
      ScaffoldMessenger.of(context)
          .toast(l.accountPhotoUnreadable, error: true);
      return;
    }
    final picture = png;
    await attempt(
      context,
      () => _server.setMyPicture(picture),
      done: l.accountPhotoSaved,
    );
    if (mounted) setState(() => _photoBusy = false);
  }

  Future<void> _removePhoto() async {
    final l = context.l10n;
    setState(() => _photoBusy = true);
    await attempt(
      context,
      _server.removeMyPicture,
      done: l.accountPhotoRemoved,
    );
    if (mounted) setState(() => _photoBusy = false);
  }

  Future<void> _rename() async {
    final l = context.l10n;
    final name = await askText(
      context,
      title: l.accountNameTitle,
      label: l.accountName,
      initial: data!.me['name'] as String? ?? '',
      maxLength: 80,
    );
    if (name == null || !mounted) return;
    if (await attempt(
      context,
      () => _server.api('PUT', '/me/name', body: {'name': name}),
      done: l.manageSaved,
    )) {
      await reload();
    }
  }

  Future<void> _email() async {
    final l = context.l10n;
    final email = await askText(
      context,
      title: l.accountEmailTitle,
      body: l.accountEmailBody,
      label: l.accountEmailLabel,
      initial: data!.sso['email'] as String? ?? '',
      allowEmpty: true,
      keyboard: TextInputType.emailAddress,
      // The server's limit, as the web's field holds it to.
      maxLength: 120,
    );
    if (email == null || !mounted) return;
    final body = await _emailChange(email);
    if (body == null || !mounted) return;
    if (await attempt(
      context,
      () => _server.api('PUT', '/me/email', body: body),
      done: l.manageSaved,
    )) {
      await reload();
    }
  }

  /// What changing the email sends: the address and, for an account with a
  /// password, that password, asked for now (the server needs it: a sign-in
  /// left open somewhere can't move the address a reset link goes to), as
  /// the web console's Account does. Null if canceled. An account with no
  /// password needs a fresh sign-in instead, which the server checks and
  /// says.
  Future<Map<String, Object?>?> _emailChange(String email) async {
    if (data?.sso['has_password'] != true) return {'email': email};
    final l = context.l10n;
    final password = await askPassword(
      context,
      title: l.accountEmailTitle,
      body: l.accountEmailPasswordAsk,
      confirm: l.manageSave,
    );
    if (password == null) return null;
    return {'email': email, 'password': password};
  }

  /// A wide window's Email field, saved.
  Future<void> _saveEmailField() async {
    final body = await _emailChange(_emailField.text.trim());
    if (body == null || !mounted) return;
    await _saveField('/me/email', body, _emailField);
  }

  Future<void> _password() async {
    final l = context.l10n;
    // True: changed, and other devices signed out; false: changed alone.
    final signedOut = await showPsDialog<bool>(
      context: context,
      builder: (_) => _ChangePassword(_server),
    );
    if (signedOut != null && mounted) {
      ScaffoldMessenger.of(context).toast(signedOut
                ? l.accountPasswordChanged
                : l.accountPasswordChangedAlone);
    }
  }

  /// A password for an account a provider made: while the sign-in is
  /// fresh, set it; otherwise sign in again at [provider] first (through
  /// the browser, as adding one is), which makes it fresh.
  Future<void> _firstPassword(Map<String, Object?>? provider) async {
    final l = context.l10n;
    if (provider != null) {
      final name = provider['name'] as String;
      final id = (provider['id'] as num).toInt();
      if (!await attempt(context, () async {
        final ticket = await _server.ssoLinkTicket();
        await SsoFlow.instance.signInAgain(
          _server.url!,
          SsoProvider(id, name),
          ticket,
        );
      })) {
        return;
      }
      await reload();
      // A wide window's Password card has the form in it now.
      if (!mounted || data?.sso['fresh'] != true || _wide) return;
    }
    final signedOut = await showPsDialog<bool>(
      context: context,
      builder: (_) => _ChangePassword(_server, first: true),
    );
    if (signedOut == null || !mounted) return;
    ScaffoldMessenger.of(
      context,
    ).toast(l.accountPasswordSetDone);
    await reload();
  }

  Future<void> _twoStepOn() async {
    final codes = await showPsDialog<List<String>>(
      context: context,
      builder: (_) => _TwoStepSetup(_server),
    );
    if (codes == null || !mounted) return;
    await reload();
    if (mounted) await _showCodes(codes);
  }

  Future<void> _twoStepOff() async {
    final l = context.l10n;
    // Without a password it protects nothing: off with a plain question.
    if (data?.sso['has_password'] != true) {
      if (!await confirmAction(
            context,
            title: l.accountTwoStep,
            body: l.accountTwoStepOffNoPassword,
            action: l.manageTurnOff,
          ) ||
          !mounted) {
        return;
      }
      if (await attempt(
        context,
        () => _server.api('POST', '/me/two-step/off', body: const {}),
        done: l.accountTwoStepTurnedOff,
      )) {
        await reload();
      }
      return;
    }
    final password = await askPassword(
      context,
      title: l.accountTwoStep,
      body: l.accountTurnOffAsk,
      confirm: l.manageTurnOff,
      danger: true,
    );
    if (password == null || !mounted) return;
    if (await attempt(
      context,
      () =>
          _server.api('POST', '/me/two-step/off', body: {'password': password}),
      done: l.accountTwoStepTurnedOff,
    )) {
      await reload();
    }
  }

  Future<void> _newCodes() async {
    final l = context.l10n;
    final password = await askPassword(
      context,
      title: l.accountRecoveryNew,
      body: l.accountRecoveryAsk,
      confirm: l.accountRecoveryNew,
    );
    if (password == null || !mounted) return;
    List<String>? codes;
    final ok = await attempt(context, () async {
      final body = await _server.api(
        'POST',
        '/me/two-step/recovery-codes',
        body: {'password': password},
      ) as Map;
      codes = (body['recovery_codes'] as List).cast<String>();
    });
    if (ok && codes != null && mounted) {
      await reload();
      if (mounted) await _showCodes(codes!);
    }
  }

  Future<void> _showCodes(List<String> codes) => showPsDialog<void>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: DialogTitle(ctx.l10n.accountRecoveryTitle),
      content: DialogWidth(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(ctx.l10n.accountRecoveryBody),
            const SizedBox(height: Tk.s4),
            SelectableText(
              codes.join('\n'),
              style: monoStyle(ctx, size: 15, weight: FontWeight.w600),
            ),
          ],
        ),
      ),
      actions: <Widget>[
        TextButton(
          onPressed: () => unawaited(copyText(ctx, codes.join('\n'))),
          child: Text(ctx.l10n.manageCopy),
        ),
        // A file of them to keep, as the web console's Download.
        TextButton(
          onPressed: () => unawaited(_saveCodes(ctx, codes)),
          child: Text(ctx.l10n.filesDownload),
        ),
        FilledButton(
          onPressed: () => Navigator.of(ctx).pop(),
          child: Text(ctx.l10n.manageDone),
        ),
      ],
    ),
  );

  /// The recovery codes saved as a text file, titled as the web console
  /// titles its download.
  Future<void> _saveCodes(BuildContext ctx, List<String> codes) async {
    final l = ctx.l10n;
    final user = _server.username ?? '';
    final title = _server.title.isNotEmpty
        ? l.accountRecoveryFileTitleOn(user, _server.title)
        : l.accountRecoveryFileTitle(user);
    final text =
        '$title\n${l.accountRecoveryFileBody}\n\n${codes.join('\n')}\n';
    final where = await getSaveLocation(
      suggestedName: 'periscope-recovery-codes.txt',
    );
    if (where == null) return;
    await XFile.fromData(
      Uint8List.fromList(utf8.encode(text)),
      mimeType: 'text/plain',
      name: 'periscope-recovery-codes.txt',
    ).saveTo(where.path);
  }

  Future<void> _addSignIn(Map<String, Object?> provider) async {
    final l = context.l10n;
    final name = provider['name'] as String;
    final id = (provider['id'] as num).toInt();
    ({String code, String verifier})? held;
    Map<String, Object?>? question;
    var added = false;
    if (!await attempt(context, () async {
      final ticket = await _server.ssoLinkTicket();
      held = await SsoFlow.instance.link(
        _server.url!,
        SsoProvider(id, name),
        ticket,
      );
      final code = held?.code;
      if (code == null) {
        // A server from before the question added it at once.
        added = true;
        return;
      }
      question = (await _server.api(
        'GET',
        '/me/sso/confirm/${Uri.encodeComponent(code)}',
      ) as Map).cast<String, Object?>();
    })) {
      return;
    }
    if (!mounted) return;
    final q = question;
    final h = held;
    if (q != null && h != null) {
      // The provider's account, held by the server until it's asked here
      // by name: a start link someone else sent can't add theirs unseen.
      final provider = q['provider'] as String? ?? name;
      final yes = await confirmAction(
        context,
        title: l.accountSsoConfirmTitle(provider),
        body: l.accountSsoConfirmBody(
          provider,
          q['account'] as String? ?? '',
          q['name'] as String? ?? '',
          q['username'] as String? ?? '',
        ),
        action: l.accountSsoConfirmAdd,
        danger: false,
      );
      if (!mounted) return;
      final path = '/me/sso/confirm/${Uri.encodeComponent(h.code)}';
      if (!yes) {
        unawaited(_server.api('DELETE', path).then((_) {}, onError: (_) {}));
        return;
      }
      added = await attempt(
        context,
        () => _server.api(
          'POST',
          path,
          body: <String, Object?>{'verifier': h.verifier},
        ),
      );
    }
    if (!added || !mounted) return;
    ScaffoldMessenger.of(
      context,
    ).toast(l.accountSignInAdded(name));
    await reload();
  }

  Future<void> _removeSignIn(Map<String, Object?> link) async {
    final l = context.l10n;
    final name = link['name'] as String;
    if (!await confirmAction(
      context,
      title: l.accountSignInRemoveTitle(name),
      body: l.accountSignInRemoveBody,
      action: l.manageRemove,
    )) {
      return;
    }
    if (!mounted) return;
    if (await attempt(
      context,
      () => _server.api('DELETE', '/me/sso/${link['id']}'),
      done: l.accountSignInRemoved,
    )) {
      await reload();
    }
  }

  @override
  void dispose() {
    unawaited(SsoFlow.instance.cancel());
    _nameField.dispose();
    _emailField.dispose();
    super.dispose();
  }

  /// Saves the inline Name or Email field (a wide window's), as the web
  /// console's cards do.
  Future<void> _saveField(
    String path,
    Map<String, Object?> body,
    TextEditingController field,
  ) async {
    setState(() => _saving = true);
    final saved = field.text;
    final ok = await attempt(
      context,
      () => _server.api('PUT', path, body: body),
      done: context.l10n.manageSaved,
    );
    if (!mounted) return;
    setState(() => _saving = false);
    if (!ok) return;
    // Saved, so no longer an edit: the server's word fills it again.
    if (field.text == saved) _filled[field] = saved;
    await reload();
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final a = data;
    final server = AppScope.of(context).server;
    // In the web console's order: who you are, how you sign in, where
    // you're signed in, and what's kept for you; then the server itself
    // (the app's alone) and Sign Out. One column, so it reads in order.
    return Scaffold(
      body: server == null
          ? const SizedBox.shrink()
          : ListenableBuilder(
              listenable: server,
              builder: (context, _) => AdaptivePage(
                header: PageHeader(
                  title: l.manageAccount,
                  intro: server.role == 'admin'
                      ? l.accountIntroAdmin(server.username ?? '')
                      : l.accountIntroMember(server.username ?? ''),
                ),
                children: <Widget>[
                  FullWidth(
                    child: Align(
                      alignment: Alignment.topLeft,
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(
                          maxWidth: accountColumnWidth,
                        ),
                        child: LayoutBuilder(
                          builder: (context, box) => Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: <Widget>[
                              serverSignedOutBanner(context, server),
                              const WebHostsOffer(),
                              if (a == null) ...<Widget>[
                                _identity(l, server, null, wide: false),
                                LoadState(
                                  error: loadError,
                                  padded: false,
                                  onRetry: () => unawaited(reload()),
                                ),
                                const SizedBox(height: Tk.s5),
                              ] else
                                ..._groups(
                                  l,
                                  server,
                                  a,
                                  wide: _wide =
                                      box.maxWidth >= pageHeaderCompactWidth,
                                ),
                              serverLinksGroup(context, server),
                              serverSignOutGroup(context, server),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
    );
  }

  /// A section's heading: Sign-In, Signed-In Devices, Your Data.
  Widget _heading(String text) => Padding(
    padding: const EdgeInsets.fromLTRB(Tk.s1, Tk.s3, Tk.s1, Tk.s3),
    child: Semantics(
      header: true,
      child: Text(
        text,
        style: TypeRoles.title.style(PsColors.of(context).textPrimary),
      ),
    ),
  );

  /// Who you are: your photo (tap to change it), your name with your role,
  /// your username on this server; and your name to change, a field with
  /// Save on a wide window, a row that opens it on a phone.
  Widget _identity(
    AppLocalizations l,
    PeriscopeServer server,
    _Account? a, {
    required bool wide,
  }) {
    final c = PsColors.of(context);
    final name = a?.me['name'] as String? ??
        server.accountName ??
        server.username ??
        '';
    final admin = server.role == 'admin';
    final picture = server.accountPicture;
    final who = Padding(
      padding: const EdgeInsets.all(Tk.s4),
      child: Row(
        children: <Widget>[
          Semantics(
            button: true,
            label: l.accountChangePhoto,
            child: InkWell(
              customBorder: const CircleBorder(),
              onTap: _photoBusy || a == null
                  ? null
                  : () => unawaited(_pickPhoto()),
              child: Stack(
                clipBehavior: Clip.none,
                children: <Widget>[
                  PersonAvatar(
                    name: name,
                    id: server.accountId,
                    picture: picture,
                    radius: 32,
                  ),
                  Positioned(
                    right: -2,
                    bottom: -2,
                    child: Container(
                      width: 26,
                      height: 26,
                      decoration: BoxDecoration(
                        color: c.accentFill,
                        shape: BoxShape.circle,
                        border: Border.all(color: c.surface, width: 2),
                      ),
                      child: Icon(
                        PsIcons.cameraPlus,
                        size: 14,
                        color: c.onAccent,
                      ),
                    ),
                  ),
                  if (_photoBusy)
                    Positioned.fill(
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: c.surround.withValues(alpha: 0.45),
                        ),
                        child: const Center(
                          child: SizedBox.square(
                            dimension: 22,
                            child: PsSpinner(strokeWidth: 2),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(width: Tk.s4),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Wrap(
                  spacing: Tk.s2,
                  runSpacing: Tk.s1,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: <Widget>[
                    Text(name, style: TypeRoles.title.style(c.textPrimary)),
                    Pill(
                      admin ? l.peopleRoleAdmin : l.peopleRoleMember,
                      accent: admin,
                    ),
                  ],
                ),
                const SizedBox(height: 2),
                Text(
                  l.serverAccountOn(server.username ?? '', server.title),
                  style: TypeRoles.meta.style(c.textSecondary),
                ),
                if (a != null) ...<Widget>[
                  const SizedBox(height: Tk.s2),
                  Wrap(
                    spacing: Tk.s2,
                    children: <Widget>[
                      OutlinedButton(
                        onPressed: _photoBusy
                            ? null
                            : () => unawaited(_pickPhoto()),
                        child: Text(l.accountChangePhoto),
                      ),
                      if (picture != null)
                        TextButton(
                          style: TextButton.styleFrom(
                            foregroundColor: c.danger,
                          ),
                          onPressed: _photoBusy
                              ? null
                              : () => unawaited(_removePhoto()),
                          child: Text(l.accountRemovePhoto),
                        ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
    if (a == null) return SettingsGroup(children: <Widget>[who]);
    final current = a.me['name'] as String? ?? '';
    return SettingsGroup(
      footer: wide ? null : '${l.accountNameBody} ${l.accountPhotoBody}',
      children: <Widget>[
        who,
        if (wide)
          _InlineForm(
            label: l.accountNameTitle,
            hint: l.accountNameBody,
            save: l.manageSave,
            onSave: _saving ||
                    _nameField.text.trim().isEmpty ||
                    _nameField.text.trim() == current
                ? null
                : () => unawaited(
                    _saveField(
                      '/me/name',
                      {'name': _nameField.text.trim()},
                      _nameField,
                    ),
                  ),
            field: TextField(
              controller: _nameField,
              maxLength: 80,
              autofillHints: const <String>[AutofillHints.name],
              decoration: const InputDecoration(counterText: ''),
            ),
          )
        else
          SettingsLink(
            icon: PsIcons.identificationBadge,
            title: l.accountName,
            value: current,
            onTap: () => unawaited(_rename()),
          ),
      ],
    );
  }

  List<Widget> _groups(
    AppLocalizations l,
    PeriscopeServer server,
    _Account a, {
    required bool wide,
  }) {
    final hasPassword = a.sso['has_password'] == true;
    final email = a.sso['email'] as String?;
    final twoStep = a.me['two_step'] == true;
    final left = (a.me['recovery_codes_left'] as num?)?.toInt() ?? 0;
    final links = (a.sso['links'] as List? ?? const <Object?>[])
        .map((e) => (e as Map).cast<String, Object?>())
        .toList();
    final linkedIds = links.map((e) => e['id']).toSet();
    final available = (a.sso['available'] as List? ?? const <Object?>[])
        .map((e) => (e as Map).cast<String, Object?>())
        .where((p) => !linkedIds.contains(p['id']))
        .toList();
    return <Widget>[
      _identity(l, server, a, wide: wide),

      _heading(l.serverSectionSignIn),
      // The email a provider can find you by, and the providers you sign
      // in with, in one group as the web's card (titled for both when
      // there are providers).
      SettingsGroup(
        title: links.isNotEmpty || available.isNotEmpty
            ? l.accountEmailAndSignIn
            : l.accountEmail,
        footer: wide ? null : l.accountEmailBody,
        children: <Widget>[
          if (wide)
            _InlineForm(
              label: l.accountEmailLabel,
              hint: l.accountEmailBody,
              save: l.manageSave,
              onSave: _saving || _emailField.text.trim() == (email ?? '')
                  ? null
                  : () => unawaited(_saveEmailField()),
              field: TextField(
                controller: _emailField,
                // The server's limit, as the web's field holds it to.
                maxLength: 120,
                keyboardType: TextInputType.emailAddress,
                autofillHints: const <String>[AutofillHints.email],
                decoration: const InputDecoration(counterText: ''),
              ),
            )
          else
            SettingsLink(
              icon: PsIcons.at,
              title: l.accountEmail,
              value: email ?? l.manageNotSet,
              onTap: () => unawaited(_email()),
            ),
          for (final link in links)
            SettingsRow(
              icon: PsIcons.sealCheck,
              leading: providerLogo(link['logo']),
              title: link['name'] as String,
              subtitle: link['email'] as String?,
              // Taking one away: a plain button (it asks first), not a
              // link in the accent.
              trailing: OutlinedButton(
                onPressed: () => unawaited(_removeSignIn(link)),
                child: Text(l.manageRemove),
              ),
            ),
          for (final p in available)
            SettingsLink(
              icon: PsIcons.plus,
              leading: providerLogo(p['logo']),
              title: l.accountSignInAdd(p['name'] as String),
              onTap: () => unawaited(_addSignIn(p)),
            ),
        ],
      ),
      SettingsGroup(
        title: l.accountPassword,
        children: <Widget>[
          if (hasPassword)
            if (wide)
              _ChangePassword(
                _server,
                inline: true,
                onDone: (signedOut) => ScaffoldMessenger.of(context).toast(
                  signedOut
                      ? l.accountPasswordChanged
                      : l.accountPasswordChangedAlone,
                ),
              )
            else
              SettingsLink(
                icon: PsIcons.password,
                title: l.accountPasswordChange,
                subtitle: l.accountPasswordBody,
                onTap: () => unawaited(_password()),
              )
          // Off on this server: a password couldn't be signed in with.
          else if (a.sso['password_login'] == false)
            SettingsRow(
              icon: PsIcons.password,
              title: l.accountPassword,
              subtitle: '${l.accountPasswordNone} ${l.accountPasswordSetOff}',
            )
          else ...<Widget>[
            SettingsRow(
              icon: PsIcons.password,
              title: l.accountPassword,
              subtitle: '${l.accountPasswordNone} ${l.accountPasswordSetBody}',
            ),
            // Set it now while the sign-in is fresh, or sign in again at
            // the provider first (one button each, as the web's card).
            if (a.sso['fresh'] == true)
              if (wide)
                _ChangePassword(
                  _server,
                  first: true,
                  inline: true,
                  onDone: (_) {
                    ScaffoldMessenger.of(context).toast(l.accountPasswordSetDone);
                    unawaited(reload());
                  },
                )
              else
                SettingsLink(
                  icon: PsIcons.password,
                  title: l.accountPasswordSetTitle,
                  onTap: () => unawaited(_firstPassword(null)),
                )
            else
              for (final link in links)
                SettingsLink(
                  icon: PsIcons.signIn,
                  leading: providerLogo(link['logo']),
                  title: l.accountPasswordSetAgain(link['name'] as String),
                  onTap: () => unawaited(_firstPassword(link)),
                ),
          ],
        ],
      ),
      // The row names it; no group title over it saying the same (as
      // the web console's one row).
      SettingsGroup(
        children: <Widget>[
          SettingsRow(
            icon: PsIcons.shieldCheck,
            title: l.accountTwoStep,
            subtitle: twoStep
                ? l.accountTwoStepOn(left)
                : hasPassword
                ? l.accountTwoStepOff
                : l.accountTwoStepNoPassword,
            // It's asked for at password sign-in: without one, nothing to
            // turn on.
            trailing: twoStep || !hasPassword
                ? null
                : FilledButton.tonal(
                    onPressed: () => unawaited(_twoStepOn()),
                    child: Text(l.manageTurnOn),
                  ),
          ),
          if (twoStep) ...<Widget>[
            if (hasPassword)
              SettingsLink(
                icon: PsIcons.lifebuoy,
                title: l.accountRecoveryNew,
                onTap: () => unawaited(_newCodes()),
              ),
            SettingsLink(
              icon: PsIcons.shieldCheck,
              title: l.manageTurnOff,
              onTap: () => unawaited(_twoStepOff()),
            ),
          ],
        ],
      ),

      // As the web's section: This Device first, the most recent few and
      // Show All, End All Others under the list, and a list that couldn't
      // load says so here alone.
      if (a.sessions.list case final sessions?) ...<Widget>[
        _heading(l.accountDevices),
        _devices(l, sessions),
      ] else if (a.sessions.error case final error?) ...<Widget>[
        _heading(l.accountDevices),
        SettingsGroup(
          footer: l.accountDevicesBody,
          children: <Widget>[
            LoadState(
              error: _signInsLoading ? null : error,
              onRetry: () => unawaited(_reloadSignIns()),
            ),
          ],
        ),
      ],

      // What's kept for you: your synced connections, and the routers your
      // machines wake through (the web console's Account has both too).
      _heading(l.accountSectionData),
      const BackupSettings().serverSyncGroup(context, server),
      SettingsGroup(
        title: l.settingsWakeRouters,
        footer: l.settingsWakeRouterFooter,
        children: const <Widget>[WakeRouterList()],
      ),
    ];
  }

  Widget _devices(AppLocalizations l, List<Map<String, Object?>> sessions) {
    final shown = shownSignIns(sessions, all: _allSignIns);
    final others = sessions.any((s) => s['current'] != true);
    return SettingsGroup(
      footer: l.accountDevicesBody,
      children: <Widget>[
        for (final s in shown)
          SettingsRow(
            icon: signedInIcon(s),
            title: signedInName(l, s),
            badge: s['current'] == true ? Pill(l.accountDeviceThis) : null,
            subtitle: switch (signedInLines(l, s)) {
              final lines when lines.isEmpty => null,
              final lines => lines.join('\n'),
            },
            trailing: s['current'] == true
                ? null
                : OutlinedButton(
                    onPressed: () => unawaited(_endSignIn(s)),
                    child: Text(l.accountDeviceEnd),
                  ),
          ),
        if (others || shown.length < sessions.length)
          Padding(
            padding: const EdgeInsets.fromLTRB(Tk.s2, Tk.s2, Tk.s3, Tk.s2),
            child: Row(
              children: <Widget>[
                if (shown.length < sessions.length)
                  TextButton(
                    onPressed: () => setState(() => _allSignIns = true),
                    child: Text(l.deviceShowAll(sessions.length)),
                  ),
                const Spacer(),
                if (others)
                  OutlinedButton(
                    onPressed: () => unawaited(_endSignIn(null)),
                    child: Text(l.accountDeviceEndAll),
                  ),
              ],
            ),
          ),
      ],
    );
  }
}

/// How wide Account's one column grows: room for a form, still read in one
/// line of sight.
const double accountColumnWidth = 760;

/// A wide window's field in a card with its Save, as the web console's
/// Account cards: the label above, the field and Save on one line, the
/// hint under it.
class _InlineForm extends StatelessWidget {
  const _InlineForm({
    required this.label,
    required this.field,
    required this.save,
    required this.onSave,
    this.hint,
  });

  final String label;
  final Widget field;
  final String save;

  /// Null while there's nothing to save.
  final VoidCallback? onSave;
  final String? hint;

  @override
  Widget build(BuildContext context) {
    final c = PsColors.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(Tk.s4, Tk.s3, Tk.s4, Tk.s4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          LabeledField(
            label: label,
            child: Row(
              children: <Widget>[
                Expanded(child: field),
                const SizedBox(width: Tk.s3),
                FilledButton(onPressed: onSave, child: Text(save)),
              ],
            ),
          ),
          if (hint case final hint?) ...<Widget>[
            const SizedBox(height: Tk.s2),
            Text(hint, style: TypeRoles.meta.style(c.textSecondary)),
          ],
        ],
      ),
    );
  }
}

class _ChangePassword extends StatefulWidget {
  const _ChangePassword(
    this.server, {
    this.first = false,
    this.inline = false,
    this.onDone,
  });
  final PeriscopeServer server;

  /// In a wide window's card with its button (the web console's), not a
  /// dialog: [onDone] once it's changed, with whether others were signed
  /// out, and the fields empty again.
  final bool inline;
  final ValueChanged<bool>? onDone;

  /// Setting one on an account that has none: no current password to ask
  /// for (the server wants a fresh sign-in at the provider instead).
  final bool first;

  @override
  State<_ChangePassword> createState() => _ChangePasswordState();
}

class _ChangePasswordState extends State<_ChangePassword> {
  final TextEditingController _current = TextEditingController();
  final TextEditingController _next = TextEditingController();
  final TextEditingController _again = TextEditingController();

  /// Strong enough for this server (StrengthMeter), where it asks.
  bool _strongOk = true;

  /// The server asks for a strong password (said by its judge): the hint
  /// says so, as the web console's does.
  bool _strongAsked = false;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _current.addListener(() => setState(() {}));
    _next.addListener(() => setState(() {}));
    _again.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _current.dispose();
    _next.dispose();
    _again.dispose();
    super.dispose();
  }

  bool get _filled =>
      (widget.first || _current.text.isNotEmpty) &&
      _next.text.isNotEmpty &&
      _again.text.isNotEmpty;

  Future<void> _go() async {
    if (_busy || !_filled || !_strongOk) return;
    if (_next.text != _again.text) {
      setState(() => _error = context.l10n.backupPasswordMismatch);
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final r = widget.first
          ? await widget.server.api(
              'POST',
              '/me/password/first',
              body: {'password': _next.text},
            )
          : await widget.server.api(
              'PUT',
              '/me/password',
              body: {'current': _current.text, 'password': _next.text},
            );
      // Whether other devices were signed out (the server says how many),
      // said as the web says it.
      final ended = r is Map ? r['signed_out'] : null;
      final signedOut = ended == true || (ended is num && ended > 0);
      if (!mounted) return;
      if (widget.inline) {
        _current.clear();
        _next.clear();
        _again.clear();
        setState(() => _busy = false);
        widget.onDone?.call(signedOut);
      } else {
        Navigator.of(context).pop(signedOut);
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
    final fields = Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            if (widget.inline && !widget.first) ...<Widget>[
              Text(
                l.accountPasswordBody,
                style: TypeRoles.meta.style(PsColors.of(context).textSecondary),
              ),
              const SizedBox(height: Tk.s3),
            ],
            if (!widget.first) ...<Widget>[
              PasswordField(
                controller: _current,
                labelText: l.accountPasswordCurrent,
                autofocus: !widget.inline,
              ),
              const SizedBox(height: Tk.s3),
            ],
            PasswordField(
              controller: _next,
              autofocus: widget.first && !widget.inline,
              labelText: l.accountPasswordNew,
              helperText: _strongAsked
                  ? l.accountPasswordHintStrong
                  : l.serverPasswordHint,
            ),
            StrengthMeter(
              password: _next,
              // Signed in: the server counts one's name and username as
              // it has them now.
              judge: (pw) async {
                final r = await widget.server.passwordStrength(
                  widget.server.url ?? '',
                  pw,
                  asMe: true,
                );
                if (r != null && r.required != _strongAsked && mounted) {
                  setState(() => _strongAsked = r.required);
                }
                return r;
              },
              onOk: (ok) => setState(() => _strongOk = ok),
            ),
            const SizedBox(height: Tk.s3),
            PasswordField(
              controller: _again,
              labelText: l.accountPasswordAgain,
              onSubmitted: (_) => unawaited(_go()),
            ),
            if (_error != null) ...<Widget>[
              const SizedBox(height: Tk.s3),
              Text(
                _error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ],
          ],
        );
    final go = FilledButton(
      onPressed: _busy || !_filled || !_strongOk
          ? null
          : () => unawaited(_go()),
      child: Text(
        widget.first ? l.accountPasswordSetSave : l.accountPasswordChange,
      ),
    );
    if (widget.inline) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(Tk.s4, Tk.s3, Tk.s4, Tk.s4),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            fields,
            const SizedBox(height: Tk.s4),
            Align(alignment: AlignmentDirectional.centerEnd, child: go),
          ],
        ),
      );
    }
    return AlertDialog(
      title: DialogTitle(
        widget.first ? l.accountPasswordSetTitle : l.accountPasswordChange,
      ),
      content: DialogWidth(child: fields),
      actions: <Widget>[
        TextButton(
          onPressed: _busy ? null : () => Navigator.of(context).pop(),
          child: Text(l.commonCancel),
        ),
        go,
      ],
    );
  }
}

/// Turning on two-step verification: the key to scan or type into an
/// authenticator app, then a code from it to prove it works. Pops with the
/// recovery codes.
class _TwoStepSetup extends StatefulWidget {
  const _TwoStepSetup(this.server);
  final PeriscopeServer server;

  @override
  State<_TwoStepSetup> createState() => _TwoStepSetupState();
}

class _TwoStepSetupState extends State<_TwoStepSetup> {
  final TextEditingController _code = TextEditingController();
  Map<String, Object?>? _setup;
  String? _error;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _code.addListener(() => setState(() {}));
    unawaited(_start());
  }

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  Future<void> _start() async {
    try {
      final body = await widget.server.api('POST', '/me/two-step') as Map;
      if (mounted) setState(() => _setup = body.cast<String, Object?>());
    } on ServerException catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
  }

  Future<void> _confirm() async {
    if (_busy || _code.text.trim().isEmpty) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final body = await widget.server.api(
        'POST',
        '/me/two-step/confirm',
        body: {'code': _code.text.trim()},
      ) as Map;
      if (mounted) {
        Navigator.of(context)
            .pop((body['recovery_codes'] as List).cast<String>());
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
    final setup = _setup;
    return AlertDialog(
      title: DialogTitle(l.accountTwoStepSetup),
      content: DialogWidth(
        child: setup == null
            ? Padding(
                padding: const EdgeInsets.all(Tk.s5),
                child: _error == null
                    ? const Center(child: PsSpinner())
                    : Text(
                        _error!,
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.error,
                        ),
                      ),
              )
            : SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    Text(l.accountTwoStepScan),
                    const SizedBox(height: Tk.s3),
                    Center(
                      child: Container(
                        color: Colors.white,
                        padding: const EdgeInsets.all(Tk.s2),
                        child: SvgPicture.string(
                          setup['qr'] as String,
                          width: 180,
                          height: 180,
                        ),
                      ),
                    ),
                    // On a phone, the authenticator is likely on it: the key
                    // handed straight to it, as the web console offers.
                    if (Theme.of(context).platform == TargetPlatform.android ||
                        Theme.of(context).platform == TargetPlatform.iOS) ...<Widget>[
                      const SizedBox(height: Tk.s3),
                      Center(
                        child: OutlinedButton(
                          onPressed: () => unawaited(
                            launchUrl(
                              Uri.parse(setup['uri'] as String),
                              mode: LaunchMode.externalApplication,
                            ),
                          ),
                          child: Text(l.accountTwoStepOpenApp),
                        ),
                      ),
                    ],
                    const SizedBox(height: Tk.s3),
                    Text(
                      l.accountTwoStepKey,
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                    SelectableText(
                      setup['secret'] as String,
                      style: monoStyle(context, size: 14),
                    ),
                    const SizedBox(height: Tk.s3),
                    LabeledField(label: l.serverTwoStepCode, child: TextField(
                      controller: _code,
                      autofocus: true,
                      enabled: !_busy,
                      keyboardType: TextInputType.number,
                      autofillHints: const <String>[AutofillHints.oneTimeCode],
                      decoration: InputDecoration(
                        hintText: '123456',
                      ),
                      onSubmitted: (_) => unawaited(_confirm()),
                    )),
                    if (_error != null) ...<Widget>[
                      const SizedBox(height: Tk.s3),
                      Text(
                        _error!,
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.error,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
      ),
      actions: <Widget>[
        TextButton(
          onPressed: _busy ? null : () => Navigator.of(context).pop(),
          child: Text(l.commonCancel),
        ),
        FilledButton(
          onPressed: setup == null || _busy || _code.text.trim().isEmpty
              ? null
              : () => unawaited(_confirm()),
          child: Text(l.accountTwoStepConfirm),
        ),
      ],
    );
  }
}
