import 'package:periscope/core/theme/ps_icons.g.dart';

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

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
import 'recordings_screen.dart' show openRecordings;
import 'server_log_screen.dart';
import 'sso.dart';
import '../../../core/widgets/choice_cards.dart';
import '../../../core/widgets/ps_select.dart';
import '../../../core/widgets/toast.dart';
import '../../../core/widgets/spinner.dart';
import '../../../core/widgets/dialog_motion.dart';

/// From this page width on, Server shows its sections as tabs across the
/// top (as the web console's); narrower, a list of pages.
const double serverTabsWidth = 920;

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
    if (page == null) {
      if (_tabbed) return setState(() => _tab = to);
      return _open(to);
    }
    if (to == 'backups' && _tabbed) return setState(() => _tab = to);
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
    final saved = await showPsDialog<bool>(
      context: context,
      builder: (_) => _EmailDialog(_server, data!.email),
    );
    if (saved == true) await reload();
  }

  Future<void> _editProvider([Map<String, Object?>? provider]) async {
    final saved = await showPsDialog<bool>(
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

  /// Where alerts go, for a phone's row: the address it holds, email, or
  /// nothing yet.
  static String _alertsSummary(AppLocalizations l, Map<String, Object?> a) =>
      a['webhook_set'] == true
      ? '${a['webhook_hint']}'
      : a['email'] == true
      ? l.adminAlertsEmail
      : l.adminAlertsWebhookNone;

  /// Alerts' whole form as a page of its own (a phone's row opens it).
  Future<void> _editAlerts() async {
    final l = context.l10n;
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (ctx) => Scaffold(
          body: AdaptivePage(
            header: PageHeader(
              back: BackLink(
                label: l.serverSectionNotifications,
                onTap: () => Navigator.of(ctx).maybePop(),
              ),
              title: l.adminAlerts,
              intro: l.adminAlertsBody,
            ),
            children: <Widget>[
              FullWidth(
                child: _AlertsForm(
                  _server,
                  data!.alerts,
                  onSaved: () async {
                    await reload();
                    if (ctx.mounted) Navigator.of(ctx).maybePop();
                  },
                  page: true,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _passwordLogin(bool on) async {
    if (await attempt(
      context,
      () => _server.api('PUT', '/oidc/password-login', body: {'on': on}),
    )) {
      await reload();
    }
  }

  /// The tab open on a wide page: Overview first (General on a server too
  /// old for it).
  String? _tab;

  /// Whether the page shows its tabs (a wide page) or its list of pages.
  bool _tabbed = false;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final a = data;
    final header = PageHeader(
      title: l.manageServerSettings,
      intro: l.serverIntro,
    );
    return Scaffold(
      body: LayoutBuilder(
        builder: (context, box) {
          // A wide page: tabs across the top, landing on Overview, each
          // section at the page's width, as the web console's. A phone:
          // its list of pages, each a page further in.
          _tabbed = box.maxWidth >= serverTabsWidth;
          if (_tabbed) return _tabs(context, l, a, header, box.maxWidth);
          return AdaptivePage(
            header: header,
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
          );
        },
      ),
    );
  }

  static const List<String> _sections = <String>[
    'overview',
    'general',
    'sign-in',
    'notifications',
    'features',
    'connection',
    'backups',
    'diagnostics',
  ];

  Widget _tabs(
    BuildContext context,
    AppLocalizations l,
    _Admin? a,
    PageHeader header,
    double width,
  ) {
    final sections = <String>[
      for (final k in _sections)
        if (k != 'overview' || a?.health != null) k,
    ];
    final tab = sections.contains(_tab) ? _tab! : sections.first;
    final pad = pagePadding(context, width);
    final strip = _TabStrip(
      label: l.manageServerSettings,
      tabs: <(String, String)>[
        for (final k in sections)
          (k, k == 'backups' ? l.manageBackups : _title(l, k)),
      ],
      value: tab,
      onChanged: (k) => setState(() => _tab = k),
    );
    // The tabs right under the header; the page's own room below them,
    // as the web console's.
    final head = Padding(
      padding: EdgeInsets.fromLTRB(pad.left, pad.top, pad.right, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          PageHeader(title: header.title, intro: header.intro),
          strip,
        ],
      ),
    );
    // Each tab's content under the tabs, at the page's width.
    final Widget body;
    if (a == null) {
      body = AdaptivePage(
        header: const SizedBox.shrink(),
        children: <Widget>[
          FullWidth(
            child: LoadState(
              error: loadError,
              padded: false,
              onRetry: () => unawaited(reload()),
            ),
          ),
        ],
      );
    } else if (tab == 'backups') {
      body = const BackupsScreen(embedded: true);
    } else {
      body = AdaptivePage(
        header: const SizedBox.shrink(),
        children: _groups(l, a, tab, true),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        head,
        Expanded(child: body),
      ],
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
          builder: (ctx) => Scaffold(
            body: ValueListenableBuilder<int>(
              valueListenable: _changed,
              builder: (_, _, _) => AdaptivePage(
                // Back to Server, above the section's title, as every
                // sub-page has it.
                header: PageHeader(
                  back: BackLink(
                    label: l.manageServerSettings,
                    onTap: () => Navigator.of(ctx).maybePop(),
                  ),
                  title: _title(l, section),
                ),
                children: data == null
                    ? <Widget>[
                        FullWidth(
                          child: LoadState(
                            error: loadError,
                            padded: false,
                            onRetry: () => unawaited(reload()),
                          ),
                        ),
                      ]
                    : _groups(l, data!, section),
              ),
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

  List<Widget> _groups(
    AppLocalizations l,
    _Admin a, [
    String? section,
    bool wide = false,
  ]) {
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
          FullWidth(
            child: ServerOverview(health: health, onOpen: _fix),
          ),
      ],
      'general' => <Widget>[
        // A wide page: the field in its card with Save; a phone: a row
        // that opens it.
        if (wide)
          _NameCard(
            name: s['name'] as String? ?? '',
            onSave: (name) => _put({'name': name}),
          )
        else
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
        // Each policy with what it asks for, both in view (the web's).
        _Card(
          title: l.adminPasswords,
          children: <Widget>[
            ChoiceCards<String>(
              legend: l.adminPolicy,
              options: <ChoiceCardOption<String>>[
                ChoiceCardOption<String>(
                  'standard',
                  l.adminPolicyStandard,
                  l.adminPolicyStandardBody,
                ),
                ChoiceCardOption<String>(
                  'strong',
                  l.adminPolicyStrong,
                  l.adminPolicyStrongBody,
                ),
              ],
              value: policy,
              onChanged: (v) => unawaited(_put({'password_policy': v})),
            ),
          ],
        ),
        // None yet: a card that says what it is, and Add Provider.
        if (providers.isEmpty)
          _Card(
            title: l.adminSso,
            body: l.adminSsoBody(a.sso['redirect_url'] as String? ?? ''),
            children: <Widget>[
              Text(
                l.adminSsoNone,
                style: TypeRoles.body.style(PsColors.of(context).textSecondary),
              ),
              Align(
                alignment: Alignment.centerRight,
                child: FilledButton.icon(
                  onPressed: () => unawaited(_editProvider()),
                  icon: const Icon(PsIcons.plus, size: 18),
                  label: Text(l.adminSsoAdd),
                ),
              ),
            ],
          )
        else
          SettingsGroup(
            title: l.adminSso,
            footer: l.adminSsoBody(a.sso['redirect_url'] as String? ?? ''),
            children: <Widget>[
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
      'notifications' =>
        wide
            ? <Widget>[
                // A wide page: each form in its card, with Save.
                _EmailDialog(_server, email, inline: true, onSaved: reload),
                _AlertsForm(_server, a.alerts, onSaved: reload),
              ]
            : <Widget>[
                // A phone: a row each, that opens its form.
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
                      icon: PsIcons.bellRinging,
                      title: l.adminAlerts,
                      subtitle: _alertsSummary(l, a.alerts),
                      onTap: () => unawaited(_editAlerts()),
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
            SettingsSwitch(
              icon: PsIcons.detective,
              title: l.adminPrivacyMode,
              subtitle: l.adminPrivacyModeBody,
              value: s['privacy_mode'] != false,
              onChanged: (v) => unawaited(_put({'privacy_mode': v})),
            ),
            SettingsSwitch(
              icon: PsIcons.codeBlock,
              title: l.adminRunCommand,
              subtitle: l.adminRunCommandBody,
              value: s['run_command'] != false,
              onChanged: (v) => unawaited(_put({'run_command': v})),
            ),
            SettingsSwitch(
              icon: PsIcons.videoCamera,
              title: l.adminRecordSessions,
              subtitle: l.adminRecordSessionsBody,
              value: s['record_sessions'] == true,
              onChanged: (v) => unawaited(_put({'record_sessions': v})),
            ),
          ],
        ),
        // With Record Sessions on: how long and how much is kept, what
        // they take now, and the recordings themselves (the web's page).
        if (s['record_sessions'] == true)
          RecordingLimits(
            settings: (s['recordings'] as Map?)?.cast<String, Object?>() ?? const <String, Object?>{},
            onSave: (days, gb) => _put({'recordings_keep_days': days, 'recordings_most_gb': gb}),
            onOpen: () => unawaited(openRecordings(context, backLabel: l.navServer)),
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

/// A settings card on a wide page (the web console's panel): its title,
/// what it's for, then its fields, with room after it.
class _Card extends StatelessWidget {
  const _Card({required this.title, required this.children, this.body});
  final String title;
  final String? body;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final c = PsColors.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: Tk.s5),
      // A Material, so a switch row's ink shows on it.
      child: Material(
        color: c.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(Tk.radius),
          side: BorderSide(color: c.border),
        ),
        child: Padding(
          padding: const EdgeInsets.all(Tk.s5),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Semantics(
                header: true,
                child: Text(title, style: TypeRoles.name.style(c.textPrimary)),
              ),
              if (body case final body?) ...<Widget>[
                const SizedBox(height: Tk.s2),
                Text(body, style: TypeRoles.body.style(c.textSecondary)),
              ],
              for (final w in children) ...<Widget>[
                const SizedBox(height: Tk.s4),
                w,
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Server's tabs across the top of a wide page, as the web console's: the
/// open one in the accent, underlined; Left and Right move between them.
class _TabStrip extends StatelessWidget {
  const _TabStrip({
    required this.label,
    required this.tabs,
    required this.value,
    required this.onChanged,
  });
  final String label;
  final List<(String, String)> tabs;
  final String value;
  final ValueChanged<String> onChanged;

  void _step(int by) {
    final at = tabs.indexWhere((t) => t.$1 == value);
    onChanged(tabs[(at + by + tabs.length) % tabs.length].$1);
  }

  @override
  Widget build(BuildContext context) {
    final c = PsColors.of(context);
    return CallbackShortcuts(
      bindings: <ShortcutActivator, VoidCallback>{
        const SingleActivator(LogicalKeyboardKey.arrowRight): () => _step(1),
        const SingleActivator(LogicalKeyboardKey.arrowLeft): () => _step(-1),
      },
      child: Semantics(
        label: label,
        container: true,
        child: DecoratedBox(
          decoration: BoxDecoration(
            border: Border(bottom: BorderSide(color: c.border)),
          ),
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: <Widget>[
                for (final (key, name) in tabs)
                  Padding(
                    padding: const EdgeInsets.only(right: Tk.s1),
                    child: Semantics(
                      selected: key == value,
                      button: true,
                      child: InkWell(
                        onTap: () => onChanged(key),
                        child: Container(
                          height: 42,
                          padding: const EdgeInsets.symmetric(horizontal: 14),
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            border: Border(
                              bottom: BorderSide(
                                width: 2,
                                color: key == value
                                    ? c.accent
                                    : Colors.transparent,
                              ),
                            ),
                          ),
                          child: Text(
                            name,
                            style: TypeRoles.body.style(
                              key == value ? c.accent : c.textSecondary,
                              weight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The server's name in its card, with Save (a wide page; a phone's row
/// asks for it in a dialog).
class _NameCard extends StatefulWidget {
  const _NameCard({required this.name, required this.onSave});
  final String name;
  final Future<void> Function(String name) onSave;

  @override
  State<_NameCard> createState() => _NameCardState();
}

class _NameCardState extends State<_NameCard> {
  late final TextEditingController _name = TextEditingController(
    text: widget.name,
  );
  bool _busy = false;

  @override
  void didUpdateWidget(_NameCard old) {
    super.didUpdateWidget(old);
    if (old.name != widget.name) _name.text = widget.name;
  }

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    setState(() => _busy = true);
    await widget.onSave(_name.text.trim());
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final c = PsColors.of(context);
    return _Card(
      title: l.adminServerName,
      body: l.adminServerNameBody,
      children: <Widget>[
        LabeledField(
          label: l.adminServerNameLabel,
          child: TextField(
            controller: _name,
            maxLength: 60,
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(
              hintText: l.adminServerNameHint,
              counterText: '',
            ),
          ),
        ),
        Text(l.adminServerNameEmpty, style: TypeRoles.meta.style(c.textFaint)),
        Align(
          alignment: Alignment.centerRight,
          child: FilledButton(
            onPressed: _busy || _name.text.trim() == widget.name.trim()
                ? null
                : () => unawaited(_save()),
            child: Text(l.manageSave),
          ),
        ),
      ],
    );
  }
}

/// Where alerts go and how: the address (held once saved, with Change), its
/// format, topic and token as the format needs, email to the admins, how
/// long to wait, Send Test and Save, as the web console's form. In its card
/// on a wide page, or the whole of its own [page] (a phone's Alerts row).
class _AlertsForm extends StatefulWidget {
  const _AlertsForm(
    this.server,
    this.alerts, {
    required this.onSaved,
    this.page = false,
  });
  final PeriscopeServer server;
  final Map<String, Object?> alerts;
  final Future<void> Function() onSaved;
  final bool page;

  @override
  State<_AlertsForm> createState() => _AlertsFormState();
}

class _AlertsFormState extends State<_AlertsForm> {
  Map<String, Object?> get _a => widget.alerts;
  final TextEditingController _hook = TextEditingController();
  final TextEditingController _token = TextEditingController();
  late final TextEditingController _topic = TextEditingController(
    text: '${_a['topic'] ?? ''}',
  );
  late final TextEditingController _grace = TextEditingController(
    text: '${_a['grace_minutes'] ?? 5}',
  );
  late String _format = '${_a['format'] ?? 'generic'}';
  late bool _email = _a['email'] == true;
  bool _changingHook = false;
  bool _changingToken = false;
  bool _busy = false;
  String? _error;

  bool get _locked => _a['locked'] == true;

  @override
  void didUpdateWidget(_AlertsForm old) {
    super.didUpdateWidget(old);
    if (!identical(old.alerts, widget.alerts)) {
      _hook.clear();
      _token.clear();
      _topic.text = '${_a['topic'] ?? ''}';
      _grace.text = '${_a['grace_minutes'] ?? 5}';
      _format = '${_a['format'] ?? 'generic'}';
      _email = _a['email'] == true;
      _changingHook = false;
      _changingToken = false;
    }
  }

  @override
  void dispose() {
    for (final c in <TextEditingController>[_hook, _token, _topic, _grace]) {
      c.dispose();
    }
    super.dispose();
  }

  static String _hookLabel(AppLocalizations l, String format) =>
      switch (format) {
        'ntfy' => l.adminAlertsServerNtfy,
        'gotify' => l.adminAlertsServerGotify,
        'apprise' => l.adminAlertsServerApprise,
        _ => l.adminAlertsWebhook,
      };

  static String _hookHint(String format) => switch (format) {
    'gotify' => 'https://gotify.example.com',
    'apprise' => 'https://apprise.example.com',
    'ntfy' => 'https://ntfy.sh',
    _ => 'https://example.com/hook',
  };

  Map<String, Object> get _body => <String, Object>{
    'format': _format,
    'topic': _topic.text.trim(),
    'email': _email,
    'grace_minutes': int.tryParse(_grace.text.trim()) ?? 5,
    if (_changingToken || _a['token_set'] != true) 'token': _token.text,
    if (_changingHook || _a['webhook_set'] != true)
      'webhook': _hook.text.trim(),
  };

  Future<bool> _put({bool quiet = false}) async {
    try {
      await widget.server.api('PUT', '/alerts', body: _body);
      if (!quiet && mounted) {
        ScaffoldMessenger.of(context).toast(context.l10n.manageSaved);
      }
      return true;
    } on ServerException catch (e) {
      if (mounted) setState(() => _error = e.message);
      return false;
    }
  }

  Future<void> _save() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    final ok = await _put();
    if (mounted) setState(() => _busy = false);
    if (ok) await widget.onSaved();
  }

  /// What's typed is saved first, so the test is of what's shown.
  Future<void> _test() async {
    final l = context.l10n;
    setState(() {
      _busy = true;
      _error = null;
    });
    if (!_locked && !await _put(quiet: true)) {
      if (mounted) setState(() => _busy = false);
      return;
    }
    try {
      final r = await widget.server.api('POST', '/alerts/test') as Map;
      final results = r['results'] as Map?;
      final hook = results?['webhook'];
      final mail = results?['email'];
      final failed = <String>[
        if (hook != null && hook != 'ok') l.adminAlertsTestFailed('$hook'),
        if (mail != null && mail != 'sent')
          l.adminAlertsTestEmailFailed('$mail'),
      ];
      if (mounted) {
        ScaffoldMessenger.of(context).toast(
          failed.isEmpty ? l.adminAlertsTestSent : failed.join(' '),
          error: failed.isNotEmpty,
        );
      }
    } on ServerException catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
    if (mounted) setState(() => _busy = false);
    if (!_locked) await widget.onSaved();
  }

  Widget _held(String shown, VoidCallback change) {
    final l = context.l10n;
    return Row(
      children: <Widget>[
        Expanded(
          child: TextFormField(
            key: ValueKey<String>(shown),
            initialValue: shown,
            enabled: false,
            decoration: const InputDecoration(),
          ),
        ),
        if (!_locked) ...<Widget>[
          const SizedBox(width: Tk.s2),
          OutlinedButton(
            onPressed: change,
            child: Text(l.adminEmailPassChange),
          ),
        ],
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final c = PsColors.of(context);
    final f = _format;
    final fields = <Widget>[
      if (_locked)
        Text(l.adminAlertsLocked, style: TypeRoles.body.style(c.textSecondary)),
      LabeledField(
        label: _hookLabel(l, f),
        child: _a['webhook_set'] == true && !_changingHook
            ? _held(
                '${_a['webhook_hint'] ?? ''}',
                () => setState(() => _changingHook = true),
              )
            : TextField(
                controller: _hook,
                enabled: !_locked,
                keyboardType: TextInputType.url,
                autocorrect: false,
                onChanged: (_) => setState(() {}),
                decoration: InputDecoration(hintText: _hookHint(f)),
              ),
      ),
      LabeledField(
        label: l.adminAlertsFormat,
        child: PsSelect<String>(
          value: f,
          label: l.adminAlertsFormat,
          options: const <(String, String)>[
            ('ntfy', 'ntfy'),
            ('gotify', 'Gotify'),
            ('apprise', 'Apprise'),
            ('discord', 'Discord'),
            ('slack', 'Slack'),
            ('generic', 'JSON'),
          ],
          onChanged: _locked ? null : (v) => setState(() => _format = v),
        ),
      ),
      if (f == 'ntfy' || f == 'apprise')
        LabeledField(
          label: f == 'ntfy' ? l.adminAlertsTopic : l.adminAlertsTag,
          child: TextField(
            controller: _topic,
            enabled: !_locked,
            autocorrect: false,
            decoration: const InputDecoration(hintText: 'periscope'),
          ),
        ),
      if (f == 'ntfy' || f == 'gotify')
        LabeledField(
          label: f == 'gotify'
              ? l.adminAlertsAppToken
              : l.adminAlertsAccessToken,
          child: _a['token_set'] == true && !_changingToken
              ? _held(
                  '\u2022\u2022\u2022\u2022\u2022\u2022\u2022\u2022',
                  () => setState(() => _changingToken = true),
                )
              : PasswordField(controller: _token),
        ),
      // The switch on the right, as everywhere.
      MergeSemantics(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    l.adminAlertsEmail,
                    style: TypeRoles.body.style(
                      c.textPrimary,
                      weight: FontWeight.w600,
                    ),
                  ),
                  // Who gets it, or what it needs first.
                  Text(
                    _a['email_possible'] == true
                        ? l.adminAlertsEmailBody
                        : l.adminAlertsEmailNeeds,
                    style: TypeRoles.meta.style(c.textFaint),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 14),
            Switch(
              value: _email,
              onChanged: _locked || _a['email_possible'] != true
                  ? null
                  : (v) => setState(() => _email = v),
            ),
          ],
        ),
      ),
      Align(
        alignment: Alignment.centerLeft,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 260),
          child: LabeledField(
            label: l.adminAlertsGrace,
            child: TextField(
              controller: _grace,
              enabled: !_locked,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(),
            ),
          ),
        ),
      ),
      if (_error != null) Text(_error!, style: TypeRoles.body.style(c.danger)),
      Wrap(
        alignment: WrapAlignment.end,
        spacing: Tk.s3,
        runSpacing: Tk.s2,
        children: <Widget>[
          // Nothing to test until there's somewhere to send it.
          OutlinedButton(
            onPressed:
                _busy ||
                    (_a['webhook_set'] != true &&
                        _hook.text.trim().isEmpty &&
                        !_email)
                ? null
                : () => unawaited(_test()),
            child: Text(l.adminAlertsTest),
          ),
          if (!_locked)
            FilledButton(
              onPressed: _busy ? null : () => unawaited(_save()),
              child: Text(l.manageSave),
            ),
        ],
      ),
    ];
    if (widget.page) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          for (final (i, w) in fields.indexed) ...<Widget>[
            if (i > 0) const SizedBox(height: Tk.s4),
            w,
          ],
        ],
      );
    }
    return _Card(
      title: l.adminAlerts,
      body: l.adminAlertsBody,
      children: fields,
    );
  }
}

/// The SMTP settings; saving, or trying them without saving. A dialog (a
/// phone's Email row opens it), or [inline] in its card with Save (a wide
/// page).
class _EmailDialog extends StatefulWidget {
  const _EmailDialog(
    this.server,
    this.email, {
    this.inline = false,
    this.onSaved,
  });
  final PeriscopeServer server;
  final Map<String, Object?> email;
  final bool inline;

  /// Inline: after a save, to load what's saved.
  final Future<void> Function()? onSaved;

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
      if (!mounted) return;
      ScaffoldMessenger.of(context).toast(
        _host.text.trim().isEmpty ? l.adminEmailTurnedOff : l.adminEmailSaved,
      );
      if (widget.inline) {
        await widget.onSaved?.call();
      } else {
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
    final save = FilledButton(
      onPressed: _busy ? null : () => unawaited(_save()),
      child: _busy && _action == 'save'
          ? const SizedBox.square(
              dimension: 18,
              child: PsSpinner(strokeWidth: 2),
            )
          : Text(l.manageSave),
    );
    if (widget.inline) {
      return _Card(
        title: l.adminEmail,
        body: l.adminEmailBody,
        children: <Widget>[
          ..._fields(context, l),
          if (!_locked) Align(alignment: Alignment.centerRight, child: save),
        ],
      );
    }
    return AlertDialog(
      title: DialogTitle(l.adminEmail),
      content: DialogWidth(
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: _fields(context, l),
          ),
        ),
      ),
      actions: <Widget>[
        TextButton(
          onPressed: _busy ? null : () => Navigator.of(context).pop(false),
          child: Text(_locked ? l.manageDone : l.commonCancel),
        ),
        if (!_locked) save,
      ],
    );
  }

  List<Widget> _fields(BuildContext context, AppLocalizations l) {
    return <Widget>[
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
        subtitle: Text(l.adminEmailSecureBody),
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
                      child: PsSpinner(strokeWidth: 2),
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
    ];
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
                  // The app's own select, as every other: its menu opens
                  // at once, as the web console's.
                  child: PsSelect<String>(
                    value: _preset,
                    label: l.adminSsoPreset,
                    options: <(String, String)>[
                      for (final (name, _) in ssoPresets)
                        (
                          name,
                          name == ssoPresetOther ? l.adminSsoPresetOther : name,
                        ),
                    ],
                    onChanged: _busy
                        ? null
                        : (v) => setState(() {
                            _preset = v;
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
                // Opening and closing over the quick token on its ease, as the web
                // console's <details>.
                expansionAnimationStyle: AnimationStyle(
                  duration: Tk.quick,
                  curve: Tk.ease,
                  reverseCurve: Tk.exitReverse,
                ),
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
                      child: PsSpinner(strokeWidth: 2),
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

/// Record Sessions' limits, under its switch: Keep For (days) and Most
/// Space (GB), each saved once it's changed (Enter, or moving away), a
/// value out of range put back; what the recordings take now and where;
/// then Recordings. As the web console's Features page.
@visibleForTesting
class RecordingLimits extends StatefulWidget {
  const RecordingLimits({required this.settings, required this.onSave, required this.onOpen, super.key});

  /// GET /api/settings' recordings: keep_days, most_gb, used, folder.
  final Map<String, Object?> settings;
  final Future<void> Function(int days, int gb) onSave;
  final VoidCallback onOpen;

  @override
  State<RecordingLimits> createState() => _RecordingLimitsState();
}

class _RecordingLimitsState extends State<RecordingLimits> {
  late final TextEditingController _days = TextEditingController(text: _savedDays);
  late final TextEditingController _gb = TextEditingController(text: _savedGb);

  String get _savedDays => '${widget.settings['keep_days'] ?? 30}';
  String get _savedGb => '${widget.settings['most_gb'] ?? 10}';

  @override
  void didUpdateWidget(RecordingLimits old) {
    super.didUpdateWidget(old);
    // Saved (or changed elsewhere): the fields say what the server has.
    if (old.settings['keep_days'] != widget.settings['keep_days']) _days.text = _savedDays;
    if (old.settings['most_gb'] != widget.settings['most_gb']) _gb.text = _savedGb;
  }

  @override
  void dispose() {
    _days.dispose();
    _gb.dispose();
    super.dispose();
  }

  /// As the web's onchange: nothing changed, nothing sent; out of range,
  /// what's saved is put back.
  Future<void> _save() async {
    final days = int.tryParse(_days.text.trim());
    final gb = int.tryParse(_gb.text.trim());
    if ('$days' == _savedDays && '$gb' == _savedGb) return;
    if (days == null || days < 1 || days > 3650 || gb == null || gb < 1 || gb > 100000) {
      _days.text = _savedDays;
      _gb.text = _savedGb;
      return;
    }
    await widget.onSave(days, gb);
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final c = PsColors.of(context);
    final s = widget.settings;
    Widget field(String label, String unit, TextEditingController ctl, Key key) => LabeledField(
      label: label,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          SizedBox(
            width: 110,
            child: Focus(
              onFocusChange: (on) {
                if (!on) unawaited(_save());
              },
              child: TextField(
                key: key,
                controller: ctl,
                keyboardType: TextInputType.number,
                inputFormatters: <TextInputFormatter>[FilteringTextInputFormatter.digitsOnly],
                onSubmitted: (_) => unawaited(_save()),
                decoration: const InputDecoration(),
              ),
            ),
          ),
          const SizedBox(width: Tk.s2),
          Text(unit, style: TypeRoles.body.style(c.textSecondary)),
        ],
      ),
    );
    final used = (s['used'] as num?)?.toInt() ?? 0;
    final most = ((s['most_gb'] as num?)?.toInt() ?? 10) * 1024 * 1024 * 1024;
    return SettingsGroup(
      children: <Widget>[
        Padding(
          padding: const EdgeInsets.all(Tk.s4),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Wrap(
                spacing: Tk.s5,
                runSpacing: Tk.s3,
                children: <Widget>[
                  field(l.adminRecordingsKeepFor, l.adminRecordingsDays, _days, const ValueKey<String>('recordings-days')),
                  field(l.adminRecordingsMostSpace, l.adminRecordingsGb, _gb, const ValueKey<String>('recordings-gb')),
                ],
              ),
              const SizedBox(height: Tk.s3),
              Text(l.adminRecordingsLimitsBody, style: TypeRoles.meta.style(c.textSecondary)),
              if (s['folder'] is String) ...<Widget>[
                const SizedBox(height: Tk.s1),
                Text(
                  l.adminRecordingsUsed(formatBytes(used), formatBytes(most), '${s['folder']}'),
                  style: TypeRoles.meta.style(c.textSecondary),
                ),
              ],
              const SizedBox(height: Tk.s3),
              OutlinedButton.icon(
                onPressed: widget.onOpen,
                icon: const Icon(PsIcons.videoCamera, size: 16),
                label: Text(l.recordingsTitle),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
