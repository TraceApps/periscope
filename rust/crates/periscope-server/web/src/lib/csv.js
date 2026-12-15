// A spreadsheet file, written the same as the app's csv.dart writes it
// (design/csv-cases.json, test/csv_test.dart): RFC 4180 (a field with a
// comma, a quote or a line break is quoted, its quotes doubled), lines
// ending CRLF, and a UTF-8 byte order mark first so Excel reads names
// like "José" right.
//
// A field that starts like a formula (=, +, -, @, a tab or a carriage
// return) gets an apostrophe in front (OWASP's rule for CSV injection):
// names and commands come from people, and a spreadsheet would otherwise
// run "=HYPERLINK(...)" as one.

const FORMULA = /^[=+\-@\t\r]/;

/** One field as the file writes it. */
export function csvField(value) {
  let s = value == null ? '' : String(value);
  if (FORMULA.test(s)) s = `'${s}`;
  return /[",\r\n]/.test(s) ? `"${s.replaceAll('"', '""')}"` : s;
}

/** Rows (lists of fields) as a whole file: the mark, then a line each. */
export function csvDocument(rows) {
  return '\uFEFF' + rows.map((r) => r.map(csvField).join(',') + '\r\n').join('');
}
