// Remote Printing's row and its printouts' words, against the cases the
// browser viewer's test reads too (design/print-cases.json,
// web/tests/print.test.mjs).
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'dart:typed_data';

import 'package:periscope/features/session/print_logic.dart';
import 'package:periscope/features/session/printouts.dart';
import 'package:periscope/features/session/widgets/printed_card.dart';
import 'package:periscope/l10n/generated/app_localizations_en.dart';

void main() {
  final cases = jsonDecode(File('design/print-cases.json').readAsStringSync()) as Map<String, Object?>;
  final l = AppLocalizationsEn();

  test("More's Remote Printing row", () {
    for (final c in cases['menu']! as List<Object?>) {
      final pair = c! as List<Object?>;
      final input = pair[0]! as Map<String, Object?>;
      final want = pair[1]! as Map<String, Object?>;
      final got = printMenu(
        agent: input['agent']! as bool,
        phone: input['phone']! as bool,
        heard: input['heard']! as bool,
        printing: input['printing'] as String?,
      );
      expect(got, PrintMenu(want['show']! as bool, want['enabled']! as bool, want['why'] as String?), reason: jsonEncode(input));
    }
  });

  test("a printout's line", () {
    for (final c in cases['detail']! as List<Object?>) {
      final pair = c! as List<Object?>;
      final input = pair[0]! as Map<String, Object?>;
      expect(
        printedDetail(l, pages: input['pages'] as int?, size: input['size']! as int, more: input['more']! as int),
        pair[1],
        reason: jsonEncode(input),
      );
    }
  });

  test('each why has its words', () {
    expect(printWhyText(l, 'update', 'Desk'), 'Update the agent on Desk for Remote Printing.');
    expect(printWhyText(l, 'off', 'Desk'), "Allow Remote Printing is off at Desk. It's turned on in its agent's settings.");
    expect(printWhyText(l, 'cups', 'Desk'), 'Remote Printing needs CUPS, the printing system, on Desk.');
    expect(printWhyText(l, 'service', 'Desk'), 'Remote Printing needs the agent on Desk installed as a service.');
    expect(printWhyText(l, 'setup', 'Desk'), "The Periscope printer isn't set up on Desk. Someone there can set it up in Periscope Agent's settings.");
    expect(printWhyText(l, 'whatever', 'Desk'), "Remote Printing isn't available on Desk.");
    expect(l.printedTitle('Desk', 'Report.pdf'), 'Desk printed Report.pdf');
  });

  test('a session holds a few printouts, and so much', () {
    Printout of(int size) => Printout(name: 'A.pdf', pages: 1, pdf: Uint8List(size));
    final held = <Printout>[];
    for (var i = 0; i < printoutsMost; i++) {
      expect(printoutFits(held, 1000), isTrue);
      held.add(of(1000));
    }
    expect(printoutFits(held, 1000), isFalse, reason: 'past the most at once');
    expect(printoutFits(<Printout>[of(200 << 20)], 56 << 20), isTrue);
    expect(printoutFits(<Printout>[of(200 << 20)], (56 << 20) + 1), isFalse, reason: 'past what they may take');
  });

  test("a printout's file here is always a PDF", () {
    expect(printoutFileName('Report.pdf'), 'Report.pdf');
    expect(printoutFileName('Report'), 'Report.pdf');
    expect(printoutFileName('a/b.PDF'), endsWith('.PDF'));
    expect(printoutFileName('Invoice.exe'), 'Invoice.exe.pdf');
  });
}
