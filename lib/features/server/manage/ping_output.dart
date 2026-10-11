/// Each reply's time from ping's output, in order, padded with nulls to
/// [count] for the ones lost: what Check From the Network reads when the
/// app pings through a router itself. A reply is a line with a TTL (Windows
/// and Linux, BusyBox too, in every language), its time the number before
/// "ms"; Windows says "<1ms" for under a millisecond, taken as half of one.
/// The server and the agent read it the same way (periscope-core ping.rs,
/// tested on the same output).
List<double?> pingReplies(String text, int count) {
  final out = <double?>[];
  for (final line in text.split('\n')) {
    if (!line.toLowerCase().contains('ttl=')) continue;
    final at = line.indexOf('ms');
    if (at < 0) continue;
    final before = line.substring(0, at);
    final start = before.lastIndexOf(RegExp('[=<]')) + 1;
    final under = start > 0 && before[start - 1] == '<';
    final ms = double.tryParse(
      before.substring(start).trim().replaceAll(',', '.'),
    );
    if (ms != null) out.add(under ? ms / 2 : ms);
    if (out.length == count) break;
  }
  while (out.length < count) {
    out.add(null);
  }
  return out;
}
