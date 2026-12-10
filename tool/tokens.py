#!/usr/bin/env python3
"""Periscope's design tokens, from design/tokens.json to every side.

    python3 tool/tokens.py           write the generated files
    python3 tool/tokens.py --check   fail if they're out of date, or a color
                                     pair misses its contrast minimum

Writes lib/core/theme/tokens.g.dart (the app), web/src/tokens.css (the web
console) and the tokens block in the agent's viewer.html (the browser viewer),
so the three can't drift apart.
"""

import json
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
SOURCE = ROOT / 'design' / 'tokens.json'
DART = ROOT / 'lib' / 'core' / 'theme' / 'tokens.g.dart'
CSS = ROOT / 'rust' / 'crates' / 'periscope-server' / 'web' / 'src' / 'tokens.css'
VIEWER = ROOT / 'rust' / 'crates' / 'periscope-agent' / 'src' / 'viewer.html'
ACCENTS_JS = ROOT / 'rust' / 'crates' / 'periscope-server' / 'web' / 'src' / 'lib' / 'accents.g.js'
MOTION_JS = ROOT / 'rust' / 'crates' / 'periscope-server' / 'web' / 'src' / 'lib' / 'motion.g.js'
BEGIN, END = '/* tokens:begin (tool/tokens.py) */', '/* tokens:end */'
FONTS_BEGIN, FONTS_END = '/* fonts:begin (tool/tokens.py) */', '/* fonts:end */'
FONTS = ROOT / 'rust' / 'crates' / 'periscope-server' / 'web' / 'public' / 'fonts'
# The viewer's faces, inline: it's one page, served by the agent on its own
# as well as through the server, so it can't count on a fonts folder.
VIEWER_FACES = [(400, 'AtkinsonHyperlegibleNext-Regular.woff2'), (600, 'AtkinsonHyperlegibleNext-SemiBold.woff2'),
                (700, 'AtkinsonHyperlegibleNext-Bold.woff2')]

# The web's names for the app's colors.
CSS_NAMES = {
    'canvas': 'canvas', 'surface': 'surface', 'surfaceRaised': 'raised', 'surfaceHigh': 'high',
    'border': 'border', 'borderStrong': 'border-strong', 'borderHover': 'border-hover',
    'textPrimary': 'text', 'textSecondary': 'text-2', 'textFaint': 'text-3',
    'accent': 'accent', 'accentFill': 'accent-fill', 'accentHover': 'accent-hover',
    'accentMuted': 'accent-muted', 'onAccent': 'on-accent',
    'reachable': 'online', 'sleeping': 'asleep', 'unreachable': 'offline',
    'danger': 'danger', 'dangerMuted': 'danger-muted', 'onDanger': 'on-danger',
    'accentAlt': 'alt', 'mono': 'field', 'surround': 'surround',
}


def luminance(hex_color):
    def channel(c):
        c = c / 255
        return c / 12.92 if c <= 0.03928 else ((c + 0.055) / 1.055) ** 2.4
    r, g, b = (int(hex_color[i:i + 2], 16) for i in (1, 3, 5))
    return 0.2126 * channel(r) + 0.7152 * channel(g) + 0.0722 * channel(b)


def ratio(a, b):
    la, lb = sorted((luminance(a), luminance(b)), reverse=True)
    return (la + 0.05) / (lb + 0.05)


def contrast_failures(t):
    failures = []
    themes = {
        'dark': t['color']['dark'],
        'light': t['color']['light'],
        'pure black': {**t['color']['dark'], **t['color']['pureBlack']},
    }
    for theme, colors in themes.items():
        for fg, bg, least in t['contrast']:
            got = ratio(colors[fg], colors[bg])
            if got < least:
                failures.append(f'{theme}: {fg} on {bg} is {got:.2f}:1, under {least}:1')
    return failures


