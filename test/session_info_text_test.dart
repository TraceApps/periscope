// Session Info's System and Desktop rows: the app's words, and the agent's
// browser viewer's (viewer.html sessionInfo) the same.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:periscope/features/session/session_info_text.dart';

void main() {
  test('System: the name with its version once', () {
    expect(agentSystemText('Windows 11 Pro', '24H2'), 'Windows 11 Pro 24H2');
    expect(agentSystemText('Ubuntu 24.04.3 LTS', '24.04.3'), 'Ubuntu 24.04.3 LTS');
    expect(agentSystemText('Fedora Linux', null), 'Fedora Linux');
    expect(agentSystemText(null, '15.1'), '15.1');
    expect(agentSystemText('  ', ''), isNull);
  });

  test('Desktop: the kind of session in parentheses', () {
    expect(agentDesktopText('KDE', 'wayland'), 'KDE (wayland)');
    expect(agentDesktopText('GNOME', null), 'GNOME');
    expect(agentDesktopText(null, 'x11'), isNull);
  });

  test('the viewer words them the same way', () {
    final viewer = File('rust/crates/periscope-agent/src/viewer.html').readAsStringSync();
    expect(viewer, contains("const system = osVersion && !osName.includes(osVersion) ? [osName, osVersion].filter(Boolean).join(' ') : osName;"));
    expect(viewer, contains(r"about.session ? `${about.desktop} (${about.session})` : about.desktop"));
  });
}
