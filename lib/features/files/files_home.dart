import 'package:periscope/core/theme/ps_icons.g.dart';
import 'package:flutter/material.dart';

import '../../app/app_scope.dart';
import '../hosts/ui/host_card.dart' show kindIcon;
import '../../core/widgets/adaptive.dart';
import '../../core/widgets/page_parts.dart';
import '../../core/theme/tokens.dart';
import '../../l10n/l10n.dart';
import '../hosts/model/host.dart';
import '../hosts/ui/os_badge.dart';
import '../hosts/ui/status_dot.dart';
import '../sessions/session_manager.dart';
import 'files_host.dart';
import '../../core/widgets/settings_widgets.dart';
import '../hosts/model/same_machine.dart';

/// The Files destination: every machine whose files Periscope can browse,
/// and the file browsers already open.
///
/// A machine is listed once however many hosts it has (RDP and SSH, one per
/// screen), under the host that browses it: its saved SSH host if it has
/// one, otherwise its desktop host reached over SSH on port 22. Opening one
/// starts a files session, beside the other sessions.
class FilesHome extends StatefulWidget {
  const FilesHome({super.key});

  /// One entry per machine: the host that browses its files, and whether
  /// that is its own saved SSH host.
  static List<Host> machines(List<Host> hosts) {
    final seen = <String>{};
    final out = <Host>[];
    // SSH hosts first, so a machine with one is listed under it.
    final ordered = <Host>[
      ...hosts.where((h) => h.protocol.overSsh),
      ...hosts.where((h) => !h.protocol.overSsh),
    ];
    for (final h in ordered) {
      final key = '${h.address.trim().toLowerCase()}|${h.jumpHostId ?? ''}';
      if (!seen.add(key)) continue;
      out.add(h);
    }
    out.sort((a, b) {
      if (a.favorite != b.favorite) return a.favorite ? -1 : 1;
      return a.label.toLowerCase().compareTo(b.label.toLowerCase());
    });
    return out;
  }

  @override
  State<FilesHome> createState() => _FilesHomeState();
}

