import 'package:periscope/core/theme/ps_icons.g.dart';
import 'package:flutter/material.dart';

import '../../app/app_scope.dart';
import '../../core/theme/tokens.dart';
import '../../l10n/l10n.dart';
import 'updates_screen.dart';

/// A dismissible card at the top of the app when a newer release is out, as
/// in Fathom: accent-tinted, with the version, a View button and a close.
/// Closing it hides it for that version; the dot on Settings stays until
/// the update is installed.
class UpdateBanner extends StatelessWidget {
  const UpdateBanner({super.key});

  @override
  Widget build(BuildContext context) {
    final scope = AppScope.of(context);
    final updates = scope.updates;
    if (updates == null) return const SizedBox.shrink();
    return ListenableBuilder(
      listenable: Listenable.merge(<Listenable>[updates, scope.settings]),
      builder: (context, _) {
        final latest = updates.latest;
        if (!updates.showBanner || latest == null) {
          return const SizedBox.shrink();
        }
        final c = PsColors.of(context);
        final l = context.l10n;
        final card = Container(
          padding: const EdgeInsets.fromLTRB(Tk.s4, Tk.s2, Tk.s1, Tk.s2),
          decoration: BoxDecoration(
            color: Color.alphaBlend(
              c.accent.withValues(alpha: 0.15),
              c.surfaceRaised,
            ),
            border: Border.all(color: c.accent.withValues(alpha: 0.30)),
            borderRadius: BorderRadius.circular(Tk.radius),
            boxShadow: <BoxShadow>[
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.25),
                blurRadius: 24,
                offset: const Offset(0, 8),
              ),
            ],
          ),
          child: Row(
            children: <Widget>[
              Icon(PsIcons.arrowCircleDown, color: c.accent, size: 22),
              const SizedBox(width: Tk.s3),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Text(
                      l.updateAvailable(latest.version),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.titleSmall,
                    ),
                    Text(
                      l.updateBannerCta,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
              const SizedBox(width: Tk.s2),
              FilledButton(
                style: FilledButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: Tk.s4),
                  minimumSize: const Size(0, 36),
                ),
                onPressed: () {
                  Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => const UpdatesScreen(),
                    ),
                  );
                  updates.dismissBanner();
                },
                child: Text(l.updateBannerView),
              ),
              IconButton(
                tooltip: l.updateBannerDismiss,
                icon: const Icon(PsIcons.x, size: 20),
                onPressed: updates.dismissBanner,
              ),
            ],
          ),
        );
        return SafeArea(
          bottom: false,
          child: Align(
            alignment: Alignment.topCenter,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(Tk.s3, Tk.s3, Tk.s3, 0),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 720),
                child: TweenAnimationBuilder<double>(
                  tween: Tween<double>(begin: 0, end: 1),
                  duration: Tk.move,
                  builder: (_, t, child) => Opacity(opacity: t, child: child),
                  child: Material(color: Colors.transparent, child: card),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
