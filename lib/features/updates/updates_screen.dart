import 'package:periscope/core/theme/ps_icons.g.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../app/app_scope.dart';
import '../../core/settings/settings_store.dart';
import '../../core/theme/tokens.dart';
import '../../core/widgets/password_field.dart';
import '../../core/widgets/adaptive.dart';
import '../../core/widgets/settings_widgets.dart';
import '../../l10n/l10n.dart';
import 'app_updates.dart';
import 'update_controller.dart';
import '../../core/widgets/page_parts.dart';
import '../../core/widgets/loading_bar.dart';
import '../../core/widgets/dialog_motion.dart';

/// Updates on a page of its own, where the update banner leads.
class UpdatesScreen extends StatelessWidget {
  const UpdatesScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(context.l10n.updatesTitle)),
      // The panel lays its groups out in columns itself.
      body: const Align(
        alignment: Alignment.topLeft,
        child: SingleChildScrollView(
          padding: EdgeInsets.fromLTRB(Tk.s4, Tk.s3, Tk.s5, Tk.s7),
          child: UpdatesPanel(),
        ),
      ),
    );
  }
}

/// The version, the channel, automatic checks, and the result of the last
/// check with a way to install it, for the Updates page. Settings shows the
/// same pieces under About.
class UpdatesPanel extends StatelessWidget {
  const UpdatesPanel({super.key});

  @override
  Widget build(BuildContext context) {
    final updates = AppScope.of(context).updates;
    if (updates == null) return const SizedBox.shrink();
    final l = context.l10n;
    // Its groups side by side on a wide window, as every settings page.
    return BalancedColumns(
      minColumnWidth: pageColumnWidth,
      runSpacing: 0,
      children: <Widget>[
        SettingsGroup(
          children: <Widget>[
            ListenableBuilder(
              listenable: updates,
              builder: (context, _) => SettingsRow(
                icon: PsIcons.hash,
                title: l.updateCurrentVersion,
                trailing: Text(
                  updates.displayVersion ?? '…',
                  style: Theme.of(context).textTheme.bodyMedium,
                ),
              ),
            ),
            const UpdateCheck(),
          ],
        ),
        const UpdateOptions(),
        // Only while the repository was private (see repoPublic).
        if (!repoPublic) const UpdateTokenGroup(),
      ],
    );
  }
}

/// How updates arrive: the channel, and whether and how often to check.
class UpdateOptions extends StatelessWidget {
  const UpdateOptions({super.key});

  @override
  Widget build(BuildContext context) {
    final scope = AppScope.of(context);
    final updates = scope.updates;
    if (updates == null) return const SizedBox.shrink();
    final s = scope.settings;
    final l = context.l10n;
    return ListenableBuilder(
      listenable: s,
      builder: (context, _) => SettingsGroup(
        title: l.updatesTitle,
        children: <Widget>[
          SettingsChoice<UpdateChannel>(
            icon: PsIcons.gitFork,
            title: l.updateChannel,
            subtitle: l.updateChannelHelp,
            value: updates.channel,
            options: <UpdateChannel, String>{
              UpdateChannel.stable: l.updateChannelStable,
              UpdateChannel.dev: l.updateChannelDev,
            },
            onChanged: (v) async {
              await s.setUpdateChannel(v);
              await updates.check();
            },
          ),
          SettingsSwitch(
            icon: PsIcons.clockClockwise,
            title: l.updateAutoCheck,
            value: s.updateAutoCheck,
            onChanged: s.setUpdateAutoCheck,
          ),
          if (s.updateAutoCheck)
            SettingsChoice<UpdateFrequency>(
              icon: PsIcons.calendarDots,
              title: l.updateFrequency,
              value: s.updateFrequency,
              options: <UpdateFrequency, String>{
                UpdateFrequency.launch: l.updateFrequencyLaunch,
                UpdateFrequency.daily: l.updateFrequencyDaily,
                UpdateFrequency.weekly: l.updateFrequencyWeekly,
              },
              onChanged: s.setUpdateFrequency,
            ),
        ],
      ),
    );
  }
}

/// A row saying where the last check got to, with Check Now beside it, and
/// under it, when there's a newer version, its notes and how to install it.
/// Sits in a settings group.
class UpdateCheck extends StatelessWidget {
  const UpdateCheck({super.key});

