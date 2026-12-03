import 'package:flutter/foundation.dart';

import '../tunnels/port_forward.dart';

/// A host named in an OpenSSH client config (`~/.ssh/config`), resolved the
/// way `ssh` resolves it.
@immutable
class SshConfigHost {
  const SshConfigHost({
    required this.alias,
    required this.hostName,
    required this.port,
    required this.user,
    this.identityFiles = const <String>[],
    this.forwardAgent = false,
    this.forwards = const <PortForward>[],
    this.jumpAlias,
    this.unsupported = const <String>[],
    this.otherAliases = const <String>[],
  });

  /// What follows `ssh`: the name in the `Host` line.
  final String alias;

  /// Other `Host` names for the same machine and account, merged into this
  /// one (their forwards and keys too): a ProxyJump naming one of them
  /// connects through this host.
  final List<String> otherAliases;
  final String hostName;
  final int port;
  final String user;

  /// Key files, with `~` and `%` tokens expanded, in the order ssh tries them.
  /// Empty means ssh's defaults.
  final List<String> identityFiles;
  final bool forwardAgent;
  final List<PortForward> forwards;

  /// The host named in a single-hop `ProxyJump` (a bare name, as another
  /// `Host` in the file would be), for the import to connect through.
  final String? jumpAlias;

  /// Settings Periscope can't carry out, as written ("ProxyJump bastion"),
  /// so the import can say so rather than drop them silently.
  final List<String> unsupported;
}

/// Reads an OpenSSH client config into the hosts it names.
///
/// Follows ssh's own rules: for each setting, the first value found wins,
/// going through the file in order and taking every block whose `Host`
/// patterns match (so `Host *` defaults at the end fill in what nothing
/// earlier set); a negated pattern (`!host`) rules a block out; lines before
/// any `Host` apply to all; `Include`d files are read in place (their
/// contents from [readInclude], which resolves patterns against `~/.ssh`);
/// and `%h`, `%d`, `%u`, `%r` and `~` are expanded. The user defaults to [localUser], as ssh's does.
///
/// Only concrete names become hosts: `Host *.example.com` has none. `Match`
/// blocks are skipped, their conditions being about the moment of
/// connecting.
List<SshConfigHost> parseSshConfig(
  String text, {
  required String home,
  required String localUser,
  List<String> Function(String pattern)? readInclude,
}) {
  final directives = <_Directive>[];
  _read(text, directives, readInclude, 0);

  // Which block each directive is in: null for before the first Host.
  final aliases = <String>[];
  final seen = <String>{};
  for (final d in directives) {
    if (d.key != 'host') continue;
    for (final p in d.args) {
      if (p.startsWith('!') || p.contains('*') || p.contains('?')) continue;
      if (seen.add(p.toLowerCase())) aliases.add(p);
    }
  }

  final hosts = <SshConfigHost>[];
  // Each machine and account once, by where it is in [hosts].
  final machines = <String, int>{};
  for (final alias in aliases) {
    final first = <String, List<String>>{};
    final identityFiles = <String>[];
    final forwards = <PortForward>[];
    final unsupported = <String>[];
    var applies = true;
    var inMatch = false;
    for (final d in directives) {
      switch (d.key) {
        case 'host':
          inMatch = false;
          applies = _matches(alias, d.args);
          continue;
        case 'match':
          inMatch = true;
          if (!unsupported.contains('Match')) unsupported.add('Match');
          continue;
      }
      if (inMatch || !applies) continue;
      switch (d.key) {
        case 'identityfile':
          identityFiles.add(d.args.join(' '));
        case 'localforward' || 'remoteforward' || 'dynamicforward':
          final f = _forward(d.key, d.args);
          if (f != null) {
            forwards.add(f);
          } else {
            unsupported.add('${d.name} ${d.args.join(' ')}');
          }
        case 'proxyjump' || 'proxycommand':
          if (!first.containsKey(d.key)) {
            first[d.key] = d.args;
            final none =
                d.args.length == 1 && d.args.first.toLowerCase() == 'none';
            // One hop by name is Periscope's Connect Through; a chain, a
            // user@host:port or a command is left to ssh.
            final single =
                d.key == 'proxyjump' &&
                d.args.length == 1 &&
                !d.args.first.contains(RegExp('[,@:]'));
            if (!none && !single) {
              unsupported.add('${d.name} ${d.args.join(' ')}');
            }
          }
        default:
          first.putIfAbsent(d.key, () => d.args);
      }
    }

    final hostName = _tokens(
      first['hostname']?.join(' ') ?? alias,
      alias: alias,
      home: home,
      localUser: localUser,
    );
    final port = int.tryParse(first['port']?.first ?? '') ?? 22;
    final user = first['user']?.join(' ') ?? localUser;
    final forwardAgent = (first['forwardagent']?.first.toLowerCase() ?? 'no');
    final made =
      SshConfigHost(
        alias: alias,
        hostName: hostName,
        port: port,
        user: user,
        identityFiles: <String>[
          for (final f in identityFiles)
            if (f.toLowerCase() != 'none')
              _tokens(
                f,
                alias: alias,
                hostName: hostName,
                user: user,
                home: home,
                localUser: localUser,
              ),
        ],
        forwardAgent: forwardAgent == 'yes' || forwardAgent == 'true',
        forwards: forwards,
        jumpAlias: switch (first['proxyjump']) {
          [final one]
              when one.toLowerCase() != 'none' &&
                  !one.contains(RegExp('[,@:]')) =>
            one,
          _ => null,
        },
        unsupported: unsupported,
      );
    // Two names for the same machine and account are one host here: the
    // second's name, forwards and keys go to the first rather than vanish.
    final machine = '${hostName.toLowerCase()}:$port:$user';
    final at = machines[machine];
    if (at == null) {
      machines[machine] = hosts.length;
      hosts.add(made);
    } else {
      hosts[at] = _merged(hosts[at], made);
    }
  }
  return hosts;
}