def custom_accent(hex_color, dark, floor):
    """A person's own accent, worked out as PsColors.withAccent (Dart),
    accentColors (the web console) and the viewer do it: (text, fill, on).
    [floor] is the theme's hardest surface for accent text (surfaceHigh)."""
    import colorsys
    r, g, b = (int(hex_color[i:i + 2], 16) / 255 for i in (1, 3, 5))
    h, l, s = colorsys.rgb_to_hls(r, g, b)

    def at(light, sat=s):
        rr, gg, bb = colorsys.hls_to_rgb(h, max(0, min(1, light)), max(0, min(1, sat)))
        return '#%02x%02x%02x' % tuple(round(x * 255) for x in (rr, gg, bb))

    fill_l = l if dark else max(0.42, min(0.56, l))
    dark_text = at(0.08, 0.6)

    def label(light):
        return dark_text if ratio(dark_text, at(light)) >= ratio('#ffffff', at(light)) else '#ffffff'

    # A mid tone reads poorly with either label: moved away from the one
    # that suits it until it reads.
    for _ in range(20):
        if ratio(label(fill_l), at(fill_l)) >= 4.5:
            break
        fill_l += 0.02 if label(fill_l) == dark_text else -0.02
    fill = at(fill_l)
    muted = at(0.16, s * 0.45) if dark else at(0.91, s * 0.6)
    # A first guess, then lighter (dark) or deeper (light) until it reads
    # on the hardest surface and on its own tint.
    ink_l = (l if l >= 0.6 else 0.65) if dark else max(0.2, min(0.3, l * 0.45))
    for _ in range(40):
        if min(ratio(at(ink_l), floor), ratio(at(ink_l), muted)) >= 4.5:
            break
        ink_l += 0.02 if dark else -0.02
    return at(ink_l), fill, label(fill_l)


# Custom accents the check tries as well as the presets: every 30 degrees of
# hue, vivid and soft, from deep to pale, and the greys.
SWEEP = [('#%02x%02x%02x' % tuple(round(x * 255) for x in __import__('colorsys').hls_to_rgb(h / 360, l, s)))
         for h in range(0, 360, 30) for s in (1.0, 0.5) for l in (0.2, 0.4, 0.5, 0.6, 0.75, 0.9)] + \
        ['#000000', '#808080', '#ffffff']


def preset_failures(t):
    failures = []
    accents = [(name, value) for name, value in t['accentPresets']] + [(v, v) for v in SWEEP]
    for name, value in accents:
        for theme in ('dark', 'light'):
            colors = t['color'][theme]
            text, fill, on = custom_accent(value, theme == 'dark', colors['surfaceHigh'])
            for fg, bg, least, label in ((text, colors['surface'], 4.5, 'text on surface'),
                                         (text, colors['canvas'], 4.5, 'text on canvas'),
                                         (text, colors['surfaceHigh'], 4.5, 'text on surfaceHigh'),
                                         (on, fill, 4.5, 'label on fill')):
                got = ratio(fg, bg)
                if got < least:
                    failures.append(f'{name} accent, {theme}: {label} is {got:.2f}:1, under {least}:1')
    return failures


def argb(hex_color):
    return f'Color(0xFF{hex_color[1:].upper()})'


def dart(t):
    colors = t['color']
    lines = [
        '// GENERATED by tool/tokens.py from design/tokens.json: edit that, then',
        '// run `python3 tool/tokens.py`. A test fails when this is out of date.',
        '',
        "part of 'tokens.dart';",
        '',
    ]
    for name in ('dark', 'light'):
        lines.append(f'const PsColors _{name} = PsColors(')
        for key, value in colors[name].items():
            lines.append(f'  {key}: {argb(value)},')
        lines.append(');')
        lines.append('')
    lines.append('/// Pure Black: what changes from the dark palette.')
    lines.append('const Map<String, Color> _pureBlack = <String, Color>{')
    for key, value in colors['pureBlack'].items():
        lines.append(f"  '{key}': {argb(value)},")
    lines.append('};')
    lines.append('')
    lines.append('const List<(String, Color)> _accentPresets = <(String, Color)>[')
    for name, value in t['accentPresets']:
        lines.append(f"  ('{name}', {argb(value)}),")
    lines.append('];')
    lines.append('')
    lines.append('abstract final class _Gen {')
    for key, value in t['space'].items():
        lines.append(f'  static const double {key} = {value};')
    lines.append(f"  static const double radiusSm = {t['radius']['sm']};")
    lines.append(f"  static const double radius = {t['radius']['md']};")
    lines.append(f"  static const double radiusLg = {t['radius']['lg']};")
    lines.append(f"  static const double minTap = {t['minTap']};")
    for theme in ('dark', 'light'):
        for level, (y, blur, alpha) in t['shadow'][theme].items():
            name = 'shadow' + level.capitalize() + theme.capitalize()
            lines.append(f'  static const (double, double, double) {name} = ({float(y)}, {float(blur)}, {float(alpha)});')
    for key in ('tap', 'quick', 'move', 'reveal', 'ping'):
        lines.append(f"  static const Duration {key} = Duration(milliseconds: {t['motion'][key]});")
    e, x = t['motion']['ease'], t['motion']['exit']
    lines.append(f'  static const Curve ease = Cubic({e[0]}, {e[1]}, {e[2]}, {e[3]});')
    lines.append(f'  static const Curve exit = Cubic({x[0]}, {x[1]}, {x[2]}, {x[3]});')
    lines.append(f"  static const String uiFont = '{t['type']['ui']}';")
    lines.append(f"  static const String monoFont = '{t['type']['mono']}';")
    lines.append('}')
    lines.append('')
    return '\n'.join(lines)


