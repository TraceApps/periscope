import '../../l10n/l10n.dart';

/// What the computer said it carries for this viewer (About's forwards):
/// "local" (to itself), "lan" (to other computers near it too), or why not
/// ("off", "rights", "help"); null from an agent from before Port
/// Forwarding.
bool forwardOffered(String? verdict) =>
    verdict == 'local' || verdict == 'lan';

/// Whether other computers may be reached through it.
bool forwardOthers(String? verdict) => verdict == 'lan';

/// Whether More shows Port Forwarding at all: never in a help session,
/// nor for a phone ([osId] "android"), as the browser viewer's.
bool forwardShown(String? verdict, {String? osId}) =>
    verdict != 'help' && osId != 'android';

/// Ports a web page is usually on: Open in Browser is offered for them (an
/// action, never a guess at the protocol that changes anything).
const Set<int> webPorts = <int>{
  80, 443, 3000, 5000, 8000, 8008, 8080, 8081, 8088, 8443, 8888, 9000, //
  9090, 9443,
};

bool looksLikeWeb(int port) => webPorts.contains(port);

/// The address to open for a forward on [local] here to [port] there:
/// https for the ports that usually are.
String forwardUrl(int local, int port) {
  final secure = port == 443 || port == 8443 || port == 9443;
  return '${secure ? 'https' : 'http'}://127.0.0.1:$local/';
}

/// What the address bar or a client would take: 127.0.0.1 and the port.
String forwardAddress(int local) => '127.0.0.1:$local';

/// Whether [host] is the computer itself (its loopback), as the sheet's
/// This Computer.
bool isThisComputer(String host) {
  final h = host.trim().toLowerCase();
  return h == 'localhost' ||
      h == '::1' ||
      h == '[::1]' ||
      RegExp(r'^127\.\d{1,3}\.\d{1,3}\.\d{1,3}$').hasMatch(h);
}

/// Where a forward goes, as Activity and the list say it: "localhost:8080",
/// an IPv6 address in brackets.
String forwardTarget(String host, int port) {
  final h = host.trim();
  return h.contains(':') && !h.startsWith('[') ? '[$h]:$port' : '$h:$port';
}

/// A port as typed, or null when it isn't one.
int? parsePort(String text) {
  final n = int.tryParse(text.trim());
  return n != null && n >= 1 && n <= 65535 ? n : null;
}

/// The computer's word for why not (periscope_stream's forward::why), in
/// the app's words, about the computer named [host].
String forwardWhyText(AppLocalizations l, String why, String host, {int? port}) =>
    switch (why) {
      'off' => l.forwardWhyOff(host),
      'rights' => l.forwardWhyRights,
      'help' => l.forwardWhyHelp,
      'others' => l.forwardWhyOthers(host),
      'blocked' => l.forwardWhyBlocked,
      'unknown' => l.forwardWhyUnknown(host),
      'refused' => l.forwardWhyRefused,
      'update' => l.forwardWhyUpdate(host),
      'ended' => l.forwardWhyEnded,
      'in-use' => l.forwardWhyInUse(port ?? 0),
      'limit' => l.forwardWhyLimit(host),
      'the computer didn\'t answer' => l.forwardWhyUnanswered(host),
      _ => why,
    };

/// A forward the person started on a computer, remembered on this device
/// to start again from Recent (never started by itself).
class RecentForward {
  const RecentForward({required this.host, required this.port, this.local});

  final String host;
  final int port;

  /// The port chosen here, when one was typed.
  final int? local;

  Map<String, Object?> toJson() => <String, Object?>{
    'host': host,
    'port': port,
    'local': ?local,
  };

  static RecentForward? fromJson(Object? json) {
    if (json is! Map) return null;
    final host = json['host'], port = json['port'], local = json['local'];
    if (host is! String || port is! int) return null;
    return RecentForward(host: host, port: port, local: local is int ? local : null);
  }

  @override
  bool operator ==(Object other) =>
      other is RecentForward &&
      other.host.toLowerCase() == host.toLowerCase() &&
      other.port == port;

  @override
  int get hashCode => Object.hash(host.toLowerCase(), port);
}

/// How many are remembered per computer.
const int recentForwardsKept = 6;

/// [recent] with [added] first (once), the oldest let go past
/// [recentForwardsKept].
List<RecentForward> rememberForward(List<RecentForward> recent, RecentForward added) => <RecentForward>[
  added,
  for (final r in recent)
    if (r != added) r,
].take(recentForwardsKept).toList(growable: false);
