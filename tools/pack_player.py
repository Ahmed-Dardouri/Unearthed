#!/usr/bin/env python3
"""Rebuild `unearthed/assets/sprites/player/player.png` from the source pack.

Not a generator like gen_textures.py: the art is lotus_garden's, and the zip in
`devnotes/ASSETS/` is the only copy of it. This exists because that atlas is derived data and was
once deleted with the rest of `assets/` while only the zip survived — the ledger in
`devnotes/ASSETS/player.md` is the spec, and this is that spec made executable.

Frames are re-cut from the pack's own sheets and loose PNGs, then re-anchored: alpha bbox bottom to
cell bottom, bbox centre-x to cell centre-x. That removes the per-canvas drift and the baked jump
arc the pack ships with, which would otherwise move the knight twice (once here, once by the
controller's own physics). No pixels are recoloured. Rows and frame counts must match
`scripts/player_visuals.gd` ROWS.

    python3 tools/pack_player.py
"""
from __future__ import annotations

import io
import os
import sys
import zipfile

import numpy as np
from PIL import Image

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(HERE)
ZIP = os.path.join(ROOT, "devnotes", "ASSETS", "pixel_knight_source.zip")
OUT = os.path.join(ROOT, "unearthed", "assets", "sprites", "player", "player.png")
CELL = 64

## anim -> (row, frame count, fps, loop); the same table player_visuals.gd reads, in the same order.
ROWS = [
    ("idle", 0, ["war idle/war-idle2-%d.png" % i for i in range(1, 9)]),
    # The run sheet's nine cells in sheet order: the loose frames are named by pose family, not by
    # frame number, so sorting their filenames does not produce the cycle.
    ("run", 1, "@war run/war run spritesheet.png:9"),
    ("jump", 2, ["war jump/war-jump%d.png" % i for i in range(1, 8)]),
    ("fall", 3, ["war jump/war-jump%d.png" % i for i in range(8, 15)]),
    # The pack has no wall-cling frame, so the wall state borrows the planted idle stance.
    ("wall", 4, ["war idle/war-idle2-1.png"]),
    ("attack", 5, ["war attack/war-attack-a%d.png" % i for i in range(1, 9)]),
    ("death", 6, ["war death/war-death%d.png" % i for i in range(1, 12)]),
]


def sheet_cells(zf: zipfile.ZipFile, name: str, count: int) -> list[Image.Image]:
    """The pack's own spritesheets are the only source whose left-to-right order *is* the animation
    order, so cells are cut from their alpha columns rather than from a fixed pitch."""
    a = np.array(Image.open(io.BytesIO(zf.read(name))).convert("RGBA"))
    cols = (a[..., 3] > 0).any(0)
    runs, start = [], None
    for i, on in enumerate(cols):
        if on and start is None:
            start = i
        elif not on and start is not None:
            runs.append((start, i))
            start = None
    if start is not None:
        runs.append((start, len(cols)))
    rows = (a[..., 3] > 0).any(1)
    y0, y1 = int(np.argmax(rows)), int(len(rows) - np.argmax(rows[::-1]))
    if len(runs) < count:
        sys.exit("%s: %d frames found, %d wanted" % (name, len(runs), count))
    out = []
    for x0, x1 in runs[:count]:
        out.append(Image.fromarray(a[y0:y1, x0:x1]))
    return out


def reanchor(frame: Image.Image) -> Image.Image:
    """Body centred horizontally, feet on the cell bottom."""
    a = np.array(frame.convert("RGBA"))
    ys, xs = np.where(a[..., 3] > 0)
    if len(xs) == 0:
        sys.exit("empty source frame")
    box = a[ys.min():ys.max() + 1, xs.min():xs.max() + 1]
    cell = np.zeros((CELL, CELL, 4), "uint8")
    h, w = box.shape[:2]
    if h > CELL or w > CELL:
        sys.exit("frame %dx%d does not fit the %d cell" % (w, h, CELL))
    x = (CELL - w) // 2
    cell[CELL - h:CELL, x:x + w] = box
    return cell


def main() -> None:
    zf = zipfile.ZipFile(ZIP)
    rows = []
    for name, row, sources in ROWS:
        if isinstance(sources, str):
            path, _, n = sources[1:].partition(":")
            cells = sheet_cells(zf, path, int(n))
        else:
            cells = [Image.open(io.BytesIO(zf.read(p))).convert("RGBA") for p in sources]
        wide = max(c.width for c in cells)
        print("  row %d %-7s %2d frames, widest %d px" % (row, name, len(cells), wide))
        rows.append((row, [reanchor(c) for c in cells]))
    cols = max(len(c) for _, c in rows)
    atlas = np.zeros((len(ROWS) * CELL, cols * CELL, 4), "uint8")
    for row, cells in rows:
        for i, c in enumerate(cells):
            atlas[row * CELL:(row + 1) * CELL, i * CELL:(i + 1) * CELL] = c
    os.makedirs(os.path.dirname(OUT), exist_ok=True)
    Image.fromarray(atlas).save(OUT)
    print("  %s  %dx%d  %d regions" % (OUT, atlas.shape[1], atlas.shape[0],
                                       sum(len(c) for _, c in rows)))


if __name__ == "__main__":
    main()
