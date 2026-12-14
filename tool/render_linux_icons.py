#!/usr/bin/env python3
"""Renders the Linux app icon (linux/packaging/*.svg) to PNGs for each size the icon
theme uses, into linux/packaging/icons/<size>.png. Run after changing the SVG.
Needs librsvg's Python bindings (gir1.2-rsvg-2.0, python3-cairo)."""
import pathlib

import cairo
import gi

gi.require_version('Rsvg', '2.0')
from gi.repository import Rsvg  # noqa: E402

SIZES = [16, 24, 32, 48, 64, 96, 128, 192, 256, 512]

root = pathlib.Path(__file__).resolve().parent.parent / 'linux' / 'packaging'
svg = Rsvg.Handle.new_from_file(str(root / 'io.github.puzzle4286svg.anki_gate.svg'))
out = root / 'icons'
out.mkdir(exist_ok=True)
for size in SIZES:
    surface = cairo.ImageSurface(cairo.FORMAT_ARGB32, size, size)
    ctx = cairo.Context(surface)
    rect = Rsvg.Rectangle()
    rect.x, rect.y, rect.width, rect.height = 0, 0, size, size
    svg.render_document(ctx, rect)
    surface.write_to_png(str(out / f'{size}.png'))
    print(f'icons/{size}.png')
