import 'package:flutter/material.dart';

import '../../../core/theme/theme.dart';
import '../../../app/app_scope.dart';
import '../../../core/theme/tokens.dart';
import '../../../l10n/l10n.dart';
import '../../server/same_computer.dart';
import '../model/host.dart';
import 'host_card.dart';
import 'os_badge.dart';

/// Everything a host can do, as a sheet: the host at the top, the four
/// things done most (connect, wake, files, power) as large buttons in reach
/// of a thumb, and the rest as a short list underneath. Resolves to the
/// action chosen.
Future<HostAction?> showHostActions(
  BuildContext context, {
  required Host host,
  required Reachability status,
  bool connected = false,
}) => showModalBottomSheet<HostAction>(
  context: context,
  isScrollControlled: true,
  showDragHandle: true,
  useSafeArea: true,
  constraints: const BoxConstraints(maxWidth: 560),
  builder: (ctx) =>
      _HostActions(host: host, status: status, connected: connected),
);

class _HostActions extends StatelessWidget {
  const _HostActions({
    required this.host,
    required this.status,
    required this.connected,
  });

  final Host host;
  final Reachability status;
  final bool connected;

  @override
  Widget build(BuildContext context) {
    final c = PsColors.of(context);
    final t = Theme.of(context).textTheme;
    final l = context.l10n;
    void pick(HostAction a) => Navigator.of(context).pop(a);
    // The same machine saved here and on the server: each offers the other.
    final scope = AppScope.of(context);
    final device = host.fromServer ? scope.server?.deviceFor(host) : null;
    final related = device == null
        ? const <Host>[]
        : localHostsFor(device, scope.hosts.hosts);
    final viaServer = !host.fromServer && (scope.server?.signedIn ?? false)
        ? scope.server!.devices
              .where((d) => d.online)
              .where((d) => sameComputer(host, d))
              .firstOrNull
        : null;
    // A server's computer is woken by the server, from here as on its page.
    final serverWake =
        host.fromServer &&
        status != Reachability.reachable &&
        (AppScope.of(context).server?.deviceFor(host)?.canWake ?? false);

    // Someone else's host: opened, or saved as a copy, never changed here.
    final owner = host.sharedWithMe ? scope.shared?.ownerOf(host.id) : null;
    final mineOnly = !host.fromServer && !host.sharedWithMe;

    final big = <Widget>[
      if (connected)
        _Big(
          icon: Icons.login_rounded,
          label: l.hostGoToSession,
          accent: true,
          onTap: () => pick(HostAction.goToSession),
        )
      else
        _Big(
          icon: switch (host.protocol) {
            Protocol.ssh => Icons.terminal_rounded,
            Protocol.sftp => Icons.folder_open_rounded,
            _ => Icons.play_arrow_rounded,
          },
          label: switch (host.protocol) {
            Protocol.ssh => l.hostCardOpenTerminal,
            Protocol.sftp => l.hostCardBrowseFiles,
            _ => l.commonConnect,
          },
          accent: true,
          onTap: () => pick(HostAction.connect),
        ),
      // Nothing to wake while it answers. A server's computer has only
      // its session: nothing about it is kept here.
      if (mineOnly && !(host.canWake && status == Reachability.reachable))
        _Big(
          icon: Icons.bolt_rounded,
          label: host.canWake ? l.commonWake : l.hostSetUpWake,
          tint: c.sleeping,
          onTap: () =>
              pick(host.canWake ? HostAction.wake : HostAction.setUpWake),
        ),
      if (serverWake)
        _Big(
          icon: Icons.bolt_rounded,
          label: l.commonWake,
          tint: c.sleeping,
          onTap: () => pick(HostAction.wake),
        ),
      if (host.protocol != Protocol.sftp && mineOnly)
        _Big(
          icon: Icons.folder_open_outlined,
          label: l.navFiles,
          onTap: () => pick(HostAction.files),
        ),
      if (mineOnly)
        _Big(
          icon: Icons.settings_power_rounded,
          label: l.powerMenu,
          onTap: () => pick(HostAction.power),
        ),
    ];

    Widget row(HostAction a, IconData icon, String label, {Color? color}) =>
        ListTile(
          leading: Icon(icon, color: color),
          title: Text(
            label,
            style: color == null ? null : TextStyle(color: color),
          ),
          onTap: () => pick(a),
          visualDensity: VisualDensity.compact,
        );

    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(0, 0, 0, Tk.s3),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Padding(
              padding: const EdgeInsets.fromLTRB(Tk.s5, 0, Tk.s5, Tk.s4),
              child: Row(
                children: <Widget>[
                  if (host.os case final os?)
                    OsBadge(os: os, size: 44)
                  else
                    Container(
                      width: 44,
                      height: 44,
                      decoration: BoxDecoration(
                        color: c.accentMuted,
                        borderRadius: BorderRadius.circular(Tk.radius),
                      ),
                      child: Icon(
                        protocolIcon(host.protocol),
                        color: c.accent,
                        size: 22,
                      ),
                    ),
                  const SizedBox(width: Tk.s3),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Row(
                          children: <Widget>[
                            Flexible(
                              child: Text(
                                host.label,
                                style: t.titleLarge,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            if (host.favorite) ...<Widget>[
                              const SizedBox(width: Tk.s1),
                              Icon(
                                Icons.star_rounded,
                                size: 18,
                                color: c.accent,
                              ),
                            ],
                          ],
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '${host.endpoint} · ${host.protocol.label}',
                          style: monoStyle(
                            context,
                            size: 12,
                            color: c.textSecondary,
                          ),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: Tk.s2),
                  StatusPill(status: status),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: Tk.s4),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  for (var i = 0; i < big.length; i++) ...<Widget>[
                    if (i > 0) const SizedBox(width: Tk.s2),
                    Expanded(child: big[i]),
                  ],
                ],
              ),
            ),
            const SizedBox(height: Tk.s3),
            const Divider(),
            if (owner != null)
              ListTile(
                leading: const Icon(Icons.people_outline_rounded),
                title: Text(l.hostSharedBy(owner)),
                subtitle: Text(l.hostSharedReadOnly(owner)),
                visualDensity: VisualDensity.compact,
              ),
            if (related.isNotEmpty)
              ListTile(
                leading: const Icon(Icons.link_rounded),
                title: Text(l.hostAlsoSaved),
                subtitle: Text(
                  related
                      .map((h) => '${h.label} (${h.protocol.label})')
                      .join(', '),
                ),
                onTap: () => pick(HostAction.openRelated),
                visualDensity: VisualDensity.compact,
              ),
            if (viaServer != null)
              ListTile(
                leading: const Icon(Icons.dns_outlined),
                title: Text(
                  l.hostViaServer(AppScope.of(context).server?.title ?? ''),
                ),
                subtitle: Text(l.hostViaServerBody(viaServer.name)),
                onTap: () => pick(HostAction.viaServer),
                visualDensity: VisualDensity.compact,
              ),
            if (host.fromServer)
              row(
                HostAction.computerPage,
                Icons.desktop_windows_outlined,
                l.hostComputerPage,
              ),
            if (connected)
              row(
                HostAction.disconnect,
                Icons.logout_rounded,
                l.commonDisconnect,
              ),
            if (host.sharedWithMe)
              row(
                HostAction.saveCopy,
                Icons.library_add_outlined,
                l.hostSaveCopy,
              ),
            if (mineOnly) ...<Widget>[
              if (host.protocol == Protocol.ssh)
                row(
                  HostAction.tunnels,
                  Icons.compare_arrows_rounded,
                  l.hostCardPortForwards,
                ),
              row(
                HostAction.favorite,
                host.favorite ? Icons.star_rounded : Icons.star_outline_rounded,
                host.favorite ? l.hostUnfavorite : l.hostFavorite,
              ),
              row(
                HostAction.moveToGroup,
                Icons.workspaces_outlined,
                l.hostMoveToGroup,
              ),
              row(HostAction.edit, Icons.edit_outlined, l.commonEdit),
              row(
                HostAction.duplicate,
                Icons.copy_all_outlined,
                l.commonDuplicate,
              ),
              if (canShareHost(context, host))
                row(HostAction.share, Icons.share_outlined, l.commonShare),
              if (Theme.of(context).platform == TargetPlatform.android)
                row(
                  HostAction.addToHome,
                  Icons.add_to_home_screen_outlined,
                  l.hostAddToHome,
                ),
              row(
                HostAction.delete,
                Icons.delete_outline_rounded,
                l.commonDelete,
                color: c.danger,
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// One of the big four: an icon on a tinted tile, and its name under it.
class _Big extends StatelessWidget {
  const _Big({
    required this.icon,
    required this.label,
    required this.onTap,
    this.accent = false,
    this.tint,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  /// The main action: filled with the accent.
  final bool accent;
  final Color? tint;

  @override
  Widget build(BuildContext context) {
    final c = PsColors.of(context);
    final t = Theme.of(context).textTheme;
    final color = accent ? c.onAccent : (tint ?? c.textPrimary);
    return Material(
      color: accent ? c.accent : c.surfaceRaised,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(Tk.radiusLg),
        side: accent ? BorderSide.none : BorderSide(color: c.border),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: Tk.s3, horizontal: 4),
          child: Column(
            children: <Widget>[
              Icon(icon, color: color, size: 24),
              const SizedBox(height: Tk.s2),
              Text(
                label,
                style: t.labelMedium?.copyWith(
                  color: accent ? c.onAccent : c.textPrimary,
                  fontWeight: FontWeight.w600,
                ),
                textAlign: TextAlign.center,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
