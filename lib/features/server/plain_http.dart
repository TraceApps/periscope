import 'package:flutter/material.dart';
import 'package:periscope/core/theme/ps_icons.g.dart';

import '../../core/theme/tokens.dart';
import '../../l10n/l10n.dart';
import '../discovery/network_scan.dart' show isPrivateIPv4;

/// Whether signing in at [address] would send a password over the open
/// internet unencrypted: http:// to anything but this computer or a private
/// network (RFC 1918, link-local, Tailscale's 100.64/10 and its .ts.net
/// names, IPv6 unique-local, single names and the home suffixes). An
/// address with no scheme is https:// ([PeriscopeServer.normalize]).
bool sendsInTheClear(String address) {
  final a = address.trim();
  if (!a.toLowerCase().startsWith('http://')) return false;
  final uri = Uri.tryParse(a);
  final host = (uri?.host ?? '').toLowerCase();
  if (host.isEmpty) return false;
  return !_privateHost(host);
}

bool _privateHost(String host) {
  if (host == 'localhost' || host.endsWith('.localhost')) return true;
  final v4 = host.split('.').map(int.tryParse).toList();
  if (v4.length == 4 && v4.every((p) => p != null && p >= 0 && p <= 255)) {
    final a = v4[0]!;
    final b = v4[1]!;
    return isPrivateIPv4(host) ||
        a == 127 ||
        (a == 169 && b == 254) ||
        (a == 100 && b >= 64 && b <= 127);
  }
  if (host.contains(':')) {
    // IPv6 (Uri gives it without brackets).
    return host == '::1' ||
        host.startsWith('fc') ||
        host.startsWith('fd') ||
        host.startsWith('fe8') ||
        host.startsWith('fe9') ||
        host.startsWith('fea') ||
        host.startsWith('feb');
  }
  // A single name ("nas") is found on the local network.
  if (!host.contains('.')) return true;
  const home = <String>['.local', '.lan', '.home', '.home.arpa', '.internal', '.ts.net'];
  return home.any(host.endsWith);
}

/// Said under a server's address while it's [sendsInTheClear]: signing in
/// still works, but not without knowing.
class PlainHttpNote extends StatelessWidget {
  const PlainHttpNote(this.address, {super.key});
  final String address;

  @override
  Widget build(BuildContext context) {
    if (!sendsInTheClear(address)) return const SizedBox.shrink();
    final c = PsColors.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: Tk.s2),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Icon(PsIcons.warning, size: 16, color: c.accent),
          const SizedBox(width: Tk.s2),
          Expanded(
            child: Text(
              context.l10n.serverPlainHttp,
              style: Theme.of(
                context,
              ).textTheme.bodySmall?.copyWith(color: c.textSecondary),
            ),
          ),
        ],
      ),
    );
  }
}
