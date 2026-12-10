import 'package:flutter/material.dart';

import '../../core/theme/theme.dart';
import '../../l10n/l10n.dart';
import '../../core/widgets/dialog_motion.dart';

/// What to do with a file sent to a folder that already has one by its
/// name: the same three answers, in the same order, in the app, the web
/// console (web/src/lib/uploads.js) and the browser viewer.
enum UploadChoice { replace, keepBoth, skip }

/// The names in a folder a file is about to be sent to, and whether each is
/// a folder. [caseless]: on a Windows computer `Report.pdf` and `report.pdf`
/// are one file.
class FolderNames {
  FolderNames(Iterable<(String, bool)> entries, {this.caseless = false}) {
    for (final (name, isFolder) in entries) {
      _names[_key(name)] = isFolder;
    }
  }

  final bool caseless;
  final Map<String, bool> _names = <String, bool>{};

  String _key(String name) => caseless ? name.toLowerCase() : name;

  bool has(String name) => _names.containsKey(_key(name));

  bool isFolder(String name) => _names[_key(name)] ?? false;

  /// Whether the new name [name] is someone else's. [renaming]: the thing
  /// being renamed, whose own name (in other capitals too, where capitals
  /// don't tell names apart) is free to it.
  bool takenBy(String name, {String? renaming}) =>
      has(name) &&
      !(renaming != null &&
          (name == renaming ||
              (caseless && name.toLowerCase() == renaming.toLowerCase())));

  /// A file by [name] is on its way there now.
  void add(String name) => _names.putIfAbsent(_key(name), () => false);

  /// A name for [name] that nothing there has: `report (2).pdf`, then
  /// `report (3).pdf`, as a download that would replace a file is named
  /// (LocalBrowser.freeName).
  String free(String name) {
    final dot = name.lastIndexOf('.');
    final stem = dot > 0 ? name.substring(0, dot) : name;
    final ext = dot > 0 ? name.substring(dot) : '';
    var candidate = name;
    for (var n = 2; has(candidate); n++) {
      candidate = '$stem ($n)$ext';
    }
    return candidate;
  }
}

/// Asks what to do about [name]; [other] is what Keep Both would send it
/// as. The choice, and whether it's for the rest too; null: put away
/// without choosing (this one is skipped).
typedef ConflictAsk =
    Future<(UploadChoice, bool)?> Function({
      required String name,
      required String other,
      required bool canReplace,
      required bool more,
    });

/// One send's answers about names already taken: asked for each, until
/// "Do the Same for the Rest" is ticked. Nothing is ever replaced without
/// an answer.
class UploadConflicts {
  UploadConflicts(this.ask);

  final ConflictAsk ask;
  UploadChoice? _rest;

  /// How many were skipped.
  int skipped = 0;

  /// The name to send [name] under into a folder holding [taken] (then
  /// counted as there); null when it's skipped. [more]: others may follow,
  /// so the rest can be answered for at once.
  Future<String?> nameFor(
    String name,
    FolderNames taken, {
    required bool more,
  }) async {
    if (!taken.has(name)) {
      taken.add(name);
      return name;
    }
    final other = taken.free(name);
    // A folder can't be replaced by a file.
    final canReplace = !taken.isFolder(name);
    var choice = _rest;
    if (choice == null || (choice == UploadChoice.replace && !canReplace)) {
      final answer = await ask(
        name: name,
        other: other,
        canReplace: canReplace,
        more: more,
      );
      choice = answer?.$1 ?? UploadChoice.skip;
      if (answer != null && answer.$2) _rest = choice;
    }
    switch (choice) {
      case UploadChoice.replace:
        return name;
      case UploadChoice.keepBoth:
        taken.add(other);
        return other;
      case UploadChoice.skip:
        skipped++;
        return null;
    }
  }
}

/// The question itself: Skip, Keep Both, Replace (in red, last), with "Do
/// the Same for the Rest" when more files follow.
Future<(UploadChoice, bool)?> askUploadConflict(
  BuildContext context, {
  required String host,
  required String name,
  required String other,
  required bool canReplace,
  required bool more,
}) {
  var rest = false;
  return showPsDialog<(UploadChoice, bool)>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setInner) {
        final l = ctx.l10n;
        return AlertDialog(
          title: Text(l.filesConflictTitle),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                canReplace
                    ? l.filesConflictBody(host, name, other)
                    : l.filesConflictBodyFolder(host, name, other),
              ),
              if (more)
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  controlAffinity: ListTileControlAffinity.leading,
                  value: rest,
                  onChanged: (v) => setInner(() => rest = v ?? false),
                  title: Text(l.filesConflictRest),
                ),
            ],
          ),
          actions: <Widget>[
            TextButton(
              onPressed: () =>
                  Navigator.of(ctx).pop((UploadChoice.skip, rest)),
              child: Text(l.filesSkip),
            ),
            TextButton(
              onPressed: () =>
                  Navigator.of(ctx).pop((UploadChoice.keepBoth, rest)),
              child: Text(l.filesKeepBoth),
            ),
            if (canReplace)
              FilledButton(
                style: dangerButtonStyle(ctx),
                onPressed: () =>
                    Navigator.of(ctx).pop((UploadChoice.replace, rest)),
                child: Text(l.filesReplace),
              ),
          ],
        );
      },
    ),
  );
}
