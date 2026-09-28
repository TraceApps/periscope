import 'package:flutter_test/flutter_test.dart';
import 'package:periscope/features/hosts/model/host.dart';

void main() {
  test('view only is kept through JSON and off unless set', () {
    const host = Host(
      id: 'a',
      label: 'Dashboard',
      address: '198.51.100.20',
      protocol: Protocol.vnc,
      port: 5900,
      viewOnly: true,
    );
    expect(Host.fromJson(host.toJson()).viewOnly, isTrue);
    // Hosts saved before it existed.
    final older = host.toJson()..remove('viewOnly');
    expect(Host.fromJson(older).viewOnly, isFalse);
    expect(host.copyWith(viewOnly: false).viewOnly, isFalse);
  });
}
