// The Connect Through hint says what the chosen way does.
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:periscope/features/hosts/ui/host_editor.dart';
import 'package:periscope/l10n/generated/app_localizations.dart';

void main() {
  final l = lookupAppLocalizations(const Locale('en'));

  test('Direct says Periscope connects itself, not how an SSH host resolves', () {
    expect(throughHelp(l, hasSsh: true, through: null), l.editorDirectHelp);
    expect(throughHelp(l, hasSsh: true, through: null), isNot(l.editorThroughHelp));
  });

  test('through an SSH host explains localhost; no SSH hosts says to add one', () {
    expect(throughHelp(l, hasSsh: true, through: 'h1'), l.editorThroughHelp);
    expect(throughHelp(l, hasSsh: false, through: null), l.editorThroughEmpty);
  });
}