def dart_roles(t):
    # Records can't destructure in a static const; write plain constants.
    out = ['abstract final class TypeRoles {']
    for role, (size, line, weight, track) in t['type']['roles'].items():
        out.append(f'  static const TypeRole {role} = TypeRole({float(size)}, {line / size:.4f}, FontWeight.w{weight}, {float(track)});')
    out.append('}')
    return '\n'.join(out)


def dart_file(t):
    return dart(t) + '/// Type roles: size, line height (as a multiple of size), weight, tracking.\n' + dart_roles(t) + '\n'


def css_vars(colors, indent='  '):
    return '\n'.join(f'{indent}--{CSS_NAMES[k]}: {v.lower()};' for k, v in colors.items())


def css_shadows(levels, indent='  '):
    return '\n'.join(f'{indent}--shadow-{k}: 0 {y}px {b}px rgb(0 0 0 / {a});' for k, (y, b, a) in levels.items())


def css_block(t, scope_dark=':root', scope_light=":root[data-theme='light']", scope_black=':root[data-black]',
              system_light=False):
    c = t['color']
    roles = t['type']['roles']
    common = [
        f"  --r-sm: {t['radius']['sm']}px;",
        f"  --r-md: {t['radius']['md']}px;",
        f"  --r-lg: {t['radius']['lg']}px;",
        *[f'  --{k}: {v}px;' for k, v in t['space'].items()],
        f"  --min-tap: {t['minTap']}px;",
        *[f"  --{k}: {t['motion'][k]}ms;" for k in ('tap', 'quick', 'move', 'reveal', 'ping')],
        '  --ease: cubic-bezier({}, {}, {}, {});'.format(*t['motion']['ease']),
        '  --exit: cubic-bezier({}, {}, {}, {});'.format(*t['motion']['exit']),
        f"  --font: '{t['type']['ui']}', system-ui, sans-serif;",
        f"  --mono: '{t['type']['mono']}', ui-monospace, monospace;",
        *[f'  --t-{r}: {w} {s}px/{l}px var(--{"mono" if r == "code" else "font"});' for r, (s, l, w, _) in roles.items()],
        *[f'  --t-{r}-track: {tr}px;' for r, (_, _, _, tr) in roles.items()],
        # The size alone, for text that keeps its own weight and line.
        *[f'  --fs-{r}: {s}px;' for r, (s, _, _, _) in roles.items()],
    ]
    sh = t['shadow']
    out = [f'{scope_dark} {{', css_vars(c['dark']), css_shadows(sh['dark']), *common, '  color-scheme: dark;', '}', '']
    if system_light:
        out += ['@media (prefers-color-scheme: light) {', "  :root:not([data-theme='dark']) {",
                css_vars(c['light'], '    '), css_shadows(sh['light'], '    '), '    color-scheme: light;', '  }', '}', '']
    out += [f'{scope_light} {{', css_vars(c['light']), css_shadows(sh['light']), '  color-scheme: light;', '}', '']
    out += [f'{scope_black} {{', '\n'.join(f'  --{CSS_NAMES[k]}: {v.lower()};' for k, v in c['pureBlack'].items()), '}', '']
    return '\n'.join(out)


def css_previews(t):
    # A theme's colors on one element ([data-preview='light'|'dark']), for
    # Settings' theme tiles: a miniature in each theme whatever the page's.
    # The accent is left to the page's (the one chosen).
    out = []
    for theme in ('dark', 'light'):
        colors = {k: v for k, v in t['color'][theme].items() if not k.startswith('accent') and k != 'onAccent'}
        out += [f"[data-preview='{theme}'] {{", css_vars(colors), '}', '']
    return '\n'.join(out)


def css_file(t):
    return ('/* GENERATED by tool/tokens.py from design/tokens.json: edit that, then\n'
            '   run `python3 tool/tokens.py`. A test fails when this is out of date. */\n\n' + css_block(t)
            + '\n' + css_previews(t))


