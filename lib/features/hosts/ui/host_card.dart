import 'package:periscope/core/theme/ps_icons.g.dart';

import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../../../core/format.dart';
import '../../../core/theme/theme.dart';
import '../../../core/theme/tokens.dart';
import '../../../app/app_scope.dart';
import '../../../core/widgets/launch_reveal.dart';
import '../../backup/host_mirror.dart';
import '../model/host.dart';
import 'status_dot.dart';
import '../../../l10n/l10n.dart';
import 'os_badge.dart';
import 'host_actions.dart';

/// What a host card can do, beyond connecting.
enum HostAction {
  connect,
  goToSession,
  disconnect,
  wake,
  setUpWake,
  power,
  files,
  tunnels,
  edit,
  duplicate,
  favorite,
  moveToGroup,
  addToHome,
  computerPage,
  openRelated,
  viaServer,

  /// Who one of this person's hosts is shared with on the server.
  share,

  /// A host shared with this person, added to their own hosts.
  saveCopy,
  delete,

  /// A server's computer this person manages, picked to act on with others.
  select,

  /// A server's computer whose agent is behind: told to update.
  updateAgent,

  /// A server's computer taken off it (or a help session ended).
  remove,
}

/// Whether [host] is a server's computer this person can pick to act on
/// with others (Wake, Move, Tag, Update Agent, Remove): one they manage.
bool canSelectHost(BuildContext context, Host host) {
  final d = AppScope.of(context).server?.deviceFor(host);
  return d != null && d.manage && !d.temporary;
}

/// The menu a server's computer has beyond its session, as the web
/// console's: Share, Update Agent and Select for one this person manages,
/// and Remove (or End Help Session) last, in red.
List<(HostAction, IconData, String)> serverComputerActions(
  BuildContext context,
  Host host,
) {
  final server = AppScope.of(context).server;
  final d = server?.deviceFor(host);
  if (d == null || !d.manage) return const <(HostAction, IconData, String)>[];
  final l = context.l10n;
  return <(HostAction, IconData, String)>[
    if (!d.temporary) (HostAction.share, PsIcons.shareNetwork, l.commonShare),
    if (server!.role == 'admin' && d.agent == 'behind' && d.online)
      (HostAction.updateAgent, PsIcons.arrowCircleUp, l.bulkUpdate),
    if (!d.temporary) (HostAction.select, PsIcons.checkSquare, l.hostsSelect),
    (
      HostAction.remove,
      d.temporary ? PsIcons.x : PsIcons.trash,
      d.temporary ? l.hostEndHelpSession : l.manageRemove,
    ),
  ];
}

/// Whether [host] can be shared from here: one of this person's, on the
/// server they're signed in to with the web console's hosts kept in step.
bool canShareHost(BuildContext context, Host host) {
  final scope = AppScope.of(context);
  return !host.fromServer &&
      !host.sharedWithMe &&
      MirrorHost.mirrors(host) &&
      scope.settings.syncWeb &&
      (scope.server?.signedIn ?? false) &&
      (scope.shared?.isMirrored(host.id) ?? false);
}

/// In place of a status dot while a machine is being woken: a small
/// spinner in the asleep color, until it answers.
class WakingDot extends StatelessWidget {
  const WakingDot({required this.color, this.size = 8, super.key});

  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: size + 2,
    child: CircularProgressIndicator(
      strokeWidth: 1.6,
      color: color,
      semanticsLabel: context.l10n.statusWaking,
    ),
  );
}

/// Status as a word as well as a color, for anyone who cannot tell the
/// colors apart and for everyone at a glance.
class StatusPill extends StatelessWidget {
  const StatusPill({
    required this.status,
    this.onImage = false,
    this.waking = false,
    super.key,
  });

  final Reachability status;

  /// A wake packet has gone out and the machine hasn't answered yet.
  final bool waking;

  /// Drawn over a preview, so it needs its own backdrop.
  final bool onImage;

  @override
  Widget build(BuildContext context) {
    final c = PsColors.of(context);
    final (String label, Color color) = switch (status) {
      _ when waking => (context.l10n.statusWaking, c.sleeping),
      Reachability.reachable => (context.l10n.statusOnline, c.reachable),
      Reachability.sleeping => (context.l10n.statusAsleep, c.sleeping),
      Reachability.unreachable => (context.l10n.statusOffline, c.textFaint),
      Reachability.unknown => (context.l10n.statusChecking, c.textFaint),
    };
    // Over a preview: a dark glass pill in the dark theme, a light one in
    // the light theme, so the dot's color reads on any picture.
    final light = Theme.of(context).brightness == Brightness.light;
    final glass = light
        ? c.surface.withValues(alpha: 0.9)
        : Colors.black.withValues(alpha: 0.55);
    final glassText = light
        ? c.textPrimary
        : Colors.white.withValues(alpha: 0.92);
    return AnimatedContainer(
      duration: MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : Tk.move,
      curve: Tk.ease,
      padding: const EdgeInsets.fromLTRB(7, 3, 9, 3),
      decoration: BoxDecoration(
        color: onImage ? glass : color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(99),
        border: onImage
            ? Border.all(
                color: light ? c.border : Colors.white.withValues(alpha: 0.12),
              )
            : null,
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          if (waking)
            WakingDot(color: color, size: 7)
          else
            StatusDot(status: status, size: 7, announce: false),
          const SizedBox(width: 6),
          Text(
            label,
            style: TextStyle(
              fontFamily: uiFont,
              fontSize: 12,
              fontWeight: FontWeight.w600,
              letterSpacing: 0.2,
              color: onImage ? glassText : color,
            ),
          ),
        ],
      ),
    );
  }
}

