/// Each reply's time from ping's output, in order, padded with nulls to
/// [count] for the ones lost: what Check From the Network reads when the
/// app pings through a router itself. A reply is a line with a TTL (Windows
/// and Linux, BusyBox too, in every language), its time the number before
/// "ms" (or "мс"); Windows says "<1ms" for under a millisecond, taken as half of one.
/// The server and the agent read it the same way (periscope-core ping.rs,
/// tested on the same output).
List<double?> pingReplies(String text, int count) {
  final out = <double?>[];
  for (final line in text.split('\n')) {
    if (!line.toLowerCase().contains('ttl=')) continue;
    // "ms", or Cyrillic "мс" (Windows in Russian, Ukrainian...).
    var at = line.indexOf('ms');
    if (at < 0) at = line.indexOf('мс');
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

/// What a router or SSH host runs to ping [address] four times, a second
/// for each: Linux's and BusyBox's ping, or BSD's and macOS's (whose -W is
/// in milliseconds, so a whole wait instead). The server runs the same
/// (devices.rs router_ping_command).
String routerPingCommand(String address) =>
    'case "\$(uname -s 2>/dev/null)" in Darwin|*BSD) ping -c 4 -t 5 $address;; '
    '*) ping -c 4 -W 1 $address;; esac';

/// The same for a Windows host (OpenSSH's cmd), when the first wasn't
/// understood.
String windowsPingCommand(String address) => 'ping -n 4 -w 1000 $address';

/// Whether ping ran and summed up (every ping, in every language, gives the
/// share lost as a percentage), rather than the command failing.
bool pingRan(String out) => out.contains('%');
