import 'dart:async';

import 'package:flutter/material.dart';

import '../../../core/theme/ps_icons.g.dart';
import '../../../core/theme/tokens.dart';
import '../../../core/widgets/periscope_mark.dart';
import '../../../l10n/l10n.dart';
import '../periscope_server.dart';
import 'install_command.dart';
import 'manage_common.dart';
import '../../../core/widgets/spinner.dart';

/// A new server's first page for its admin, as the web console's
/// (FirstComputer.svelte): add the computer this is open on. The install
/// link is made at once (Home, connecting right away; both can be changed
/// on its page), the command for this system is ready to copy, and the page
/// waits for it to check in, then says so with Connect. Another computer,
/// many at once, or a machine without the agent are the quieter ways.
class FirstComputer extends StatefulWidget {
  const FirstComputer({
    required this.server,
    required this.onConnect,
    required this.onDone,
    required this.onAnother,
    this.onMany,
    this.onHost,
    super.key,
  });

  final PeriscopeServer server;

  /// Its session, by the computer's id.
  final ValueChanged<int> onConnect;
  final VoidCallback onDone;
  final VoidCallback onAnother;

  /// Deploy (many at once); null where it can't be opened from here.
  final VoidCallback? onMany;

  /// A saved host (a machine without the agent).
  final VoidCallback? onHost;

  @override
  State<FirstComputer> createState() => FirstComputerState();
}

/// One link for this run of the app, by server and account, so coming back
/// to the page doesn't make another (the web keeps it for the tab).
final Map<String, Map<String, Object?>> _kept =
    <String, Map<String, Object?>>{};

class FirstComputerState extends State<FirstComputer> {
  Map<String, Object?>? _link;
  String? _error;

  /// Its name and computer id once it has checked in.
  (String, int)? _joined;
  Timer? _poll;

  String get _key => '${widget.server.url}|${widget.server.username}';

  @override
  void initState() {
    super.initState();
    unawaited(_start());
  }

  @override
  void dispose() {
    _poll?.cancel();
    super.dispose();
  }

  int get _now => DateTime.now().millisecondsSinceEpoch ~/ 1000;

  Future<void> _start() async {
    _poll?.cancel();
    setState(() {
      _error = null;
      _link = null;
    });
    final kept = _kept[_key];
    if (kept != null && ((kept['expires'] as num?) ?? 0) > _now + 600) {
      try {
        final s = await widget.server.api(
          'GET',
          '/join-links/${kept['token']}',
        ) as Map;
        if (s['device'] == null && s['usable'] != false) {
          _use(kept);
          return;
        }
      } on ServerException {
        // Made again below.
      }
    }
    try {
      final made = await widget.server.api(
        'POST',
        '/join-links',
        body: <String, Object>{'group': 'Home', 'access': 'unattended'},
      ) as Map;
      final link = made.cast<String, Object?>();
      _kept[_key] = link;
      _use(link);
    } on ServerException catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
  }

  void _use(Map<String, Object?> link) {
    if (!mounted) return;
    setState(() => _link = link);
    _poll = Timer.periodic(const Duration(seconds: 2), (_) {
      if (!_inSight) return;
      if (_now > ((link['expires'] as num?) ?? 0)) {
        unawaited(_start());
      } else {
        unawaited(check());
      }
    });
  }

  /// Whether anyone can see the page, so asking is worth it: not with the
  /// app in the background, nor under another place (its tickers off).
  /// A window that merely lost focus still counts: the command is being
  /// run in a terminal beside it.
  bool get _inSight {
    if (!mounted) return false;
    final state = WidgetsBinding.instance.lifecycleState;
    final front =
        state == null ||
        state == AppLifecycleState.resumed ||
        state == AppLifecycleState.inactive;
    return front && TickerMode.valuesOf(context).enabled;
  }

