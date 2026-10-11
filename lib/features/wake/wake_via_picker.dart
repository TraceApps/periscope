import 'package:periscope/core/theme/ps_icons.g.dart';
import 'package:flutter/material.dart';

import '../../core/theme/tokens.dart';
import '../../l10n/l10n.dart';
import '../hosts/model/host.dart';

/// Picks the SSH host that sends a machine's magic packet (its Wake
/// Through), or the choice made without one: a saved host's in its editor,
/// a server computer's on its page.
class WakeViaPicker extends StatelessWidget {
  const WakeViaPicker({
    required this.value,
    required this.hosts,
    required this.onChanged,
    required this.none,
    required this.helper,
    this.stale,
    super.key,
  });

  /// The chosen host's id, or null for [none].
  final String? value;

  /// The SSH hosts it may be woken through.
  final List<Host> hosts;
  final ValueChanged<String?>? onChanged;

  /// What the choice without a host is called.
  final String none;
  final String helper;

  /// What a [value] none of [hosts] has is shown as (the host is gone); when
  /// null, such a value shows as [none].
  final String? stale;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final known = hosts.any((h) => h.id == value);
    final gone = !known && value != null && stale != null;
    return DropdownButtonFormField<String?>(
      icon: const Icon(PsIcons.caretUpDown, size: 18),
      initialValue: known || gone ? value : null,
      isExpanded: true,
      // Dropdowns default to a heavier style than text fields; this keeps a
      // chosen value looking like a typed one.
      style: Theme.of(
        context,
      ).textTheme.bodyLarge?.copyWith(color: PsColors.of(context).textPrimary),
      decoration: InputDecoration(
        labelText: l.editorWakeThrough,
        prefixIcon: const Icon(PsIcons.cellTower, size: 20),
        helperText: helper,
        helperMaxLines: 4,
      ),
      items: <DropdownMenuItem<String?>>[
        DropdownMenuItem<String?>(
          child: Text(none, overflow: TextOverflow.ellipsis),
        ),
        for (final h in hosts)
          DropdownMenuItem<String?>(
            value: h.id,
            child: Text(
              l.editorThroughItem(h.label),
              overflow: TextOverflow.ellipsis,
            ),
          ),
        if (gone)
          DropdownMenuItem<String?>(
            value: value,
            child: Text(stale!, overflow: TextOverflow.ellipsis),
          ),
      ],
      onChanged: onChanged,
    );
  }
}
