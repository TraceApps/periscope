import 'package:flutter_test/flutter_test.dart';
import 'package:periscope/features/hosts/model/host.dart';
import 'package:periscope/features/hosts/ui/quick_connect.dart';

void main() {
  test('plain links pass through', () {
    expect(linkTarget('ssh://sam@203.0.113.40'), 'ssh://sam@203.0.113.40');
    expect(linkTarget('vnc://pi.local:5901'), 'vnc://pi.local:5901');
    expect(linkTarget('rdp://198.51.100.10:13391'), 'rdp://198.51.100.10:13391');
  });

  test("Microsoft's rdp:// form is read", () {
    final t = linkTarget(
      'rdp://full%20address=s:desk.lan:3390&username=s:jay&audiomode=i:0',
    );
    expect(t, 'rdp://jay@desk.lan:3390');
    final q = QuickTarget.parse(t!)!;
    expect(q.protocol, Protocol.rdp);
    expect(q.port, 3390);
    expect(q.username, 'jay');
  });

  test('SSH fingerprints, queries and escapes are left behind', () {
    expect(
      linkTarget('ssh://root;fingerprint=ssh-ed25519-abc@router.lan:2222'),
      'ssh://root@router.lan:2222',
    );
    expect(linkTarget('vnc://mac.local?quality=high'), 'vnc://mac.local');
    expect(linkTarget('ssh://s%61m@box.lan'), 'ssh://sam@box.lan');
  });

  test('anything else is not a link', () {
    expect(linkTarget('https://example.com'), isNull);
    expect(linkTarget('/home/sam/file.rdp'), isNull);
    expect(linkTarget('rdp://'), isNull);
  });
}
