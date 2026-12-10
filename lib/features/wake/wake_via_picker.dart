import 'package:periscope/core/theme/ps_icons.g.dart';
import 'package:flutter/material.dart';

import '../../l10n/l10n.dart';
import '../hosts/model/host.dart';
import '../../core/widgets/ps_select.dart';
import '../../core/widgets/page_parts.dart';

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
    return LabeledField(
      label: l.editorWakeThrough,
      child: PsSelect<String?>(
        value: known || gone ? value : null,
        decoration: InputDecoration(
          prefixIcon: const Icon(PsIcons.cellTower, size: 20),
          helperText: helper,
          helperMaxLines: 4,
        ),
        options: <(String?, String)>[
          (null, none),
          for (final h in hosts) (h.id, l.editorThroughItem(h.label)),
          if (gone) (value, stale!),
        ],
        onChanged: onChanged,
      ),
    );
  }
}