class _FilesHomeState extends State<FilesHome> {
  /// The saved hosts' reachability, checked on opening, for their dots (the
  /// web console's list has them).
  final Map<String, Reachability> _status = <String, Reachability>{};

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _probe());
  }

  Future<void> _probe() async {
    if (!mounted) return;
    final scope = AppScope.of(context);
    try {
      final found = await scope.probe.probeAll(
        FilesHome.machines(scope.hosts.hosts),
      );
      if (mounted) setState(() => _status.addAll(found));
    } catch (_) {
      // Unchecked: no dots.
    }
  }

  @override
  Widget build(BuildContext context) {
    final scope = AppScope.of(context);
    final l = context.l10n;
    final header = PageHeader(title: l.navFiles, intro: l.filesIntro);
    return Scaffold(
      body: ListenableBuilder(
        listenable: Listenable.merge(<Listenable>[
          scope.hosts,
          scope.sessions,
          ?scope.server,
        ]),
        builder: (context, _) {
          final hosts = scope.hosts.hosts;
          final open = scope.sessions.sessions
              .where((s) => s.kind == SessionKind.files)
              .toList();
          final list = FilesHome.machines(hosts);
          // The server's computers whose agent sends files (not help
          // sessions'), online first, as the web console lists them; one
          // that's off or asks first is shown, but can't be opened.
          final server = scope.server;
          final computers = <Host>[
            if (server != null && server.signedIn)
              for (final h in server.hosts)
                if (server.deviceFor(h) case final d?
                    when d.about['files'] == true && !d.temporary)
                  h,
          ];
          computers.sort((a, b) {
            final ao = server!.deviceFor(a)!.online;
            final bo = server.deviceFor(b)!.online;
            if (ao != bo) return ao ? -1 : 1;
            return a.label.toLowerCase().compareTo(b.label.toLowerCase());
          });
          if (list.isEmpty && computers.isEmpty) {
            return AdaptivePage(
              header: header,
              children: <Widget>[
                FullWidth(
                  child: EmptyCard(
                    icon: PsIcons.folderOpen,
                    title: l.filesEmptyTitle,
                    body: l.filesEmptyBody,
                  ),
                ),
              ],
            );
          }
          // One readable list, as the web console's Files: groups one
          // under another, no wider than reads well, the footer under them.
          return LayoutBuilder(
            builder: (context, box) => ListView(
              padding: pagePadding(context, box.maxWidth),
              children: <Widget>[
                header,
                Align(
                  alignment: AlignmentDirectional.topStart,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: _readable),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: <Widget>[
                        if (open.isNotEmpty)
                          _Group(l.filesHomeOpen, <Widget>[
                            for (final s in open)
                              _MachineTile(
                                host: s.host,
                                subtitle:
                                    filesHostLine(s.host),
                                trailing: const Icon(PsIcons.arrowRight),
                                // open() brings the existing tab forward, and the view with it.
                                onTap: () => scope.sessions.open(
                                  s.host,
                                  SessionKind.files,
                                ),
                              ),
                          ]),
                        if (computers.isNotEmpty)
                          _Group(
                            l.filesHomeServer(scope.server!.title),
                            <Widget>[
                              for (final h in computers)
                                if (server!.deviceFor(h) case final d?)
                                  _MachineTile(
                                    host: h,
                                    status: server.statusOf(h),
                                    // Why it can't be opened, if it can't;
                                    // otherwise its system, as the web says.
                                    subtitle: !d.online
                                        ? l.statusOffline
                                        : d.access != 'unattended'
                                        ? l.filesAsksFirst
                                        : h.os?.name ?? l.sessionInfoComputer,
                                    onTap: d.online && d.access == 'unattended'
                                        ? () => scope.sessions.open(
                                            h,
                                            SessionKind.desktop,
                                            filesFirst: true,
                                          )
                                        : null,
                                  ),
                            ],
                          ),
                        if (list.isNotEmpty)
                          _Group(l.filesHomeMachines, <Widget>[
                            for (final h in list)
                              _MachineTile(
                                host: h,
                                status: _status[h.id],
                                subtitle: h.protocol.overSsh
                                    ? filesHostLine(h)
                                    : l.filesHomeOverSsh(h.address),
                                onTap: () async {
                                  final key = await trustedKeys();
                                  scope.sessions.open(
                                    filesHostFor(hosts, h, key: key),
                                    SessionKind.files,
                                  );
                                },
                              ),
                          ]),
                        if (list.isNotEmpty)
                          Text(
                            l.filesHomeFooter,
                            style: Theme.of(context).textTheme.bodySmall
                                ?.copyWith(
                                  color: PsColors.of(context).textFaint,
                                ),
                          ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}

/// As wide as the list reads well, as the web console's (760 px).
const double _readable = 760;

/// A heading, then its rows between lines.
class _Group extends StatelessWidget {
  const _Group(this.title, this.rows);
  final String title;
  final List<Widget> rows;

  @override
  Widget build(BuildContext context) {
    final line = Divider(
      height: 1,
      thickness: 1,
      color: PsColors.of(context).border,
    );
    return Padding(
      padding: const EdgeInsets.only(bottom: Tk.s5),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          _Header(title),
          line,
          for (final r in rows) ...<Widget>[r, line],
        ],
      ),
    );
  }
}

class _Header extends StatelessWidget {
  const _Header(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(0, Tk.s3, 0, Tk.s2),
    child: Text(text, style: sectionHeadingStyle(context)),
  );
}

class _MachineTile extends StatelessWidget {
  const _MachineTile({
    required this.host,
    required this.subtitle,
    required this.onTap,
    this.trailing,
    this.status,
  });

  final Host host;
  final String subtitle;

  /// Null: it can't be opened from here (off, or asks first).
  final VoidCallback? onTap;
  final Widget? trailing;

  /// Its dot, where known.
  final Reachability? status;

  @override
  Widget build(BuildContext context) {
    final c = PsColors.of(context);
    final os = host.os;
    final t = Theme.of(context).textTheme;
    return ListTile(
      minTileHeight: 64,
      contentPadding: const EdgeInsets.symmetric(horizontal: Tk.s2),
      leading: os != null
          ? OsBadge(os: os, size: 36)
          : CircleAvatar(
              radius: 18,
              backgroundColor: c.surface,
              child: kindIcon(host.protocol, color: c.textSecondary, size: 18),
            ),
      title: Text(
        host.label,
        overflow: TextOverflow.ellipsis,
        style: t.bodyLarge?.copyWith(
          fontWeight: FontWeight.w600,
          color: onTap == null ? c.textSecondary : null,
        ),
      ),
      // Said whole, in the normal font: it wraps rather than stop mid-way.
      subtitle: Padding(
        padding: const EdgeInsets.only(top: 2),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            if (status case final s?) ...<Widget>[
              Padding(
                padding: const EdgeInsets.only(top: 5),
                child: StatusDot(status: s, size: 8),
              ),
              const SizedBox(width: Tk.s2),
            ],
            Flexible(
              child: Text(
                subtitle,
                style: t.bodySmall?.copyWith(
                  color: c.textSecondary,
                  fontFeatures: const <FontFeature>[
                    FontFeature.tabularFigures(),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
      enabled: onTap != null,
      trailing: onTap == null
          ? null
          : trailing ?? Icon(PsIcons.caretRight, color: c.textFaint),
      onTap: onTap,
    );
  }
}

/// user@address, or the address alone with no username saved (the web
/// console's Files the same).
@visibleForTesting
String filesHostLine(Host h) =>
    (h.username ?? '').isEmpty ? h.endpoint : '${h.username}@${h.endpoint}';
