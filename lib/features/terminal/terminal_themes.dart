import 'package:flutter/material.dart';
import 'package:xterm/xterm.dart' as xterm;

import '../../core/settings/settings_store.dart';
import '../../core/theme/theme.dart';
import '../../core/theme/tokens.dart';

/// Display name for each terminal theme.
String terminalThemeName(TerminalTheme t) => switch (t) {
  TerminalTheme.periscope => 'Periscope',
  TerminalTheme.midnight => 'Midnight',
  TerminalTheme.solarizedDark => 'Solarized Dark',
  TerminalTheme.solarizedLight => 'Solarized Light',
  TerminalTheme.gruvbox => 'Gruvbox',
  TerminalTheme.nord => 'Nord',
  TerminalTheme.paper => 'Paper',
};

xterm.TerminalTheme _theme({
  required Color bg,
  required Color fg,
  required Color cursor,
  required List<int> ansi,
}) {
  Color c(int i) => Color(ansi[i]);
  return xterm.TerminalTheme(
    cursor: cursor,
    selection: cursor.withValues(alpha: 0.3),
    foreground: fg,
    background: bg,
    black: c(0),
    red: c(1),
    green: c(2),
    yellow: c(3),
    blue: c(4),
    magenta: c(5),
    cyan: c(6),
    white: c(7),
    brightBlack: c(8),
    brightRed: c(9),
    brightGreen: c(10),
    brightYellow: c(11),
    brightBlue: c(12),
    brightMagenta: c(13),
    brightCyan: c(14),
    brightWhite: c(15),
    searchHitBackground: const Color(0xFFFFE08A),
    searchHitBackgroundCurrent: const Color(0xFFFFB347),
    searchHitForeground: const Color(0xFF000000),
  );
}