/// [first] with [same]'s name as another of its own, and its forwards, keys
/// and notes added where they aren't there already.
SshConfigHost _merged(SshConfigHost first, SshConfigHost same) {
  List<T> union<T>(List<T> a, List<T> b) => <T>[
    ...a,
    for (final x in b)
      if (!a.contains(x)) x,
  ];
  return SshConfigHost(
    alias: first.alias,
    hostName: first.hostName,
    port: first.port,
    user: first.user,
    identityFiles: union(first.identityFiles, same.identityFiles),
    forwardAgent: first.forwardAgent || same.forwardAgent,
    forwards: union(first.forwards, same.forwards),
    jumpAlias: first.jumpAlias ?? same.jumpAlias,
    unsupported: union(first.unsupported, same.unsupported),
    otherAliases: <String>[...first.otherAliases, same.alias],
  );
}

class _Directive {
  const _Directive(this.name, this.args);

  /// As written, for telling the user; [key] is what's compared.
  final String name;
  final List<String> args;
  String get key => name.toLowerCase();
}

/// Adds the directives in [text] to [out], with `Include`d files in place.
void _read(
  String text,
  List<_Directive> out,
  List<String> Function(String pattern)? readInclude,
  int depth,
) {
  for (final raw in text.split(RegExp(r'\r?\n'))) {
    final words = _split(raw);
    if (words.isEmpty) continue;
    var name = words.first;
    var args = words.sublist(1);
    // `Key=value` and `Key = value` are the same as `Key value`.
    final eq = name.indexOf('=');
    if (eq > 0) {
      args = <String>[
        name.substring(eq + 1),
        ...args,
      ].where((a) => a.isNotEmpty).toList();
      name = name.substring(0, eq);
    } else if (args.isNotEmpty && args.first.startsWith('=')) {
      final rest = args.first.substring(1);
      args = <String>[if (rest.isNotEmpty) rest, ...args.skip(1)];
    }
    if (args.isEmpty) continue;
    if (name.toLowerCase() == 'include') {
      // ssh gives up past 16 levels, which only a loop would reach.
      if (depth >= 16 || readInclude == null) continue;
      for (final pattern in args) {
        for (final included in readInclude(pattern)) {
          _read(included, out, readInclude, depth + 1);
        }
      }
      continue;
    }
    out.add(_Directive(name, args));
  }
}

