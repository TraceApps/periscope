import 'package:flutter_test/flutter_test.dart';
import 'package:periscope/features/server/manage/ping_output.dart';

/// Ping's output read as the server and the agent read it (the same
/// samples as periscope-core's ping.rs tests).
void main() {
  test('Linux replies and a lost one', () {
    const text =
        'PING 192.0.2.7 (192.0.2.7) 56(84) bytes of data.\n'
        '64 bytes from 192.0.2.7: icmp_seq=1 ttl=64 time=0.412 ms\n'
        '64 bytes from 192.0.2.7: icmp_seq=3 ttl=64 time=12.5 ms\n'
        '\n--- 192.0.2.7 ping statistics ---\n'
        '4 packets transmitted, 2 received, 50% packet loss, time 905ms\n';
    expect(pingReplies(text, 4), <double?>[0.412, 12.5, null, null]);
  });

  test('Windows replies in English and German, under a millisecond', () {
    const english =
        'Pinging 192.0.2.7 with 32 bytes of data:\r\n'
        'Reply from 192.0.2.7: bytes=32 time<1ms TTL=128\r\n'
        'Reply from 192.0.2.7: bytes=32 time=3ms TTL=128\r\n'
        'Reply from 192.0.2.1: Destination host unreachable.\r\n'
        'Request timed out.\r\n';
    expect(pingReplies(english, 4), <double?>[0.5, 3.0, null, null]);
    const german = 'Antwort von 192.0.2.7: Bytes=32 Zeit=7ms TTL=128\r\n';
    expect(pingReplies(german, 2), <double?>[7.0, null]);
  });

  test("a router's BusyBox ping", () {
    const text =
        'PING 192.0.2.7 (192.0.2.7): 56 data bytes\n'
        '64 bytes from 192.0.2.7: seq=0 ttl=64 time=0.512 ms\n'
        '64 bytes from 192.0.2.7: seq=1 ttl=64 time=0.420 ms\n'
        '\n--- 192.0.2.7 ping statistics ---\n'
        '4 packets transmitted, 2 packets received, 50% packet loss\n';
    expect(pingReplies(text, 4), <double?>[0.512, 0.42, null, null]);
  });

  test('nothing answered', () {
    expect(
      pingReplies('Request timed out.\nRequest timed out.\n', 2),
      <double?>[null, null],
    );
  });
}
