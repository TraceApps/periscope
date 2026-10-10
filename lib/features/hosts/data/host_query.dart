/// The Computers search box, as the web console's (web/src/lib/filter.js):
/// plain words match a machine's name, address, system, owner, group, tags
/// and notes; key:value terms narrow it:
///
///   tag:office          tagged office (tag:a,b: either)
///   group:"Home Lab"    in that group
///   os:windows          running that system
///   owner:jay           its owner
///   status:offline      online, asleep, offline, in-use, shared, mine, help
///   agent:old           old, current, or part of its version number
///
/// A leading - turns a term around: -tag:office is the ones not tagged it.
library;

/// What a machine offers the search: a computer with the agent or a saved
/// host alike.
class SearchTarget {
  const SearchTarget({
    required this.name,
    required this.status,
    this.group = '',
    this.owner = '',
    this.tags = const <String>[],
    this.os = '',
    this.text = const <String>[],
    this.mine = true,
    this.help = false,
    this.agent,
    this.agentVersion,
  });

  final String name;

  /// online, in-use, asleep, offline, or unknown while it's checked.
  final String status;
  final String group;
  final String owner;
  final List<String> tags;

  /// Its system, as an id and a name ("arch Arch Linux").
  final String os;

  /// More words plain search finds it by: its address, notes, kind.
  final List<String> text;
  final bool mine;

  /// A help session (a computer someone brought in for help).
  final bool help;

  /// A computer's agent: current, behind or unknown; null for a saved host.
  final String? agent;
  final String? agentVersion;
}

class _Term {
  const _Term(this.key, this.values, this.not);
  final String key;
  final List<String> values;
  final bool not;
}

const Map<String, String> _keys = <String, String>{
  'tag': 'tag',
  't': 'tag',
  'group': 'group',
  'g': 'group',
  'os': 'os',
  'owner': 'owner',
  'user': 'owner',
  'u': 'owner',
  'status': 'status',
  'is': 'status',
  'agent': 'agent',
};

/// The search text, parsed once.
class HostQuery {
  HostQuery._(this._terms, this._words);

  factory HostQuery.parse(String query) {
    final terms = <_Term>[];
    final words = <String>[];
    final re = RegExp(
      r'(-?)(?:([a-z]+):)?(?:"([^"]*)"|(\S+))',
      caseSensitive: false,
    );
    for (final m in re.allMatches(query)) {
      final minus = m.group(1) ?? '';
      final key = m.group(2);
      final quoted = m.group(3);
      final bare = m.group(4);
      final value = (quoted ?? bare ?? '').toLowerCase();
      final known = key == null ? null : _keys[key.toLowerCase()];
      if (known != null) {
        if (value.isNotEmpty) {
          terms.add(
            _Term(
              known,
              value.split(',').where((v) => v.isNotEmpty).toList(),
              minus == '-',
            ),
          );
        }
      } else {
        // Not a key it knows (a time, an address): all of it is a word.
        words.add(
          '$minus${key == null ? '' : '$key:'}${quoted ?? bare ?? ''}'
              .toLowerCase(),
        );
      }
    }
    return HostQuery._(terms, words);
  }

  final List<_Term> _terms;
  final List<String> _words;

  bool get isEmpty => _terms.isEmpty && _words.isEmpty;

  /// Whether [t] matches every term and word.
  bool matches(SearchTarget t) {
    for (final term in _terms) {
      if (_fits(t, term) == term.not) return false;
    }
    if (_words.isNotEmpty) {
      final text = <String>[
        t.name,
        t.os,
        t.owner,
        t.group,
        ...t.tags,
        ...t.text,
      ].join(' ').toLowerCase();
      for (final w in _words) {
        final not = w.startsWith('-') && w.length > 1;
        if (text.contains(not ? w.substring(1) : w) == not) return false;
      }
    }
    return true;
  }

  static bool _fits(SearchTarget t, _Term term) {
    bool any(bool Function(String) test) => term.values.any(test);
    switch (term.key) {
      case 'tag':
        return any((v) => t.tags.any((tag) => tag.toLowerCase() == v));
      case 'group':
        return any((v) => t.group.toLowerCase().contains(v));
      case 'os':
        return any((v) => t.os.toLowerCase().contains(v));
      case 'owner':
        return any((v) => t.owner.toLowerCase().contains(v));
      case 'status':
        return any(
          (v) => switch (v) {
            'online' => t.status == 'online' || t.status == 'in-use',
            'offline' => t.status == 'offline',
            'asleep' => t.status == 'asleep',
            'in-use' || 'inuse' || 'busy' => t.status == 'in-use',
            'shared' => !t.mine,
            'mine' => t.mine,
            'help' => t.help,
            _ => false,
          },
        );
      case 'agent':
        if (t.agent == null) return false;
        return any(
          (v) => switch (v) {
            'old' || 'behind' || 'outdated' => t.agent == 'behind',
            'current' || 'latest' || 'ok' => t.agent == 'current',
            _ => (t.agentVersion ?? '').toLowerCase().contains(v),
          },
        );
      default:
        return true;
    }
  }
}

/// The search term for tag [t] (quoted when it has a space in it).
String tagToken(String t) =>
    RegExp(r'[\s"]').hasMatch(t) ? 'tag:"${t.replaceAll('"', '')}"' : 'tag:$t';

List<String> _parts(String query) =>
    RegExp(r'(?:[^\s"]+|"[^"]*")+')
        .allMatches(query)
        .map((m) => m.group(0)!)
        .toList();

/// Whether [token] is in [query].
bool hasToken(String query, String token) =>
    _parts(query.toLowerCase()).contains(token.toLowerCase());

/// [query] with [token] put in, or taken out if it's there (a tag's tap).
String toggleToken(String query, String token) {
  final list = _parts(query);
  final at = list.indexWhere((p) => p.toLowerCase() == token.toLowerCase());
  if (at >= 0) {
    list.removeAt(at);
  } else {
    list.add(token);
  }
  return list.join(' ');
}