/// A host in the list: a card with its desktop as last seen (grid), a
/// compact row with a thumbnail (list), or a single line (compact list).
class HostCard extends StatefulWidget {
  const HostCard({
    required this.host,
    required this.status,
    required this.onConnect,
    required this.onAction,
    this.preview,
    this.terminalText,
    this.showPreview = true,
    this.compact = false,
    this.dense = false,
    this.waking = false,
    this.activeTunnels = 0,
    this.via,
    this.connected = false,
    this.sharedBy,
    this.sharedOut = false,
    this.belongsTo,
    this.selecting = false,
    this.selected = false,
    super.key,
  });

  /// Picking machines to act on together: a tap (or long-press) picks this
  /// one ([onConnect] is the pick), and [selected] marks it picked.
  final bool selecting;
  final bool selected;

  /// Whose it is, when it's someone else's that this person manages (an
  /// admin, looking at another's computer).
  final String? belongsTo;

  /// A session to this host is open.
  final bool connected;

  /// Who shared this host with this person (a host of someone else's).
  final String? sharedBy;

  /// This person shares this host of theirs with others.
  final bool sharedOut;

  final Host host;
  final Reachability status;
  final Uint8List? preview;

  /// A terminal host's screen as last seen (see [PreviewStore.textFor]).
  final String? terminalText;
  final bool showPreview;

  /// A row rather than a card: phones, and anyone who prefers a list.
  final bool compact;

  /// A single line: status, name, address and protocol, for a long list
  /// read at a glance.
  final bool dense;

  /// A wake packet has gone out and the machine hasn't answered yet.
  final bool waking;
  final int activeTunnels;

  /// The SSH host this one is reached through, for the subtitle.
  final Host? via;
  final VoidCallback onConnect;
  final ValueChanged<HostAction> onAction;

  @override
  State<HostCard> createState() => _HostCardState();
}

class _HostCardState extends State<HostCard> {
  /// Asleep and wakeable: by its MAC here, or (a server's computer, asleep
  /// only when it can be) by the server, for someone who manages it.
  bool get _wakes =>
      widget.host.canWake ||
      (AppScope.of(context).server?.deviceFor(widget.host)?.manage ?? false);

  bool _hovered = false;

  Host get host => widget.host;

  /// Connecting from this card opens the session out of it; see
  /// [LaunchReveal].
  void _connect() {
    if (!widget.selecting) LaunchOrigin.from(context);
    widget.onConnect();
  }

  /// Actions that open a session do too.
  void _act(HostAction a) {
    if (a
        case HostAction.connect || HostAction.goToSession || HostAction.files) {
      LaunchOrigin.from(context);
    }
    widget.onAction(a);
  }