/// Splits a config line into words: whitespace between them, double quotes
/// around one with spaces, and a `#` word starting a comment.
List<String> _split(String line) {
  final words = <String>[];
  final word = StringBuffer();
  var quoted = false;
  var any = false;
  for (final ch in line.runes.map(String.fromCharCode)) {
    if (ch == '"') {
      quoted = !quoted;
      any = true;
      continue;
    }
    if (!quoted && (ch == ' ' || ch == '\t')) {
      if (any) {
        words.add(word.toString());
        word.clear();
        any = false;
      }
      continue;
    }
    if (!quoted && !any && ch == '#') break;
    word.write(ch);
    any = true;
  }
  if (any) words.add(word.toString());
  return words;
}

/// Whether [alias] is one of [patterns]: a match on any, and none of the
/// negated ones. Case doesn't matter, as in ssh.
bool _matches(String alias, List<String> patterns) {
  final name = alias.toLowerCase();
  var matched = false;
  for (final p in patterns) {
    final negated = p.startsWith('!');
    final glob = (negated ? p.substring(1) : p).toLowerCase();
    if (_glob(glob, name)) {
      if (negated) return false;
      matched = true;
    }
  }
  return matched;
}

/// `*` for any run of characters, `?` for any one.
bool _glob(String pattern, String text) {
  final re = RegExp(
    '^${pattern.split('').map((c) => switch (c) {
      '*' => '.*',
      '?' => '.',
      _ => RegExp.escape(c),
    }).join()}\$',
  );
  return re.hasMatch(text);
}

/// Expands `~` and the `%` tokens ssh expands in HostName and IdentityFile.
String _tokens(
  String value, {
  required String alias,
  required String home,
  required String localUser,
  String? hostName,
  String? user,
}) {
  var v = value;
  if (v == '~' || v.startsWith('~/')) v = '$home${v.substring(1)}';
  final out = StringBuffer();
  for (var i = 0; i < v.length; i++) {
    final c = v[i];
    if (c != '%' || i + 1 >= v.length) {
      out.write(c);
      continue;
    }
    i++;
    out.write(switch (v[i]) {
      '%' => '%',
      'h' => hostName ?? alias,
      'n' => alias,
      'd' => home,
      'u' => localUser,
      'r' => user ?? localUser,
      final other => '%$other',
    });
  }
  return out.toString();
}

/// A LocalForward, RemoteForward or DynamicForward, or null for the kinds
/// Periscope doesn't do (Unix sockets, a remote SOCKS proxy).
PortForward? _forward(String key, List<String> args) {
  int? port(String s) {
    // `[bind_address:]port`: only the port matters here.
    final p = int.tryParse(
      s.contains(':') ? s.substring(s.lastIndexOf(':') + 1) : s,
    );
    return p != null && p > 0 && p < 65536 ? p : null;
  }

  (String, int)? target(String s) {
    final v6 = RegExp(r'^\[([^\]]+)\]:(\d+)$').firstMatch(s);
    if (v6 != null) return (v6.group(1)!, int.parse(v6.group(2)!));
    final i = s.lastIndexOf(':');
    if (i <= 0) return null;
    final p = int.tryParse(s.substring(i + 1));
    return p == null ? null : (s.substring(0, i), p);
  }

  final listen = args.isEmpty ? null : port(args.first);
  if (listen == null) return null;
  switch (key) {
    case 'dynamicforward':
      return PortForward(kind: ForwardKind.dynamic, listenPort: listen);
    case 'localforward' || 'remoteforward':
      if (args.length < 2) return null;
      final to = target(args[1]);
      if (to == null) return null;
      return PortForward(
        kind: key == 'localforward' ? ForwardKind.local : ForwardKind.remote,
        listenPort: listen,
        targetHost: to.$1,
        targetPort: to.$2,
      );
  }
  return null;
}
