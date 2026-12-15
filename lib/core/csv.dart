/// A spreadsheet file, written the same as the web console's csv.js writes
/// it (design/csv-cases.json, test/csv_test.dart): RFC 4180 (a field with a
/// comma, a quote or a line break is quoted, its quotes doubled), lines
/// ending CRLF, and a UTF-8 byte order mark first so Excel reads names like
/// "José" right.
///
/// A field that starts like a formula (=, +, -, @, a tab or a carriage
/// return) gets an apostrophe in front (OWASP's rule for CSV injection):
/// names and commands come from people, and a spreadsheet would otherwise
/// run "=HYPERLINK(...)" as one.
library;

final RegExp _formula = RegExp('^[=+\\-@\\t\\r]');
final RegExp _quoted = RegExp('[",\\r\\n]');

/// One field as the file writes it.
String csvField(Object? value) {
  var s = value == null ? '' : '$value';
  if (_formula.hasMatch(s)) s = "'$s";
  return _quoted.hasMatch(s) ? '"${s.replaceAll('"', '""')}"' : s;
}

/// Rows (lists of fields) as a whole file: the mark, then a line each.
String csvDocument(List<List<Object?>> rows) {
  final out = StringBuffer('\uFEFF');
  for (final r in rows) {
    out
      ..write(r.map(csvField).join(','))
      ..write('\r\n');
  }
  return out.toString();
}
