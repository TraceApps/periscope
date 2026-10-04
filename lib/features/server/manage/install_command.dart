import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';

import '../../../core/theme/theme.dart';
import '../../../core/theme/tokens.dart';
import '../../../l10n/l10n.dart';
import 'manage_common.dart';

/// A computer's platform, for its install command.
enum InstallPlatform { windows, linux }

/// Who an install is for: the whole computer (the service) or just the
/// person installing it.
enum InstallFor { computer, me }

/// Windows the whole computer (the service), Linux the person (its service
/// doesn't do everything yet). The web console's lib/install.js says the same.
InstallFor defaultFor(InstallPlatform p) =>
    p == InstallPlatform.windows ? InstallFor.computer : InstallFor.me;

/// The command to paste, from an install link's or deploy key's [url]:
/// PowerShell on Windows, a terminal on Linux.
String installCommand(
  String url,
  InstallPlatform p,
  InstallFor who,
) => switch ((p, who)) {
  (InstallPlatform.windows, InstallFor.computer) =>
    'irm $url/install.ps1 | iex',
  (InstallPlatform.windows, InstallFor.me) => 'irm $url/install-user.ps1 | iex',
  (InstallPlatform.linux, InstallFor.me) => 'curl -fsSL $url/install.sh | sh',
  (InstallPlatform.linux, InstallFor.computer) =>
    'curl -fsSL $url/install-service.sh | sh',
};

/// The platform this device is (Linux on Linux, Windows otherwise).
InstallPlatform get thisPlatform =>
    Platform.isLinux ? InstallPlatform.linux : InstallPlatform.windows;

/// An install command: the platform, who it's for, what that means, and the
/// command to copy. The web console's InstallCommand.svelte is the same.
class InstallCommandPicker extends StatefulWidget {
  const InstallCommandPicker({
    required this.url,
    this.platform,
    this.label,
    super.key,
  });

  final String url;

  /// The platform to start on; this device's when none is given.
  final InstallPlatform? platform;

  /// Above the command; "Install Command" when none is given.
  final String? label;

  @override
  State<InstallCommandPicker> createState() => _InstallCommandPickerState();
}

class _InstallCommandPickerState extends State<InstallCommandPicker> {
  late InstallPlatform _platform = widget.platform ?? thisPlatform;
  late InstallFor _who = defaultFor(_platform);

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final command = installCommand(widget.url, _platform, _who);
    final meaning = switch ((_platform, _who)) {
      (InstallPlatform.windows, InstallFor.computer) =>
        l.installWindowsComputer,
      (InstallPlatform.windows, InstallFor.me) => l.installWindowsMe,
      (InstallPlatform.linux, InstallFor.computer) => l.installLinuxComputer,
      (InstallPlatform.linux, InstallFor.me) => l.installLinuxMe,
    };
    final where = _platform == InstallPlatform.windows
        ? l.installWhereWindows
        : l.installWhereLinux;
    final recommended = defaultFor(_platform);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        SegmentedButton<InstallPlatform>(
          segments: <ButtonSegment<InstallPlatform>>[
            ButtonSegment<InstallPlatform>(
              value: InstallPlatform.windows,
              label: Text(l.installWindows),
            ),
            ButtonSegment<InstallPlatform>(
              value: InstallPlatform.linux,
              label: Text(l.installLinux),
            ),
          ],
          selected: <InstallPlatform>{_platform},
          onSelectionChanged: (v) => setState(() {
            _platform = v.first;
            _who = defaultFor(_platform);
          }),
        ),
        const SizedBox(height: Tk.s2),
        SegmentedButton<InstallFor>(
          segments: <ButtonSegment<InstallFor>>[
            ButtonSegment<InstallFor>(
              value: InstallFor.computer,
              label: Text(l.installComputer),
            ),
            ButtonSegment<InstallFor>(
              value: InstallFor.me,
              label: Text(l.installMe),
            ),
          ],
          selected: <InstallFor>{_who},
          onSelectionChanged: (v) => setState(() => _who = v.first),
        ),
        const SizedBox(height: Tk.s2),
        Text(
          '${_who == recommended ? '${l.installRecommended} ' : ''}$meaning $where',
          style: Theme.of(context).textTheme.bodySmall,
        ),
        const SizedBox(height: Tk.s2),
        Row(
          children: <Widget>[
            Expanded(
              child: Text(
                widget.label ?? l.installCommand,
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ),
            TextButton(
              onPressed: () => unawaited(copyText(context, command)),
              child: Text(l.manageCopy),
            ),
          ],
        ),
        SelectableText(command, style: monoStyle(context, size: 12)),
      ],
    );
  }
}