def viewer_text(t, current):
    # The viewer is one page served by the agent: the same tokens, inline,
    # following the browser's light or dark (or the console's choice, passed
    # in as data-theme).
    block = BEGIN + '\n' + css_block(t, system_light=True) + END
    if BEGIN not in current or END not in current:
        raise SystemExit(f'{VIEWER} has no tokens block ({BEGIN} ... {END})')
    a = current.index(BEGIN)
    b = current.index(END) + len(END)
    current = current[:a] + block + current[b:]
    import base64
    faces = '\n'.join(
        "@font-face { font-family: '%s'; font-weight: %d; font-display: swap; src: url(data:font/woff2;base64,%s) format('woff2'); }"
        % (t['type']['ui'], weight, base64.b64encode((FONTS / name).read_bytes()).decode())
        for weight, name in VIEWER_FACES)
    if FONTS_BEGIN not in current or FONTS_END not in current:
        raise SystemExit(f'{VIEWER} has no fonts block ({FONTS_BEGIN} ... {FONTS_END})')
    a = current.index(FONTS_BEGIN)
    b = current.index(FONTS_END) + len(FONTS_END)
    return current[:a] + FONTS_BEGIN + '\n' + faces + '\n' + FONTS_END + current[b:]


APPEARANCE = ROOT / 'rust' / 'crates' / 'periscope-server' / 'web' / 'src' / 'lib' / 'accent.js'
FLOOR_LINE = re.compile(r'const FLOOR = \{[^}]*\}; // tool/tokens\.py')


def floor_text(t, current, path):
    # The web console's and the viewer's accent steps read the hardest
    # surface for accent text from one line each, kept to the tokens here.
    line = 'const FLOOR = %s; // tool/tokens.py' % json.dumps(
        {theme: t['color'][theme]['surfaceHigh'] for theme in ('dark', 'light')})
    if not FLOOR_LINE.search(current):
        raise SystemExit(f'{path} has no FLOOR line (const FLOOR = {{...}}; // tool/tokens.py)')
    return FLOOR_LINE.sub(lambda _: line, current)


def accents_js(t):
    lines = [
        '// GENERATED by tool/tokens.py from design/tokens.json (accentPresets):',
        '// the accents offered, Periscope\'s own first, the same as the app\'s.',
        '// Edit that, then run `python3 tool/tokens.py`.',
        'export const ACCENTS = [',
    ]
    lines += [f"  ['{value.lower()}', '{name}']," for name, value in t['accentPresets']]
    lines += ['];', '']
    return '\n'.join(lines)


def motion_js(t):
    m = t['motion']
    lines = [
        '// GENERATED by tool/tokens.py from design/tokens.json (motion): the',
        '// durations (ms) and curves the CSS has as --tap ... --exit, for the',
        '// motion the console runs from script (lib/motion.js). Edit that, then',
        '// run `python3 tool/tokens.py`.',
        'export const MS = { ' + ', '.join(f'{k}: {m[k]}' for k in ('tap', 'quick', 'move', 'reveal', 'ping')) + ' };',
        'export const EASE = [' + ', '.join(str(v) for v in m['ease']) + '];',
        'export const EXIT = [' + ', '.join(str(v) for v in m['exit']) + '];',
        '',
    ]
    return '\n'.join(lines)


def main():
    t = json.loads(SOURCE.read_text(encoding='utf-8'))
    check = '--check' in sys.argv
    problems = contrast_failures(t) + preset_failures(t)
    outputs = {DART: dart_file(t), CSS: css_file(t), ACCENTS_JS: accents_js(t), MOTION_JS: motion_js(t)}
    viewer = VIEWER.read_text(encoding='utf-8')
    outputs[VIEWER] = floor_text(t, viewer_text(t, viewer), VIEWER)
    outputs[APPEARANCE] = floor_text(t, APPEARANCE.read_text(encoding='utf-8'), APPEARANCE)
    for path, text in outputs.items():
        if check:
            if not path.exists() or path.read_text(encoding='utf-8') != text:
                problems.append(f'{path.relative_to(ROOT)} is out of date: run python3 tool/tokens.py')
        else:
            path.write_text(text, encoding='utf-8', newline='\n')
    if problems:
        print('\n'.join(problems), file=sys.stderr)
        sys.exit(1)
    if not check:
        print('tokens written')


if __name__ == '__main__':
    main()
