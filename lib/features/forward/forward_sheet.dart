import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/storage/json_file.dart';
import '../../core/theme/ps_icons.g.dart';
import '../../core/theme/theme.dart';
import '../../core/theme/tokens.dart';
import '../../core/widgets/dialog_motion.dart';
import '../../core/widgets/page_parts.dart';
import '../../core/widgets/pill_choice.dart';
import '../../core/widgets/spinner.dart';
import '../../core/widgets/toast.dart';
import '../../l10n/l10n.dart';
import '../../src/rust/api/forward.dart' as rust;
import '../files/downloads.dart';
import '../tunnels/tunnels_screen.dart' show tunnelTargetProblem;
import 'forward_logic.dart';

/// A forward as the sheet shows it.
@immutable
class ForwardRow {
  const ForwardRow({
    required this.id,
    required this.local,
    required this.host,
    required this.port,
    this.connections = 0,
    this.sent = 0,
    this.received = 0,
    this.stopped,
  });

  final int id;
  final int local;
  final String host;
  final int port;
  final int connections;
  final int sent;
  final int received;

  /// Why it stopped (the computer's word); null while it listens.
  final String? stopped;
}

/// What the sheet drives: a session's forwards (the bridge's), or a
/// stand-in in tests.
abstract class ForwardBackend {
  /// Starts one; throws the computer's word for why not.
  Future<ForwardRow> add(String host, int port, int local);
  void stop(int id);
  List<ForwardRow> list();
  int freePort(int port);
}

/// The session's forwards, through the bridge (periscope_stream's
/// forward.rs does the work).
class AgentForwards implements ForwardBackend {
  AgentForwards(this.textureId);

  final int textureId;

  static ForwardRow _row(rust.AgentForward f) => ForwardRow(
    id: f.id,
    local: f.local,
    host: f.host,
    port: f.port,
    connections: f.connections,
    sent: f.sent.toInt(),
    received: f.received.toInt(),
    stopped: f.stopped,
  );

  @override
  Future<ForwardRow> add(String host, int port, int local) async => _row(
    await rust.agentForwardAdd(
      textureId: textureId,
      host: host,
      port: port,
      local: local,
    ),
  );

  @override
  void stop(int id) => rust.agentForwardStop(textureId: textureId, id: id);

  @override
  List<ForwardRow> list() => <ForwardRow>[
    for (final f in rust.agentForwards(textureId: textureId)) _row(f),
  ];

  @override
  int freePort(int port) => rust.agentForwardFreePort(port: port);
}

/// Forwards started on each computer, remembered on this device (never
/// synced, never started by themselves): Recent in the sheet.
class ForwardRecents {
  ForwardRecents({@visibleForTesting this.directoryOverride});

  static final ForwardRecents instance = ForwardRecents();

  @visibleForTesting
  final Directory? directoryOverride;

  Map<String, List<RecentForward>>? _byComputer;

  Future<File> _file() async {
    final dir = directoryOverride ?? await getApplicationSupportDirectory();
    if (!dir.existsSync()) dir.createSync(recursive: true);
    return File('${dir.path}${Platform.pathSeparator}forward_recents.json');
  }

  late final JsonFile _json = JsonFile(_file);

  Future<List<RecentForward>> of(String computer) async {
    if (_byComputer == null) {
      try {
        final raw = await _json.read();
        _byComputer = <String, List<RecentForward>>{
          if (raw is Map)
            for (final e in raw.entries)
              if (e.value is List)
                '${e.key}': <RecentForward>[
                  for (final r in e.value as List) ?RecentForward.fromJson(r),
                ],
        };
      } catch (_) {
        _byComputer = <String, List<RecentForward>>{};
        await _json.setAside();
      }
    }
    return _byComputer![computer] ?? const <RecentForward>[];
  }

  Future<void> remember(String computer, RecentForward f) async {
    final now = rememberForward(await of(computer), f);
    _byComputer![computer] = now;
    await _json.write(
      () => <String, Object?>{
        for (final e in _byComputer!.entries)
          e.key: <Object?>[for (final r in e.value) r.toJson()],
      },
    );
  }
}

/// Port Forwarding for a session on [host] (its label), whose agent said
/// [verdict] (About's forwards): a panel from the bottom on a phone, a
/// dialog wider up, as Run Command and Power.
Future<void> showPortForwarding(
  BuildContext context, {
  required ForwardBackend backend,
  required String host,
  required String computer,
  required String? verdict,
  ForwardRecents? recents,
}) {
  final body = PortForwardingPanel(
    backend: backend,
    host: host,
    computer: computer,
    verdict: verdict,
    recents: recents,
  );
  if (MediaQuery.sizeOf(context).width < 600) {
    return showModalBottomSheet<void>(
      context: context,
      sheetAnimationStyle: psSheetStyle(context),
      isScrollControlled: true,
      showDragHandle: true,
      useSafeArea: true,
      constraints: const BoxConstraints(maxWidth: 640),
      builder: (_) => body,
    );
  }
  return showPsDialog<void>(
    context: context,
    builder: (_) => Dialog(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 640),
        child: body,
      ),
    ),
  );
}

