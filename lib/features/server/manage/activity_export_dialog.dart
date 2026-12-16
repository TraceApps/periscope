import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../../../app/app_scope.dart';
import '../../../core/format.dart';
import '../../../core/platform/save_file.dart';
import '../../../core/theme/ps_icons.g.dart';
import '../../../core/theme/tokens.dart';
import '../../../core/widgets/adaptive.dart';
import '../../../core/widgets/dialog_motion.dart';
import '../../../core/widgets/loading_bar.dart';
import '../../../core/widgets/page_parts.dart';
import '../../../core/widgets/pill_choice.dart';
import '../../../core/widgets/spinner.dart';
import '../../../core/widgets/toast.dart';
import '../../../l10n/l10n.dart';
import '../periscope_server.dart';
import 'activity_export.dart';

/// Saves an export where the person picks, resolving to where it went (null:
/// canceled). A test puts its own here.
typedef ExportSaver =
    Future<String?> Function(
      List<int> bytes,
      String name, {
      required String mime,
      required String typeLabel,
      required String extension,
    });

Future<String?> _saveAs(
  List<int> bytes,
  String name, {
  required String mime,
  required String typeLabel,
  required String extension,
}) => saveFileAs(
  Uint8List.fromList(bytes),
  name,
  mime: mime,
  typeLabel: typeLabel,
  extension: extension,
);

/// How an export is saved: a save dialog on a desktop, Android's file
/// picker on a phone (saveFileAs). A test puts its own here.
@visibleForTesting
ExportSaver exportSaver = _saveAs;

/// Export Activity: which time and which format, then every matching entry
/// fetched and saved as a file, with the count going up and Cancel while it
/// works, and why it didn't with Try Again. The same dialog as the web
/// console's ExportActivity.svelte. [computer] or [person]: whose it is,
/// when it's one computer's or one person's.
Future<void> showExportActivity(
  BuildContext context, {
  required ExportFilter filter,
  String? computer,
  String? person,
  PeriscopeServer? server,
  ExportSaver? save,
}) async {
  final messenger = ScaffoldMessenger.of(context);
  final l = context.l10n;
  final s = server ?? AppScope.of(context).server!;
  final saved = await showPsDialog<String>(
    context: context,
    builder: (_) => ExportActivityDialog(
      filter: filter,
      computer: computer,
      person: person,
      get: (q) async =>
          ((await s.api('GET', '/activity', query: q)) as Map)
              .cast<String, Object?>(),
      save: save ?? exportSaver,
    ),
  );
  if (saved != null) {
    messenger.toast(l.activityExportSaved(saved));
  }
}

/// The dialog itself, given how to fetch a page and how to save.
class ExportActivityDialog extends StatefulWidget {
  const ExportActivityDialog({
    required this.filter,
    required this.get,
    required this.save,
    this.computer,
    this.person,
    this.now,
    super.key,
  });

  final ExportFilter filter;
  final Future<Map<String, Object?>> Function(Map<String, String> query) get;
  final ExportSaver save;
  final String? computer;
  final String? person;

  /// The time, for a test; the clock's otherwise.
  final DateTime? now;

  @override
  State<ExportActivityDialog> createState() => _ExportActivityDialogState();
}

class _ExportActivityDialogState extends State<ExportActivityDialog> {
  String _range = defaultExportRange;
  String _format = 'csv';
  bool _working = false;
  int _count = 0;
  String? _error;
  bool _none = false;
  bool _canceled = false;

  Future<void> _run() async {
    final l = context.l10n;
    setState(() {
      _working = true;
      _error = null;
      _none = false;
      _count = 0;
    });
    try {
      final now = widget.now ?? DateTime.now();
      final since = rangeSince(_range, now.millisecondsSinceEpoch ~/ 1000);
      final events = await fetchAll(
        widget.get,
        widget.filter,
        since,
        canceled: () => _canceled || !mounted,
        onProgress: (n) {
          if (mounted) setState(() => _count = n);
        },
      );
      if (!mounted) return;
      if (events.isEmpty) {
        setState(() {
          _none = true;
          _working = false;
        });
        return;
      }
      final json = _format == 'json';
      final name = exportFileName(
        day: localDay(now),
        computer: _computer,
        person: _person,
        format: _format,
      );
      final text = json ? exportJson(l, events) : exportCsv(l, events);
      String? where;
      try {
        where = await widget.save(
          utf8.encode(text),
          name,
          mime: json ? 'application/json' : 'text/csv',
          typeLabel: json ? l.activityExportJsonType : l.activityExportCsvType,
          extension: _format,
        );
      } catch (_) {
        // The file couldn't be written where it was asked to go: said in
        // the dialog, with Try Again.
        if (!mounted) return;
        setState(() {
          _error = l.activityExportSaveFailed;
          _working = false;
        });
        return;
      }
      if (!mounted) return;
      // Not saved after all (the save dialog closed): back to the choices.
      if (where == null) {
        setState(() => _working = false);
        return;
      }
      Navigator.of(context).pop(name);
    } on ExportCanceled {
      return;
    } on ServerException catch (e) {
      if (!mounted) return;
      setState(() {
        // An older server, asked for a member's own computer: it lets only
        // admins see Activity at all.
        _error = widget.filter.device != null && e.status == 403
            ? l.activityExportOlderServer
            : l.activityExportFailed(e.message);
        _working = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = l.activityExportFailed('$e');
        _working = false;
      });
    }
  }

