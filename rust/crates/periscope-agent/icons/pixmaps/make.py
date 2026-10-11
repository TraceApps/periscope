#!/usr/bin/env python3
"""The tray icons as ARGB32 pixels (network byte order), for panels that
don't find the named icons, and for Windows: from ../*.svg at 22, 44 and 64
pixels in the mark's own light color, and at 64 in graphite (NAME-64-dark)
for a light Windows taskbar.

    python3 make.py        (needs rsvg-convert and ImageMagick's magick)
"""
import subprocess, tempfile
from pathlib import Path

HERE = Path(__file__).resolve().parent
NAMES = ['periscope-agent', 'periscope-agent-active', 'periscope-agent-recording',
         'periscope-agent-asking', 'periscope-agent-offline']
LIGHT, DARK = '#eceae4', '#16181c'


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
    assert LIGHT in svg, f'{name}.svg: expected the mark in {LIGHT}'
    for size in (22, 44, 64):
        argb(svg, size, HERE / f'{name}-{size}.argb')
    argb(svg.replace(LIGHT, DARK), 64, HERE / f'{name}-64-dark.argb')
print('pixmaps written')
