import 'package:flutter/material.dart';

import '../../../core/theme/theme.dart';
import '../../../core/theme/tokens.dart';
import '../model/host.dart';
import 'status_dot.dart';

/// One host in the list.
///
/// Layout is information-first: status, name, then the endpoint in monospace
/// because that is the string people compare against something else. The wake
/// action only appears when it can actually do something, so the tile never
/// offers a button that will silently fail.
class HostTile extends StatefulWidget {
  const HostTile({
    required this.host,
    required this.status,
    required this.onConnect,
    required this.onWake,
    required this.onEdit,
    this.onFiles,
    this.onTunnels,
    this.activeTunnels = 0,
    super.key,
  });

  final Host host;
  final Reachability status;
  final VoidCallback onConnect;
  final VoidCallback onWake;
  final VoidCallback onEdit;

  /// Opens the host's files. Only SSH hosts have any.
  final VoidCallback? onFiles;

  /// Opens the host's port forwards. Only SSH hosts have any.
  final VoidCallback? onTunnels;

  /// How many forwards are running, shown on the button.
  final int activeTunnels;

  @override
  State<HostTile> createState() => _HostTileState();
}

class _HostTileState extends State<HostTile> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final c = PsColors.of(context);
    final text = Theme.of(context).textTheme;
    final showWake =
        widget.host.canWake && widget.status != Reachability.reachable;

    return Semantics(
      button: true,
      label:
          '${widget.host.label}, ${widget.host.protocol.label}, '
          '${widget.status.label}',
      child: MouseRegion(
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 120),
          curve: Curves.easeOut,
          decoration: BoxDecoration(
            color: _hovered ? c.surfaceRaised : c.surface,
            borderRadius: BorderRadius.circular(Tk.radius),
            border: Border.all(color: _hovered ? c.borderStrong : c.border),
          ),
          child: Material(
            type: MaterialType.transparency,
            child: InkWell(
              onTap: widget.onConnect,
              onSecondaryTap: widget.onEdit,
              onLongPress: widget.onEdit,
              borderRadius: BorderRadius.circular(Tk.radius),
              child: Padding(
                padding: const EdgeInsets.all(Tk.s4),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Padding(
                      padding: const EdgeInsets.only(top: Tk.s1 + 2),
                      child: StatusDot(status: widget.status),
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
                                  widget.host.label,
                                  style: text.titleMedium,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                              const SizedBox(width: Tk.s2),
                              _ProtocolBadge(protocol: widget.host.protocol),
                            ],
                          ),
                          const SizedBox(height: Tk.s1 + 2),
                          Text(
                            widget.host.endpoint,
                            style: monoStyle(context),
                            overflow: TextOverflow.ellipsis,
                          ),
                          if (widget.host.tags.isNotEmpty) ...<Widget>[
                            const SizedBox(height: Tk.s2),
                            Wrap(
                              spacing: Tk.s1 + 2,
                              runSpacing: Tk.s1,
                              children: <Widget>[
                                for (final tag in widget.host.tags)
                                  _Tag(label: tag),
                              ],
                            ),
                          ],
                        ],
                      ),
                    ),
                    if (widget.onTunnels != null)
                      Padding(
                        padding: const EdgeInsets.only(left: Tk.s1),
                        child: IconButton(
                          tooltip: widget.activeTunnels == 0
                              ? 'Port Forwards'
                              : 'Port Forwards (${widget.activeTunnels} Running)',
                          icon: Badge(
                            isLabelVisible: widget.activeTunnels > 0,
                            label: Text('${widget.activeTunnels}'),
                            child: const Icon(Icons.alt_route, size: 20),
                          ),
                          onPressed: widget.onTunnels,
                        ),
                      ),
                    if (widget.onFiles != null)
                      Padding(
                        padding: const EdgeInsets.only(left: Tk.s1),
                        child: IconButton(
                          tooltip: 'Browse Files',
                          icon: const Icon(
                            Icons.folder_open_outlined,
                            size: 20,
                          ),
                          onPressed: widget.onFiles,
                        ),
                      ),
                    if (showWake)
                      Padding(
                        padding: const EdgeInsets.only(left: Tk.s2),
                        child: _WakeButton(onPressed: widget.onWake),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ProtocolBadge extends StatelessWidget {
  const _ProtocolBadge({required this.protocol});

  final Protocol protocol;

  @override
  Widget build(BuildContext context) {
    final c = PsColors.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: c.mono,
        borderRadius: BorderRadius.circular(4),
        border: Border.all(color: c.border),
      ),
      child: Text(
        protocol.label,
        style: monoStyle(context, size: 10, color: c.textFaint),
      ),
    );
  }
}

class _Tag extends StatelessWidget {
  const _Tag({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    final c = PsColors.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
      decoration: BoxDecoration(
        color: c.accentMuted.withValues(alpha: 0.5),
        borderRadius: BorderRadius.circular(4),
      ),
      child: Text(
        label,
        style: TextStyle(fontSize: 11, color: c.accent, height: 1.4),
      ),
    );
  }
}

class _WakeButton extends StatelessWidget {
  const _WakeButton({required this.onPressed});

  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final c = PsColors.of(context);
    return Tooltip(
      message: 'Send Wake-on-LAN',
      child: SizedBox(
        width: Tk.minTap,
        height: Tk.minTap,
        child: IconButton(
          onPressed: onPressed,
          iconSize: 18,
          style: IconButton.styleFrom(
            foregroundColor: c.sleeping,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(Tk.radius - 2),
            ),
          ),
          icon: const Icon(Icons.bolt_outlined),
        ),
      ),
    );
  }
}
