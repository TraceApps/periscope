import 'package:flutter/material.dart';
import 'package:periscope/core/theme/ps_icons.g.dart';

import '../../core/theme/theme.dart';
import '../../core/theme/tokens.dart';
import '../../l10n/l10n.dart';

/// Over a terminal whose session has ended: what happened, and the ended
/// page's own ways on (leaving first, Reconnect last, Wake and Connect
/// after it when the host can be woken), with the terminal left in sight
/// below to read, scroll and copy from. The web terminal has the same bar.
class TerminalEndedBar extends StatefulWidget {
  const TerminalEndedBar({
    required this.detail,
    required this.onReconnect,
    required this.onClose,
    this.technical,
    this.onEdit,
    this.onWakeAndConnect,
    super.key,
  });

  /// What happened, in words.
  final String detail;

  /// The failure as the library reported it, behind Details.
  final String? technical;
  final VoidCallback onReconnect;
  final VoidCallback onClose;
  final VoidCallback? onEdit;
  final VoidCallback? onWakeAndConnect;

  @override
  State<TerminalEndedBar> createState() => _TerminalEndedBarState();
}

class _TerminalEndedBarState extends State<TerminalEndedBar> {
  bool _details = false;

  @override
  Widget build(BuildContext context) {
    final c = PsColors.of(context);
    final t = Theme.of(context).textTheme;
    final l = context.l10n;
    final technical = widget.technical;
    final wake = widget.onWakeAndConnect;
    return Semantics(
      liveRegion: true,
      container: true,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: c.surface,
          border: Border(bottom: BorderSide(color: c.border)),
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(Tk.s4, Tk.s2, Tk.s2, Tk.s2),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: Tk.s3,
                runSpacing: Tk.s1,
                children: <Widget>[
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      Icon(PsIcons.linkBreak, size: 18, color: c.danger),
                      const SizedBox(width: Tk.s2),
                      Flexible(
                        child: Text(
                          widget.detail,
                          style: t.bodyMedium?.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ),
                  Wrap(
                    spacing: Tk.s1,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: <Widget>[
                      if (technical != null)
                        TextButton(
                          onPressed: () => setState(() => _details = !_details),
                          child: Text(
                            _details ? l.sessionHideDetails : l.sessionDetails,
                          ),
                        ),
                      TextButton(
                        onPressed: widget.onClose,
                        child: Text(l.sessionBackToComputers),
                      ),
                      if (widget.onEdit != null)
                        TextButton(
                          onPressed: widget.onEdit,
                          child: Text(l.sessionEditHost),
                        ),
                      if (wake == null)
                        FilledButton(
                          onPressed: widget.onReconnect,
                          child: Text(l.sessionReconnect),
                        )
                      else ...<Widget>[
                        OutlinedButton(
                          onPressed: widget.onReconnect,
                          child: Text(l.sessionReconnect),
                        ),
                        FilledButton.icon(
                          onPressed: wake,
                          icon: const Icon(PsIcons.lightning),
                          label: Text(l.hostsWakeAndConnect),
                        ),
                      ],
                    ],
                  ),
                ],
              ),
              if (technical != null && _details)
                Padding(
                  padding: const EdgeInsets.only(top: Tk.s2, right: Tk.s2),
                  child: SelectableText(
                    technical,
                    style: monoStyle(context, size: 12, color: c.textSecondary),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
