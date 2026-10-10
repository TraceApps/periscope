import 'package:periscope/core/theme/ps_icons.g.dart';
import 'package:flutter/material.dart';

import '../../app/shell_menu.dart';
import '../../app/app_scope.dart';
import '../../core/widgets/adaptive.dart';
import '../../core/theme/theme.dart';
import '../../core/theme/tokens.dart';
import '../../l10n/l10n.dart';
import '../hosts/model/host.dart';
import '../hosts/ui/os_badge.dart';
import '../sessions/session_manager.dart';
import 'files_host.dart';
import '../../core/widgets/settings_widgets.dart';

/// The Files destination: every machine whose files Periscope can browse,
/// and the file browsers already open.
///
/// A machine is listed once however many hosts it has (RDP and SSH, one per
/// screen), under the host that browses it: its saved SSH host if it has
/// one, otherwise its desktop host reached over SSH on port 22. Opening one
/// starts a files session, beside the other sessions.
class FilesHome extends StatelessWidget {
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
  Widget build(BuildContext context) {
    final scope = AppScope.of(context);
    final l = context.l10n;
    return Scaffold(
      appBar: AppBar(leading: const ShellMenuButton(), title: Text(l.navFiles)),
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
          final list = machines(hosts);
          // The server's computers that are on: their files open through a
          // session with them.
          final server = scope.server;
          final online = <Host>[
            if (server != null && server.signedIn)
              for (final h in server.hosts)
                if (server.deviceFor(h)?.online ?? false) h,
          ];
          if (list.isEmpty && online.isEmpty) return const _Empty();
          // Machines in columns on a wide window, each heading across them.
          return AdaptivePage(
            minColumnWidth: 360,
            footer: Text(
              l.filesHomeFooter,
              style: Theme.of(context).textTheme.bodySmall
                  ?.copyWith(color: PsColors.of(context).textFaint),
            ),
            children: <Widget>[
              if (open.isNotEmpty) ...<Widget>[
                FullWidth(child: _Header(l.filesHomeOpen)),
                for (final s in open)
                  _MachineTile(
                    host: s.host,
                    subtitle: '${s.host.username ?? ''}@${s.host.endpoint}',
                    trailing: const Icon(PsIcons.arrowRight),
                    // open() brings the existing tab forward, and the view with it.
                    onTap: () => scope.sessions.open(s.host, SessionKind.files),
                  ),
              ],
              if (online.isNotEmpty) ...<Widget>[
                FullWidth(
                  child: _Header(l.filesHomeServer(scope.server!.title)),
                ),
                for (final h in online)
                  _MachineTile(
                    host: h,
                    subtitle: l.filesHomeServerBody,
                    onTap: () => scope.sessions.open(
                      h,
                      SessionKind.desktop,
                      filesFirst: true,
                    ),
                  ),
              ],
              if (list.isNotEmpty)
                FullWidth(child: _Header(l.filesHomeMachines)),
              for (final h in list)
                _MachineTile(
                  host: h,
                  subtitle: h.protocol.overSsh
                      ? '${h.username ?? ''}@${h.endpoint}'
                      : l.filesHomeOverSsh(h.address),
                  onTap: () => scope.sessions.open(
                    filesHostFor(hosts, h),
                    SessionKind.files,
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}

class _Header extends StatelessWidget {
  const _Header(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(Tk.s4, Tk.s3, Tk.s4, Tk.s1),
    child: Text(text, style: sectionHeadingStyle(context)),
  );
}

class _MachineTile extends StatelessWidget {
  const _MachineTile({
    required this.host,
    required this.subtitle,
    required this.onTap,
    this.trailing,
  });

  final Host host;
  final String subtitle;
  final VoidCallback onTap;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final c = PsColors.of(context);
    final os = host.os;
    return ListTile(
      leading: os != null
          ? OsBadge(os: os, size: 36)
          : CircleAvatar(
              radius: 18,
              backgroundColor: c.surface,
              child: Icon(PsIcons.folder, color: c.accent, size: 20),
            ),
      title: Text(host.label, overflow: TextOverflow.ellipsis),
      subtitle: Text(
        [subtitle, ?os?.name].join('  ·  '),
        overflow: TextOverflow.ellipsis,
        style: monoStyle(context, size: 12, color: c.textSecondary),
      ),
      trailing: trailing ?? const Icon(PsIcons.caretRight),
      onTap: onTap,
    );
  }
}

class _Empty extends StatelessWidget {
  const _Empty();

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final t = Theme.of(context).textTheme;
    final c = PsColors.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(Tk.s6),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Icon(PsIcons.folderOpen, size: 48, color: c.textFaint),
            const SizedBox(height: Tk.s3),
            Text(l.filesHomeEmptyTitle, style: t.titleMedium),
            const SizedBox(height: Tk.s2),
            Text(
              l.filesHomeEmptyBody,
              textAlign: TextAlign.center,
              style: t.bodyMedium?.copyWith(color: c.textSecondary),
            ),
          ],
        ),
      ),
    );
  }
}