  @override
  Widget build(BuildContext context) {
    final updates = AppScope.of(context).updates;
    if (updates == null) return const SizedBox.shrink();
    return ListenableBuilder(
      listenable: updates,
      builder: (context, _) => _content(context, updates),
    );
  }

  Widget _content(BuildContext context, UpdateController updates) {
    final l = context.l10n;
    final c = PsColors.of(context);
    final checking = updates.state == UpdateCheckState.checking;
    final available =
        updates.state == UpdateCheckState.done &&
        updates.updateAvailable &&
        updates.latest != null;
    final (IconData icon, Color? color, String title) = switch (updates.state) {
      UpdateCheckState.checking => (
        PsIcons.arrowCircleDown,
        null,
        l.updateChecking,
      ),
      UpdateCheckState.failed => (
        PsIcons.warningCircle,
        c.danger,
        updates.error?.needsToken ?? false
            ? l.updateNeedsToken
            : l.updateCheckFailed,
      ),
      UpdateCheckState.done when available => (
        PsIcons.arrowCircleDown,
        c.accent,
        l.updateAvailable(updates.latest!.version),
      ),
      UpdateCheckState.done => (
        PsIcons.checkCircle,
        c.reachable,
        l.updateUpToDate,
      ),
      UpdateCheckState.idle => (PsIcons.arrowCircleDown, null, l.updatesTitle),
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        SettingsRow(
          icon: icon,
          iconColor: color,
          title: title,
          trailing: TextButton(
            onPressed: checking ? null : updates.check,
            child: Text(l.updateCheckNow),
          ),
        ),
        if (available)
          Padding(
            padding: const EdgeInsets.fromLTRB(Tk.s4, 0, Tk.s4, Tk.s4),
            child: _result(context, updates),
          ),
      ],
    );
  }

  /// The newer version's notes and how to install it.
  Widget _result(BuildContext context, UpdateController updates) {
    final l = context.l10n;
    final c = PsColors.of(context);
    final t = Theme.of(context).textTheme;
    final latest = updates.latest!;
    return Container(
      padding: const EdgeInsets.all(Tk.s4),
      decoration: BoxDecoration(
        color: c.surface,
        borderRadius: BorderRadius.circular(Tk.radius),
        border: Border.all(color: c.accent.withValues(alpha: 0.4)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          if (latest.body.isNotEmpty) ...<Widget>[
            Text(l.updateReleaseNotes, style: t.labelLarge),
            const SizedBox(height: Tk.s1),
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 260),
              child: SingleChildScrollView(
                child: ReleaseNotes(markdown: latest.body),
              ),
            ),
          ],
          const SizedBox(height: Tk.s4),
          _actions(context, updates, latest),
        ],
      ),
    );
  }

  /// Download and install where this install can replace itself; otherwise
  /// the release page.
  Widget _actions(
    BuildContext context,
    UpdateController updates,
    GithubRelease latest,
  ) {
    final l = context.l10n;
    final c = PsColors.of(context);
    final t = Theme.of(context).textTheme;
    final viewButton = TextButton.icon(
      onPressed: () => launchUrl(
        Uri.parse(latest.htmlUrl),
        mode: LaunchMode.externalApplication,
      ),
      icon: const Icon(PsIcons.arrowSquareOut, size: 18),
      label: Text(l.updateViewOnGitHub),
    );
    if (!canSelfInstall || latest.platformAsset == null) {
      return Align(alignment: Alignment.centerLeft, child: viewButton);
    }
    if (updates.installing) {
      final pct = (updates.progress * 100).clamp(0, 100).toStringAsFixed(0);
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Text(l.updateDownloading(pct), style: t.bodyMedium),
          const SizedBox(height: Tk.s2),
          ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: updates.progress > 0
                ? LinearProgressIndicator(value: updates.progress)
                : const PsLoadingBar(height: 4),
          ),
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        if (updates.installError != null) ...<Widget>[
          Text(
            l.updateInstallFailed,
            style: t.bodyMedium?.copyWith(color: c.danger),
          ),
          SelectableText(updates.installError!, style: t.bodySmall),
          const SizedBox(height: Tk.s2),
        ],
        FilledButton.icon(
          onPressed: updates.install,
          icon: Icon(
            updates.updateStaged
                ? PsIcons.arrowCircleDown
                : PsIcons.arrowCircleDown,
            size: 18,
          ),
          label: Text(
            updates.updateStaged
                ? l.updateInstallDownloaded
                : l.updateDownloadInstall,
          ),
        ),
        const SizedBox(height: Tk.s2),
        viewButton,
      ],
    );
  }
}

