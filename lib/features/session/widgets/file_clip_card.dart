import 'package:periscope/core/theme/ps_icons.g.dart';
import 'package:flutter/material.dart';

import '../../../core/theme/tokens.dart';
import '../../../l10n/l10n.dart';
import '../../../src/rust/api/session.dart' as rust;
import '../../files/downloads.dart';
import '../../../core/widgets/loading_bar.dart';

/// A small card over the desktop for files on the RDP clipboard: what the
/// remote copied, with Save, or how a transfer is going.
class FileClipCard extends StatelessWidget {
  const FileClipCard({
    required this.hostLabel,
    required this.remoteFiles,
    required this.transfer,
    required this.onSave,
    required this.onDismiss,
    required this.onCancel,
    super.key,
  });

  final String hostLabel;
  final List<rust.BridgeRemoteFile> remoteFiles;

  /// A transfer under way; the card shows its progress instead.
  final rust.BridgeTransfer? transfer;
  final VoidCallback onSave;
  final VoidCallback onDismiss;
  final VoidCallback onCancel;

  @override
  Widget build(BuildContext context) {
    final c = PsColors.of(context);
    final t = Theme.of(context).textTheme;
    final l = context.l10n;
    final running = transfer;

    final IconData icon;
    final String title;
    final String? detail;
    final double? progress;
    final List<Widget> actions;
    if (running != null) {
      icon = running.upload ? PsIcons.uploadSimple : PsIcons.downloadSimple;
      final current = (running.filesDone + 1).clamp(1, running.filesTotal);
      title = running.upload
          ? l.fileClipSending(current, running.filesTotal, hostLabel)
          : l.fileClipSaving(current, running.filesTotal);
      final total = running.total.toInt();
      detail = total > 0
          ? l.fileClipBytes(
              formatBytes(running.done.toInt()),
              formatBytes(total),
            )
          : null;
      progress = total > 0 ? running.done.toInt() / total : null;
      actions = <Widget>[
        if (!running.upload)
          TextButton(onPressed: onCancel, child: Text(l.commonCancel)),
      ];
    } else {
      icon = PsIcons.files;
      final top = _topLevel(remoteFiles);
      title = top.length == 1
          ? l.fileClipCopiedOne(top.first, hostLabel)
          : l.fileClipCopiedMany(top.length, hostLabel);
      final size = remoteFiles.fold<int>(
        0,
        (sum, f) => sum + (f.size?.toInt() ?? 0),
      );
      detail = size > 0 ? formatBytes(size) : null;
      progress = null;
      actions = <Widget>[
        FilledButton.tonal(onPressed: onSave, child: Text(l.fileClipSave)),
        IconButton(
          tooltip: l.commonClose,
          onPressed: onDismiss,
          icon: const Icon(PsIcons.x, size: 20),
        ),
      ];
    }

    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 440),
      child: Material(
        color: c.surface,
        elevation: 6,
        borderRadius: BorderRadius.circular(Tk.radius),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(Tk.s4, Tk.s3, Tk.s2, Tk.s3),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Row(
                children: <Widget>[
                  Icon(icon, color: c.accent),
                  const SizedBox(width: Tk.s3),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        Text(
                          title,
                          style: t.titleSmall,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                        if (detail != null)
                          Text(
                            detail,
                            style: t.bodySmall?.copyWith(
                              color: c.textSecondary,
                            ),
                          ),
                      ],
                    ),
                  ),
                  ...actions,
                ],
              ),
              if (running != null) ...<Widget>[
                const SizedBox(height: Tk.s2),
                Padding(
                  padding: const EdgeInsets.only(right: Tk.s2),
                  child: progress == null
                      ? const PsLoadingBar(height: 4)
                      : LinearProgressIndicator(value: progress),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  /// The names the user copied: top-level files and folders, not what is
  /// inside the folders.
  static List<String> _topLevel(List<rust.BridgeRemoteFile> files) {
    final seen = <String>{};
    for (final f in files) {
      seen.add(f.path.split('/').first);
    }
    return seen.toList();
  }
}