  /// Whether its computer has checked in, asked now.
  Future<bool> check() async {
    if (_joined != null) return true;
    final token = _link?['token'];
    if (token == null) return false;
    try {
      final s = await widget.server.api('GET', '/join-links/$token') as Map;
      if (s['joined'] is String && s['device'] is num) {
        _poll?.cancel();
        _kept.remove(_key);
        if (mounted) {
          setState(
            () =>
                _joined = (s['joined'] as String, (s['device'] as num).toInt()),
          );
        }
        return true;
      }
    } on ServerException catch (e) {
      // Gone from the server: a new one.
      if (e.status == 404 && _link?['token'] == token) unawaited(_start());
    }
    return false;
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final c = PsColors.of(context);
    final joined = _joined;
    final title = TypeRoles.page.style(c.textPrimary);
    final body = TypeRoles.body.style(c.textSecondary);
    final children = joined != null
        ? <Widget>[
            // Lit once as it appears: one ring of the online green out to
            // 24 and gone (1.2 s, ease-out), as the web console's.
            TweenAnimationBuilder<double>(
              tween: Tween<double>(begin: 0, end: 1),
              duration: MediaQuery.disableAnimationsOf(context)
                  ? Duration.zero
                  : const Duration(milliseconds: 1200),
              curve: Curves.easeOut,
              builder: (context, t, child) => Container(
                width: 64,
                height: 64,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: c.reachable.withValues(alpha: 0.18),
                  boxShadow: t >= 1
                      ? null
                      : <BoxShadow>[
                          BoxShadow(
                            color: c.reachable.withValues(alpha: 0.5 * (1 - t)),
                            spreadRadius: 24 * t,
                          ),
                        ],
                ),
                child: child,
              ),
              child: Icon(PsIcons.checkCircle, size: 30, color: c.reachable),
            ),
            const SizedBox(height: Tk.s3),
            Semantics(
              liveRegion: true,
              header: true,
              child: Text(
                l.firstJoined(joined.$1),
                style: title,
                textAlign: TextAlign.center,
              ),
            ),
            const SizedBox(height: Tk.s2),
            Text(l.firstJoinedBody, style: body, textAlign: TextAlign.center),
            const SizedBox(height: Tk.s4),
            Wrap(
              spacing: Tk.s2,
              children: <Widget>[
                TextButton(onPressed: widget.onDone, child: Text(l.manageDone)),
                FilledButton.icon(
                  onPressed: () => widget.onConnect(joined.$2),
                  icon: const Icon(PsIcons.plugsConnected, size: 18),
                  label: Text(l.commonConnect),
                ),
              ],
            ),
          ]
        : <Widget>[
            const Center(
              child: SizedBox.square(
                dimension: 56,
                child: PeriscopeMark(size: 56),
              ),
            ),
            const SizedBox(height: Tk.s3),
            Semantics(
              header: true,
              child: Text(
                l.firstTitle,
                style: title,
                textAlign: TextAlign.center,
              ),
            ),
            const SizedBox(height: Tk.s2),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 520),
              child: Text(
                l.firstBody,
                style: body,
                textAlign: TextAlign.center,
              ),
            ),
            const SizedBox(height: Tk.s4),
            if (_link?['url'] case final String url) ...<Widget>[
              InstallCommandPicker(url: url),
              const SizedBox(height: Tk.s3),
              WaitingBox(text: l.firstWaiting),
            ] else if (_error case final error?)
              LoadErrorBanner(error: error, onRetry: () => unawaited(_start()))
            else
              Semantics(
                label: l.addComputerMaking,
                child: const SizedBox.square(
                  dimension: 24,
                  child: PsSpinner(strokeWidth: 2.5),
                ),
              ),
            const SizedBox(height: Tk.s4),
            Wrap(
              alignment: WrapAlignment.center,
              spacing: Tk.s3,
              runSpacing: Tk.s1,
              children: <Widget>[
                TextButton.icon(
                  onPressed: widget.onAnother,
                  icon: const Icon(PsIcons.monitorArrowUp, size: 18),
                  label: Text(l.firstAnother),
                ),
                if (widget.onMany case final many?)
                  TextButton.icon(
                    onPressed: many,
                    icon: const Icon(PsIcons.rocketLaunch, size: 18),
                    label: Text(l.firstMany),
                  ),
                if (widget.onHost case final host?)
                  TextButton.icon(
                    onPressed: host,
                    icon: const Icon(PsIcons.plus, size: 18),
                    label: Text(l.firstHost),
                  ),
              ],
            ),
          ];
    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 620),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: Tk.s6),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: joined != null || _link == null
                ? CrossAxisAlignment.center
                : CrossAxisAlignment.stretch,
            children: children,
          ),
        ),
      ),
    );
  }
}

/// Waiting for it to check in: a slow pulse and the words, in a quiet box.
class WaitingBox extends StatefulWidget {
  const WaitingBox({required this.text, super.key});

  final String text;

  @override
  State<WaitingBox> createState() => _WaitingBoxState();
}

class _WaitingBoxState extends State<WaitingBox>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pulse = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1400),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _pulse.stop();
    } else if (!_pulse.isAnimating) {
      unawaited(_pulse.repeat());
    }
  }

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = PsColors.of(context);
    return Semantics(
      liveRegion: true,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: Tk.s3),
        decoration: BoxDecoration(
          color: c.surface,
          borderRadius: BorderRadius.circular(Tk.radius),
          border: Border.all(color: c.border),
        ),
        child: Row(
          children: <Widget>[
            FadeTransition(
              opacity: TweenSequence<double>(<TweenSequenceItem<double>>[
                // Each half on CSS's ease-in-out, as the web console's
                // keyframes (Curves.easeInOut is the same cubic).
                TweenSequenceItem(
                  tween: Tween<double>(begin: 1, end: 0.25)
                      .chain(CurveTween(curve: Curves.easeInOut)),
                  weight: 1,
                ),
                TweenSequenceItem(
                  tween: Tween<double>(begin: 0.25, end: 1)
                      .chain(CurveTween(curve: Curves.easeInOut)),
                  weight: 1,
                ),
              ]).animate(_pulse),
              child: Container(
                width: 8,
                height: 8,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: c.accentFill,
                ),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                widget.text,
                style: TypeRoles.body.style(c.textSecondary),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
