import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:periscope/core/widgets/page_parts.dart';

/// The text field of [type] that [text] names: its label above it (a
/// [LabeledField], the app's one field style) or a hint or text inside it.
Finder fieldNamed(String text, [Type type = TextField]) {
  final inside = find.widgetWithText(type, text);
  final labeled = find.descendant(
    of: find.ancestor(of: find.text(text), matching: find.byType(LabeledField)),
    matching: find.byType(type),
  );
  return find.byElementPredicate(
    (e) =>
        e.widget.runtimeType == type &&
        (labeled.evaluate().contains(e) || inside.evaluate().contains(e)),
    description: 'the $type named "$text"',
  );
}
