import 'package:periscope/core/theme/ps_icons.g.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/theme/tokens.dart';
import '../../core/widgets/adaptive.dart';
import '../../core/widgets/settings_widgets.dart';
import '../../l10n/l10n.dart';

/// Settings > Support. The only place the app asks for support: no banners,
/// popups or reminders anywhere else. Money and free ways to help share the
/// page, so everyone who opens it has something to do. Same layout as the
/// Support page in Fathom and the Trace apps, and the same places as the
/// web console's Support (web/src/lib/support.js; a test keeps them in step).
class SupportScreen extends StatelessWidget {
  const SupportScreen({super.key});

  /// The project's GitHub page is private for now: starring, reporting a
  /// bug and translating stay out of sight until it isn't.
  static const repoPublic = false;

  /// Who makes Periscope ("from TraceApps", in About).
  static const traceApps = 'https://github.com/TraceApps';
  static const _kofi = 'https://ko-fi.com/traceapps';
  static const _sponsors =
      'https://github.com/sponsors/TraceApps?metadata_app=periscope&metadata_from=app';
  static const _repo = 'https://github.com/TraceApps/periscope';
  static const _newIssue = 'https://github.com/TraceApps/periscope/issues/new';
  static const _translate =
      'https://github.com/TraceApps/periscope#translating';

  static void _open(String url) =>
      launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);

  static void openTraceApps() => _open(traceApps);

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final c = PsColors.of(context);
    final text = Theme.of(context).textTheme;
    Widget openIcon() =>
        Icon(PsIcons.arrowSquareOut, size: 18, color: c.textFaint);
    return Scaffold(
      appBar: AppBar(title: Text(l.settingsSupport)),
      body: AdaptivePage(
        children: <Widget>[
          SettingsGroup(
            children: <Widget>[
              Padding(
                padding: const EdgeInsets.all(Tk.s4),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Icon(PsIcons.handHeart, color: c.accent, size: 28),
                    const SizedBox(width: Tk.s3),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Text(l.supportLead, style: text.bodyLarge),
                          const SizedBox(height: Tk.s3),
                          Wrap(
                            spacing: Tk.s2,
                            runSpacing: Tk.s2,
                            children: <Widget>[
                              // Both leave the app: the same cue as the
                              // rows beside them.
                              OutlinedButton.icon(
                                onPressed: () => _open(_kofi),
                                icon: const Icon(PsIcons.coffee, size: 18),
                                label: const _External('Ko-fi'),
                              ),
                              OutlinedButton.icon(
                                onPressed: () => _open(_sponsors),
                                icon: const Icon(PsIcons.heartFill, size: 18),
                                label: _External(l.settingsSponsor),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          if (repoPublic)
            SettingsGroup(
              title: l.supportOtherWays,
              children: <Widget>[
                SettingsRow(
                  icon: PsIcons.githubLogo,
                  title: l.supportStar,
                  subtitle: l.supportStarSubtitle,
                  trailing: openIcon(),
                  onTap: () => _open(_repo),
                ),
                SettingsRow(
                  icon: PsIcons.bug,
                  title: l.supportReportBug,
                  subtitle: l.supportReportBugSubtitle,
                  trailing: openIcon(),
                  onTap: () => _open(_newIssue),
                ),
                SettingsRow(
                  icon: PsIcons.translate,
                  title: l.supportTranslate,
                  subtitle: l.supportTranslateSubtitle,
                  trailing: openIcon(),
                  onTap: () => _open(_translate),
                ),
              ],
            ),
        ],
      ),
    );
  }
}

/// A button's words with the opens-elsewhere arrow after them.
class _External extends StatelessWidget {
  const _External(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: <Widget>[
      Text(text),
      const SizedBox(width: Tk.s2),
      const Icon(PsIcons.arrowSquareOut, size: 14),
    ],
  );
}
