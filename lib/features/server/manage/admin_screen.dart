import 'package:periscope/core/theme/ps_icons.g.dart';

import 'dart:async';

import 'package:flutter/material.dart';

import '../../../app/app_scope.dart';
import '../../../core/theme/theme.dart';
import '../../../core/theme/tokens.dart';
import '../../../core/widgets/adaptive.dart';
import '../../../core/widgets/page_parts.dart';
import '../../../core/widgets/password_field.dart';
import '../../../core/widgets/settings_widgets.dart';
import '../../../l10n/l10n.dart';
import '../periscope_server.dart';
import '../provider_logo.dart';
import '../../files/downloads.dart' show formatBytes;
import 'backups_screen.dart';
import 'deploy_screen.dart';
import 'manage_common.dart';
import 'overview.dart';
import 'people_screen.dart';
import 'server_log_screen.dart';
import 'sso.dart';
import '../../../core/widgets/pill_choice.dart';
import '../../../core/widgets/toast.dart';

class _Admin {
  const _Admin(this.settings, this.email, this.sso, this.alerts, this.health);
  final Map<String, Object?> settings;
  final Map<String, Object?> email;
  final Map<String, Object?> sso;
  final Map<String, Object?> alerts;

  /// How it's doing (Overview); null from a server too old to say.
  final Map<String, Object?>? health;
}

/// The server's own settings: its name, the password policy, email for
/// resets and invites, and the single sign-on providers. Admins only.
class ServerAdminScreen extends StatefulWidget {
  const ServerAdminScreen({super.key});

  @override
  State<ServerAdminScreen> createState() => _ServerAdminScreenState();
}

