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
    const russian =
        'Ответ от 192.0.2.7: число байт=32 время<1мс TTL=128\r\n'
        'Ответ от 192.0.2.7: число байт=32 время=4мс TTL=128\r\n';
    expect(pingReplies(russian, 2), <double?>[0.5, 4.0]);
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

  test("a router's ping command and whether it ran, as the server's", () {
    expect(
      routerPingCommand('192.0.2.7'),
      'case "\$(uname -s 2>/dev/null)" in Darwin|*BSD) ping -c 4 -t 5 192.0.2.7;; '
      '*) ping -c 4 -W 1 192.0.2.7;; esac',
    );
    expect(windowsPingCommand('192.0.2.7'), 'ping -n 4 -w 1000 192.0.2.7');
    expect(pingRan('4 packets transmitted, 0 received, 100% packet loss'), isTrue);
    expect(
      pingRan("'case' is not recognized as an internal or external command"),
      isFalse,
    );
  });
}