/// The colors for [t]. The established schemes use their published
/// palettes; Periscope's own follows the app's.
xterm.TerminalTheme terminalColors(
  TerminalTheme t, {
  Color accent = const Color(0xFFE2B451),
}) => switch (t) {
  TerminalTheme.periscope => _theme(
    bg: const Color(0xFF121417),
    fg: const Color(0xFFECEAE4),
    cursor: accent,
    ansi: const <int>[
      0xFF1B222C,
      0xFFFF6B6B,
      0xFF3DDC84,
      0xFFF5B84B,
      0xFF5AA9FF,
      0xFFC792EA,
      0xFF45D6C6,
      0xFFD9E1EA,
      0xFF4A5566,
      0xFFFF8A8A,
      0xFF6BEBA3,
      0xFFFFD27A,
      0xFF84C1FF,
      0xFFDDB3F5,
      0xFF7AE8DB,
      0xFFFFFFFF,
    ],
  ),
  TerminalTheme.midnight => _theme(
    bg: const Color(0xFF000000),
    fg: const Color(0xFFCCCCCC),
    cursor: const Color(0xFFFFFFFF),
    ansi: const <int>[
      0xFF000000,
      0xFFCD3131,
      0xFF0DBC79,
      0xFFE5E510,
      0xFF2472C8,
      0xFFBC3FBC,
      0xFF11A8CD,
      0xFFE5E5E5,
      0xFF666666,
      0xFFF14C4C,
      0xFF23D18B,
      0xFFF5F543,
      0xFF3B8EEA,
      0xFFD670D6,
      0xFF29B8DB,
      0xFFFFFFFF,
    ],
  ),
  TerminalTheme.solarizedDark => _theme(
    bg: const Color(0xFF002B36),
    fg: const Color(0xFF839496),
    cursor: const Color(0xFF93A1A1),
    ansi: const <int>[
      0xFF073642,
      0xFFDC322F,
      0xFF859900,
      0xFFB58900,
      0xFF268BD2,
      0xFFD33682,
      0xFF2AA198,
      0xFFEEE8D5,
      0xFF002B36,
      0xFFCB4B16,
      0xFF586E75,
      0xFF657B83,
      0xFF839496,
      0xFF6C71C4,
      0xFF93A1A1,
      0xFFFDF6E3,
    ],
  ),
  TerminalTheme.solarizedLight => _theme(
    bg: const Color(0xFFFDF6E3),
    fg: const Color(0xFF657B83),
    cursor: const Color(0xFF586E75),
    ansi: const <int>[
      0xFF073642,
      0xFFDC322F,
      0xFF859900,
      0xFFB58900,
      0xFF268BD2,
      0xFFD33682,
      0xFF2AA198,
      0xFFEEE8D5,
      0xFF002B36,
      0xFFCB4B16,
      0xFF586E75,
      0xFF657B83,
      0xFF839496,
      0xFF6C71C4,
      0xFF93A1A1,
      0xFFFDF6E3,
    ],
  ),
  TerminalTheme.gruvbox => _theme(
    bg: const Color(0xFF282828),
    fg: const Color(0xFFEBDBB2),
    cursor: const Color(0xFFEBDBB2),
    ansi: const <int>[
      0xFF282828,
      0xFFCC241D,
      0xFF98971A,
      0xFFD79921,
      0xFF458588,
      0xFFB16286,
      0xFF689D6A,
      0xFFA89984,
      0xFF928374,
      0xFFFB4934,
      0xFFB8BB26,
      0xFFFABD2F,
      0xFF83A598,
      0xFFD3869B,
      0xFF8EC07C,
      0xFFEBDBB2,
    ],
  ),
  TerminalTheme.nord => _theme(
    bg: const Color(0xFF2E3440),
    fg: const Color(0xFFD8DEE9),
    cursor: const Color(0xFFD8DEE9),
    ansi: const <int>[
      0xFF3B4252,
      0xFFBF616A,
      0xFFA3BE8C,
      0xFFEBCB8B,
      0xFF81A1C1,
      0xFFB48EAD,
      0xFF88C0D0,
      0xFFE5E9F0,
      0xFF4C566A,
      0xFFBF616A,
      0xFFA3BE8C,
      0xFFEBCB8B,
      0xFF81A1C1,
      0xFFB48EAD,
      0xFF8FBCBB,
      0xFFECEFF4,
    ],
  ),
  TerminalTheme.paper => _theme(
    bg: const Color(0xFFFAFAF7),
    fg: const Color(0xFF2B2B2B),
    cursor: const Color(0xFF7C5A0C),
    ansi: const <int>[
      0xFF2B2B2B,
      0xFFC0392B,
      0xFF1E8449,
      0xFFB7950B,
      0xFF1F618D,
      0xFF7D3C98,
      0xFF0B9484,
      0xFFBDBDBD,
      0xFF7F7F7F,
      0xFFE74C3C,
      0xFF27AE60,
      0xFFD4AC0D,
      0xFF2E86C1,
      0xFF9B59B6,
      0xFF17A589,
      0xFF2B2B2B,
    ],
  ),
};

/// A few lines of a shell session in [theme]'s colors, for choosing one.
class TerminalSample extends StatelessWidget {
  const TerminalSample({
    required this.theme,
    this.fontSize = 12,
    this.selected = false,
    super.key,
  });

  final xterm.TerminalTheme theme;
  final double fontSize;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    TextSpan s(String text, Color color) => TextSpan(
      text: text,
      style: TextStyle(color: color),
    );
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: theme.background,
        borderRadius: BorderRadius.circular(Tk.radius),
        border: Border.all(
          color: selected
              ? theme.cursor
              : theme.brightBlack.withValues(alpha: 0.5),
          width: selected ? 2 : 1,
        ),
      ),
      child: Text.rich(
        TextSpan(
          style: TextStyle(
            fontFamily: terminalFont,
            fontSize: fontSize,
            height: 1.4,
            color: theme.foreground,
          ),
          children: <InlineSpan>[
            s('sam@server', theme.green),
            s(':', theme.foreground),
            s('~', theme.blue),
            s('\$ ls\n', theme.foreground),
            s('docker  ', theme.blue),
            s('notes.md  ', theme.foreground),
            s('run.sh\n', theme.green),
            s('error ', theme.red),
            s('warn ', theme.yellow),
            s('info ', theme.cyan),
            s('ok', theme.brightGreen),
          ],
        ),
      ),
    );
  }
}