class _ServerAdminScreenState extends State<ServerAdminScreen>
    with ServerLoader<ServerAdminScreen, _Admin> {
  PeriscopeServer get _server => AppScope.of(context).server!;

  Future<Map<String, Object?>> _get(String path) async =>
      ((await _server.api('GET', path)) as Map).cast<String, Object?>();

  @override
  Future<_Admin> fetch() async => _Admin(
    await _get('/settings'),
    await _get('/email'),
    await _get('/oidc/providers'),
    await _get('/alerts'),
    await _health(),
  );

  /// Null from a server too old to say, or one that couldn't this time:
  /// the rest of Server still opens, without the Overview.
  Future<Map<String, Object?>?> _health() async {
    try {
      return await _get('/health');
    } on ServerException {
      return null;
    }
  }

  /// Where an Overview line is fixed: a section here, or another place.
  void _fix(String to) {
    Widget? page = switch (to) {
      '/deploy' => const DeployScreen(),
      '/people' => const PeopleScreen(),
      'backups' => const BackupsScreen(),
      _ => null,
    };
    if (page == null) return _open(to);
    // Back from fixing it, the Overview says how it stands now.
    unawaited(
      Navigator.of(context)
          .push(MaterialPageRoute<void>(builder: (_) => page))
          .then((_) => reload()),
    );
  }

  Future<void> _put(Map<String, Object> change, {String? done}) async {
    if (await attempt(
      context,
      () => _server.api('PUT', '/settings', body: change),
      done: done ?? context.l10n.manageSaved,
    )) {
      await reload();
    }
  }

  Future<void> _rename() async {
    final l = context.l10n;
    final name = await askText(
      context,
      title: l.adminServerName,
      body: l.adminServerNameBody,
      label: l.adminServerNameLabel,
      initial: data!.settings['name'] as String? ?? '',
      maxLength: 60,
      allowEmpty: true,
    );
    if (name != null) await _put({'name': name});
  }

  Future<void> _editEmail() async {
    final saved = await showDialog<bool>(
      context: context,
      builder: (_) => _EmailDialog(_server, data!.email),
    );
    if (saved == true) await reload();
  }

  Future<void> _editProvider([Map<String, Object?>? provider]) async {
    final saved = await showDialog<bool>(
      context: context,
      builder: (_) => _ProviderDialog(
        _server,
        provider,
        redirect: data!.sso['redirect_url'] as String? ?? '',
      ),
    );
    if (saved == true) await reload();
  }

  Future<void> _removeProvider(Map<String, Object?> p) async {
    final l = context.l10n;
    if (!await confirmAction(
      context,
      title: l.adminSsoRemoveTitle('${p['name']}'),
      body: l.adminSsoRemoveBody,
      action: l.manageRemove,
    )) {
      return;
    }
    if (!mounted) return;
    if (await attempt(
      context,
      () => _server.api('DELETE', '/oidc/providers/${p['id']}'),
      done: l.adminSsoRemoved,
    )) {
      await reload();
    }
  }

  Future<void> _saveAlerts(Map<String, Object> change) async {
    if (await attempt(
      context,
      () => _server.api('PUT', '/alerts', body: change),
      done: context.l10n.manageSaved,
    )) {
      await reload();
    }
  }

  /// What the alerts' address is called for [format]: its server, or a
  /// webhook (the web console's words).
  static String _hookLabel(AppLocalizations l, Object? format) =>
      switch (format) {
        'ntfy' => l.adminAlertsServerNtfy,
        'gotify' => l.adminAlertsServerGotify,
        'apprise' => l.adminAlertsServerApprise,
        _ => l.adminAlertsWebhook,
      };

  Future<void> _alertWebhook(Object? format) async {
    final l = context.l10n;
    final hook = await askText(
      context,
      title: _hookLabel(l, format),
      label: _hookLabel(l, format),
      allowEmpty: true,
      keyboard: TextInputType.url,
    );
    if (hook != null) await _saveAlerts({'webhook': hook});
  }

  Future<void> _alertTopic(bool ntfy) async {
    final l = context.l10n;
    final topic = await askText(
      context,
      title: ntfy ? l.adminAlertsTopic : l.adminAlertsTag,
      label: ntfy ? l.adminAlertsTopic : l.adminAlertsTag,
      initial: '${data!.alerts['topic'] ?? ''}',
      allowEmpty: !ntfy,
    );
    if (topic != null) await _saveAlerts({'topic': topic});
  }

  Future<void> _alertToken() async {
    final l = context.l10n;
    final token = await askText(
      context,
      title: l.adminAlertsAppToken,
      label: l.adminAlertsAppToken,
      allowEmpty: true,
    );
    if (token != null) await _saveAlerts({'token': token});
  }

  Future<void> _alertGrace() async {
    final l = context.l10n;
    final minutes = await askText(
      context,
      title: l.adminAlertsGrace,
      label: l.adminAlertsGrace,
      initial: '${data!.alerts['grace_minutes']}',
      keyboard: TextInputType.number,
    );
    final n = int.tryParse(minutes ?? '');
    if (n != null) await _saveAlerts({'grace_minutes': n});
  }

  Future<void> _alertTest() async {
    final l = context.l10n;
    Map? result;
    if (!await attempt(context, () async {
      result = await _server.api('POST', '/alerts/test') as Map;
    })) {
      return;
    }
    if (!mounted) return;
    final results = result?['results'] as Map?;
    final hook = results?['webhook'];
    final mail = results?['email'];
    final failed = <String>[
      if (hook != null && hook != 'ok') l.adminAlertsTestFailed('$hook'),
      if (mail != null && mail != 'sent') l.adminAlertsTestEmailFailed('$mail'),
    ];
    final text = failed.isEmpty ? l.adminAlertsTestSent : failed.join(' ');
    ScaffoldMessenger.of(context).toast(text, error: failed.isNotEmpty);
  }

  Future<void> _passwordLogin(bool on) async {
    if (await attempt(
      context,
      () => _server.api('PUT', '/oidc/password-login', body: {'on': on}),
    )) {
      await reload();
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final a = data;
    return Scaffold(
      body: AdaptivePage(
        header: PageHeader(title: l.manageServerSettings, intro: l.serverIntro),
        children: a == null
            ? <Widget>[
                FullWidth(
                  child: LoadState(
                    error: loadError,
                    padded: false,
                    onRetry: () => unawaited(reload()),
                  ),
                ),
              ]
            : _groups(l, a),
      ),
    );
  }

  /// Ticks whenever this page's state changes, so an open section (a route
  /// of its own, which Back closes) draws what changed.
  final ValueNotifier<int> _changed = ValueNotifier<int>(0);

  @override
  void setState(VoidCallback fn) {
    super.setState(fn);
    _changed.value++;
  }

  @override
  void dispose() {
    _changed.dispose();
    super.dispose();
  }

  /// A section (the web console's tab) as a page of its own: Back, on any
  /// platform, comes back to the list of sections.
  void _open(String section) {
    final l = context.l10n;
    unawaited(
      Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => Scaffold(
            appBar: AppBar(title: Text(_title(l, section))),
            body: ValueListenableBuilder<int>(
              valueListenable: _changed,
              builder: (_, _, _) => data == null
                  ? LoadState(
                      error: loadError,
                      onRetry: () => unawaited(reload()),
                    )
                  : AdaptivePage(children: _groups(l, data!, section)),
            ),
          ),
        ),
      ),
    );
  }

  static String _title(AppLocalizations l, String section) => switch (section) {
    'overview' => l.serverSectionOverview,
    'general' => l.serverSectionGeneral,
    'sign-in' => l.serverSectionSignIn,
    'notifications' => l.serverSectionNotifications,
    'features' => l.serverSectionFeatures,
    'connection' => l.serverSectionConnection,
    _ => l.serverSectionDiagnostics,
  };

  List<Widget> _groups(AppLocalizations l, _Admin a, [String? section]) {
    final s = a.settings;
    final relay = (s['relay'] as Map?)?.cast<String, Object?>();
    final email = a.email;
    final providers = <Map<String, Object?>>[
      for (final p in (a.sso['providers'] as List? ?? const <Object?>[]))
        (p as Map).cast<String, Object?>(),
    ];
    final policy = s['password_policy'] as String? ?? 'standard';
    final loginLocked = a.sso['password_login_locked'] == true;
    if (section == null) {
      // Its sections, as the web console's tabs, each a page further in.
      Widget link(
        String key,
        IconData icon,
        String title,
        String summary, {
        Widget? badge,
      }) => SettingsLink(
        icon: icon,
        title: title,
        subtitle: summary,
        badge: badge,
        onTap: () => key == 'backups'
            ? unawaited(
                Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => const BackupsScreen(),
                  ),
                ),
              )
            : _open(key),
      );
      final health = a.health;
      final needs = health == null ? 0 : healthNeeds(health, l);
      return <Widget>[
        SettingsGroup(
          children: <Widget>[
            if (health != null)
              link(
                'overview',
                PsIcons.heartbeat,
                l.serverSectionOverview,
                needs > 0 ? l.healthNeedsYou(needs) : l.healthAllSet,
                badge: needs > 0
                    ? Icon(
                        PsIcons.warning,
                        size: 18,
                        color: PsColors.of(context).accent,
                      )
                    : null,
              ),
            link(
              'general',
              PsIcons.hardDrives,
              l.serverSectionGeneral,
              l.serverSectionGeneralBody,
            ),
            link(
              'sign-in',
              PsIcons.signIn,
              l.serverSectionSignIn,
              l.serverSectionSignInBody,
            ),
            link(
              'notifications',
              PsIcons.bellRinging,
              l.serverSectionNotifications,
              l.serverSectionNotificationsBody,
            ),
            link(
              'features',
              PsIcons.puzzlePiece,
              l.serverSectionFeatures,
              l.serverSectionFeaturesBody,
            ),
            link(
              'connection',
              PsIcons.network,
              l.serverSectionConnection,
              l.serverSectionConnectionBody,
            ),
            link(
              'backups',
              PsIcons.archive,
              l.manageBackups,
              l.manageBackupsBody,
            ),
            link(
              'diagnostics',
              PsIcons.stethoscope,
              l.serverSectionDiagnostics,
              l.serverSectionDiagnosticsBody,
            ),
          ],
        ),
      ];
    }
    return switch (section) {
      'overview' => <Widget>[
        if (a.health case final health?)
          ServerOverview(health: health, onOpen: _fix),
      ],
      'general' => <Widget>[
        SettingsGroup(
          children: <Widget>[
            SettingsLink(
              icon: PsIcons.identificationBadge,
              title: l.adminServerName,
              value: (s['name'] as String?) ?? 'Periscope',
              onTap: () => unawaited(_rename()),
            ),
          ],
        ),
        // From a server too old for the Overview, what it said here before.
        if (a.health == null)
          SettingsGroup(
            title: l.adminAbout,
            children: <Widget>[
              SettingsRow(
                icon: PsIcons.hash,
                title: l.adminAboutVersion,
                subtitle: '${s['version']}',
              ),
              SettingsRow(
                icon: PsIcons.users,
                title: l.adminAboutPeople,
                subtitle: '${s['people']}',
              ),
              SettingsRow(
                icon: PsIcons.monitor,
                title: l.adminAboutComputers,
                subtitle: '${s['devices']}',
              ),
            ],
          ),
      ],
      'sign-in' => <Widget>[
        SettingsGroup(
          children: <Widget>[
            SettingsRow(
              icon: PsIcons.listChecks,
              title: l.adminPolicy,
              // What the chosen one asks for, as the web console says it.
              subtitle: policy == 'strong'
                  ? l.adminPolicyStrongBody
                  : l.adminPolicyStandardBody,
              below: PillChoice<String>(
                options: <PillOption<String>>[
                  PillOption<String>('standard', l.adminPolicyStandard),
                  PillOption<String>('strong', l.adminPolicyStrong),
                ],
                value: policy,
                onChanged: (v) => unawaited(_put({'password_policy': v})),
              ),
            ),
          ],
        ),
        SettingsGroup(
          title: l.adminSso,
          footer: l.adminSsoBody(a.sso['redirect_url'] as String? ?? ''),
          children: <Widget>[
            if (providers.isEmpty)
              SettingsRow(icon: PsIcons.sealCheck, title: l.adminSsoNone),
            // As the web's rows: Off beside the name, the issuer, then
            // what it does; one set by the environment says so instead
            // of offering changes.
            for (final p in providers)
              SettingsRow(
                icon: PsIcons.sealCheck,
                leading: providerLogo(p['logo']),
                title: '${p['name']}',
                // Pills beside the name (a phone has no room at the end
                // of the row for the longer one).
                badge: p['enabled'] == false || p['locked'] == true
                    ? Wrap(
                        spacing: Tk.s2,
                        runSpacing: Tk.s1,
                        children: <Widget>[
                          if (p['enabled'] == false) Pill(l.adminSsoOff),
                          if (p['locked'] == true)
                            Pill(
                              l.adminSsoLocked,
                              tooltip: l.adminSsoLockedTip,
                            ),
                        ],
                      )
                    : null,
                subtitle: '${p['issuer']}\n${ssoSummary(l, p)}',
                onTap: p['locked'] == true
                    ? null
                    : () => unawaited(_editProvider(p)),
                trailing: p['locked'] == true
                    ? null
                    : IconButton(
                        tooltip: l.manageRemove,
                        icon: const Icon(PsIcons.minusCircle, size: 20),
                        onPressed: () => unawaited(_removeProvider(p)),
                      ),
              ),
            SettingsLink(
              icon: PsIcons.plus,
              title: l.adminSsoAdd,
              onTap: () => unawaited(_editProvider()),
            ),
            if (providers.isNotEmpty)
              SettingsRow(
                icon: PsIcons.asterisk,
                title: l.adminPasswordLogin,
                subtitle: loginLocked
                    ? l.adminPasswordLoginLocked
                    : l.adminPasswordLoginBody,
                trailing: Switch(
                  value: a.sso['password_login'] != false,
                  onChanged: loginLocked
                      ? null
                      : (v) => unawaited(_passwordLogin(v)),
                ),
              ),
          ],
        ),
      ],
      'notifications' => <Widget>[
        SettingsGroup(
          title: l.adminEmail,
          footer: email['locked'] == true
              ? l.adminEmailLocked
              : l.adminEmailBody,
          children: <Widget>[
            SettingsLink(
              icon: PsIcons.envelopeSimple,
              title: l.adminEmail,
              subtitle: email['enabled'] == true
                  ? l.adminEmailOn('${email['from']}')
                  : l.adminEmailOff,
              onTap: () => unawaited(_editEmail()),
            ),
          ],
        ),
        SettingsGroup(
          title: l.adminAlerts,
          footer: a.alerts['locked'] == true
              ? l.adminAlertsLocked
              : l.adminAlertsBody,
          children: <Widget>[
            SettingsLink(
              icon: PsIcons.webhooksLogo,
              title: _hookLabel(l, a.alerts['format']),
              value: a.alerts['webhook_set'] == true
                  ? '${a.alerts['webhook_hint']}'
                  : l.adminAlertsWebhookNone,
              onTap: a.alerts['locked'] == true
                  ? null
                  : () => unawaited(_alertWebhook(a.alerts['format'])),
            ),
            SettingsRow(
              icon: PsIcons.bracketsCurly,
              title: l.adminAlertsFormat,
              below: Wrap(
                spacing: Tk.s2,
                children: <Widget>[
                  for (final (value, label) in const <(String, String)>[
                    ('ntfy', 'ntfy'),
                    ('gotify', 'Gotify'),
                    ('apprise', 'Apprise'),
                    ('discord', 'Discord'),
                    ('slack', 'Slack'),
                    ('generic', 'JSON'),
                  ])
                    ChoiceChip(
                      label: Text(label),
                      materialTapTargetSize: MaterialTapTargetSize.padded,
                      selected: (a.alerts['format'] ?? 'generic') == value,
                      onSelected: a.alerts['locked'] == true
                          ? null
                          : (_) => unawaited(_saveAlerts({'format': value})),
                    ),
                ],
              ),
            ),
            if (const <String>['ntfy', 'apprise'].contains(a.alerts['format']))
              SettingsLink(
                icon: PsIcons.rss,
                title: a.alerts['format'] == 'ntfy'
                    ? l.adminAlertsTopic
                    : l.adminAlertsTag,
                value: '${a.alerts['topic'] ?? ''}',
                onTap: a.alerts['locked'] == true
                    ? null
                    : () =>
                          unawaited(_alertTopic(a.alerts['format'] == 'ntfy')),
              ),
            if (const <String>['ntfy', 'gotify'].contains(a.alerts['format']))
              SettingsLink(
                icon: PsIcons.ticket,
                title: a.alerts['format'] == 'gotify'
                    ? l.adminAlertsAppToken
                    : l.adminAlertsAccessToken,
                value: a.alerts['token_set'] == true
                    ? '\u2022\u2022\u2022\u2022\u2022\u2022'
                    : l.adminAlertsWebhookNone,
                onTap: a.alerts['locked'] == true
                    ? null
                    : () => unawaited(_alertToken()),
              ),
            SettingsRow(
              icon: PsIcons.mailbox,
              title: l.adminAlertsEmail,
              // Who gets it, or what it needs first, as the web's.
              subtitle: a.alerts['email_possible'] == true
                  ? l.adminAlertsEmailBody
                  : l.adminAlertsEmailNeeds,
              trailing: Switch(
                value: a.alerts['email'] == true,
                onChanged:
                    a.alerts['locked'] == true ||
                        a.alerts['email_possible'] != true
                    ? null
                    : (v) => unawaited(_saveAlerts({'email': v})),
              ),
            ),
            SettingsLink(
              icon: PsIcons.timer,
              title: l.adminAlertsGrace,
              value: '${a.alerts['grace_minutes']}',
              onTap: a.alerts['locked'] == true
                  ? null
                  : () => unawaited(_alertGrace()),
            ),
            // Nothing to test until a webhook or email is set: dimmed and
            // not tappable, as the web's button.
            if (a.alerts['webhook_set'] != true && a.alerts['email'] != true)
              Opacity(
                opacity: 0.5,
                child: SettingsLink(
                  icon: PsIcons.megaphone,
                  title: l.adminAlertsTest,
                ),
              )
            else
              SettingsLink(
                icon: PsIcons.megaphone,
                title: l.adminAlertsTest,
                onTap: () => unawaited(_alertTest()),
              ),
          ],
        ),
      ],
      'features' => <Widget>[
        SettingsGroup(
          children: <Widget>[
            SettingsSwitch(
              icon: PsIcons.terminal,
              title: l.adminWebTerminal,
              subtitle: s['web_terminal_locked'] == true
                  ? '${l.adminWebTerminalBody} ${l.adminWebTerminalLocked}'
                  : l.adminWebTerminalBody,
              value: s['web_terminal'] == true,
              onChanged: s['web_terminal_locked'] == true
                  ? null
                  : (v) => unawaited(_put({'web_terminal': v})),
            ),
            SettingsSwitch(
              icon: PsIcons.image,
              title: l.adminPictures,
              subtitle: l.adminPicturesBody,
              value: s['computer_pictures'] != false,
              onChanged: (v) => unawaited(_put({'computer_pictures': v})),
            ),
            SettingsSwitch(
              icon: PsIcons.handPalm,
              title: l.adminBlockInput,
              subtitle: l.adminBlockInputBody,
              value: s['block_input'] != false,
              onChanged: (v) => unawaited(_put({'block_input': v})),
            ),
          ],
        ),
      ],
      'connection' => <Widget>[
        SettingsGroup(
          children: <Widget>[
            // As the web's page: the address, and whether it's set (or
            // taken from how the server was reached).
            SettingsRow(
              icon: PsIcons.mapPin,
              title: l.adminAboutAddress,
              subtitle: s['public_url'] is String
                  ? '${s['public_url']}\n${l.serverAddressSet}'
                  : '${s['address']}',
            ),
            // The relay, and what it's for (or how to turn it on).
            SettingsRow(
              icon: PsIcons.path,
              title: l.adminAboutRelay,
              subtitle: relay == null
                  ? l.serverRelayOffBody
                  : '${relayText(l, relay.cast<String, Object?>(), '${s['address']}')}\n'
                        '${l.serverRelayBody((relay['port'] as num?)?.toInt() ?? 0)}',
            ),
          ],
        ),
      ],
      _ => <Widget>[
        // Diagnostics: the log, and where the server keeps its files (for
        // the person at its shell).
        SettingsGroup(
          children: <Widget>[
            if (s['data'] case final Map data)
              SettingsRow(
                icon: PsIcons.database,
                title: l.adminAboutData,
                subtitle: l.adminAboutDataValue(
                  '${data['folder']}',
                  _size((data['size'] as num?)?.toInt() ?? 0),
                ),
              ),
            if (s['agents_folder'] is String)
              SettingsRow(
                icon: PsIcons.package,
                title: l.adminAboutBuilds,
                subtitle: '${s['agents_folder']}',
              ),
            // Then the log, as the web's page orders them.
            SettingsLink(
              icon: PsIcons.scroll,
              title: l.adminServerLog,
              subtitle: l.adminServerLogBody,
              onTap: () => unawaited(
                Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => const ServerLogScreen(),
                  ),
                ),
              ),
            ),
          ],
        ),
      ],
    };
  }
}

