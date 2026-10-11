/// The command bar's words, the same as the web console's
/// (web/src/lib/command.js; both are held to design/command-cases.json):
/// a computer's name, address or tag finds it, and a verb first says what
/// to do with it ("wake kitchen", "files media", "page garage").
library;

/// What the command bar can do with a computer.
enum CommandVerb { connect, wake, files, page, share }

/// The words that say each verb (the first word typed).
const Map<String, CommandVerb> commandVerbWords = <String, CommandVerb>{
  'connect': CommandVerb.connect,
  'open': CommandVerb.connect,
  'ssh': CommandVerb.connect,
  'rdp': CommandVerb.connect,
  'vnc': CommandVerb.connect,
  'wake': CommandVerb.wake,
  'files': CommandVerb.files,
  'file': CommandVerb.files,
  'browse': CommandVerb.files,
  'page': CommandVerb.page,
  'info': CommandVerb.page,
  'details': CommandVerb.page,
  'share': CommandVerb.share,
};

/// A computer the bar can find, and what can be done with it now.
class CommandTarget {
  const CommandTarget({
    required this.id,
    required this.name,
    this.address = '',
    this.tags = const <String>[],
    this.group = '',
    this.canConnect = true,
    this.canWake = false,
    this.canFiles = false,
    this.hasPage = false,
    this.canShare = false,
    this.lastUsed = 0,
  });

  final String id;
  final String name;
  final String address;
  final List<String> tags;
  final String group;
  final bool canConnect;
  final bool canWake;
  final bool canFiles;
  final bool hasPage;
  final bool canShare;

  /// When it was last connected to (seconds; 0 never): ties go to the
  /// most recent.
  final int lastUsed;

  bool can(CommandVerb verb) => switch (verb) {
    CommandVerb.connect => canConnect,
    CommandVerb.wake => canWake,
    CommandVerb.files => canFiles,
    CommandVerb.page => hasPage,
    CommandVerb.share => canShare,
  };
}

/// One thing the bar offers: [verb] on [target].
class CommandMatch {
  const CommandMatch(this.verb, this.target, this.score);
  final CommandVerb verb;
  final CommandTarget target;
  final int score;
}

/// Lower case, accents off, so "Café" is found by "cafe".
String foldCommand(String s) {
  const from = 'àáâãäåçèéêëìíîïñòóôõöùúûüýÿ';
  const to = 'aaaaaaceeeeiiiinooooouuuuyy';
  final b = StringBuffer();
  for (final ch in s.toLowerCase().split('')) {
    final i = from.indexOf(ch);
    b.write(i < 0 ? ch : to[i]);
  }
  return b.toString();
}

/// The verb the query starts with (and the rest), or connect, unsaid.
({CommandVerb verb, String rest, bool said}) parseCommand(String query) {
  final q = foldCommand(query.trim());
  final space = q.indexOf(RegExp(r'\s'));
  final first = space < 0 ? q : q.substring(0, space);
  final verb = commandVerbWords[first];
  if (verb == null) return (verb: CommandVerb.connect, rest: q, said: false);
  return (
    verb: verb,
    rest: space < 0 ? '' : q.substring(space).trim(),
    said: true,
  );
}

/// How well one word matches a target: its name first, then its address,
/// tags and group; 0 for not at all.
int _wordScore(String word, CommandTarget t) {
  final name = foldCommand(t.name);
  if (name == word) return 100;
  if (name.startsWith(word)) return 80;
  if (name.split(RegExp(r'[^a-z0-9]+')).any((w) => w.startsWith(word))) {
    return 60;
  }
  if (name.contains(word)) return 40;
  final address = foldCommand(t.address);
  if (address.startsWith(word) || address.contains('@$word')) return 35;
  if (address.contains(word)) return 30;
  if (t.tags.any((tag) => foldCommand(tag) == word)) return 25;
  if (t.tags.any((tag) => foldCommand(tag).startsWith(word))) return 20;
  if (foldCommand(t.group).startsWith(word)) return 15;
  return 0;
}

/// What the bar offers for [query]: each target every word matches, with
/// the verb said (or connect), where that can be done; best first, then
/// the most recently used, then by name.
List<CommandMatch> matchCommand(String query, List<CommandTarget> targets) {
  final (:verb, :rest, :said) = parseCommand(query);
  final words = rest.split(RegExp(r'\s+')).where((w) => w.isNotEmpty);
  if (words.isEmpty && !said) return const <CommandMatch>[];
  final out = <CommandMatch>[];
  for (final t in targets) {
    if (!t.can(verb)) continue;
    var score = 0;
    var all = true;
    for (final w in words) {
      final s = _wordScore(w, t);
      if (s == 0) {
        all = false;
        break;
      }
      score += s;
    }
    if (all) out.add(CommandMatch(verb, t, score));
  }
  out.sort((a, b) {
    final s = b.score.compareTo(a.score);
    if (s != 0) return s;
    final r = b.target.lastUsed.compareTo(a.target.lastUsed);
    if (r != 0) return r;
    return foldCommand(a.target.name).compareTo(foldCommand(b.target.name));
  });
  return out;
}

/// Whether the query is an address to connect to as it is (Quick Connect):
/// an IP address, a name with a dot, user@host, either with a port.
bool looksLikeAddress(String query) {
  final q = query.trim();
  if (q.isEmpty || q.contains(RegExp(r'\s')) || q.startsWith('@')) {
    return false;
  }
  final host = q.contains('@') ? q.substring(q.indexOf('@') + 1) : q;
  if (host.isEmpty) return false;
  if (RegExp(r'^\[[0-9a-fA-F:]+\](:\d{1,5})?$').hasMatch(host)) return true;
  final bare = host.replaceFirst(RegExp(r':\d{1,5}$'), '');
  if (RegExp(r'^\d{1,3}(\.\d{1,3}){3}$').hasMatch(bare)) return true;
  // Digits and dots that aren't a whole IP address: a search, not a name.
  if (RegExp(r'^[\d.]+$').hasMatch(bare)) return false;
  // A name: needs a dot (or user@ before it) to be told from a search.
  final name = RegExp(
    r'^[A-Za-z0-9]([A-Za-z0-9-]*[A-Za-z0-9])?(\.[A-Za-z0-9]([A-Za-z0-9-]*[A-Za-z0-9])?)*$',
  );
  if (!name.hasMatch(bare)) return false;
  return bare.contains('.') || q.contains('@');
}