  /// Whose it is: a blank name is no name, as on the web.
  static String? _named(String? v) =>
      v == null || v.trim().isEmpty ? null : v;
  String? get _computer => _named(widget.computer);
  String? get _person => _named(widget.person);

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final c = PsColors.of(context);
    final computer = _computer;
    final person = _person;
    final name = computer ?? person;
    final body = computer != null
        ? l.activityExportBodyComputer(computer)
        : person != null
        ? l.activityExportBodyPerson(person)
        : l.activityExportBody;
    final label = TypeRoles.meta.style(c.textSecondary).copyWith(
      fontWeight: FontWeight.w600,
    );
    Widget note(IconData icon, String text, {bool error = false}) => Container(
      margin: const EdgeInsets.only(top: Tk.s4),
      padding: error ? const EdgeInsets.all(Tk.s3) : EdgeInsets.zero,
      decoration: error
          ? BoxDecoration(
              color: c.dangerMuted,
              borderRadius: BorderRadius.circular(Tk.radius),
            )
          : null,
      child: Semantics(
        liveRegion: true,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Icon(
                icon,
                size: 18,
                color: error ? c.danger : c.textSecondary,
              ),
            ),
            const SizedBox(width: Tk.s2),
            Expanded(
              child: Text(
                text,
                style: TypeRoles.body.style(
                  error ? c.danger : c.textSecondary,
                ),
              ),
            ),
          ],
        ),
      ),
    );
    return AlertDialog(
      scrollable: true,
      title: DialogTitle(
        name == null ? l.activityExportTitle : l.activityExportFor(name),
      ),
      content: DialogWidth(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Text(body, style: TypeRoles.body.style(c.textSecondary)),
            const SizedBox(height: Tk.s4),
            Text(l.activityExportRange, style: label),
            const SizedBox(height: Tk.s2),
            PillChoice<String>(
              label: l.activityExportRange,
              fill: true,
              value: _range,
              onChanged: _working
                  ? null
                  : (v) => setState(() {
                      _range = v;
                      _none = false;
                    }),
              options: <PillOption<String>>[
                PillOption<String>('week', l.activityExportWeek),
                PillOption<String>('month', l.activityExportMonth),
                PillOption<String>('all', l.activityExportAll),
              ],
            ),
            const SizedBox(height: Tk.s4),
            Text(l.activityExportFormat, style: label),
            const SizedBox(height: Tk.s2),
            PillChoice<String>(
              label: l.activityExportFormat,
              fill: true,
              value: _format,
              onChanged: _working ? null : (v) => setState(() => _format = v),
              options: <PillOption<String>>[
                PillOption<String>('csv', l.activityExportCsv),
                PillOption<String>('json', l.activityExportJson),
              ],
            ),
            const SizedBox(height: Tk.s2),
            Text(
              _format == 'json'
                  ? l.activityExportJsonHint
                  : l.activityExportCsvHint,
              style: TypeRoles.meta.style(c.textFaint),
            ),
            if (_working) ...<Widget>[
              const SizedBox(height: Tk.s4),
              const ClipRRect(
                borderRadius: BorderRadius.all(Radius.circular(2)),
                child: PsLoadingBar(),
              ),
              const SizedBox(height: Tk.s2),
              Semantics(
                liveRegion: true,
                child: Text(
                  l.activityExporting(_count, formatCount(_count, l)),
                  style: TypeRoles.body
                      .style(c.textSecondary)
                      .copyWith(
                        fontFeatures: const <FontFeature>[
                          FontFeature.tabularFigures(),
                        ],
                      ),
                ),
              ),
            ] else if (_none)
              note(PsIcons.magnifyingGlass, l.activityExportNone)
            else if (_error != null)
              note(PsIcons.warningCircle, _error!, error: true),
          ],
        ),
      ),
      actions: <Widget>[
        TextButton(
          onPressed: () {
            _canceled = true;
            Navigator.of(context).pop();
          },
          child: Text(l.commonCancel),
        ),
        FilledButton.icon(
          onPressed: _working ? null : () => unawaited(_run()),
          icon: _working
              ? Builder(
                  builder: (context) => SizedBox.square(
                    dimension: 16,
                    child: PsSpinner(
                      strokeWidth: 2,
                      color: IconTheme.of(context).color,
                    ),
                  ),
                )
              : Icon(
                  _error != null
                      ? PsIcons.arrowCounterClockwise
                      : PsIcons.trayArrowUp,
                  size: 18,
                ),
          label: Text(_error != null ? l.commonTryAgain : l.activityExport),
        ),
      ],
    );
  }
}