class PortForwardingPanel extends StatefulWidget {
  const PortForwardingPanel({
    required this.backend,
    required this.host,
    required this.computer,
    required this.verdict,
    this.recents,
    super.key,
  });

  final ForwardBackend backend;

  /// The computer's name, as the words say it.
  final String host;

  /// Its id, for Recent.
  final String computer;
  final String? verdict;

  /// Where Recent is kept (tests give their own).
  final ForwardRecents? recents;

  @override
  State<PortForwardingPanel> createState() => _PortForwardingPanelState();
}

class _PortForwardingPanelState extends State<PortForwardingPanel> {
  late ForwardRecents _recents = widget.recents ?? ForwardRecents.instance;
  List<ForwardRow> _rows = const <ForwardRow>[];
  List<RecentForward> _recent = const <RecentForward>[];
  bool _other = false;
  final _host = TextEditingController();
  final _port = TextEditingController();
  final _local = TextEditingController();
  final _form = GlobalKey<FormState>();
  bool _busy = false;
  String? _error;
  Timer? _poll;

  @override
  void initState() {
    super.initState();
    _refresh();
    // Connections and bytes, as they go.
    _poll = Timer.periodic(const Duration(seconds: 1), (_) => _refresh());
    unawaited(
      _recents.of(widget.computer).then((r) {
        if (mounted) setState(() => _recent = r);
      }),
    );
  }

  @override
  void didUpdateWidget(PortForwardingPanel old) {
    super.didUpdateWidget(old);
    if (widget.recents != old.recents) {
      _recents = widget.recents ?? ForwardRecents.instance;
    }
  }

  @override
  void dispose() {
    _poll?.cancel();
    _host.dispose();
    _port.dispose();
    _local.dispose();
    super.dispose();
  }

  void _refresh() {
    final rows = widget.backend.list();
    if (!mounted) return;
    if (!listEquals(rows.map((r) => (r.id, r.connections, r.sent, r.received, r.stopped)).toList(), _rows.map((r) => (r.id, r.connections, r.sent, r.received, r.stopped)).toList())) {
      setState(() => _rows = rows);
    }
  }

  String? _portProblem(String? v, {bool optional = false}) {
    if (optional && (v ?? '').trim().isEmpty) return null;
    return parsePort(v ?? '') == null ? context.l10n.forwardPortInvalid : null;
  }

