import 'package:flutter/material.dart';

import 'downloads.dart' show formatBytes;
import '../../core/theme/ps_icons.g.dart';
import '../../core/theme/tokens.dart';
import '../../l10n/l10n.dart';
import '../../core/widgets/loading_bar.dart';

/// How a transfer stands.
enum TransferState { going, waiting, done, failed, canceled, stopped }

/// One file on its way, as every transfer list shows it (the file
/// browser's Transfers, Shared Files; the web console's TransferRow.svelte,
/// the viewer's): its icon, its name over a bar, how far along or how it
/// ended, and Cancel while it can stop.
class TransferRow extends StatelessWidget {
  const TransferRow({
    required this.name,
    required this.state,
    this.done = 0,
    this.total,
    this.progress,
    this.amount,
    this.why,
    this.upload = true,
    this.folder = false,
    this.onCancel,
    super.key,
  });

  final String name;
  final TransferState state;
  final int done;

  /// Its size, when known; the bar runs without one.
  final int? total;

  /// How far along, where it isn't [done] of [total] (a folder's files).
  final double? progress;

  /// What's said at its end in place of the bytes so far ("214 of 2,000").
  final String? amount;

  /// Why it failed, or who stopped it, said when pointed at.
  final String? why;
  final bool upload;

  /// A folder copied as one.
  final bool folder;
  final VoidCallback? onCancel;

  @override
  Widget build(BuildContext context) {
    final c = PsColors.of(context);
    final t = Theme.of(context).textTheme;
    final l = context.l10n;
    final open = state == TransferState.going || state == TransferState.waiting;
    final color = switch (state) {
      TransferState.failed => c.danger,
      TransferState.canceled || TransferState.stopped => c.textFaint,
      TransferState.done => c.reachable,
      _ => c.accent,
    };
    final icon = switch (state) {
      TransferState.failed => PsIcons.warningCircle,
      TransferState.canceled || TransferState.stopped => PsIcons.xCircle,
      TransferState.done => PsIcons.checkCircle,
      _ when folder => PsIcons.folder,
      _ => upload ? PsIcons.uploadSimple : PsIcons.downloadSimple,
    };
    final total = this.total;
    final value = state == TransferState.waiting
        ? 0.0
        : progress ??
              (total == null || total == 0
                  ? (state == TransferState.done ? 1.0 : null)
                  : (done / total).clamp(0.0, 1.0));
    final said = switch (state) {
      TransferState.failed when amount == null => l.filesFailed,
      TransferState.canceled => l.filesCanceled,
      TransferState.stopped => l.filesStopped,
      TransferState.waiting => l.filesWaiting,
      _ => amount ?? formatBytes(done),
    };
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 36),
      child: Row(
        children: <Widget>[
          Icon(icon, size: 18, color: color),
          const SizedBox(width: Tk.s2),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Text(name, overflow: TextOverflow.ellipsis, style: t.bodySmall),
                const SizedBox(height: 4),
                ClipRRect(
                  borderRadius: BorderRadius.circular(2),
                  // How far unknown while it goes: the sliding bar, as
                  // the web console's and the viewer's; ended, where it
                  // got to (none at all when that's unknown).
                  child: value == null && state == TransferState.going
                      ? const PsLoadingBar(height: 3)
                      : LinearProgressIndicator(
                          minHeight: 3,
                          value: value ?? 0,
                          color: state == TransferState.done
                              ? c.reachable
                              : null,
                        ),
                ),
              ],
            ),
          ),
          const SizedBox(width: Tk.s2),
          Tooltip(
            message: why ?? '',
            child: Text(
              said,
              style: t.bodySmall?.copyWith(
                color: c.textFaint,
                fontFeatures: const <FontFeature>[FontFeature.tabularFigures()],
              ),
            ),
          ),
          if (open && onCancel != null)
            IconButton(
              visualDensity: VisualDensity.compact,
              tooltip: l.filesCancelTransfer(name),
              icon: const Icon(PsIcons.x, size: 16),
              onPressed: onCancel,
            ),
        ],
      ),
    );
  }
}