/// The GitHub token for checking a private repository's releases.
class UpdateTokenGroup extends StatefulWidget {
  const UpdateTokenGroup({super.key});

  @override
  State<UpdateTokenGroup> createState() => _TokenGroupState();
}

class _TokenGroupState extends State<UpdateTokenGroup> {
  bool? _hasToken;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _load();
  }

  Future<void> _load() async {
    final token = await AppScope.of(context).vault.secret(updateTokenSecret);
    if (mounted) setState(() => _hasToken = token != null);
  }

  Future<void> _edit() async {
    final scope = AppScope.of(context);
    final l = context.l10n;
    final controller = TextEditingController();
    final saved = await showPsDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: DialogTitle(l.updateTokenTitle),
        content: DialogWidth(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                l.updateTokenBody,
                style: Theme.of(ctx).textTheme.bodyMedium,
              ),
              const SizedBox(height: Tk.s3),
              PasswordField(
                controller: controller,
                labelText: l.updateToken,
                autofocus: true,
                onSubmitted: (v) => Navigator.of(ctx).pop(v),
              ),
            ],
          ),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: Text(l.commonCancel),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(controller.text),
            child: Text(l.editorSave),
          ),
        ],
      ),
    );
    controller.dispose();
    if (saved == null) return;
    await scope.vault.setSecret(updateTokenSecret, saved.trim());
    await _load();
    await scope.updates?.check();
  }

  Future<void> _remove() async {
    final scope = AppScope.of(context);
    await scope.vault.setSecret(updateTokenSecret, null);
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final has = _hasToken ?? false;
    return SettingsGroup(
      title: l.updatePrivateReleases,
      children: <Widget>[
        SettingsRow(
          icon: PsIcons.ticket,
          title: l.updateToken,
          subtitle: has ? l.updateTokenSet : l.updateTokenHelp,
          onTap: _edit,
          trailing: has
              ? IconButton(
                  tooltip: l.updateTokenRemove,
                  icon: const Icon(PsIcons.minusCircle, size: 20),
                  onPressed: _remove,
                )
              : const Icon(PsIcons.caretRight),
        ),
      ],
    );
  }
}

/// A small Markdown reader for release notes: headings, bullets and plain
/// lines, with `**` and backticks dropped. Enough for the notes this project
/// writes, without a Markdown dependency.
class ReleaseNotes extends StatelessWidget {
  const ReleaseNotes({required this.markdown, super.key});

  final String markdown;

  String _clean(String s) => s.trim().replaceAll('**', '').replaceAll('`', '');

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final rows = <Widget>[];
    for (final raw in markdown.replaceAll('\r\n', '\n').split('\n')) {
      final line = raw.trim();
      if (line.isEmpty) {
        rows.add(const SizedBox(height: Tk.s2));
      } else if (line.startsWith('#')) {
        rows.add(
          Padding(
            padding: const EdgeInsets.only(top: Tk.s2, bottom: 2),
            child: Text(
              _clean(line.replaceFirst(RegExp(r'^#+'), '')),
              style: t.titleSmall,
            ),
          ),
        );
      } else if (line.startsWith('- ') || line.startsWith('* ')) {
        rows.add(
          Padding(
            padding: const EdgeInsets.only(bottom: 3),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text('•  ', style: t.bodyMedium),
                Expanded(
                  child: Text(_clean(line.substring(2)), style: t.bodyMedium),
                ),
              ],
            ),
          ),
        );
      } else {
        rows.add(
          Padding(
            padding: const EdgeInsets.only(bottom: 3),
            child: Text(_clean(line), style: t.bodyMedium),
          ),
        );
      }
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: rows,
    );
  }
}