  Future<void> _start() async {
    if (!(_form.currentState?.validate() ?? false)) return;
    final host = _other ? _host.text.trim() : 'localhost';
    final port = parsePort(_port.text)!;
    final typed = parsePort(_local.text);
    final local = typed ?? widget.backend.freePort(port);
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.backend.add(host, port, local);
      unawaited(
        _recents.remember(
          widget.computer,
          RecentForward(host: host, port: port, local: typed),
        ),
      );
      if (!mounted) return;
      setState(() {
        _busy = false;
        _recent = rememberForward(_recent, RecentForward(host: host, port: port, local: typed));
        _port.clear();
        _local.clear();
        _host.clear();
      });
      _refresh();
    } catch (e) {
      if (!mounted) return;
      final why = e is String ? e : '$e';
      setState(() {
        _busy = false;
        _error = forwardWhyText(context.l10n, why, widget.host, port: local);
      });
    }
  }

  void _fill(RecentForward r) {
    setState(() {
      _other = !isThisComputer(r.host);
      _host.text = _other ? r.host : '';
      _port.text = '${r.port}';
      _local.text = r.local == null ? '' : '${r.local}';
      _error = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final c = PsColors.of(context);
    final t = Theme.of(context).textTheme;
    final offered = forwardOffered(widget.verdict);
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.fromLTRB(Tk.s5, Tk.s5, Tk.s5, Tk.s2),
            child: DefaultTextStyle.merge(
              style: Theme.of(context).dialogTheme.titleTextStyle ?? t.titleLarge,
              child: DialogTitle(l.sessionPortForwarding),
            ),
          ),
          Flexible(
            child: SingleChildScrollView(
              padding: const EdgeInsets.symmetric(horizontal: Tk.s5),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  Text(
                    l.forwardIntro(widget.host),
                    style: t.bodyMedium?.copyWith(color: c.textSecondary),
                  ),
                  const SizedBox(height: Tk.s4),
                  if (!offered)
                    _Notice(
                      icon: PsIcons.info,
                      text: forwardWhyText(l, widget.verdict ?? 'update', widget.host),
                    ),
                  if (_rows.isEmpty && offered)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: Tk.s2),
                      child: Text(l.forwardEmpty, style: t.bodySmall?.copyWith(color: c.textFaint)),
                    )
                  else if (_rows.isNotEmpty)
                    DecoratedBox(
                      decoration: BoxDecoration(
                        border: Border.all(color: c.border),
                        borderRadius: BorderRadius.circular(Tk.radius),
                      ),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(Tk.radius),
                        child: Column(
                          children: <Widget>[
                            for (final (i, r) in _rows.indexed) ...<Widget>[
                              if (i > 0) Divider(height: 1, color: c.border),
                              _ForwardTile(
                                row: r,
                                host: widget.host,
                                onStop: () {
                                  widget.backend.stop(r.id);
                                  _refresh();
                                },
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                  if (offered) ...<Widget>[
                    const SizedBox(height: Tk.s5),
                    Text(l.forwardAdd, style: t.titleSmall),
                    const SizedBox(height: Tk.s3),
                    if (_recent.isNotEmpty) ...<Widget>[
                      Text(l.forwardRecent, style: TypeRoles.meta.style(c.textSecondary)),
                      const SizedBox(height: Tk.s2),
                      Wrap(
                        spacing: Tk.s2,
                        runSpacing: Tk.s2,
                        children: <Widget>[
                          for (final r in _recent)
                            ActionChip(
                              avatar: const Icon(PsIcons.clockCounterClockwise, size: 16),
                              label: Text(forwardTarget(r.host, r.port), style: monoStyle(context, size: 12)),
                              onPressed: _busy ? null : () => _fill(r),
                            ),
                        ],
                      ),
                      const SizedBox(height: Tk.s4),
                    ],
                    Form(
                      key: _form,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: <Widget>[
                          LabeledField(
                            label: l.forwardRemoteHost,
                            child: PillChoice<bool>(
                              fill: true,
                              label: l.forwardRemoteHost,
                              options: <PillOption<bool>>[
                                PillOption<bool>(false, l.forwardThisComputer, icon: PsIcons.monitor),
                                PillOption<bool>(
                                  true,
                                  l.forwardOtherComputer,
                                  icon: PsIcons.network,
                                  enabled: forwardOthers(widget.verdict),
                                ),
                              ],
                              value: _other,
                              onChanged: _busy ? null : (v) => setState(() => _other = v),
                            ),
                          ),
                          if (!forwardOthers(widget.verdict))
                            Padding(
                              padding: const EdgeInsets.only(top: Tk.s2),
                              child: Text(l.forwardWhyOthers(widget.host), style: t.bodySmall?.copyWith(color: c.textSecondary)),
                            ),
                          if (_other) ...<Widget>[
                            const SizedBox(height: Tk.s3),
                            TextFormField(
                              controller: _host,
                              autocorrect: false,
                              enabled: !_busy,
                              decoration: InputDecoration(hintText: l.forwardOtherHint(widget.host)),
                              validator: (v) => tunnelTargetProblem(v ?? '', l),
                            ),
                          ],
                          const SizedBox(height: Tk.s3),
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: <Widget>[
                              Expanded(
                                child: LabeledField(
                                  label: l.forwardRemotePort,
                                  child: TextFormField(
                                    controller: _port,
                                    enabled: !_busy,
                                    keyboardType: TextInputType.number,
                                    inputFormatters: <TextInputFormatter>[FilteringTextInputFormatter.digitsOnly],
                                    decoration: const InputDecoration(hintText: '8080'),
                                    validator: _portProblem,
                                    onFieldSubmitted: (_) => unawaited(_start()),
                                  ),
                                ),
                              ),
                              const SizedBox(width: Tk.s3),
                              Expanded(
                                child: LabeledField(
                                  label: l.forwardLocalPort,
                                  child: TextFormField(
                                    controller: _local,
                                    enabled: !_busy,
                                    keyboardType: TextInputType.number,
                                    inputFormatters: <TextInputFormatter>[FilteringTextInputFormatter.digitsOnly],
                                    decoration: InputDecoration(hintText: l.forwardLocalPortHint, hintMaxLines: 2),
                                    validator: (v) => _portProblem(v, optional: true),
                                    onFieldSubmitted: (_) => unawaited(_start()),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    if (_error case final e?)
                      Padding(
                        padding: const EdgeInsets.only(top: Tk.s3),
                        child: Semantics(
                          liveRegion: true,
                          child: Text(e, style: t.bodySmall?.copyWith(color: c.danger)),
                        ),
                      ),
                  ],
                ],
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(Tk.s5),
            child: Wrap(
              alignment: WrapAlignment.end,
              spacing: Tk.s3,
              runSpacing: Tk.s2,
              children: <Widget>[
                TextButton(
                  onPressed: () => Navigator.of(context).pop(),
                  child: Text(l.commonClose),
                ),
                if (offered)
                  FilledButton.icon(
                    onPressed: _busy ? null : () => unawaited(_start()),
                    icon: _busy
                        ? const SizedBox(width: 18, height: 18, child: PsSpinner(strokeWidth: 2))
                        : const Icon(PsIcons.arrowsLeftRight, size: 18),
                    label: Text(l.forwardStart),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _Notice extends StatelessWidget {
  const _Notice({required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    final c = PsColors.of(context);
    return Container(
      padding: const EdgeInsets.all(Tk.s3),
      decoration: BoxDecoration(
        color: c.surfaceRaised,
        borderRadius: BorderRadius.circular(Tk.radiusSm),
        border: Border.all(color: c.border),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Icon(icon, size: 18, color: c.textSecondary),
          const SizedBox(width: Tk.s2),
          Expanded(child: Text(text, style: Theme.of(context).textTheme.bodyMedium)),
        ],
      ),
    );
  }
}

/// One forward: where from and to, what it carries, and its actions.
class _ForwardTile extends StatelessWidget {
  const _ForwardTile({required this.row, required this.host, required this.onStop});

  final ForwardRow row;
  final String host;
  final VoidCallback onStop;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final c = PsColors.of(context);
    final t = Theme.of(context).textTheme;
    final live = row.stopped == null;
    final traffic = l.tunnelsTraffic(row.connections, formatBytes(row.received), formatBytes(row.sent));
    return Padding(
      padding: const EdgeInsets.fromLTRB(Tk.s3, Tk.s3, Tk.s1, Tk.s3),
      child: Row(
        children: <Widget>[
          // A phone keeps the room for where it goes.
          if (MediaQuery.sizeOf(context).width >= 600) ...<Widget>[
            Container(
              width: 36,
              height: 36,
              decoration: BoxDecoration(
                color: live ? c.accentMuted : c.surfaceRaised,
                borderRadius: BorderRadius.circular(Tk.radiusSm),
              ),
              child: Icon(PsIcons.arrowsLeftRight, size: 18, color: live ? c.accent : c.textFaint),
            ),
            const SizedBox(width: Tk.s3),
          ],
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                // A phone: where it goes on a line of its own, whole.
                LayoutBuilder(
                  builder: (context, box) {
                    final arrow = WidgetSpan(
                      alignment: PlaceholderAlignment.middle,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: Tk.s1),
                        child: Icon(PsIcons.arrowRight, size: 12, color: c.textFaint),
                      ),
                    );
                    final narrow = box.maxWidth < 280;
                    return Text.rich(
                      TextSpan(
                        children: <InlineSpan>[
                          TextSpan(text: forwardAddress(row.local)),
                          if (narrow) const TextSpan(text: '\n'),
                          arrow,
                          TextSpan(text: forwardTarget(row.host, row.port)),
                        ],
                      ),
                      maxLines: narrow ? 2 : 1,
                      overflow: TextOverflow.ellipsis,
                      style: monoStyle(context, size: 13, color: c.textPrimary),
                    );
                  },
                ),
                const SizedBox(height: 2),
                Semantics(
                  liveRegion: true,
                  child: Text(
                    live
                        ? (row.connections == 0 && row.sent == 0 && row.received == 0 ? l.forwardListening : traffic)
                        : '${l.tunnelsStopped}: ${forwardWhyText(l, row.stopped!, host)}',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: t.bodySmall?.copyWith(color: live ? c.reachable : c.textSecondary),
                  ),
                ),
              ],
            ),
          ),
          if (live && looksLikeWeb(row.port))
            IconButton(
              tooltip: l.forwardOpenInBrowser,
              icon: const Icon(PsIcons.arrowSquareOut, size: 18),
              onPressed: () => unawaited(
                launchUrl(Uri.parse(forwardUrl(row.local, row.port)), mode: LaunchMode.externalApplication),
              ),
            ),
          if (live)
            IconButton(
              tooltip: l.tunnelsCopyAddress,
              icon: const Icon(PsIcons.copy, size: 18),
              onPressed: () {
                unawaited(Clipboard.setData(ClipboardData(text: forwardAddress(row.local))));
                ScaffoldMessenger.maybeOf(context)?.toast(l.forwardCopied);
              },
            ),
          IconButton(
            tooltip: live ? l.forwardStop : l.forwardDismiss,
            icon: Icon(live ? PsIcons.stopCircle : PsIcons.x, size: 18),
            color: live ? c.danger : null,
            onPressed: onStop,
          ),
        ],
      ),
    );
  }
}
