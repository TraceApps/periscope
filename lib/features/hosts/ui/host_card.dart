import 'package:periscope/core/theme/ps_icons.g.dart';

import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

import '../../../core/format.dart';
import '../../../core/theme/theme.dart';
import '../../../core/theme/tokens.dart';
import '../../../app/app_scope.dart';
import '../../../core/widgets/launch_reveal.dart';
import '../../../core/widgets/periscope_mark.dart';
import '../../backup/host_mirror.dart';
import '../../power/restart_wait.dart';
import '../../server/manage/agent_update.dart';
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
    if (!d.temporary)
      (HostAction.moveToGroup, PsIcons.squaresFour, l.hostMoveToGroup),
    if (!d.temporary) (HostAction.share, PsIcons.shareNetwork, l.commonShare),
    // Not while one is under way (its card says how it's going).
    if (server!.role == 'admin' &&
        d.agent == 'behind' &&
        d.online &&
        !updateRunning(d.update, updating: server.updatingAgent(d.id)))
      (HostAction.updateAgent, PsIcons.arrowCircleUp, l.bulkUpdate),
    if (!d.temporary) (HostAction.select, PsIcons.checkSquare, l.hostsSelect),
    (
      HostAction.remove,
      d.temporary ? PsIcons.phoneDisconnect : PsIcons.minusCircle,
      d.temporary ? l.hostEndHelpSession : l.manageRemove,
    ),
  ];
}

/// Whether a server's computer's files can be opened from its card, as the
/// web console's card offers them: online, with files, left unattended,
/// and not a help session's.
bool serverFiles(BuildContext context, Host host) {
  final d = AppScope.of(context).server?.deviceFor(host);
  return d != null &&
      d.online &&
      d.about['files'] == true &&
      d.access == 'unattended' &&
      !d.temporary;
}

