import 'package:periscope/core/theme/ps_icons.g.dart';
import '../../../core/widgets/dialog_motion.dart';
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
  sheetAnimationStyle: psSheetStyle(context),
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
        (AppScope.of(context).server?.deviceFor(host)?.canWake ?? false) &&
        (AppScope.of(context).server?.deviceFor(host)?.manage ?? false);

    // Someone else's host: opened, its files and Power used (each signed in
    // to with one's own password, as the server lets anyone it's shared
    // with), or saved as a copy; never changed or woken here (its MAC is
    // the owner's).
    final owner = host.sharedWithMe ? scope.shared?.ownerOf(host.id) : null;
    final mineOnly = !host.fromServer && !host.sharedWithMe;

    final big = <Widget>[
      if (connected)
        _Big(
          icon: PsIcons.arrowRight,
          label: l.hostGoToSession,
          accent: true,
          onTap: () => pick(HostAction.goToSession),
        )
      // A server's computer only while it's on (asleep, Wake is below), as
      // the web console's menu.
      else if (!host.fromServer || (device?.online ?? false))
        _Big(
          icon: switch (host.protocol) {
            Protocol.ssh => PsIcons.terminal,
            Protocol.sftp => PsIcons.folderOpen,
            _ => PsIcons.plugsConnected,
          },
          // Connect for every kind, as the web's menu says it.
          label: l.commonConnect,
          accent: true,
          onTap: () => pick(HostAction.connect),
        ),
      // In the web console's order: Connect, its files, Wake, Power.
      if ((host.protocol != Protocol.sftp && !host.fromServer) ||
          (host.fromServer && serverFiles(context, host)))
        _Big(
          icon: PsIcons.folderOpen,
          label: l.navFiles,
          onTap: () => pick(HostAction.files),
        ),
      // Nothing to wake while it answers. A server's computer is woken
      // by the server (below).
      if (mineOnly && !(host.canWake && status == Reachability.reachable))
        _Big(
          icon: host.canWake ? PsIcons.lightning : PsIcons.wrench,
          label: host.canWake ? l.commonWake : l.hostSetUpWake,
          onTap: () =>
              pick(host.canWake ? HostAction.wake : HostAction.setUpWake),
        ),
      if (serverWake)
        _Big(
          icon: PsIcons.lightning,
          label: l.commonWake,
          onTap: () => pick(HostAction.wake),
        ),
      if (!host.fromServer || serverPower(context, host))
        _Big(
          icon: PsIcons.plugCharging,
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
                      child: Center(
                        child: kindIcon(
                          host.protocol,
                          color: c.accent,
                          size: 22,
                        ),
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
                              Icon(PsIcons.starFill, size: 18, color: c.accent),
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
                leading: const Icon(PsIcons.handArrowDown),
                title: Text(l.hostSharedBy(owner)),
                subtitle: Text(l.hostSharedReadOnly(owner)),
                visualDensity: VisualDensity.compact,
              ),
            if (related.isNotEmpty)
              ListTile(
                leading: const Icon(PsIcons.graph),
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
                leading: const Icon(PsIcons.path),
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
                PsIcons.identificationCard,
                l.hostComputerPage,
              ),
            for (final (a, icon, label) in serverComputerActions(context, host))
              row(
                a,
                icon,
                label,
                color: a == HostAction.remove ? c.danger : null,
              ),
            if (connected)
              row(HostAction.disconnect, PsIcons.plugs, l.commonDisconnect),
            if (host.sharedWithMe)
              row(HostAction.saveCopy, PsIcons.copySimple, l.hostSaveCopy),
            if (mineOnly) ...<Widget>[
              if (host.protocol == Protocol.ssh)
                row(
                  HostAction.tunnels,
                  PsIcons.arrowsLeftRight,
                  l.hostCardPortForwards,
                ),
              row(
                HostAction.favorite,
                host.favorite ? PsIcons.starFill : PsIcons.star,
                host.favorite ? l.hostUnfavorite : l.hostFavorite,
              ),
              row(
                HostAction.moveToGroup,
                PsIcons.squaresFour,
                l.hostMoveToGroup,
              ),
              row(HostAction.select, PsIcons.checkSquare, l.hostsSelect),
              row(HostAction.edit, PsIcons.pencilSimple, l.commonEdit),
              row(HostAction.duplicate, PsIcons.copySimple, l.commonDuplicate),
              if (canShareHost(context, host))
                row(HostAction.share, PsIcons.shareNetwork, l.commonShare),
              if (Theme.of(context).platform == TargetPlatform.android)
                row(HostAction.addToHome, PsIcons.pushPin, l.hostAddToHome),
              row(
                HostAction.delete,
                PsIcons.trash,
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
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  /// The main action: filled with the accent.
  final bool accent;

  @override
  Widget build(BuildContext context) {
    final c = PsColors.of(context);
    final t = Theme.of(context).textTheme;
    final color = accent ? c.onAccent : c.textPrimary;
    return Material(
      color: accent ? c.accentFill : c.surfaceRaised,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(Tk.radius),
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