  @override
  Widget build(BuildContext context) {
    final c = PsColors.of(context);
    final motion = !MediaQuery.disableAnimationsOf(context);
    final border = _hovered ? c.borderStrong : c.border;

    final body = widget.dense
        ? _line(context)
        : widget.compact
        ? _row(context)
        : _card(context);
    // A line doesn't lift on hover: in a long list that would be restless.
    final lift = _hovered && motion && !widget.dense;
    return MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: AnimatedContainer(
        duration: motion ? Tk.move : Duration.zero,
        curve: Tk.ease,
        transform: Matrix4.translationValues(0, lift ? -2 : 0, 0),
        decoration: BoxDecoration(
          color: _hovered ? c.surfaceRaised : c.surface,
          borderRadius: BorderRadius.circular(Tk.radius),
          border: Border.all(
            color: widget.selected ? c.accentFill : border,
            width: widget.selected ? 2 : 1,
          ),
          boxShadow: lift
              ? <BoxShadow>[
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.25),
                    blurRadius: 24,
                    offset: const Offset(0, 10),
                  ),
                ]
              : const <BoxShadow>[],
        ),
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            borderRadius: BorderRadius.circular(Tk.radius),
            onTap: _connect,
            // Long-press is where people look for more on a touch screen;
            // it opens the actions, never an editor by accident.
            onLongPress: widget.selecting
                ? widget.onConnect
                : () async {
                    final a = await showHostActions(
                      context,
                      host: host,
                      status: widget.status,
                      connected: widget.connected,
                    );
                    if (a != null) _act(a);
                  },
            onSecondaryTapUp: (d) => _menuAt(context, d.globalPosition),
            child: widget.selected
                ? Stack(
                    children: <Widget>[
                      body,
                      Positioned(
                        top: Tk.s2,
                        left: Tk.s2,
                        child: Icon(
                          PsIcons.checkCircleFill,
                          color: c.accentFill,
                          size: 22,
                        ),
                      ),
                    ],
                  )
                : body,
          ),
        ),
      ),
    );
  }

  /// The first line of the host's notes, to tell similar machines apart
  /// at a glance; Edit Host has the rest.
  String? get _noteLine {
    final line = (widget.host.notes ?? '')
        .split('\n')
        .map((l) => l.trim())
        .firstWhere((l) => l.isNotEmpty, orElse: () => '');
    return line.isEmpty ? null : line;
  }

  String get _subtitle {
    // A server's computer is reached through the server, whose address says
    // nothing about it: what it is instead.
    if (host.fromServer) {
      final os = host.os;
      if (os == null) return host.address;
      return <String>[os.name, ?os.desktop].join(' · ');
    }
    final via = widget.via;
    return via == null
        ? host.endpoint
        : context.l10n.hostCardVia(host.endpoint, via.label);
  }

  Widget _card(BuildContext context) {
    final c = PsColors.of(context);
    final t = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        if (widget.showPreview)
          AspectRatio(
            aspectRatio: 16 / 9,
            child: Stack(
              fit: StackFit.expand,
              children: <Widget>[
                ClipRRect(
                  borderRadius: const BorderRadius.vertical(
                    top: Radius.circular(Tk.radius - 1),
                  ),
                  child: HostPreview(
                    host: host,
                    image: widget.preview,
                    text: widget.terminalText,
                  ),
                ),
                // Hover says what a click does.
                AnimatedOpacity(
                  opacity: _hovered ? 1 : 0,
                  duration: Tk.move,
                  curve: Tk.ease,
                  child: ColoredBox(
                    color: Colors.black.withValues(alpha: 0.45),
                    child: Center(
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: Tk.s4,
                          vertical: Tk.s2,
                        ),
                        decoration: BoxDecoration(
                          color: c.accentFill,
                          borderRadius: BorderRadius.circular(99),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: <Widget>[
                            Icon(
                              switch (host.protocol) {
                                Protocol.ssh => PsIcons.terminalWindow,
                                Protocol.sftp => PsIcons.folderOpen,
                                _ => PsIcons.play,
                              },
                              size: 18,
                              color: c.onAccent,
                            ),
                            const SizedBox(width: 6),
                            Text(
                              switch (host.protocol) {
                                Protocol.ssh =>
                                  context.l10n.hostCardOpenTerminal,
                                Protocol.sftp =>
                                  context.l10n.hostCardBrowseFiles,
                                _ => context.l10n.commonConnect,
                              },
                              style: TextStyle(
                                fontFamily: uiFont,
                                fontWeight: FontWeight.w600,
                                fontSize: 13.5,
                                color: c.onAccent,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
                Positioned(
                  left: Tk.s2,
                  top: Tk.s2,
                  child: StatusPill(
                    status: widget.status,
                    onImage: true,
                    waking: widget.waking,
                  ),
                ),
                Positioned(
                  right: Tk.s2,
                  top: Tk.s2,
                  child: _ProtocolBadge(protocol: host.protocol, onImage: true),
                ),
                if (host.os case final os?)
                  Positioned(
                    right: Tk.s2,
                    bottom: Tk.s2,
                    child: OsBadge(os: os),
                  ),
              ],
            ),
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(Tk.s4, Tk.s3, Tk.s1, Tk.s3),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Row(
                      children: <Widget>[
                        Flexible(
                          child: Text(
                            host.label,
                            style: t.titleMedium,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        if (host.favorite) ...<Widget>[
                          const SizedBox(width: Tk.s1),
                          Icon(PsIcons.starFill, size: 16, color: c.accent),
                        ],
                        if (!widget.showPreview) ...<Widget>[
                          const SizedBox(width: Tk.s2),
                          StatusPill(
                            status: widget.status,
                            waking: widget.waking,
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 3),
                    Text(
                      _subtitle,
                      style: monoStyle(
                        context,
                        size: 12,
                        color: c.textSecondary,
                      ),
                      overflow: TextOverflow.ellipsis,
                    ),
                    if (_noteLine case final note?) ...<Widget>[
                      const SizedBox(height: 2),
                      _Note(note),
                    ],
                    const SizedBox(height: Tk.s2),
                    _MetaLine(
                      host: host,
                      activeTunnels: widget.activeTunnels,
                      connected: widget.connected,
                      sharedBy: widget.sharedBy,
                      sharedOut: widget.sharedOut,
                      belongsTo: widget.belongsTo,
                    ),
                  ],
                ),
              ),
              _Menu(
                host: host,
                status: widget.status,
                connected: widget.connected,
                onAction: _act,
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _line(BuildContext context) {
    final c = PsColors.of(context);
    final t = Theme.of(context).textTheme;
    return SizedBox(
      height: 44,
      child: Padding(
        padding: const EdgeInsets.only(left: Tk.s3),
        child: LayoutBuilder(
          builder: (context, box) => Row(
            children: <Widget>[
              widget.waking
                  ? WakingDot(color: PsColors.of(context).sleeping, size: 8)
                  : StatusDot(status: widget.status, size: 8),
              const SizedBox(width: Tk.s3),
              if (host.os case final os?) ...<Widget>[
                OsBadge(os: os, size: 18),
                const SizedBox(width: Tk.s2),
              ],
              // A fixed share of the line, so the addresses line up in a
              // column to read down.
              Expanded(
                flex: 3,
                child: Row(
                  children: <Widget>[
                    Flexible(
                      child: Text(
                        host.label,
                        style: t.titleSmall,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    if (host.favorite) ...<Widget>[
                      const SizedBox(width: Tk.s1),
                      Icon(PsIcons.starFill, size: 15, color: c.accent),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: Tk.s3),
              Expanded(
                flex: 3,
                child: Text(
                  _subtitle,
                  style: monoStyle(context, size: 12, color: c.textSecondary),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              // With room to spare, what it runs, its tags and when it was
              // last used, as a column of their own.
              if (box.maxWidth >= 880) ...<Widget>[
                const SizedBox(width: Tk.s3),
                Expanded(
                  flex: 5,
                  child: _MetaLine(
                    host: host,
                    activeTunnels: widget.activeTunnels,
                    sharedBy: widget.sharedBy,
                    sharedOut: widget.sharedOut,
                    belongsTo: widget.belongsTo,
                  ),
                ),
              ],
              _ProtocolBadge(protocol: host.protocol),
              // One fixed slot, so every line's columns stay where they are:
              // waking a sleeping machine, or that it's connected.
              SizedBox(
                width: 40,
                child: widget.status == Reachability.sleeping && _wakes
                    ? IconButton(
                        tooltip: context.l10n.commonWake,
                        visualDensity: VisualDensity.compact,
                        onPressed: () => _act(HostAction.wake),
                        icon: Icon(
                          PsIcons.lightning,
                          size: 18,
                          color: c.textSecondary,
                        ),
                      )
                    : widget.connected
                    ? Icon(PsIcons.link, size: 16, color: c.accent)
                    : null,
              ),
              _Menu(
                host: host,
                status: widget.status,
                connected: widget.connected,
                onAction: _act,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _row(BuildContext context) {
    final c = PsColors.of(context);
    final t = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(Tk.s3, Tk.s3, Tk.s1, Tk.s3),
      child: Row(
        children: <Widget>[
          if (widget.showPreview)
            ClipRRect(
              borderRadius: BorderRadius.circular(Tk.radiusSm),
              child: SizedBox(
                width: 92,
                height: 58,
                child: Stack(
                  fit: StackFit.expand,
                  children: <Widget>[
                    HostPreview(
                      host: host,
                      image: widget.preview,
                      text: widget.terminalText,
                      small: true,
                    ),
                    if (host.os case final os?)
                      Positioned(
                        right: 3,
                        bottom: 3,
                        child: OsBadge(os: os, size: 18),
                      ),
                  ],
                ),
              ),
            )
          else
            Stack(
              clipBehavior: Clip.none,
              children: <Widget>[
                _ProtocolTile(protocol: host.protocol),
                if (host.os case final os?)
                  Positioned(
                    right: -4,
                    bottom: -4,
                    child: OsBadge(os: os, size: 18),
                  ),
              ],
            ),
          const SizedBox(width: Tk.s3),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    widget.waking
                        ? WakingDot(
                            color: PsColors.of(context).sleeping,
                            size: 8,
                          )
                        : StatusDot(status: widget.status, size: 8),
                    const SizedBox(width: Tk.s2),
                    Flexible(
                      child: Text(
                        host.label,
                        style: t.titleMedium,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    if (host.favorite) ...<Widget>[
                      const SizedBox(width: Tk.s1),
                      Icon(PsIcons.starFill, size: 16, color: c.accent),
                    ],
                  ],
                ),
                const SizedBox(height: 3),
                Text(
                  _subtitle,
                  style: monoStyle(context, size: 12, color: c.textSecondary),
                  overflow: TextOverflow.ellipsis,
                ),
                if (_noteLine case final note?) ...<Widget>[
                  const SizedBox(height: 2),
                  _Note(note),
                ],
                const SizedBox(height: 5),
                _MetaLine(
                  host: host,
                  activeTunnels: widget.activeTunnels,
                  withProtocol: true,
                  connected: widget.connected,
                  sharedBy: widget.sharedBy,
                  sharedOut: widget.sharedOut,
                  belongsTo: widget.belongsTo,
                ),
              ],
            ),
          ),
          if (widget.status == Reachability.sleeping && _wakes)
            IconButton(
              tooltip: context.l10n.commonWake,
              onPressed: () => _act(HostAction.wake),
              icon: Icon(PsIcons.lightning, color: c.textSecondary),
            ),
          _Menu(
            host: host,
            status: widget.status,
            connected: widget.connected,
            onAction: _act,
          ),
        ],
      ),
    );
  }

  Future<void> _menuAt(BuildContext context, Offset position) async {
    final overlay =
        Overlay.of(context).context.findRenderObject()! as RenderBox;
    final action = await showMenu<HostAction>(
      context: context,
      position: RelativeRect.fromRect(
        position & const Size(1, 1),
        Offset.zero & overlay.size,
      ),
      items: _menuItems(context, host, widget.status, widget.connected),
    );
    if (action != null) _act(action);
  }
}

List<PopupMenuEntry<HostAction>> _menuItems(
  BuildContext context,
  Host host,
  Reachability status,
  bool connected,
) {
  // Deleting in the danger color, as everywhere.
  final danger = PsColors.of(context).danger;
  PopupMenuItem<HostAction> item(HostAction a, IconData icon, String label) =>
      PopupMenuItem<HostAction>(
        value: a,
        child: Row(
          children: <Widget>[
            Icon(
              icon,
              size: 18,
              color: a == HostAction.delete || a == HostAction.remove
                  ? danger
                  : null,
            ),
            const SizedBox(width: Tk.s3),
            Text(
              label,
              style: a == HostAction.delete || a == HostAction.remove
                  ? TextStyle(color: danger)
                  : null,
            ),
          ],
        ),
      );
  // A server's computer has only its session: nothing about it is kept
  // here to edit, move or delete. Nor is a host someone shared, which can
  // be saved as a copy of one's own instead.
  if (host.fromServer || host.sharedWithMe) {
    return <PopupMenuEntry<HostAction>>[
      if (connected) ...<PopupMenuEntry<HostAction>>[
        item(
          HostAction.goToSession,
          PsIcons.signIn,
          context.l10n.hostGoToSession,
        ),
        item(
          HostAction.disconnect,
          PsIcons.signOut,
          context.l10n.commonDisconnect,
        ),
      ] else
        item(HostAction.connect, PsIcons.play, context.l10n.commonConnect),
      if (host.fromServer) ...<PopupMenuEntry<HostAction>>[
        if (status == Reachability.sleeping &&
            (AppScope.of(context).server?.deviceFor(host)?.manage ?? false))
          item(HostAction.wake, PsIcons.lightning, context.l10n.commonWake),
        const PopupMenuDivider(),
        item(
          HostAction.computerPage,
          PsIcons.monitor,
          context.l10n.hostComputerPage,
        ),
        for (final (a, icon, label) in serverComputerActions(context, host))
          if (a == HostAction.remove) ...<PopupMenuEntry<HostAction>>[
            const PopupMenuDivider(),
            item(a, icon, label),
          ] else
            item(a, icon, label),
      ],
      if (host.sharedWithMe) ...<PopupMenuEntry<HostAction>>[
        const PopupMenuDivider(),
        item(
          HostAction.saveCopy,
          PsIcons.copySimple,
          context.l10n.hostSaveCopy,
        ),
      ],
    ];
  }
  // In groups, most used first: the session, the machine, its files, where
  // it sits in the list, the host itself, and deleting it well apart.
  final groups = <List<PopupMenuEntry<HostAction>>>[
    if (connected)
      <PopupMenuEntry<HostAction>>[
        item(
          HostAction.goToSession,
          PsIcons.signIn,
          context.l10n.hostGoToSession,
        ),
        item(
          HostAction.disconnect,
          PsIcons.signOut,
          context.l10n.commonDisconnect,
        ),
      ],
    <PopupMenuEntry<HostAction>>[
      // Nothing to wake while it answers.
      if (!host.canWake)
        item(
          HostAction.setUpWake,
          PsIcons.lightning,
          context.l10n.hostSetUpWake,
        )
      else if (status != Reachability.reachable)
        item(HostAction.wake, PsIcons.lightning, context.l10n.commonWake),
      item(HostAction.power, PsIcons.power, context.l10n.powerMenu),
    ],
    <PopupMenuEntry<HostAction>>[
      // Any host: a desktop host's files come over SSH to the same machine.
      item(
        HostAction.files,
        PsIcons.folderOpen,
        context.l10n.hostCardBrowseFiles,
      ),
      if (host.protocol == Protocol.ssh)
        item(
          HostAction.tunnels,
          PsIcons.arrowsLeftRight,
          context.l10n.hostCardPortForwards,
        ),
    ],
    <PopupMenuEntry<HostAction>>[
      item(
        HostAction.favorite,
        host.favorite ? PsIcons.starFill : PsIcons.star,
        host.favorite ? context.l10n.hostUnfavorite : context.l10n.hostFavorite,
      ),
      item(
        HostAction.moveToGroup,
        PsIcons.squaresFour,
        context.l10n.hostMoveToGroup,
      ),
    ],
    <PopupMenuEntry<HostAction>>[
      item(HostAction.edit, PsIcons.pencilSimple, context.l10n.commonEdit),
      item(HostAction.duplicate, PsIcons.copy, context.l10n.commonDuplicate),
      if (canShareHost(context, host))
        item(HostAction.share, PsIcons.shareNetwork, context.l10n.commonShare),
      if (Theme.of(context).platform == TargetPlatform.android)
        item(
          HostAction.addToHome,
          PsIcons.deviceMobile,
          context.l10n.hostAddToHome,
        ),
    ],
    <PopupMenuEntry<HostAction>>[
      item(HostAction.delete, PsIcons.trash, context.l10n.commonDelete),
    ],
  ];
  return <PopupMenuEntry<HostAction>>[
    for (final (i, g) in groups.indexed) ...<PopupMenuEntry<HostAction>>[
      if (i > 0) const PopupMenuDivider(),
      ...g,
    ],
  ];
}

/// A phone gets its actions as a sheet with the host at the top and the big
/// four within thumb's reach; a wide window keeps the menu.
bool _useSheet(BuildContext context) => MediaQuery.sizeOf(context).width < 600;

class _Menu extends StatelessWidget {
  const _Menu({
    required this.host,
    required this.status,
    required this.onAction,
    this.connected = false,
  });

  final Host host;
  final Reachability status;
  final bool connected;
  final ValueChanged<HostAction> onAction;

  @override
  Widget build(BuildContext context) {
    if (_useSheet(context)) {
      return IconButton(
        tooltip: context.l10n.commonMore,
        icon: const Icon(PsIcons.dotsThreeVertical, size: 20),
        onPressed: () async {
          final a = await showHostActions(
            context,
            host: host,
            status: status,
            connected: connected,
          );
          if (a != null) onAction(a);
        },
      );
    }
    return PopupMenuButton<HostAction>(
      tooltip: context.l10n.commonMore,
      icon: const Icon(PsIcons.dotsThreeVertical, size: 20),
      onSelected: onAction,
      itemBuilder: (_) => _menuItems(context, host, status, connected),
    );
  }
}

class _Note extends StatelessWidget {
  const _Note(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Text(
    text,
    maxLines: 1,
    overflow: TextOverflow.ellipsis,
    style: Theme.of(context).textTheme.bodySmall?.copyWith(
      color: PsColors.of(context).textSecondary,
      fontStyle: FontStyle.italic,
    ),
  );
}

class _MetaLine extends StatelessWidget {
  const _MetaLine({
    required this.host,
    required this.activeTunnels,
    this.withProtocol = false,
    this.connected = false,
    this.sharedBy,
    this.sharedOut = false,
    this.belongsTo,
  });

  final Host host;
  final int activeTunnels;
  final bool withProtocol;
  final bool connected;
  final String? sharedBy;
  final bool sharedOut;
  final String? belongsTo;

  @override
  Widget build(BuildContext context) {
    final c = PsColors.of(context);
    final t = Theme.of(context).textTheme;
    final last = host.lastConnected;
    final parts = <Widget>[
      if (withProtocol) _ProtocolBadge(protocol: host.protocol),
      if (connected) _Tag(label: context.l10n.hostCardConnected, live: true),
      // Whose it is, as the web console's tag says.
      if (sharedBy case final owner?)
        _Tag(label: context.l10n.hostSharedBy(owner), accent: true)
      else if (belongsTo case final owner?)
        _Tag(label: context.l10n.hostBelongsTo(owner))
      else if (sharedOut)
        _Tag(label: context.l10n.hostShared, accent: true),
      if (activeTunnels > 0)
        _Tag(label: context.l10n.hostCardForwards(activeTunnels), accent: true),
      // A server computer's agent behind the server's: brass, "your move".
      if (AppScope.of(context).server?.deviceFor(host)?.agent == 'behind')
        _Tag(label: context.l10n.agentBehind, accent: true),
      // What it runs, in words; the logo on the preview says it at a glance,
      // and Edit Host > System has the rest.
      if (host.os case final os?)
        Text(os.name, style: t.bodySmall?.copyWith(color: c.textSecondary)),
      for (final tag in host.tags.take(3)) _Tag(label: tag),
      // Only once there is something to say: "Never connected" on every new
      // host crowded out its tags.
      if (last != null)
        Text(
          timeAgo(last, context.l10n),
          style: t.bodySmall?.copyWith(color: c.textFaint),
        ),
    ];
    // One line, most important first: grid cards have a fixed height, so
    // what doesn't fit is left out rather than pushing the card open.
    return ClipRect(
      child: SizedBox(
        height: 24,
        child: Wrap(
          spacing: 6,
          runSpacing: 24,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: parts,
        ),
      ),
    );
  }
}

class _Tag extends StatelessWidget {
  const _Tag({required this.label, this.accent = false, this.live = false});

  final String label;

  /// Yours to know about (shared, forwarding): in the accent.
  final bool accent;

  /// A session is open to it: in the status green (it answers, it isn't
  /// something to press).
  final bool live;

  @override
  Widget build(BuildContext context) {
    final c = PsColors.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(
        color: live
            ? c.reachable.withValues(alpha: 0.14)
            : accent
            ? c.accentMuted
            : c.surfaceHigh,
        borderRadius: BorderRadius.circular(Tk.radiusSm),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontFamily: uiFont,
          fontSize: 12,
          fontWeight: FontWeight.w500,
          color: live
              ? c.reachable
              : accent
              ? c.accent
              : c.textSecondary,
        ),
      ),
    );
  }
}

class _ProtocolBadge extends StatelessWidget {
  const _ProtocolBadge({required this.protocol, this.onImage = false});

  final Protocol protocol;
  final bool onImage;

  @override
  Widget build(BuildContext context) {
    final c = PsColors.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: onImage
            ? Colors.black.withValues(alpha: 0.55)
            : Colors.transparent,
        borderRadius: BorderRadius.circular(Tk.radiusSm),
        border: Border.all(
          color: onImage
              ? Colors.white.withValues(alpha: 0.14)
              : c.borderStrong,
        ),
      ),
      child: Text(
        protocol.label,
        // A label, not something to copy: the UI's caption, not monospace.
        style: TypeRoles.caption.style(
          onImage ? Colors.white.withValues(alpha: 0.88) : c.textSecondary,
          family: uiFont,
        ),
      ),
    );
  }
}

class _ProtocolTile extends StatelessWidget {
  const _ProtocolTile({required this.protocol});

  final Protocol protocol;

  @override
  Widget build(BuildContext context) {
    final c = PsColors.of(context);
    return Container(
      width: 44,
      height: 44,
      decoration: BoxDecoration(
        color: c.accentMuted,
        borderRadius: BorderRadius.circular(Tk.radius),
      ),
      child: Icon(protocolIcon(protocol), color: c.accent, size: 22),
    );
  }
}

IconData protocolIcon(Protocol p) => switch (p) {
  Protocol.ssh => PsIcons.terminalWindow,
  Protocol.sftp => PsIcons.folders,
  Protocol.rdp => PsIcons.monitor,
  Protocol.vnc => PsIcons.screencast,
  Protocol.agent => PsIcons.screencast,
};

/// The picture on a host card: the desktop as last seen, or a placeholder
/// that says what kind of host it is.
class HostPreview extends StatelessWidget {
  const HostPreview({
    required this.host,
    this.image,
    this.text,
    this.small = false,
    super.key,
  });

  final Host host;
  final Uint8List? image;
  final String? text;
  final bool small;

  @override
  Widget build(BuildContext context) {
    final c = PsColors.of(context);
    final bytes = image;
    if (bytes != null) {
      return Stack(
        fit: StackFit.expand,
        children: <Widget>[
          Image.memory(
            bytes,
            fit: BoxFit.cover,
            gaplessPlayback: true,
            filterQuality: FilterQuality.medium,
          ),
          // A shade at the top so the pills stay readable on a bright desktop.
          if (!small)
            DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.center,
                  colors: <Color>[
                    Colors.black.withValues(alpha: 0.35),
                    Colors.transparent,
                  ],
                ),
              ),
            ),
        ],
      );
    }
    if (text case final text? when host.protocol == Protocol.ssh) {
      return _TerminalPreview(
        text: text,
        small: small,
        clearOfLogo: host.os != null,
      );
    }
    if (host.protocol.overSsh) {
      final user = host.username ?? 'user';
      final name = host.label.toLowerCase().replaceAll(
        RegExp(r'[^a-z0-9]+'),
        '-',
      );
      return ColoredBox(
        color: c.mono,
        child: Padding(
          // Clear of the OS logo in the bottom-right corner.
          padding: EdgeInsets.fromLTRB(
            small ? 7 : Tk.s4,
            small ? 7 : Tk.s4,
            host.os == null ? (small ? 7 : Tk.s4) : (small ? 24 : 44),
            small ? 7 : Tk.s4,
          ),
          child: Align(
            alignment: small ? Alignment.centerLeft : Alignment.bottomLeft,
            child: Text.rich(
              TextSpan(
                children: <InlineSpan>[
                  TextSpan(
                    text: '$user@$name',
                    style: TextStyle(color: c.reachable),
                  ),
                  TextSpan(
                    // An SFTP host is a file server: its prompt says so.
                    text: host.protocol == Protocol.sftp
                        ? ':/ sftp> '
                        : ':~\$ ',
                    style: TextStyle(color: c.textFaint),
                  ),
                  TextSpan(
                    text: '▍',
                    style: TextStyle(color: c.textSecondary),
                  ),
                ],
              ),
              maxLines: small ? 2 : 1,
              overflow: TextOverflow.fade,
              style: monoStyle(
                context,
                size: small ? 9.5 : 13,
              ).copyWith(fontFamily: terminalFont),
            ),
          ),
        ),
      );
    }
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: <Color>[c.surfaceHigh, c.mono],
        ),
      ),
      child: CustomPaint(
        painter: _GridPainter(c.border),
        child: Center(
          child: Icon(
            protocolIcon(host.protocol),
            size: small ? 22 : 40,
            color: c.textFaint.withValues(alpha: 0.7),
          ),
        ),
      ),
    );
  }
}

/// A terminal's last screen, in miniature: the newest lines at the bottom,
/// fading out at the top, prompts in green as a shell draws them, in the
/// terminal's own typeface.
class _TerminalPreview extends StatelessWidget {
  const _TerminalPreview({
    required this.text,
    required this.small,
    required this.clearOfLogo,
  });

  final String text;
  final bool small;
  final bool clearOfLogo;

  static final RegExp _prompt = RegExp(
    r'^(\S*?[\w.-]+@[\w.-]+)(:[^$#%>]*[$#%>])(.*)$',
  );

  @override
  Widget build(BuildContext context) {
    final c = PsColors.of(context);
    final size = small ? 6.5 : 10.5;
    final style = monoStyle(
      context,
      size: size,
      color: c.textSecondary,
    ).copyWith(height: 1.3, fontFamily: terminalFont);
    final lines = text.split('\n');

    InlineSpan line(String l, bool last) {
      final cursor = last
          ? <InlineSpan>[
              TextSpan(
                text: '▍',
                style: TextStyle(color: c.textSecondary),
              ),
            ]
          : const <InlineSpan>[];
      final m = _prompt.firstMatch(l);
      if (m == null) {
        return TextSpan(
          children: <InlineSpan>[
            TextSpan(text: last ? '$l ' : l),
            ...cursor,
          ],
        );
      }
      return TextSpan(
        children: <InlineSpan>[
          TextSpan(
            text: m.group(1),
            style: TextStyle(color: c.reachable),
          ),
          TextSpan(
            text: m.group(2),
            style: TextStyle(color: c.textFaint),
          ),
          TextSpan(
            text: last ? '${m.group(3)} ' : m.group(3),
            style: TextStyle(color: c.textPrimary),
          ),
          ...cursor,
        ],
      );
    }

    return ColoredBox(
      color: c.mono,
      child: ShaderMask(
        blendMode: BlendMode.dstIn,
        shaderCallback: (r) => const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: <Color>[Colors.transparent, Colors.transparent, Colors.black],
          // Clear under the status pill at the top of a large card.
          stops: <double>[0, 0.12, 0.5],
        ).createShader(r),
        child: Padding(
          padding: EdgeInsets.fromLTRB(
            small ? 6 : Tk.s3,
            small ? 4 : 36,
            clearOfLogo ? (small ? 22 : 40) : (small ? 6 : Tk.s3),
            small ? 5 : Tk.s3,
          ),
          // Whole lines only, as many as fit, newest last.
          child: LayoutBuilder(
            builder: (context, box) {
              final probe = TextPainter(
                text: TextSpan(text: 'M', style: style),
                textDirection: TextDirection.ltr,
                textScaler: MediaQuery.textScalerOf(context),
              )..layout();
              final fit = (box.maxHeight / probe.height).floor().clamp(
                1,
                lines.length,
              );
              probe.dispose();
              final shown = lines.sublist(lines.length - fit);
              return Column(
                mainAxisAlignment: MainAxisAlignment.end,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  for (var i = 0; i < shown.length; i++)
                    Text.rich(
                      line(shown[i], i == shown.length - 1),
                      style: style,
                      maxLines: 1,
                      softWrap: false,
                      overflow: TextOverflow.clip,
                    ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}

/// A faint grid, like a screen waiting for a picture.
class _GridPainter extends CustomPainter {
  const _GridPainter(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()
      ..color = color.withValues(alpha: 0.6)
      ..strokeWidth = 1;
    const step = 22.0;
    for (var x = step; x < size.width; x += step) {
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), p);
    }
    for (var y = step; y < size.height; y += step) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), p);
    }
  }

  @override
  bool shouldRepaint(_GridPainter old) => old.color != color;
}
