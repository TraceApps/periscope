import '../hosts/model/host.dart';
import 'periscope_server.dart';

/// Telling that a host saved on this device and a computer on the server are
/// the same machine, so each can offer the other as another way in: the
/// server's computer by its addresses, or its name.
String _mac(String m) => m.trim().toLowerCase().replaceAll('-', ':');
String _name(String n) => n.trim().toLowerCase();

/// Whether [host] (saved here) is the machine [device] (on the server).
bool sameComputer(Host host, ServerDevice device) {
  if (host.fromServer) return false;
  final mac = host.macAddress;
  if (mac != null && mac.isNotEmpty) {
    final m = _mac(mac);
    if (device.macs.any((d) => _mac(d) == m)) return true;
  }
  final address = host.address.trim().toLowerCase();
  if (address.isNotEmpty && device.lan.any((a) => a == address)) return true;
  return _name(host.label).isNotEmpty &&
      _name(host.label) == _name(device.name);
}

/// The hosts saved here that are [device].
List<Host> localHostsFor(ServerDevice device, Iterable<Host> hosts) => <Host>[
  for (final h in hosts)
    if (sameComputer(h, device)) h,
];

/// The server's computer that [host] (saved here) is, if there is one.
ServerDevice? serverComputerFor(Host host, Iterable<ServerDevice> devices) {
  for (final d in devices) {
    if (sameComputer(host, d)) return d;
  }
  return null;
}
