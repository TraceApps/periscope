import 'dart:async';
import 'dart:io';

import 'package:dartssh2/dartssh2.dart';
import 'package:flutter/foundation.dart';

import '../../l10n/l10n.dart';

/// Which way a forward points.
enum ForwardKind {
  /// `ssh -L`: a port here reaches a host:port from the server's side.
  local,

  /// `ssh -R`: a port on the server reaches a host:port from this side.
  remote,

  /// `ssh -D`: a SOCKS proxy here that goes out through the server.
  dynamic;

  /// The kind's name on its badge and in the editor's choice.
  String label(AppLocalizations l) => switch (this) {
    local => l.tunnelsKindLocal,
    remote => l.tunnelsKindRemote,
    dynamic => l.tunnelsKindSocks,
  };
}

/// The server would not listen on a remote forward's port (`ssh -R`).
class RemoteListenRefused implements Exception {
  const RemoteListenRefused(this.port);

  final int port;

  @override
  String toString() => tr.tunnelsServerRefused('$port');
}

/// A saved forward on an SSH host.
@immutable
class PortForward {
  const PortForward({
    required this.kind,
    required this.listenPort,
    this.targetHost = 'localhost',
    this.targetPort = 0,
  });

  final ForwardKind kind;

  /// Local port for local and SOCKS forwards; the server's port for remote.
  final int listenPort;

  /// Where connections end up. Unused for SOCKS, which asks per connection.
  final String targetHost;
  final int targetPort;

  /// `8080 → localhost:80`, as `ssh` itself would be told.
  String summary(AppLocalizations l) => switch (kind) {
    ForwardKind.local => '$listenPort → $targetHost:$targetPort',
    ForwardKind.remote => l.tunnelsSummaryRemote(
      '$listenPort',
      '$targetHost:$targetPort',
    ),
    ForwardKind.dynamic => l.tunnelsSummarySocks('$listenPort'),
  };

  Map<String, Object?> toJson() => <String, Object?>{
    'kind': kind.name,
    'listenPort': listenPort,
    'targetHost': targetHost,
    'targetPort': targetPort,
  };

  static PortForward? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final kind = ForwardKind.values
        .where((k) => k.name == raw['kind'])
        .firstOrNull;
    final listen = raw['listenPort'];
    if (kind == null || listen is! int) return null;
    return PortForward(
      kind: kind,
      listenPort: listen,
      targetHost: raw['targetHost'] as String? ?? 'localhost',
      targetPort: raw['targetPort'] as int? ?? 0,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is PortForward &&
      other.kind == kind &&
      other.listenPort == listenPort &&
      other.targetHost == targetHost &&
      other.targetPort == targetPort;

  @override
  int get hashCode => Object.hash(kind, listenPort, targetHost, targetPort);
}

/// A running forward. Counts connections and bytes so the UI can show that
/// traffic is actually flowing, which is the first thing anyone debugging a
/// tunnel wants to know.
class ActiveForward extends ChangeNotifier {
  ActiveForward._(this.spec, this.boundPort, this._close);

  final PortForward spec;

  /// The port actually listened on; differs from the spec when it asked for
  /// port 0 (any free port).
  final int boundPort;

  final Future<void> Function() _close;
  int connections = 0;
  int bytesIn = 0;
  int bytesOut = 0;
  bool closed = false;

  Future<void> close() async {
    if (closed) return;
    closed = true;
    await _close();
    notifyListeners();
  }

  void _count({int connected = 0, int inBytes = 0, int outBytes = 0}) {
    connections += connected;
    bytesIn += inBytes;
    bytesOut += outBytes;
    notifyListeners();
  }

  /// Starts [spec] over [client].
  static Future<ActiveForward> start(SSHClient client, PortForward spec) {
    return switch (spec.kind) {
      ForwardKind.local => _local(client, spec),
      ForwardKind.remote => _remote(client, spec),
      ForwardKind.dynamic => _dynamic(client, spec),
    };
  }

  /// Loopback only: a forward reachable from the rest of the network would
  /// hand the server's side of the tunnel to anyone on the local Wi-Fi.
  static Future<ActiveForward> _local(
    SSHClient client,
    PortForward spec,
  ) async {
    final server = await ServerSocket.bind(
      InternetAddress.loopbackIPv4,
      spec.listenPort,
    );
    final sockets = <Socket>{};
    late final ActiveForward forward;
    final sub = server.listen((socket) async {
      sockets.add(socket);
      forward._count(connected: 1);
      try {
        final channel = await client.forwardLocal(
          spec.targetHost,
          spec.targetPort,
        );
        _pipe(socket, channel, forward);
      } catch (_) {
        socket.destroy();
      } finally {
        unawaited(
          socket.done
              .catchError((Object _) {})
              .whenComplete(() => sockets.remove(socket)),
        );
      }
    });
    forward = ActiveForward._(spec, server.port, () async {
      await sub.cancel();
      await server.close();
      for (final s in sockets.toList()) {
        s.destroy();
      }
    });
    return forward;
  }

  static Future<ActiveForward> _remote(
    SSHClient client,
    PortForward spec,
  ) async {
    final remote = await client.forwardRemote(
      host: 'localhost',
      port: spec.listenPort,
    );
    if (remote == null) {
      throw RemoteListenRefused(spec.listenPort);
    }
    late final ActiveForward forward;
    final sub = remote.connections.listen((channel) async {
      forward._count(connected: 1);
      try {
        final socket = await Socket.connect(spec.targetHost, spec.targetPort);
        _pipe(socket, channel, forward);
      } catch (_) {
        await channel.close();
      }
    });
    forward = ActiveForward._(spec, remote.port, () async {
      await sub.cancel();
      // Not remote.close(): that sends the cancel request without awaiting
      // it, so closing the connection straight afterwards leaves an error
      // nothing can catch. A connection that is already gone has canceled
      // the forward anyway.
      try {
        await client.cancelForwardRemote(remote);
      } catch (_) {}
    });
    return forward;
  }

  static Future<ActiveForward> _dynamic(
    SSHClient client,
    PortForward spec,
  ) async {
    final socks = await client.forwardDynamic(bindPort: spec.listenPort);
    return ActiveForward._(spec, socks.port, socks.close);
  }

  static void _pipe(
    Socket socket,
    SSHForwardChannel channel,
    ActiveForward forward,
  ) {
    channel.stream
        .map((data) {
          forward._count(inBytes: data.length);
          return data;
        })
        .cast<List<int>>()
        .pipe(socket)
        .catchError((Object _) {});
    socket
        .map<List<int>>((data) {
          forward._count(outBytes: data.length);
          return data;
        })
        .pipe(channel.sink)
        .catchError((Object _) {});
  }
}