/// Whether a server's computer has the Power menu on its card: one this
/// person manages, not a help session's (as the web console's).
bool serverPower(BuildContext context, Host host) {
  final d = AppScope.of(context).server?.deviceFor(host);
  return d != null && d.manage && !d.temporary;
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

/// A status dot while a machine is being woken: the asleep dot, pulsing,
/// until it answers, as the web console's card and the computer page.
/// [color] is the asleep color the dot draws anyway.
class WakingDot extends StatelessWidget {
  const WakingDot({required this.color, this.size = 8, super.key});

  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) => Semantics(
    label: context.l10n.statusWaking,
    child: StatusDot(
      status: Reachability.sleeping,
      size: size,
      announce: false,
      pulse: true,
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
      Reachability.untold => (context.l10n.statusUnknown, c.textFaint),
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
              fontSize: TypeRoles.caption.size,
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
    this.owner,
    this.onTag,
    this.tagOn,
    this.selecting = false,
    this.selected = false,
    this.fresh = false,
    this.synced = false,
    super.key,
  });

  /// It joined while the list was open: it lights up once.
  final bool fresh;

  /// Kept in step with the web console (a mark by its protocol), as the web
  /// console marks the hosts the app keeps in step.
  final bool synced;

  /// Picking machines to act on together: a tap (or long-press) picks this
  /// one ([onConnect] is the pick), and [selected] marks it picked.
  final bool selecting;
  final bool selected;

  /// Whose it is, in words, on a line of its own under the status: who
  /// shared it, whose it is, or who it's shared with (see owner_line.dart).
  final String? owner;

  /// A tag pressed on the card narrows the list to it ([tagOn]: whether
  /// the list is narrowed to it now), as the web console's tag pills.
  final ValueChanged<String>? onTag;
  final bool Function(String tag)? tagOn;

  /// A session to this host is open.
  final bool connected;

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

class _HostCardState extends State<HostCard>
    with SingleTickerProviderStateMixin {
  /// The lens (or a row's thumbnail): where a session grows out of.
  final GlobalKey _lens = GlobalKey();

  /// Wake on an asleep card, for the reach of its tap ([_WakeReach]).
  final GlobalKey _wakeKey = GlobalKey();

  /// One sonar ping when it comes on from asleep (woken) or joins: the
  /// signature's light, once, never on every check.
  late final AnimationController _ping = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1200),
  );

  void _pingOnce() {
    if (!mounted || MediaQuery.disableAnimationsOf(context)) return;
    _ping.forward(from: 0);
  }

  @override
  void initState() {
    super.initState();
    if (widget.fresh) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _pingOnce());
    }
  }

  @override
  void didUpdateWidget(HostCard old) {
    super.didUpdateWidget(old);
    final wasAsleep = old.waking || old.status == Reachability.sleeping;
    final on = !widget.waking && widget.status == Reachability.reachable;
    if ((wasAsleep && on) || (widget.fresh && !old.fresh)) _pingOnce();
  }

  @override
  void dispose() {
    _ping.dispose();
    super.dispose();
  }

  /// The ping's ring, as a shadow around the lens: out and gone.
  List<BoxShadow> _ring(PsColors c) {
    if (!_ping.isAnimating) return const <BoxShadow>[];
    final t = Curves.easeOut.transform(_ping.value);
    return <BoxShadow>[
      BoxShadow(
        color: c.reachable.withValues(alpha: 0.55 * (1 - t)),
        spreadRadius: 18 * t,
      ),
    ];
  }

  /// Asleep and wakeable: by its MAC here, or (a server's computer, asleep
  /// only when it can be) by the server, for someone who manages it.
  bool get _wakes =>
      widget.host.canWake ||
      (AppScope.of(context).server?.deviceFor(widget.host)?.manage ?? false);

  bool _hovered = false;

  /// Keyboard focus lights the same cues as the pointer (the lens border,
  /// the hint, a row's wash), so tabbing shows where you are.
  bool _focused = false;
  bool get _lit => _hovered || _focused;

  Host get host => widget.host;

  /// Connecting from this card opens the session out of it; see
  /// [LaunchReveal].
  void _connect() {
    if (!widget.selecting) LaunchOrigin.from(_lens.currentContext ?? context);
    widget.onConnect();
  }

  /// Actions that open a session do too.
  void _act(HostAction a) {
    if (a
        case HostAction.connect || HostAction.goToSession || HostAction.files) {
      LaunchOrigin.from(_lens.currentContext ?? context);
    }
    widget.onAction(a);
  }

  @override
  Widget build(BuildContext context) {
    final c = PsColors.of(context);
    final motion = !MediaQuery.disableAnimationsOf(context);

    final body = widget.dense
        ? _line(context)
        : widget.compact
        ? _row(context)
        : _card(context);
    // Nothing lifts on hover: a grid card's lens lights instead, and a row
    // takes a wash (in a long list, movement would be restless).
    final grid = !widget.dense && !widget.compact;
    if (grid) {
      return Semantics(
        button: true,
        child: MouseRegion(
          onEnter: (_) => setState(() => _hovered = true),
          onExit: (_) => setState(() => _hovered = false),
          child: Material(
            type: MaterialType.transparency,
            child: InkWell(
              borderRadius: BorderRadius.circular(Tk.radius),
              // The lens's border and hint say it's under the pointer; a
              // wash over the words as well would be noise.
              hoverColor: Colors.transparent,
              // Focus lights the lens instead, as hover does.
              focusColor: Colors.transparent,
              onFocusChange: (f) => setState(() => _focused = f),
              onTap: _connect,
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
                            PsIcons.checkSquareFill,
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
    return Semantics(
      button: true,
      child: MouseRegion(
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: AnimatedContainer(
          duration: motion ? Tk.move : Duration.zero,
          curve: Tk.ease,
          // A row has no box (the list draws a hairline between rows, as
          // the web console's): a wash under the pointer, and the accent's
          // when it's picked.
          decoration: BoxDecoration(
            color: widget.selected
                ? c.accentMuted
                : _lit
                ? c.surfaceRaised
                : Colors.transparent,
            borderRadius: BorderRadius.circular(Tk.radiusSm),
          ),
          child: Material(
            type: MaterialType.transparency,
            child: InkWell(
              borderRadius: BorderRadius.circular(Tk.radiusSm),
              focusColor: Colors.transparent,
              onFocusChange: (f) => setState(() => _focused = f),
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
                            PsIcons.checkSquareFill,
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
    // Short, as the web console's ("Arch Linux"): the desktop it runs is
    // on its page.
    if (host.fromServer) return host.os?.name ?? host.address;
    // Who it signs in as, and where, as the web console's card says it.
    final user = host.username;
    final at = user == null || user.isEmpty
        ? host.endpoint
        : '$user@${host.endpoint}';
    final via = widget.via;
    return via == null ? at : context.l10n.hostCardVia(at, via.label);
  }

  /// "Now", or when a server's computer was last seen ("5 min ago").
  String? _lastSeen(BuildContext context) {
    final d = AppScope.of(context).server?.deviceFor(host);
    if (d == null) return null;
    if (d.online) return context.l10n.computerNow;
    final at = d.lastSeen;
    return at == null ? null : timeAgo(at, context.l10n);
  }

  bool get _off => widget.status == Reachability.unreachable;
  bool get _asleep => widget.status == Reachability.sleeping || widget.waking;

  /// Who's in it now, from the server (a computer someone's connected to).
  String? get _viewer => AppScope.of(context).server?.deviceFor(host)?.viewer;

  /// Status as the web console's card says it: a glyph and a word, in the
  /// status's own color.
  Widget _status(BuildContext context) {
    final (word, color) = _statusWord(context);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        _statusGlyph(context),
        const SizedBox(width: 7),
        Flexible(
          child: Text(
            word,
            overflow: TextOverflow.ellipsis,
            style: _statusStyle(color),
          ),
        ),
      ],
    );
  }

  static TextStyle _statusStyle(Color color) => TextStyle(
    fontFamily: uiFont,
    fontSize: TypeRoles.meta.size,
    fontWeight: FontWeight.w600,
    color: color,
  );

  Widget _statusGlyph(BuildContext context) => widget.waking
      ? WakingDot(color: PsColors.of(context).sleeping, size: 8)
      : StatusDot(
          status: widget.status,
          size: 8,
          announce: false,
          inUse: _viewer != null,
        );

  (String, Color) _statusWord(BuildContext context) {
    final c = PsColors.of(context);
    final l = context.l10n;
    final viewer = _viewer;
    return switch (widget.status) {
      _ when widget.waking => (l.statusWaking, c.sleeping),
      Reachability.reachable when viewer != null => (
        l.computerInUse(viewer),
        c.reachable,
      ),
      Reachability.reachable => (l.statusOnline, c.reachable),
      Reachability.sleeping => (l.statusAsleep, c.sleeping),
      Reachability.unreachable => (l.statusOffline, c.textSecondary),
      Reachability.unknown => (l.statusChecking, c.textSecondary),
      Reachability.untold => (l.statusUnknown, c.textSecondary),
    };
  }

  /// Grid: the lens (the last picture, lit when it's on, dimmed asleep,
  /// faded to its system's mark when off), and its name, status and what
  /// else under it, as the web console's card. The lens is the object; no
  /// box around the words.
  Widget _card(BuildContext context) {
    final c = PsColors.of(context);
    final l = context.l10n;
    final t = Theme.of(context).textTheme;
    final picture = widget.showPreview
        ? (widget.preview != null ||
              (widget.terminalText != null && host.protocol == Protocol.ssh))
        : false;
    final shown = picture && !_off;
    final wakes = _asleep && _wakes && !widget.waking;
    final toPage = _toPage;
    final lensBorder = widget.selected
        ? c.accentFill
        : _lit
        ? c.accent
        : c.border;
    // Wake's finger-sized target reaches past its line ([_WakeReach]), so
    // a card is the same height asleep or awake, as the web console's.
    return _WakeReach(
      target: _wakeKey,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          AspectRatio(
            key: _lens,
            aspectRatio: 16 / 10,
            child: AnimatedBuilder(
              animation: _ping,
              builder: (context, child) => AnimatedContainer(
                duration: MediaQuery.disableAnimationsOf(context)
                    ? Duration.zero
                    : Tk.quick,
                curve: Tk.ease,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(Tk.radius),
                  border: Border.all(
                    color: _ping.isAnimating ? c.reachable : lensBorder,
                    width: widget.selected ? 2 : 1,
                  ),
                  boxShadow: _ring(c),
                ),
                child: child,
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(Tk.radius - 1),
                child: Stack(
                  fit: StackFit.expand,
                  children: <Widget>[
                    HostPreview(
                      host: host,
                      image: widget.showPreview ? widget.preview : null,
                      text: widget.showPreview ? widget.terminalText : null,
                      status: widget.status,
                      waking: widget.waking,
                    ),
                    Positioned(
                      right: Tk.s2,
                      top: Tk.s2,
                      child: _ProtocolBadge(
                        protocol: host.protocol,
                        onImage: shown,
                        synced: widget.synced,
                      ),
                    ),
                    if (shown && host.os != null)
                      Positioned(
                        right: Tk.s2,
                        bottom: Tk.s2,
                        child: OsBadge(os: host.os!, size: 22),
                      ),
                    // Hover says what a click does.
                    if (!widget.selecting && !widget.waking)
                      AnimatedOpacity(
                        opacity: _lit ? 1 : 0,
                        duration: MediaQuery.disableAnimationsOf(context)
                            ? Duration.zero
                            : Tk.quick,
                        curve: Tk.ease,
                        child: ColoredBox(
                          color: Colors.black.withValues(alpha: 0.35),
                          child: Center(
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: Tk.s3,
                                vertical: 6,
                              ),
                              decoration: BoxDecoration(
                                color: wakes && !toPage
                                    ? c.sleeping
                                    : c.accentFill,
                                borderRadius: BorderRadius.circular(Tk.radius),
                              ),
                              child: Text(
                                toPage
                                    ? l.hostCardOpenPage
                                    : wakes
                                    ? l.hostsWakeAndConnect
                                    : l.commonConnect,
                                style: TextStyle(
                                  fontFamily: uiFont,
                                  fontWeight: FontWeight.w700,
                                  fontSize: TypeRoles.meta.size,
                                  color: wakes && !toPage
                                      ? c.canvas
                                      : c.onAccent,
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
          const SizedBox(height: 6),
          Row(
            children: <Widget>[
              Expanded(
                child: Row(
                  children: <Widget>[
                    Flexible(
                      child: Text(
                        host.label,
                        style: t.titleSmall?.copyWith(
                          fontSize: TypeRoles.body.size,
                        ),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    if (host.favorite) ...<Widget>[
                      const SizedBox(width: 6),
                      Icon(PsIcons.starFill, size: 14, color: c.accent),
                    ],
                  ],
                ),
              ),
              SizedBox(
                height: 32,
                child: _Menu(
                  host: host,
                  status: widget.status,
                  connected: widget.connected,
                  onAction: _act,
                  compact: true,
                ),
              ),
            ],
          ),
          // The status as wide as its words (at most most of the line), the
          // address in what's left, at the far end. A line's height, taller
          // with larger text rather than cut off (a set height: the cards'
          // rows measure theirs, which a LayoutBuilder can't answer). Wake's
          // finger-sized target reaches past it ([_WakeReach]), so a card is
          // the same height asleep or awake, as the web console's.
          SizedBox(
            height: [
              20.0,
              MediaQuery.textScalerOf(context).scale(13) * 1.5,
            ].reduce((a, b) => a > b ? a : b),
            child: LayoutBuilder(
              builder: (context, box) => Row(
                children: <Widget>[
                  ConstrainedBox(
                    constraints: BoxConstraints(maxWidth: box.maxWidth * 0.62),
                    child: _status(context),
                  ),
                  const SizedBox(width: Tk.s2),
                  // Asleep: Wake, the thing to do, where the address would be.
                  if (wakes) ...<Widget>[
                    const Spacer(),
                    _WakeWord(
                      key: _wakeKey,
                      onTap: () => _act(HostAction.wake),
                    ),
                  ] else
                    Expanded(
                      child: Text(
                        _subtitle,
                        textAlign: TextAlign.end,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontFamily: uiFont,
                          fontSize: TypeRoles.meta.size,
                          color: c.textFaint,
                          fontFeatures: const <FontFeature>[
                            FontFeature.tabularFigures(),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
          if (_noteLine case final note?) ...<Widget>[
            const SizedBox(height: 2),
            _Note(note),
          ],
          // Whose it is, then its tags, each wrapping onto more lines rather
          // than cut off (the rows of cards take the tallest one's height).
          if (widget.owner case final owner?) ...<Widget>[
            const SizedBox(height: 4),
            _OwnerLine(owner),
          ],
          const SizedBox(height: 6),
          _MetaLine(
            host: host,
            activeTunnels: widget.activeTunnels,
            connected: widget.connected,
            withOs: !host.fromServer,
            onAction: _act,
            onTag: widget.onTag,
            tagOn: widget.tagOn,
          ),
        ],
      ),
    );
  }

  /// A server's computer that's off, or asleep with nobody here to wake
  /// it, opens its page instead (as tapping it does, and the web's card).
  bool get _toPage {
    final device = AppScope.of(context).server?.deviceFor(host);
    return host.fromServer &&
        widget.status != Reachability.reachable &&
        !(device != null && device.canWake && device.manage);
  }

  /// Compact: one line, as the web console's: its system and name (whose
  /// it is under it), where it is, its status in words, its kind, and Wake
  /// or Connect at the end.
  Widget _line(BuildContext context) {
    final c = PsColors.of(context);
    final t = Theme.of(context).textTheme;
    final l = context.l10n;
    final wakes =
        widget.status == Reachability.sleeping && _wakes && !widget.waking;
    final owner = widget.owner;
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 44),
      child: Padding(
        padding: const EdgeInsets.only(left: Tk.s3),
        child: LayoutBuilder(
          builder: (context, box) => Row(
            children: <Widget>[
              if (host.os case final os?) ...<Widget>[
                OsBadge(os: os, size: 18),
                const SizedBox(width: Tk.s2),
              ],
              // A fixed share of the line, so the addresses line up in a
              // column to read down.
              Expanded(
                flex: 3,
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: Tk.s1),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      Row(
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
                      if (owner != null)
                        Text(
                          owner,
                          style: TextStyle(
                            fontFamily: uiFont,
                            fontSize: TypeRoles.caption.size,
                            color: c.textSecondary,
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: Tk.s3),
              // Its kind, as a pill, as on a list row.
              SizedBox(
                width: 64,
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: _ProtocolBadge(
                    protocol: host.protocol,
                    synced: widget.synced,
                  ),
                ),
              ),
              // Where it is, where there's room (the web's narrow table
              // leaves it out too).
              if (box.maxWidth >= 600) ...<Widget>[
                const SizedBox(width: Tk.s3),
                Expanded(
                  flex: 3,
                  child: Text(
                    _subtitle,
                    style: TypeRoles.meta
                        .style(c.textFaint)
                        .copyWith(
                          fontFamily: uiFont,
                          fontFeatures: const <FontFeature>[
                            FontFeature.tabularFigures(),
                          ],
                        ),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
              const SizedBox(width: Tk.s3),
              // Its status in words, with the In Use ring, as on a card.
              Expanded(flex: 2, child: _status(context)),
              // When it was last seen, as the web console's table: a
              // computer's (a saved host has nobody to tell).
              if (box.maxWidth >= 600) ...<Widget>[
                const SizedBox(width: Tk.s3),
                SizedBox(
                  width: 96,
                  child: Text(
                    _lastSeen(context) ?? '',
                    overflow: TextOverflow.ellipsis,
                    style: TypeRoles.meta.style(c.textSecondary),
                  ),
                ),
              ],
              // Wake or Connect, the thing to do, at the end (a session open
              // to it: the plug, which is all there is to say).
              // As wide as Connect, so every line's columns stay put
              // (grown with the text size).
              ConstrainedBox(
                constraints: BoxConstraints(
                  minWidth: MediaQuery.textScalerOf(context).scale(96),
                ),
                child: Align(
                  alignment: Alignment.centerRight,
                  widthFactor: 1,
                  child: wakes
                      ? IconButton(
                          tooltip: l.commonWake,
                          visualDensity: VisualDensity.compact,
                          onPressed: () => _act(HostAction.wake),
                          icon: Icon(
                            PsIcons.lightning,
                            size: 18,
                            color: c.accent,
                          ),
                        )
                      : widget.connected
                      ? Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: Tk.s3,
                          ),
                          child: Icon(
                            PsIcons.plugsConnected,
                            size: 16,
                            color: c.accent,
                          ),
                        )
                      : !widget.waking && !_toPage && !widget.selecting
                      ? Padding(
                          padding: const EdgeInsets.only(left: Tk.s2),
                          child: OutlinedButton(
                            style: OutlinedButton.styleFrom(
                              visualDensity: VisualDensity.compact,
                              padding: const EdgeInsets.symmetric(
                                horizontal: Tk.s3,
                              ),
                            ),
                            onPressed: () => _act(HostAction.connect),
                            child: Text(l.commonConnect),
                          ),
                        )
                      : null,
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
          // The lens, small: the same lighting as the grid's, and its
          // system's mark with previews off (never an icon tile).
          AnimatedBuilder(
            key: _lens,
            animation: _ping,
            builder: (context, child) => Container(
              width: 92,
              height: 58,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(Tk.radiusSm),
                boxShadow: _ring(c),
              ),
              foregroundDecoration: BoxDecoration(
                borderRadius: BorderRadius.circular(Tk.radiusSm),
                border: Border.all(
                  color: _ping.isAnimating ? c.reachable : c.border,
                ),
              ),
              child: child,
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(Tk.radiusSm),
              child: SizedBox(
                width: 92,
                height: 58,
                child: Stack(
                  fit: StackFit.expand,
                  children: <Widget>[
                    HostPreview(
                      host: host,
                      image: widget.showPreview ? widget.preview : null,
                      text: widget.showPreview ? widget.terminalText : null,
                      status: widget.status,
                      waking: widget.waking,
                      small: true,
                    ),
                    if (host.os case final os?
                        when !_off &&
                            widget.showPreview &&
                            (widget.preview != null ||
                                widget.terminalText != null))
                      Positioned(
                        right: 3,
                        bottom: 3,
                        child: OsBadge(os: os, size: 18),
                      ),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(width: Tk.s3),
          // The web console's list row: the name (and its kind at the end),
          // the status and where it is, then what else.
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    Expanded(
                      child: Row(
                        children: <Widget>[
                          Flexible(
                            child: Text(
                              host.label,
                              style: t.titleSmall?.copyWith(
                                fontSize: TypeRoles.body.size,
                              ),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          if (host.favorite) ...<Widget>[
                            const SizedBox(width: 6),
                            Icon(PsIcons.starFill, size: 14, color: c.accent),
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(width: Tk.s2),
                    if (widget.synced) ...<Widget>[
                      Tooltip(
                        message: context.l10n.hostSyncedTipApp,
                        child: Icon(
                          PsIcons.arrowsClockwise,
                          size: 12,
                          color: c.textFaint,
                          semanticLabel: context.l10n.hostSyncedTipApp,
                        ),
                      ),
                      const SizedBox(width: 4),
                    ],
                    Text(
                      host.protocol.label,
                      style: TypeRoles.caption.style(
                        c.textFaint,
                        family: uiFont,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 3),
                // One line (a row of rows is measured, which a layout
                // builder can't be): the status, then where it is, cut at
                // the end when it's long.
                Text.rich(
                  TextSpan(
                    children: <InlineSpan>[
                      WidgetSpan(
                        alignment: PlaceholderAlignment.middle,
                        child: Padding(
                          padding: const EdgeInsets.only(right: 7),
                          child: _statusGlyph(context),
                        ),
                      ),
                      TextSpan(
                        text: _statusWord(context).$1,
                        style: _statusStyle(_statusWord(context).$2),
                      ),
                      TextSpan(
                        text: '   $_subtitle',
                        style: TextStyle(
                          fontFamily: uiFont,
                          fontSize: TypeRoles.meta.size,
                          color: c.textFaint,
                          fontFeatures: const <FontFeature>[
                            FontFeature.tabularFigures(),
                          ],
                        ),
                      ),
                    ],
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                if (_noteLine case final note?) ...<Widget>[
                  const SizedBox(height: 2),
                  _Note(note),
                ],
                if (widget.owner case final owner?) ...<Widget>[
                  const SizedBox(height: 3),
                  _OwnerLine(owner),
                ],
                const SizedBox(height: 5),
                _MetaLine(
                  host: host,
                  activeTunnels: widget.activeTunnels,
                  connected: widget.connected,
                  withOs: !host.fromServer,
                  onAction: _act,
                  onTag: widget.onTag,
                  tagOn: widget.tagOn,
                ),
              ],
            ),
          ),
          if (widget.status == Reachability.sleeping && _wakes)
            IconButton(
              tooltip: context.l10n.commonWake,
              onPressed: () => _act(HostAction.wake),
              icon: Icon(PsIcons.lightning, color: c.accent),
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
      popUpAnimationStyle: AnimationStyle.noAnimation,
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
            // A long label (another language, a large text size) wraps
            // rather than running off the menu.
            Flexible(
              child: Text(
                label,
                style: a == HostAction.delete || a == HostAction.remove
                    ? TextStyle(color: danger)
                    : null,
              ),
            ),
          ],
        ),
      );
  // A server's computer has only its session: nothing about it is kept
  // here to edit, move or delete. Nor is a host someone shared, which can
  // be saved as a copy of one's own instead; its files and Power are used
  // as one's own host's are (signed in to with one's own password), as the
  // web console's menu has them.
  if (host.fromServer || host.sharedWithMe) {
    return <PopupMenuEntry<HostAction>>[
      if (connected) ...<PopupMenuEntry<HostAction>>[
        item(
          HostAction.goToSession,
          PsIcons.arrowRight,
          context.l10n.hostGoToSession,
        ),
        item(
          HostAction.disconnect,
          PsIcons.plugs,
          context.l10n.commonDisconnect,
        ),
      ] else if (!host.fromServer ||
          (AppScope.of(context).server?.deviceFor(host)?.online ?? false))
        // A server's computer only while it's on (asleep, Wake is next),
        // as the web console's menu.
        item(
          HostAction.connect,
          PsIcons.plugsConnected,
          context.l10n.commonConnect,
        ),
      if (host.fromServer) ...<PopupMenuEntry<HostAction>>[
        // As the web console's card: its files (unattended, not a help
        // session's), Wake, the Power menu, then the rest.
        if (serverFiles(context, host))
          item(HostAction.files, PsIcons.folderOpen, context.l10n.navFiles),
        if (status == Reachability.sleeping &&
            (AppScope.of(context).server?.deviceFor(host)?.manage ?? false))
          item(HostAction.wake, PsIcons.lightning, context.l10n.commonWake),
        if (serverPower(context, host))
          item(HostAction.power, PsIcons.plugCharging, context.l10n.powerMenu),
        const PopupMenuDivider(),
        item(
          HostAction.computerPage,
          PsIcons.identificationCard,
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
        if (host.protocol != Protocol.sftp)
          item(HostAction.files, PsIcons.folderOpen, context.l10n.navFiles),
        item(HostAction.power, PsIcons.plugCharging, context.l10n.powerMenu),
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
          PsIcons.arrowRight,
          context.l10n.hostGoToSession,
        ),
        item(
          HostAction.disconnect,
          PsIcons.plugs,
          context.l10n.commonDisconnect,
        ),
      ],
    // In the web console's order: Connect, its files, Wake, the Power menu.
    <PopupMenuEntry<HostAction>>[
      if (!connected)
        item(
          HostAction.connect,
          PsIcons.plugsConnected,
          context.l10n.commonConnect,
        ),
      // Any host: a desktop host's files come over SSH to the same machine.
      if (host.protocol != Protocol.sftp)
        item(HostAction.files, PsIcons.folderOpen, context.l10n.navFiles),
      // Nothing to wake while it answers.
      if (!host.canWake)
        item(HostAction.setUpWake, PsIcons.wrench, context.l10n.hostSetUpWake)
      else if (status != Reachability.reachable)
        item(HostAction.wake, PsIcons.lightning, context.l10n.commonWake),
      item(HostAction.power, PsIcons.plugCharging, context.l10n.powerMenu),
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
      // Picked with others, to move, tag or delete together, as the web
      // console's.
      item(HostAction.select, PsIcons.checkSquare, context.l10n.hostsSelect),
    ],
    <PopupMenuEntry<HostAction>>[
      item(HostAction.edit, PsIcons.pencilSimple, context.l10n.commonEdit),
      item(
        HostAction.duplicate,
        PsIcons.copySimple,
        context.l10n.commonDuplicate,
      ),
      if (canShareHost(context, host))
        item(HostAction.share, PsIcons.shareNetwork, context.l10n.commonShare),
      if (Theme.of(context).platform == TargetPlatform.android)
        item(HostAction.addToHome, PsIcons.pushPin, context.l10n.hostAddToHome),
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
    this.compact = false,
  });

  final Host host;
  final Reachability status;
  final bool connected;
  final ValueChanged<HostAction> onAction;

  /// Under a lens: a smaller target that keeps the name's line short.
  final bool compact;

  @override
  Widget build(BuildContext context) {
    if (_useSheet(context)) {
      return IconButton(
        tooltip: context.l10n.commonMore,
        visualDensity: compact ? VisualDensity.compact : null,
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
      popUpAnimationStyle: AnimationStyle.noAnimation,
      tooltip: context.l10n.commonMore,
      style: compact
          ? IconButton.styleFrom(visualDensity: VisualDensity.compact)
          : null,
      icon: const Icon(PsIcons.dotsThreeVertical, size: 20),
      onSelected: onAction,
      itemBuilder: (_) => _menuItems(context, host, status, connected),
    );
  }
}

/// Wake, in brass, where an asleep card's address would be: the one thing
/// to do about it.
/// The status line, whose Wake ([target]) takes taps up to [Tk.minTap] tall
/// on a touch screen though the line is shorter, as the web console's
/// `.wake` with its negative margins: the card keeps its height asleep or
/// awake, and a finger a little above or below the word still wakes.
class _WakeReach extends SingleChildRenderObjectWidget {
  const _WakeReach({required this.target, required super.child});

  final GlobalKey target;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderWakeReach(target, _touch(context));

  @override
  void updateRenderObject(BuildContext context, _RenderWakeReach r) {
    r
      ..target = target
      ..touch = _touch(context);
  }

  static bool _touch(BuildContext context) =>
      Theme.of(context).materialTapTargetSize == MaterialTapTargetSize.padded;
}

class _RenderWakeReach extends RenderProxyBox {
  _RenderWakeReach(this.target, this.touch);

  GlobalKey target;
  bool touch;

  @override
  bool hitTest(BoxHitTestResult result, {required Offset position}) {
    // Near Wake: Wake, before the lines around it (they're hit first
    // otherwise, being later in the card).
    final box = target.currentContext?.findRenderObject();
    if (touch && box is RenderBox && box.attached && box.hasSize) {
      final rect = MatrixUtils.transformRect(
        box.getTransformTo(this),
        Offset.zero & box.size,
      );
      final reach = ((Tk.minTap - rect.height) / 2).clamp(0.0, Tk.minTap);
      if (position.dx >= rect.left &&
          position.dx <= rect.right &&
          position.dy >= rect.top - reach &&
          position.dy <= rect.bottom + reach) {
        // Into the word itself, at the same distance along it.
        final into = Offset(
          position.dx,
          position.dy.clamp(rect.top + 0.5, rect.bottom - 0.5),
        );
        if (super.hitTest(result, position: into)) return true;
      }
    }
    return super.hitTest(result, position: position);
  }
}

class _WakeWord extends StatelessWidget {
  const _WakeWord({required this.onTap, super.key});
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = PsColors.of(context);
    // On a touch screen, a finger's width (44, as the web console's on a
    // coarse pointer), and its height through [_WakeReach]; the asleep
    // card's one action.
    final touch =
        Theme.of(context).materialTapTargetSize == MaterialTapTargetSize.padded;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(Tk.radiusSm),
      child: Container(
        constraints: touch ? const BoxConstraints(minWidth: Tk.minTap) : null,
        alignment: touch ? Alignment.center : null,
        padding: EdgeInsets.symmetric(horizontal: touch ? Tk.s2 : 4),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Icon(PsIcons.lightning, size: 14, color: c.accent),
            const SizedBox(width: 4),
            Text(
              context.l10n.commonWake,
              style: TextStyle(
                fontFamily: uiFont,
                fontSize: TypeRoles.meta.size,
                fontWeight: FontWeight.w600,
                color: c.accent,
              ),
            ),
          ],
        ),
      ),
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

/// Whose it is, on a line of its own that wraps (never cut off), as the
/// web console's card has it.
class _OwnerLine extends StatelessWidget {
  const _OwnerLine(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Text(
    text,
    style: TextStyle(
      fontFamily: uiFont,
      fontSize: TypeRoles.meta.size,
      color: PsColors.of(context).textSecondary,
    ),
  );
}

/// What else there is to know, as tags that wrap onto more lines rather
/// than being cut off (as the web console's card): connected, forwards, its
/// agent's update, what it runs, its tags (each narrows the list to it),
/// when it was last used.
class _MetaLine extends StatelessWidget {
  const _MetaLine({
    required this.host,
    required this.activeTunnels,
    this.connected = false,
    this.withOs = true,
    this.onAction,
    this.onTag,
    this.tagOn,
  });

  final Host host;
  final int activeTunnels;

  /// What it runs, in words (left out where the line above says it).
  final bool withOs;
  final bool connected;

  /// Its agent's Update (or Try Again) on the badge.
  final ValueChanged<HostAction>? onAction;
  final ValueChanged<String>? onTag;
  final bool Function(String tag)? tagOn;

  @override
  Widget build(BuildContext context) {
    final c = PsColors.of(context);
    final t = Theme.of(context).textTheme;
    final l = context.l10n;
    final last = host.lastConnected;
    final server = AppScope.of(context).server;
    final d = server?.deviceFor(host);
    // A server computer's agent behind the server's: brass, "your move";
    // an admin's Update (agent_update.dart, as the web's card).
    final badge = d == null
        ? null
        : agentBadge(
            l,
            agent: d.agent,
            online: d.online,
            update: d.update,
            viewer: d.viewer,
            version: d.agentVersion,
            admin: server!.role == 'admin',
            updating: server.updatingAgent(d.id),
          );
    // Restarting through Power, and Safe Mode (restart_wait.dart; the web
    // console's card the same).
    final restarting = restartCardText(l, d?.restart);
    final parts = <Widget>[
      if (connected) _Tag(label: l.hostCardConnected, live: true),
      if (restarting != null) _Tag(label: restarting, accent: true),
      if (d != null && d.safeMode)
        _Tag(
          label: l.safeModeChip,
          accent: true,
          icon: PsIcons.toolbox,
          tooltip: l.safeModeTip(host.label),
        ),
      if (activeTunnels > 0)
        _Tag(label: l.hostCardForwards(activeTunnels), accent: true),
      if (badge != null)
        _Tag(
          label: badge.text,
          accent: true,
          tooltip: badge.tip,
          icon: badge.action != null ? PsIcons.arrowCircleUp : null,
          onTap: badge.action != null && onAction != null
              ? () => onAction!(HostAction.updateAgent)
              : null,
        ),
      // What it runs, in words; the logo on the preview says it at a glance,
      // and Edit Host > System has the rest.
      if (host.os case final os? when withOs)
        Text(os.name, style: t.bodySmall?.copyWith(color: c.textSecondary)),
      for (final tag in host.tags)
        _Tag(
          label: tag,
          selected: tagOn?.call(tag) ?? false,
          tooltip: onTag == null ? null : l.computersShowOnlyTag(tag),
          onTap: onTag == null ? null : () => onTag!(tag),
        ),
      // Only once there is something to say: "Never connected" on every new
      // host crowded out its tags.
      if (last != null)
        Text(
          timeAgo(last, l),
          style: t.bodySmall?.copyWith(color: c.textFaint),
        ),
    ];
    if (parts.isEmpty) return const SizedBox.shrink();
    return Wrap(
      spacing: 6,
      runSpacing: 4,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: parts,
    );
  }
}

class _Tag extends StatelessWidget {
  const _Tag({
    required this.label,
    this.accent = false,
    this.live = false,
    this.selected = false,
    this.icon,
    this.tooltip,
    this.onTap,
  });

  final String label;

  /// Yours to know about (shared, forwarding): in the accent.
  final bool accent;

  /// A session is open to it: in the status green (it answers, it isn't
  /// something to press).
  final bool live;

  /// A tag the list is narrowed to now: in the accent, as the web's.
  final bool selected;
  final IconData? icon;
  final String? tooltip;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final c = PsColors.of(context);
    final fg = live
        ? c.reachable
        : accent || selected
        ? c.accent
        : c.textSecondary;
    Widget tag = Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(
        color: live
            ? c.reachable.withValues(alpha: 0.14)
            : accent || selected
            ? c.accentMuted
            : c.surfaceHigh,
        borderRadius: BorderRadius.circular(Tk.radiusSm),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          if (icon != null) ...<Widget>[
            Icon(icon, size: 14, color: fg),
            const SizedBox(width: 4),
          ],
          Flexible(
            child: Text(
              label,
              style: TextStyle(
                fontFamily: uiFont,
                fontSize: TypeRoles.caption.size,
                fontWeight: FontWeight.w500,
                color: fg,
              ),
            ),
          ),
        ],
      ),
    );
    if (onTap != null) {
      tag = Semantics(
        button: true,
        selected: selected,
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            borderRadius: BorderRadius.circular(Tk.radiusSm),
            onTap: onTap,
            child: tag,
          ),
        ),
      );
    }
    return tooltip == null ? tag : Tooltip(message: tooltip, child: tag);
  }
}

class _ProtocolBadge extends StatelessWidget {
  const _ProtocolBadge({
    required this.protocol,
    this.onImage = false,
    this.synced = false,
  });

  final Protocol protocol;
  final bool onImage;

  /// Kept in step with the web console: a sync mark before the protocol.
  final bool synced;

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
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          if (synced) ...<Widget>[
            Tooltip(
              message: context.l10n.hostSyncedTipApp,
              child: Icon(
                PsIcons.arrowsClockwise,
                size: 11,
                color: onImage
                    ? Colors.white.withValues(alpha: 0.88)
                    : c.textSecondary,
                semanticLabel: context.l10n.hostSyncedTipApp,
              ),
            ),
            const SizedBox(width: 4),
          ],
          Text(
            protocol.label,
            // A label, not something to copy: the UI's caption, not monospace.
            style: TypeRoles.caption.style(
              onImage ? Colors.white.withValues(alpha: 0.88) : c.textSecondary,
              family: uiFont,
            ),
          ),
        ],
      ),
    );
  }
}

/// Each kind of machine's own picture, the same as the web console's: no
/// two kinds share one. An agent computer is Periscope's own mark, which is
/// drawn (see [kindIcon]); where only a font glyph fits, it falls back to
/// the plain monitor of Computers.
IconData protocolIcon(Protocol p) => switch (p) {
  Protocol.ssh => PsIcons.terminalWindow,
  Protocol.sftp => PsIcons.folders,
  Protocol.rdp => PsIcons.desktopTower,
  Protocol.vnc => PsIcons.monitorPlay,
  Protocol.agent => PsIcons.monitor,
};

/// A machine's kind as a picture: [protocolIcon], or for an agent computer
/// Periscope's mark in the same size and color.
/// The kinds in the order the Kind filter lists them, the web console's too:
/// Periscope's own agent first.
const List<Protocol> kindOrder = <Protocol>[
  Protocol.agent,
  Protocol.rdp,
  Protocol.vnc,
  Protocol.ssh,
  Protocol.sftp,
];

Widget kindIcon(Protocol p, {double size = 24, Color? color}) =>
    p == Protocol.agent
    // Without a color, the icons' around it (a menu's text color), as an
    // Icon takes, not the mark's own brass.
    ? Builder(
        builder: (context) => PeriscopeMark(
          size: size,
          color: color ?? IconTheme.of(context).color,
        ),
      )
    : Icon(protocolIcon(p), size: size, color: color);

/// The lens: the desktop (or terminal) as last seen, lit when the machine
/// is on, dimmed and moon-tinted asleep, and faded to its system's mark
/// when it's off or there's no picture yet, on a quiet surface (never an
/// empty screen; black is only ever around a real picture). The web
/// console's card draws it the same way.
class HostPreview extends StatelessWidget {
  const HostPreview({
    required this.host,
    this.image,
    this.text,
    this.status = Reachability.reachable,
    this.waking = false,
    this.small = false,
    super.key,
  });

  final Host host;
  final Uint8List? image;
  final String? text;
  final Reachability status;
  final bool waking;
  final bool small;

  @override
  Widget build(BuildContext context) {
    final c = PsColors.of(context);
    final off = status == Reachability.unreachable;
    final asleep = status == Reachability.sleeping || waking;
    Widget? picture;
    if (!off) {
      if (image case final bytes?) {
        picture = Image.memory(
          bytes,
          // Decoded no bigger than a card shows it (twice over, for sharp
          // screens), whatever size it came in.
          cacheWidth: 640,
          fit: BoxFit.cover,
          gaplessPlayback: true,
          filterQuality: FilterQuality.medium,
        );
      } else if (text case final text? when host.protocol == Protocol.ssh) {
        picture = _TerminalPreview(
          text: text,
          small: small,
          clearOfLogo: host.os != null,
        );
      }
    }
    // Asleep, picture or not: a wash of moonlight from the top.
    final moon = DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: <Color>[
            c.sleeping.withValues(alpha: 0.18),
            Colors.transparent,
          ],
        ),
      ),
    );
    if (picture != null) {
      if (!asleep) return picture;
      return Stack(
        fit: StackFit.expand,
        children: <Widget>[
          ColorFiltered(colorFilter: _asleepFilter, child: picture),
          moon,
        ],
      );
    }
    final os = host.os;
    final Widget mark = os != null
        ? OsBadge(os: os, size: small ? 28 : 48)
        : kindIcon(host.protocol, size: small ? 18 : 30, color: c.textFaint);
    return ColoredBox(
      color: c.surfaceHigh,
      child: Stack(
        fit: StackFit.expand,
        children: <Widget>[
          if (asleep && !off) moon,
          Center(
            child: Opacity(opacity: off || asleep ? 0.6 : 1, child: mark),
          ),
        ],
      ),
    );
  }
}

/// Asleep: the last picture mostly gray and at half its light (CSS's
/// grayscale(0.85) brightness(0.5), as the web console's lens).
const ColorFilter _asleepFilter = ColorFilter.matrix(<double>[
  0.165, 0.304, 0.031, 0, 0, //
  0.090, 0.379, 0.031, 0, 0, //
  0.090, 0.304, 0.106, 0, 0, //
  0, 0, 0, 1, 0, //
]);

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
          // Clear under the kind badge at the top of a large card.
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