// In powers of 1024, as every other size here and on the web.
String _size(int bytes) => formatBytes(bytes);

/// The SMTP settings; saving, or trying them without saving.
class _EmailDialog extends StatefulWidget {
  const _EmailDialog(this.server, this.email);
  final PeriscopeServer server;
  final Map<String, Object?> email;

  @override
  State<_EmailDialog> createState() => _EmailDialogState();
}

class _EmailDialogState extends State<_EmailDialog> {
  late final TextEditingController _host = TextEditingController(
    text: widget.email['host'] as String? ?? '',
  );
  late final TextEditingController _port = TextEditingController(
    text: '${widget.email['port'] ?? 587}',
  );
  late final TextEditingController _user = TextEditingController(
    text: widget.email['user'] as String? ?? '',
  );
  late final TextEditingController _from = TextEditingController(
    text: widget.email['from'] as String? ?? '',
  );
  final TextEditingController _pass = TextEditingController();
  final TextEditingController _to = TextEditingController();
  late bool _secure = widget.email['secure'] == true;
  late bool _changingPass = (widget.email['pass'] as String? ?? '').isEmpty;
  String? _error;
  String? _note;
  bool _busy = false;
  String? _action;

  bool get _locked => widget.email['locked'] == true;

  /// A saved password only goes to the server it was saved for, as it was
  /// saved (the server holds to it): another server, port, username, or
  /// TLS changed, asks for it again.
  bool get _elsewhere =>
      (widget.email['pass'] as String? ?? '').isNotEmpty &&
      (_host.text.trim().toLowerCase() !=
              (widget.email['host'] as String? ?? '').trim().toLowerCase() ||
          (int.tryParse(_port.text.trim()) ?? 587) !=
              ((widget.email['port'] as num?)?.toInt() ?? 587) ||
          _secure != (widget.email['secure'] == true) ||
          _user.text.trim() != (widget.email['user'] as String? ?? '').trim());

