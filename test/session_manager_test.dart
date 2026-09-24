import 'package:flutter_test/flutter_test.dart';
import 'package:periscope/features/hosts/model/host.dart';
import 'package:periscope/features/sessions/session_manager.dart';

const _a = Host(
  id: 'a',
  label: 'A',
  address: '1',
  protocol: Protocol.ssh,
  port: 22,
);
const _b = Host(
  id: 'b',
  label: 'B',
  address: '2',
  protocol: Protocol.rdp,
  port: 3389,
);

void main() {
  test('opening selects, and reopening brings the same tab forward', () {
    final m = SessionManager();
    final first = m.open(_a, SessionKind.terminal);
    m.open(_b, SessionKind.desktop);
    expect(m.selectedId, isNot(first.id));
    final again = m.open(_a, SessionKind.terminal);
    expect(again.id, first.id);
    expect(m.sessions, hasLength(2));
    expect(m.selectedId, first.id);
  });

  test('a different kind for the same host is its own tab', () {
    final m = SessionManager()
      ..open(_a, SessionKind.terminal)
      ..open(_a, SessionKind.files);
    expect(m.sessions, hasLength(2));
  });

  test('closing the selected tab selects its neighbour', () {
    final m = SessionManager();
    final x = m.open(_a, SessionKind.terminal);
    final y = m.open(_a, SessionKind.files);
    final z = m.open(_b, SessionKind.desktop);
    m.close(z.id);
    expect(m.selectedId, y.id);
    m
      ..select(x.id)
      ..close(x.id);
    expect(m.selectedId, y.id);
    m.close(y.id);
    expect(m.selectedId, isNull);
    expect(m.sessions, isEmpty);
  });

  test('closing a background tab keeps the selection', () {
    final m = SessionManager();
    final x = m.open(_a, SessionKind.terminal);
    final y = m.open(_b, SessionKind.desktop);
    m.close(x.id);
    expect(m.selectedId, y.id);
  });

  test('every open bumps the generation, even a reopen', () {
    final m = SessionManager()..open(_a, SessionKind.terminal);
    final g = m.openedGeneration;
    m.open(_a, SessionKind.terminal);
    expect(m.openedGeneration, g + 1);
  });
}
