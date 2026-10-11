#!/usr/bin/env python3
"""The tray icons as ARGB32 pixels (network byte order), for panels that
don't find the named icons, and for Windows: from ../*.svg at 22, 44 and 64
pixels in brass (it reads on light and dark panels), and at 64 light
(NAME-64-light) and graphite (NAME-64-dark) for a dark or light Windows
taskbar.

    python3 make.py        (needs rsvg-convert and ImageMagick's magick)
"""
import subprocess, tempfile
from pathlib import Path

HERE = Path(__file__).resolve().parent
NAMES = ['periscope-agent', 'periscope-agent-active', 'periscope-agent-recording',
         'periscope-agent-asking', 'periscope-agent-offline']
BRASS, LIGHT, DARK = '#e2b451', '#eceae4', '#16181c'


def argb(svg_text, size, out):
    with tempfile.TemporaryDirectory() as tmp:
        src, png, raw = Path(tmp, 'i.svg'), Path(tmp, 'i.png'), Path(tmp, 'i.rgba')
        src.write_text(svg_text)
        subprocess.run(['rsvg-convert', '-w', str(size), '-h', str(size), str(src), '-o', str(png)], check=True)
        subprocess.run(['magick', str(png), '-depth', '8', f'RGBA:{raw}'], check=True)
        rgba = raw.read_bytes()
    out.write_bytes(b''.join(bytes((rgba[i + 3], rgba[i], rgba[i + 1], rgba[i + 2]))
                             for i in range(0, len(rgba), 4)))


for name in NAMES:
    svg = (HERE.parent / f'{name}.svg').read_text()
    # Only the mark's own color: the dot keeps its (the asking dot is brass too).
    mark = f'.ColorScheme-Text {{ color: {BRASS}; }}'
    assert mark in svg, f'{name}.svg: expected the mark in {BRASS}'
    for size in (22, 44, 64):
        argb(svg, size, HERE / f'{name}-{size}.argb')
    argb(svg.replace(mark, mark.replace(BRASS, LIGHT)), 64, HERE / f'{name}-64-light.argb')
    argb(svg.replace(mark, mark.replace(BRASS, DARK)), 64, HERE / f'{name}-64-dark.argb')
print('pixmaps written')