  /// Asked for by that alone: kept again when the server and username go
  /// back to the saved ones with nothing typed.
  bool _askedAgain = false;

  void _edited() {
    setState(() {
      if (_elsewhere && !_changingPass) {
        _changingPass = true;
        _askedAgain = true;
      } else if (!_elsewhere && _askedAgain && _pass.text.isEmpty) {
        _changingPass = false;
        _askedAgain = false;
      }
    });
  }

  @override
  void initState() {
    super.initState();
    _host.addListener(_edited);
    _port.addListener(_edited);
    _user.addListener(_edited);
  }

  @override
  void dispose() {
    for (final c in <TextEditingController>[
      _host,
      _port,
      _user,
      _from,
      _pass,
      _to,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  Map<String, Object?> get _form => <String, Object?>{
    'host': _host.text.trim(),
    'from': _from.text.trim(),
    'port': int.tryParse(_port.text.trim()),
    'secure': _secure,
    'user': _user.text.trim(),
    // Untouched keeps the saved one.
    'pass': _changingPass ? _pass.text : null,
  };

  Future<void> _run(
    Future<void> Function() go, {
    String? note,
    required String action,
  }) async {
    setState(() {
      _busy = true;
      _action = action;
      _error = null;
      _note = null;
    });
    try {
      await go();
      if (mounted) {
        setState(() {
          _busy = false;
          _action = null;
          _note = note;
        });
      }
    } on ServerException catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _action = null;
          _error = e.message;
        });
      }
    }
  }

  Future<void> _save() async {
    final l = context.l10n;
    await _run(() async {
      await widget.server.api('PUT', '/email', body: _form);
      if (mounted) {
        ScaffoldMessenger.of(context).toast(l.adminEmailSaved);
        Navigator.of(context).pop(true);
      }
    }, action: 'save');
  }

  Future<void> _test() async {
    final l = context.l10n;
    await _run(
      () => widget.server.api(
        'POST',
        '/email/test',
        body: <String, Object?>{..._form, 'to': _to.text.trim()},
      ),
      note: l.adminEmailTestSent,
      action: 'test',
    );
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    return AlertDialog(
      title: DialogTitle(l.adminEmail),
      content: DialogWidth(
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              if (_locked) ...<Widget>[
                Text(l.adminEmailLocked),
                const SizedBox(height: Tk.s3),
              ],
              LabeledField(
                label: l.adminEmailHost,
                child: TextField(
                  controller: _host,
                  enabled: !_locked,
                  keyboardType: TextInputType.url,
                  autocorrect: false,
                  decoration: InputDecoration(),
                ),
              ),
              LabeledField(
                label: l.adminEmailPort,
                child: TextField(
                  controller: _port,
                  enabled: !_locked,
                  keyboardType: TextInputType.number,
                  decoration: InputDecoration(),
                ),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                value: _secure,
                onChanged: _locked
                    ? null
                    : (v) {
                        _secure = v;
                        _edited();
                      },
                title: Text(l.adminEmailSecure),
              ),
              LabeledField(
                label: l.adminEmailUser,
                child: TextField(
                  controller: _user,
                  enabled: !_locked,
                  autocorrect: false,
                  decoration: InputDecoration(),
                ),
              ),
              const SizedBox(height: Tk.s2),
              if (_changingPass) ...<Widget>[
                PasswordField(controller: _pass, labelText: l.adminEmailPass),
                if (_elsewhere)
                  Padding(
                    padding: const EdgeInsets.only(top: Tk.s1),
                    child: Text(
                      l.adminEmailPassAgain,
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ),
              ] else
                Row(
                  children: <Widget>[
                    Expanded(child: Text('${l.adminEmailPass}: ••••••••')),
                    if (!_locked)
                      TextButton(
                        onPressed: () => setState(() => _changingPass = true),
                        child: Text(l.adminEmailPassChange),
                      ),
                  ],
                ),
              LabeledField(
                label: l.adminEmailFrom,
                child: TextField(
                  controller: _from,
                  enabled: !_locked,
                  keyboardType: TextInputType.emailAddress,
                  decoration: InputDecoration(hintText: l.adminEmailFromHint),
                ),
              ),
              if (!_locked) ...<Widget>[
                const SizedBox(height: Tk.s4),
                Row(
                  children: <Widget>[
                    Expanded(
                      child: LabeledField(
                        label: l.adminEmailTestTo,
                        child: TextField(
                          controller: _to,
                          keyboardType: TextInputType.emailAddress,
                          decoration: InputDecoration(),
                          onChanged: (_) => setState(() {}),
                        ),
                      ),
                    ),
                    const SizedBox(width: Tk.s2),
                    OutlinedButton(
                      onPressed: _busy || _to.text.trim().isEmpty
                          ? null
                          : () => unawaited(_test()),
                      child: _busy && _action == 'test'
                          ? const SizedBox.square(
                              dimension: 18,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : Text(l.adminEmailTest),
                    ),
                  ],
                ),
              ],
              if (_note != null) ...<Widget>[
                const SizedBox(height: Tk.s3),
                Text(_note!),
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
        TextButton(
          onPressed: _busy ? null : () => Navigator.of(context).pop(false),
          child: Text(_locked ? l.manageDone : l.commonCancel),
        ),
        if (!_locked)
          FilledButton(
            onPressed: _busy ? null : () => unawaited(_save()),
            child: _busy && _action == 'save'
                ? const SizedBox.square(
                    dimension: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : Text(l.manageSave),
          ),
      ],
    );
  }
}

/// Adds or edits a single sign-on provider; the server checks the
/// provider's address as it saves, which can take a moment.
class _ProviderDialog extends StatefulWidget {
  const _ProviderDialog(this.server, this.provider, {required this.redirect});
  final PeriscopeServer server;
  final Map<String, Object?>? provider;
  final String redirect;

  @override
  State<_ProviderDialog> createState() => _ProviderDialogState();
}

class _ProviderDialogState extends State<_ProviderDialog> {
  late final Map<String, Object?> _p = widget.provider ?? const {};
  // A new one starts as Authentik, as the web's dialog.
  late final TextEditingController _name = TextEditingController(
    text: _p['name'] as String? ?? 'Authentik',
  );

  /// The Provider chosen for a new one (its example issuer address shows);
  /// none when changing one.
  late String _preset = _adding ? 'Authentik' : '';
  late final TextEditingController _issuer = TextEditingController(
    text: _p['issuer'] as String? ?? '',
  );
  late final TextEditingController _clientId = TextEditingController(
    text: _p['client_id'] as String? ?? '',
  );
  final TextEditingController _secret = TextEditingController();
  late final TextEditingController _redirect = TextEditingController(
    text: widget.redirect,
  );
  late final TextEditingController _scopes = TextEditingController(
    text: _p['scopes'] as String? ?? 'openid profile email',
  );
  late final TextEditingController _claim = TextEditingController(
    text: _p['admin_claim'] as String? ?? '',
  );
  late final TextEditingController _value = TextEditingController(
    text: _p['admin_value'] as String? ?? '',
  );
  late bool _linkByEmail = _p['link_by_email'] != false;
  late bool _autoRegister = _p['auto_register'] == true;
  late bool _enabled = _p['enabled'] != false;
  String? _error;
  bool _busy = false;

  bool get _adding => widget.provider == null;

  @override
  void initState() {
    super.initState();
    for (final c in <TextEditingController>[
      _name,
      _issuer,
      _clientId,
      _secret,
    ]) {
      c.addListener(() => setState(() {}));
    }
  }

  @override
  void dispose() {
    for (final c in <TextEditingController>[
      _name,
      _issuer,
      _clientId,
      _secret,
      _redirect,
      _scopes,
      _claim,
      _value,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  bool get _ready =>
      _name.text.trim().isNotEmpty &&
      _issuer.text.trim().isNotEmpty &&
      _clientId.text.trim().isNotEmpty &&
      (!_adding || _secret.text.isNotEmpty);

  Future<void> _save() async {
    final l = context.l10n;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final body = <String, Object>{
        'name': _name.text.trim(),
        'issuer': _issuer.text.trim(),
        'client_id': _clientId.text.trim(),
        'client_secret': _secret.text,
        'scopes': _scopes.text.trim(),
        'link_by_email': _linkByEmail,
        'auto_register': _autoRegister,
        'admin_claim': _claim.text.trim(),
        'admin_value': _value.text.trim(),
        'enabled': _enabled,
      };
      await widget.server.api(
        _adding ? 'POST' : 'PUT',
        _adding ? '/oidc/providers' : '/oidc/providers/${_p['id']}',
        body: body,
      );
      if (mounted) {
        ScaffoldMessenger.of(context).toast(l.adminSsoSaved);
        Navigator.of(context).pop(true);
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

  /// A switch with what it does under it, as the web's rows.
  Widget _switch(
    String title,
    String body,
    bool value,
    ValueChanged<bool> onChanged,
  ) => SwitchListTile(
    contentPadding: EdgeInsets.zero,
    value: value,
    onChanged: onChanged,
    title: Text(title),
    subtitle: Text(body),
  );

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    // The web's order: where to register it, which provider, the four
    // fields, the two switches, then More (scopes, admin claim, On).
    return AlertDialog(
      title: DialogTitle(_adding ? l.adminSsoAdd : l.adminSsoEdit),
      content: DialogWidth(
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Text(l.adminSsoRegisterFirst),
              const SizedBox(height: Tk.s3),
              LabeledField(
                label: l.adminSsoRedirect,
                child: TextField(
                  controller: _redirect,
                  readOnly: true,
                  // The whole address shows, to check it against the
                  // provider's (wrapped on a phone, never cut off).
                  minLines: 1,
                  maxLines: null,
                  style: monoStyle(context, size: 12),
                  decoration: InputDecoration(
                    suffixIcon: IconButton(
                      tooltip: l.manageCopy,
                      icon: const Icon(PsIcons.copy, size: 20),
                      onPressed: () =>
                          unawaited(copyText(context, widget.redirect)),
                    ),
                  ),
                ),
              ),
              if (_adding) ...<Widget>[
                const SizedBox(height: Tk.s3),
                LabeledField(
                  label: l.adminSsoPreset,
                  child: DropdownButtonFormField<String>(
                    initialValue: _preset,
                    style: Theme.of(context).textTheme.bodyLarge,
                    decoration: InputDecoration(),
                    items: <DropdownMenuItem<String>>[
                      for (final (name, _) in ssoPresets)
                        DropdownMenuItem<String>(
                          value: name,
                          child: Text(
                            name == ssoPresetOther
                                ? l.adminSsoPresetOther
                                : name,
                          ),
                        ),
                    ],
                    onChanged: _busy
                        ? null
                        : (v) => setState(() {
                            _preset = v ?? _preset;
                            _name.text = ssoNameAfterPick(_name.text, _preset);
                          }),
                  ),
                ),
              ],
              const SizedBox(height: Tk.s3),
              LabeledField(
                label: l.adminSsoName,
                child: TextField(
                  controller: _name,
                  maxLength: 40,
                  decoration: InputDecoration(
                    hintText: 'Authentik',
                    helperText: l.adminSsoNameHint(
                      _name.text.trim().isEmpty ? '…' : _name.text,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: Tk.s3),
              LabeledField(
                label: l.adminSsoIssuer,
                child: TextField(
                  controller: _issuer,
                  keyboardType: TextInputType.url,
                  autocorrect: false,
                  decoration: InputDecoration(
                    hintText: ssoPresetExample(_preset),
                    helperText: l.adminSsoIssuerHint,
                    helperMaxLines: 4,
                  ),
                ),
              ),
              const SizedBox(height: Tk.s3),
              LabeledField(
                label: l.adminSsoClientId,
                child: TextField(
                  controller: _clientId,
                  autocorrect: false,
                  decoration: InputDecoration(),
                ),
              ),
              const SizedBox(height: Tk.s3),
              PasswordField(
                controller: _secret,
                labelText: l.adminSsoClientSecret,
                helperText: _adding ? null : l.adminSsoSecretKeep,
              ),
              const SizedBox(height: Tk.s2),
              _switch(
                l.adminSsoLinkByEmail,
                l.adminSsoLinkByEmailBody,
                _linkByEmail,
                (v) => setState(() => _linkByEmail = v),
              ),
              _switch(
                l.adminSsoAutoRegister,
                l.adminSsoAutoRegisterBody,
                _autoRegister,
                (v) => setState(() => _autoRegister = v),
              ),
              ExpansionTile(
                title: Text(l.commonMore),
                tilePadding: EdgeInsets.zero,
                childrenPadding: EdgeInsets.zero,
                shape: const Border(),
                collapsedShape: const Border(),
                expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  const SizedBox(height: Tk.s2),
                  LabeledField(
                    label: l.adminSsoScopes,
                    child: TextField(
                      controller: _scopes,
                      autocorrect: false,
                      decoration: InputDecoration(),
                    ),
                  ),
                  const SizedBox(height: Tk.s3),
                  LabeledField(
                    label: l.adminSsoAdminClaim,
                    child: TextField(
                      controller: _claim,
                      autocorrect: false,
                      decoration: InputDecoration(hintText: 'groups'),
                    ),
                  ),
                  const SizedBox(height: Tk.s3),
                  LabeledField(
                    label: l.adminSsoAdminValue,
                    child: TextField(
                      controller: _value,
                      autocorrect: false,
                      decoration: InputDecoration(
                        hintText: 'periscope-admins',
                        helperText: l.adminSsoAdminHint,
                        helperMaxLines: 3,
                      ),
                    ),
                  ),
                  _switch(
                    l.adminSsoEnabled,
                    l.adminSsoEnabledBody,
                    _enabled,
                    (v) => setState(() => _enabled = v),
                  ),
                ],
              ),
              if (_busy) ...<Widget>[
                const SizedBox(height: Tk.s3),
                Row(
                  children: <Widget>[
                    const SizedBox.square(
                      dimension: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                    const SizedBox(width: Tk.s2),
                    Text(l.adminSsoChecking),
                  ],
                ),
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
        TextButton(
          onPressed: _busy ? null : () => Navigator.of(context).pop(false),
          child: Text(l.commonCancel),
        ),
        FilledButton(
          onPressed: _busy || !_ready ? null : () => unawaited(_save()),
          child: Text(l.manageSave),
        ),
      ],
    );
  }
}

/// Where connections are relayed, as the web console's Server page says
/// it: the relay address an admin set, as given; otherwise the server's own
/// host with the relay's port; and the testing mode that relays everything,
/// when it's on. Null [relay]: off.
String relayText(
  AppLocalizations l,
  Map<String, Object?>? relay,
  String serverAddress,
) {
  if (relay == null) return l.adminAboutRelayOff;
  final port = (relay['port'] as num?)?.toInt() ?? 0;
  final set = relay['address'] as String?;
  final host = Uri.tryParse(serverAddress)?.host ?? '';
  final where = set != null && set.isNotEmpty
      ? set
      : host.isNotEmpty
      ? l.adminAboutRelayAt(host, port)
      : l.serverRelayPort(port);
  return relay['only'] == true ? '$where\n${l.serverRelayOnly}' : where;
}
