import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:periscope/core/settings/settings_store.dart' show TerminalTheme;
import 'package:periscope/core/theme/theme.dart';
import 'package:periscope/core/theme/tokens.dart';
import 'package:periscope/features/terminal/terminal_search.dart';
import 'package:periscope/features/terminal/terminal_search_bar.dart';
import 'package:periscope/features/terminal/terminal_themes.dart';
import 'package:xterm/xterm.dart' hide TerminalTheme;

import 'harness.dart';

/// The find bar over a terminal with a build log in it, as the SSH screen
/// lays it out.
void main() {
  setUpAll(loadFonts);

  for (final device in <Device>[Device.phone, Device.desktop]) {
    testWidgets('terminal find ${device.name}', (tester) async {
      final scope = (await tester.runAsync(seededScope))!;
      final terminal = Terminal(maxLines: 1000);
      final controller = TerminalController();
      final search = TerminalSearch(terminal: terminal, controller: controller);
      final field = TextEditingController(text: 'error');
      final focus = FocusNode();
      await shot(
        tester,
        'terminal_find',
        Builder(
          builder: (context) {
            final colors = terminalColors(
              TerminalTheme.periscope,
              accent: PsColors.of(context).accent,
            );
            search.setColors(colors);
            return Scaffold(
              backgroundColor: colors.background,
              appBar: AppBar(title: const Text('Mini PC')),
              body: Stack(
                children: <Widget>[
                  Positioned.fill(
                    child: TerminalView(
                      terminal,
                      controller: controller,
                      theme: colors,
                      textStyle: const TerminalStyle(
                        fontSize: 13,
                        fontFamily: monoFont,
                      ),
                      autoResize: false,
                      padding: const EdgeInsets.fromLTRB(12, 64, 12, 12),
                    ),
                  ),
                  Positioned(
                    top: 8,
                    left: 8,
                    right: 8,
                    child: Align(
                      alignment: Alignment.topRight,
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 520),
                        child: TerminalSearchBar(
                          search: search,
                          field: field,
                          focusNode: focus,
                          onClose: () {},
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            );
          },
        ),
        scope: scope,
        device: device,
        then: (t) async {
          terminal.write(
            'sam@home-server:~\$ make\r\n'
            'cc -c main.c\r\n'
            'main.c:12: error: expected ";"\r\n'
            'cc -c net.c\r\n'
            'net.c:40: warning: unused variable\r\n'
            'net.c:88: error: undeclared "sock"\r\n'
            'make: *** [Makefile:9] Error 1\r\n'
            'sam@home-server:~\$ ',
          );
          search.search('error');
          search.older();
        },
      );
    });
  }
}
