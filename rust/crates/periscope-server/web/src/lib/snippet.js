// What a snippet types: its lines with terminal line ends, and Enter after
// it when it runs. The app's Snippet.payload, rule for rule (tested on both
// sides with the same input).
export function payload(s) {
  const text = s.command.replaceAll('\r\n', '\n').replaceAll('\n', '\r');
  return s.run ? `${text}\r` : text;
}
