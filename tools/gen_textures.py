#!/usr/bin/env python3
"""Source for every world and enemy texture in `unearthed/assets/` (the player is still the
downloaded pack — see devnotes/ASSETS/player.md).

    python3 tools/gen_textures.py [--only surfaces,atlas_props,atlas_crawler]

Why generated: `devnotes/IMPLEMENTATION.md` §Art planned on free packs, but every candidate pack
is pixel art and the look has moved off pixel art. Painting these by hand is an artist's day;
fBm + painted passes is a script — reproducible, tweakable, CC0 by construction. Also emitted:
`unearthed/scripts/asset_regions.gd`, the same region table this script drew, so the GDScript
side reads coordinates it cannot drift from.

Two output kinds, because a tiled surface and a point sprite need different handling:
  * `assets/textures/*.png` — standalone, seamless. Godot's `texture_repeat` wraps a whole
    texture, so anything that tiles across arbitrary geometry (wall, backdrop, parallax bands)
    must be its own file; an atlas region cannot tile without a seam.
  * `assets/atlas/*.png` — regions for point sprites (props, enemy frames), addressed through
    AtlasTexture at a fixed rect.

Conventions the consumers rely on:
  * surfaces tile seamlessly in x and y (the fBm lattices wrap; strata run whole cycles; near-edge
    speckle is drawn on both sides of the seam).
  * `ledge.png` carries its own worn lip in the top rows and a dark underside in the bottom rows,
    so it can cap a thin platform with no extra geometry. It tiles in x only.
  * crawler cells: facing right, feet on the cell bottom, body on the cell centre line — the same
    contract `player.png` already keeps, so one flip rule serves both.
"""
from __future__ import annotations

import argparse
import math
import os
import random

import numpy as np
from PIL import Image, ImageDraw, ImageFilter

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
TEX = os.path.join(ROOT, "unearthed", "assets", "textures")
ATL = os.path.join(ROOT, "unearthed", "assets", "atlas")
REGIONS_GD = os.path.join(ROOT, "unearthed", "scripts", "asset_regions.gd")

# ------------------------------------------------------------------ palette
# Cool stone, warm torchlight, teal bio-glow: the three light sources the game already names
# (helmet cone, torches, bioluminescence) stay the only warm/saturated things on screen.
INK = (11, 11, 19)
ROCK_D, ROCK_M, ROCK_L, ROCK_HI = (26, 25, 40), (58, 56, 78), (104, 100, 128), (150, 146, 172)
LIP = (141, 132, 156)
MOSS = (56, 96, 74)
SPORE = (116, 232, 205)
SPORE_2 = (152, 122, 228)
SHELL_D, SHELL_M, SHELL_L = (30, 34, 44), (62, 74, 82), (108, 124, 128)
CHITIN = (22, 24, 30)
BG_FAR, BG_MID = (15, 16, 28), (24, 26, 44)
AMBER = (255, 176, 92)


def lerp(a, b, t):
    return tuple(int(round(a[i] + (b[i] - a[i]) * t)) for i in range(3))


def rgba(c, a=255):
    return (int(c[0]), int(c[1]), int(c[2]), int(a))


# ------------------------------------------------------------------ value noise
def value_noise(shape, cell, seed, octaves=1, gain=0.5):
    """Seamless fBm value noise, float32 in [0,1], shaped like `shape`.

    `cell` is the first octave's lattice cell in pixels; each later octave halves it. Lattice
    indices wrap, so every octave tiles at the image size — which is what lets a surface texture
    be repeated across a wall with no visible seam.
    """
    h, w = shape
    rng = np.random.default_rng(seed)
    acc = np.zeros((h, w), dtype="float32")
    amp, norm = 1.0, 0.0
    for o in range(octaves):
        c = max(2.0, cell / (2 ** o))
        gx, gy = max(2, round(w / c)), max(2, round(h / c))
        lat = rng.random((gy, gx)).astype("float32")
        xs = (np.arange(w, dtype="float32") * (gx / w)).reshape(1, w)
        ys = (np.arange(h, dtype="float32") * (gy / h)).reshape(h, 1)
        x0, y0 = np.floor(xs).astype(int), np.floor(ys).astype(int)
        fx, fy = xs - x0, ys - y0
        x0, y0, x1, y1 = x0 % gx, y0 % gy, (x0 + 1) % gx, (y0 + 1) % gy
        sx, sy = fx * fx * (3 - 2 * fx), fy * fy * (3 - 2 * fy)
        g = lambda ya, xa: lat[np.ix_(ya.ravel(), xa.ravel())].reshape(h, w)
        acc += amp * (g(y0, x0) * (1 - sx) * (1 - sy) + g(y0, x1) * sx * (1 - sy)
                      + g(y1, x0) * (1 - sx) * sy + g(y1, x1) * sx * sy)
        norm += amp
        amp *= gain
    return acc / norm


def tone(n, dark, base, light):
    """Map a [0,1] field onto a three-stop colour ramp (float32 RGB in [0,1])."""
    lo, mid, up = (np.array(c, "float32") / 255 for c in (dark, base, light))
    t = np.clip((n - 0.30) / 0.44, 0, 1)[..., None]
    return np.where(t < 0.5, lo + (mid - lo) * t * 2, mid + (up - mid) * (t - 0.5) * 2)


def img_from(col):
    return Image.fromarray((np.clip(col, 0, 1) * 255).astype("uint8"), "RGB").convert("RGBA")


def gray(v):
    return Image.fromarray((np.clip(v, 0, 1) * 255).astype("uint8"), "L")


def wraps(p, size, r):
    """Draw offsets that also put a dot at `p` across a wrapping seam."""
    return [0, size] if p < r else ([0, -size] if p > size - r else [0])


def ink(img, mask, color=INK):
    """Paint a float [0,1] mask over `img` in `color`; the mask is the alpha."""
    layer = Image.new("RGBA", img.size, rgba(color, 0))
    layer.putalpha(gray(mask))
    img.alpha_composite(layer)


# ------------------------------------------------------------------ painting helpers
_GLOW = {}


def glow_kernel(radius, soft):
    """A radial falloff, cached: `exp(-k r^2)` in unit-radius space. A blurred disc is uniform
    across its own centre, which is what made early glows read as flat squares."""
    key = (max(2, int(radius)), round(soft, 2))
    if key not in _GLOW:
        r, d = key[0], key[0] * 2 + 2
        yy, xx = np.mgrid[0:d, 0:d].astype("float32")
        q = ((xx - d / 2) ** 2 + (yy - d / 2) ** 2) / (r * r)
        k = 2.2 / max(0.25, soft * soft)          # soft > 1: a wide halo; < 1: a tight bead
        # The taper drives alpha to exactly 0 at the patch's own edge, which is what stops a
        # glow from showing the rectangular boundary of the region it was painted into.
        taper = np.clip(1 - np.sqrt(q), 0, 1) ** 1.6
        _GLOW[key] = gray(np.exp(-q * k) * taper)
    return _GLOW[key]


def add_glow(img, cx, cy, radius, color, strength=1.0, soft=1.0):
    """Stamp a soft radial blob. Reads as emitted light against dark stone."""
    m = glow_kernel(radius, soft)
    if strength < 1.0:
        m = m.point(lambda v: int(v * strength))
    patch = Image.new("RGBA", m.size, rgba(color))
    patch.putalpha(m)
    img.alpha_composite(patch, (int(cx - m.width / 2), int(cy - m.height / 2)))


def smooth_loop(cx, cy, rx, ry, wob, seed, n=56):
    """An organic closed loop: radius modulated by two incommensurate sines."""
    k1, k2 = np.random.default_rng(seed).random(2) * 6.283
    pts = []
    for i in range(n):
        t = 2 * math.pi * i / n
        r = 1 + wob * (0.6 * math.sin(3 * t + k1) + 0.4 * math.sin(5 * t + k2))
        pts.append((cx + rx * r * math.cos(t), cy + ry * r * math.sin(t)))
    return pts


# ------------------------------------------------------------------ surfaces
def masonry(w, h, seed, bh=64, widths=(128, 256, 64), base=ROCK_M, dark=ROCK_D, light=ROCK_L,
            mortar=(8, 8, 13), lip=0, moss=0.0, grain=0.10, weight=0.12, chips=1.0,
            joint=3, lit=0.5):
    """Laid stone: courses of blocks with staggered joints, one block tone each, lit on top and
    shaded below, sunk into dark mortar. This is what makes a surface read as a built wall rather
    than as noise, and it is the shape the eye expects from worked cavern masonry.

    Tileable by construction: every width in `widths` divides `w` and every course offset is a
    multiple of the block height, so joints line up across the seam. `lip` rows of worn capstone
    along the top break y-tiling on purpose — only `ledge.png` asks for it.
    """
    rng = random.Random(seed)
    img = Image.new("RGBA", (w, h), rgba(mortar))
    d = ImageDraw.Draw(img)
    fine = value_noise((h, w), max(3.0, bh / 5), seed + 31, octaves=2)
    for r in range(int(h / bh)):
        y0 = r * bh
        x = -max(widths) + rng.choice([0, bh // 2, bh])  # stagger the joints between courses
        while x < w + max(widths):
            bw = rng.choice(widths)
            x1, y1 = x + bw, y0 + bh
            j = 2  # corner jitter: joints are hand-laid, not machine-cut
            pts = [(x + joint + rng.uniform(-j, j), y0 + joint + rng.uniform(-j, j)),
                   (x1 - joint + rng.uniform(-j, j), y0 + joint + rng.uniform(-j, j)),
                   (x1 - joint + rng.uniform(-j, j), y1 - joint + rng.uniform(-j, j)),
                   (x - joint + rng.uniform(-j, j), y1 - joint + rng.uniform(-j, j))]
            col = lerp(dark, base, 0.55 + 0.45 * rng.random())
            col = lerp(col, light, 0.35 * max(0.0, rng.random() - 0.6))
            if moss and rng.random() < moss:
                col = lerp(col, MOSS, rng.uniform(0.3, 0.7))
            d.polygon(pts, fill=rgba(col))
            d.line([pts[3], pts[2]], fill=rgba(lerp(col, INK, 0.45), 200), width=2)     # shaded under-edge
            d.line([pts[0], pts[1]], fill=rgba(lerp(col, ROCK_HI, lit), 190), width=2)  # lit top edge
            d.line([pts[0], pts[3]], fill=rgba(lerp(col, ROCK_HI, lit * 0.5), 120), width=1)
            for _ in range(int(chips * bw * bh / 5000)):  # chipped corners and pitting
                cx, cy = rng.uniform(x + 4, x1 - 4), rng.uniform(y0 + 4, y1 - 4)
                rr = rng.uniform(1.5, 4.5)
                d.ellipse([cx - rr, cy - rr, cx + rr, cy + rr], fill=rgba(lerp(col, dark, 0.75), 130))
                d.arc([cx - rr, cy - rr, cx + rr, cy + rr], 200, 330, fill=rgba(light, 70), width=1)
            x = x1
    arr = np.array(img, "float32") / 255
    arr *= (1 - grain * 0.5) + grain * fine[..., None]      # grain *inside* the stone, not over it
    if weight:
        arr *= (1 - weight * (np.arange(h) / h) ** 1.6)[:, None, None]
    img = Image.fromarray((np.clip(arr, 0, 1) * 255).astype("uint8"), "RGBA")
    if lip:
        d = ImageDraw.Draw(img)
        d.rectangle([0, 0, w, lip], fill=rgba(LIP))
        d.line([0, lip, w, lip], fill=rgba(INK, 200), width=2)
        for x in range(0, w, 3):  # chipped catch-light along the very edge
            d.point((x, (x // 3) % 2), fill=rgba(ROCK_HI, 150))
    return img


def surf_wall():
    return masonry(1024, 1024, 11)


def surf_backgr():
    """The wall behind the wall: bigger blocks, no lit edges, half the contrast — it should sit
    behind the player without competing for attention."""
    return masonry(1024, 1024, 5, bh=128, widths=(256, 512, 128),
                   base=lerp(ROCK_M, BG_FAR, 0.35), dark=lerp(ROCK_D, BG_FAR, 0.4),
                   light=lerp(ROCK_L, BG_FAR, 0.45), mortar=(7, 7, 12), weight=0.2,
                   chips=0.5, lit=0.3, moss=0.12)


def surf_ledge():
    """Walkable top: a worn capstone lip, moss in the joints, and a broken underside silhouette so
    a ledge end is not a clean rectangle."""
    img = masonry(1024, 256, 23, bh=64, lip=12, moss=0.45, weight=0.2)
    d = ImageDraw.Draw(img)
    d.rectangle([0, 232, 1024, 256], fill=rgba(lerp(ROCK_D, INK, 0.6)))  # underside in shadow
    d.line([0, 232, 1024, 232], fill=rgba(INK, 220), width=2)
    for x in range(0, 1024, 8):
        h = int(6 + 12 * value_noise((1, 1), 1, x)[0, 0] + 6 * abs(math.sin(x / 23)))
        d.rectangle([x, 256 - h, x + 8, 256], fill=rgba(lerp(ROCK_D, INK, 0.75)))
    return img


def surf_spires():
    """Mid parallax: a silhouetted ridge with stalactites hanging off its top. Tiles in x, and it
    is transparent above the ridge — an opaque band here hides the backdrop behind it and the
    whole depth stack collapses into one flat wash."""
    w, h, seed = 1024, 512, 17
    # A sum of harmonics, not value noise: the band tiles in x, and aperiodic noise jumps at every
    # seam. Integer harmonics of 2*pi/w are periodic over w exactly.
    ph = np.linspace(0, 2 * math.pi, w, dtype="float32")
    rng0 = random.Random(seed)
    ridge = np.zeros(w, "float32")
    for k, amp in ((1, 0.30), (2, 0.22), (3, 0.16), (5, 0.10), (9, 0.06)):
        ridge += (amp * np.sin(k * ph + rng0.uniform(0, 2 * math.pi))).astype("float32")
    ridge = np.clip(0.5 + 0.55 * (ridge - ridge.min()) / max(1e-6, ridge.max() - ridge.min()),
                    0, 1)
    img = Image.new("RGBA", (w, h), rgba(INK, 0))   # open sky above the ridge, not a flat fill
    d = ImageDraw.Draw(img)
    teeth = h - (ridge ** 2 * h * 0.6)
    ridge_pts = [(x, teeth[x]) for x in range(w)] + [(w - 1, h), (0, h)]
    rng = random.Random(seed)
    for _ in range(16):  # fangs hanging from the band's top, wrapped so the seam closes
        cx = rng.randrange(w)
        ww, ln = rng.uniform(w * 0.008, w * 0.03), rng.uniform(h * 0.08, h * 0.42)
        for off in (cx, cx - w, cx + w):
            d.polygon([(off - ww, -1), (off + ww, -1), (off, ln)],
                      fill=rgba(lerp(BG_MID, INK, 0.5)))
    d.polygon(ridge_pts, fill=rgba(lerp(BG_MID, BG_FAR, 0.45)))
    # a rim light along the ridge, one pixel of it: enough to separate the band from the sky
    d.line([(x, teeth[x]) for x in range(0, w, 4)],
           fill=rgba(lerp(BG_MID, ROCK_L, 0.35), 120), width=3)
    return img


def surf_cone():
    """Light2D cone for the helmet lamp (M1): soft edges, fading with distance. Rotate the light."""
    size = 256
    m = Image.new("L", (size, size), 0)
    d = ImageDraw.Draw(m)
    cx, spread = size / 2, size * 0.46
    d.polygon([(cx, size * 0.04), (cx - spread, size * 0.99), (cx + spread, size * 0.99)], fill=255)
    m = m.filter(ImageFilter.GaussianBlur(size * 0.05))
    # Bright at the lamp, then gone before the rectangle's end: a cone still at full alpha on its
    # last row terminates in a hard line across the wall, which reads as a fault, not as a light.
    t = np.linspace(0, 1, size, dtype="float32")[:, None]
    fade = (1 - t) ** 0.9 * np.clip(t / 0.05, 0, 1)   # ramp in over the first 5% (the lamp itself)
    a = np.array(m, "float32") / 255 * fade
    out = Image.new("RGBA", (size, size), (255, 255, 255, 0))
    out.putalpha(gray(a))
    return out


def surf_void():
    """Nothing-but-depth: what shows through a hole. Near-black, faint vertical drop."""
    h = 256
    col = np.zeros((h, 64, 3), "float32") + np.array((0.03, 0.033, 0.06), "float32")
    col *= (1 - 0.6 * (np.arange(h) / h) ** 2)[:, None, None]
    return img_from(col)


def tex_vignette(size=512):
    """HUD vignette: clear centre, inked corners. Keeps the eye on the player."""
    yy, xx = np.mgrid[0:size, 0:size].astype("float32")
    r = np.sqrt(((xx - size / 2) / (size / 2)) ** 2 + ((yy - size / 2) / (size / 2)) ** 2)
    out = Image.new("RGBA", (size, size), rgba(INK, 0))
    out.putalpha(gray(np.clip((r - 0.5) / 0.55, 0, 1) ** 1.7 * 0.8))
    return out


def tex_glow(size, color, core=None, soft=1.6):
    img = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    add_glow(img, size / 2, size / 2, size / 2 - 2, color, 1.0, soft)
    if core:
        ImageDraw.Draw(img).ellipse([size * .44, size * .44, size * .56, size * .56],
                                    fill=rgba(core))
    return img


# ------------------------------------------------------------------ props (atlas regions)
def prop_crystal(w, h, seed):
    """Clustered prisms: a lit facet, a shaded facet, a bright core ridge, glow at the tip."""
    img = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    rng = random.Random(seed)
    for i in range(4):
        bx = w * (0.18 + 0.21 * i) + rng.uniform(-3, 3)
        tall = h * rng.uniform(0.42, 0.95)
        ww = w * rng.uniform(0.09, 0.15)
        tip = (bx + rng.uniform(-ww * 0.5, ww * 0.5), h - tall)
        quad = [(bx - ww, h), (bx - ww * 0.72, tip[1] + tall * 0.22), tip,
                (bx + ww * 0.78, tip[1] + tall * 0.3), (bx + ww, h)]
        d.polygon(quad, fill=rgba(lerp(SPORE, SHELL_D, 0.72), 245))
        d.polygon([quad[0], quad[1], tip, (bx, h)],
                  fill=rgba(lerp(SPORE, (255, 255, 255), 0.30), 225))
        d.line(quad + [quad[0]], fill=rgba(lerp(SPORE, BG_FAR, 0.25), 235), width=2)
        d.line([tip, (bx, h)], fill=rgba((235, 255, 250), 190), width=2)
        add_glow(img, bx, tip[1] + tall * 0.3, tall * 0.26, SPORE, 0.3, soft=1.4)
    return img


def prop_shroom(w, h, seed):
    img = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    for i, (cx, cy, rx, ry) in enumerate(
            [(w * 0.5, h * 0.4, w * 0.34, h * 0.28), (w * 0.22, h * 0.6, w * 0.17, h * 0.14),
             (w * 0.8, h * 0.64, w * 0.13, h * 0.11)]):
        d.polygon([(cx - rx * 0.13, h), (cx + rx * 0.13, h), (cx + rx * 0.08, cy + ry * 0.4),
                   (cx - rx * 0.08, cy + ry * 0.4)], fill=rgba(lerp(SPORE_2, BG_FAR, 0.55)))
        d.pieslice([cx - rx, cy - ry, cx + rx, cy + ry * 1.1], 180, 360,
                   fill=rgba(lerp(SPORE_2, SHELL_D, 0.45)))              # dome, flat side down
        d.chord([cx - rx * 0.94, cy + ry * 0.15, cx + rx * 0.94, cy + ry * 1.5], 0, 180,
                fill=rgba(lerp(SPORE, BG_FAR, 0.4), 215))                # glowing gills
        d.arc([cx - rx, cy - ry, cx + rx, cy + ry * 0.6], 205, 335, fill=rgba(ROCK_HI, 110),
              width=3)
        add_glow(img, cx, cy + ry * 0.9, rx * 0.8, SPORE, 0.3, soft=1.4)
    return img


def prop_rubble(w, h, seed):
    img = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    rng = random.Random(seed)
    for _ in range(10):
        cx, cy = rng.uniform(12, w - 12), rng.uniform(h * 0.3, h - 8)
        r = rng.uniform(7, 20)
        pts = smooth_loop(cx, cy, r, r * rng.uniform(0.5, 0.85), 0.35, rng.randrange(9999))
        d.ellipse([cx - r * 1.1, cy + r * 0.45, cx + r * 1.1, cy + r], fill=rgba(INK, 90))
        d.polygon(pts, fill=rgba(lerp(ROCK_M, ROCK_D, rng.random())))
        d.line(pts + [pts[0]], fill=rgba(INK, 210), width=2, joint="curve")
        d.line([pts[i] for i in (0, 8, 16)], fill=rgba(ROCK_L, 90), width=2)  # a lit facet
    return img


def prop_torch(w, h, seed):
    img = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    d.polygon([(w * 0.43, h), (w * 0.57, h), (w * 0.54, h * 0.46), (w * 0.46, h * 0.46)],
              fill=rgba(lerp(SHELL_D, INK, 0.4)))
    d.ellipse([w * 0.34, h * 0.4, w * 0.66, h * 0.54], fill=rgba(lerp(ROCK_M, INK, 0.3)))
    add_glow(img, w * 0.5, h * 0.32, w * 0.44, AMBER, 0.7, soft=1.3)
    d.polygon([(w * 0.5, h * 0.08), (w * 0.68, h * 0.42), (w * 0.5, h * 0.56), (w * 0.32, h * 0.42)],
              fill=rgba(AMBER, 245))
    d.polygon([(w * 0.5, h * 0.2), (w * 0.6, h * 0.4), (w * 0.5, h * 0.5), (w * 0.4, h * 0.4)],
              fill=rgba((255, 244, 205), 245))
    return img


def prop_vine(w, h, seed):
    img = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    rng = random.Random(seed)
    for k in range(3):
        x0 = w * (0.2 + 0.3 * k)
        sway = rng.uniform(-w * 0.2, w * 0.2)
        long = rng.uniform(0.7, 1.0)
        pts = [((1 - t) ** 2 * x0 + 2 * (1 - t) * t * (x0 + sway) + t ** 2 * (x0 - sway * 0.7),
                h * 0.02 + t * h * 0.96 * long) for t in (i / 24 for i in range(25))]
        d.line(pts, fill=rgba(lerp(MOSS, BG_FAR, 0.45)), width=3)
        d.line([(p[0] - 1, p[1]) for p in pts], fill=rgba(MOSS, 120), width=1)
        for i in (5, 12, 19, 23):  # leaf pair + glowing node
            px, py = pts[i]
            d.ellipse([px - 7, py - 2, px + 1, py + 2], fill=rgba(lerp(MOSS, ROCK_D, 0.25)))
            d.ellipse([px - 1, py - 2, px + 7, py + 2], fill=rgba(lerp(MOSS, ROCK_D, 0.45)))
            add_glow(img, px, py, 5, SPORE, 0.55, soft=0.8)
            d.ellipse([px - 2, py - 2, px + 2, py + 2], fill=rgba(SPORE))
    return img


def prop_spikes(w, h, seed):
    """Pit hazard: crystal spikes in a cracked socket, lit at the tips. Sits at the bottom of a hole,
    so it reads as the reason the hole is there."""
    rng = random.Random(seed)
    img = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    d.ellipse([w * 0.05, h * 0.72, w * 0.95, h], fill=rgba(lerp(ROCK_D, INK, 0.6)))
    for i in range(6):
        bx = w * (0.1 + 0.16 * i) + rng.uniform(-3, 3)
        tall = h * rng.uniform(0.5, 1.0)
        ww = w * rng.uniform(0.04, 0.07)
        tip = (bx + rng.uniform(-ww, ww), h - tall)
        quad = [(bx - ww, h), (bx - ww * 0.6, tip[1] + tall * 0.25), tip,
                (bx + ww * 0.7, tip[1] + tall * 0.35), (bx + ww, h)]
        d.polygon(quad, fill=rgba(lerp((150, 60, 62), ROCK_D, 0.55)))
        d.polygon([quad[0], quad[1], tip, (bx, h)], fill=rgba((196, 96, 84), 215))
        d.line(quad + [quad[0]], fill=rgba(lerp((90, 24, 30), INK, 0.4), 235), width=2)
        add_glow(img, bx, tip[1], ww * 3.2, (255, 120, 90), 0.5, soft=1.2)
    d.line([0, h - 3, w, h - 3], fill=rgba(INK, 200), width=3)
    return img


def prop_pillar(w, h, seed):
    """Broken column: reads as scale, and hides a wall seam behind it. Lit on its left third,
    fluted, jointed into drums, snapped at the top."""
    n = value_noise((h, w), 34, seed, octaves=3)
    ramp = np.linspace(1.25, 0.55, w, dtype="float32")[None, :, None]   # light from the left
    col = tone(n, ROCK_D, ROCK_M, ROCK_L) * ramp
    img = img_from(col)
    d = ImageDraw.Draw(img)
    for cx in (w * 0.3, w * 0.72):  # flutes: a shadow line and its catch-light
        d.line([cx, 0, cx, h], fill=rgba(INK, 140), width=4)
        d.line([cx + 4, 0, cx + 4, h], fill=rgba(ROCK_L, 80), width=2)
    for seg in range(4):  # drum joints
        yy = h * (0.18 + 0.22 * seg)
        d.line([0, yy, w, yy + 4], fill=rgba(INK, 180), width=4)
        d.line([0, yy + 4, w, yy + 5], fill=rgba(ROCK_L, 60), width=1)
    d.polygon([(0, 0), (w, 0), (w * 0.72, h * 0.08), (w * 0.2, h * 0.03)], fill=rgba(BG_FAR, 255))
    d.line([(0, 0), (w * 0.2, h * 0.03), (w * 0.72, h * 0.08), (w, 0)],
           fill=rgba(ROCK_HI, 160), width=2)                       # the fresh break catches light
    d.rectangle([0, 0, w - 1, h - 1], outline=rgba(INK, 140), width=3)
    return img


def prop_dummy(w, h, seed):
    """Training post: a scarred plank hung from a bent iron arm on a bolted post, chalked ring and
    a lit bullseye. Reads as gear someone installed, not as scenery."""
    rng = random.Random(seed)
    img = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    px = w * 0.28                                   # the upright
    d.rectangle([px - w * 0.05, h * 0.1, px + w * 0.05, h * 0.94], fill=rgba(lerp(SHELL_D, INK, 0.25)))
    d.line([px - w * 0.05, h * 0.1, px - w * 0.05, h * 0.94], fill=rgba(SHELL_M, 150), width=2)
    d.rectangle([px - w * 0.11, h * 0.9, px + w * 0.11, h], fill=rgba(lerp(ROCK_M, INK, 0.35)))
    for by in (h * 0.93, h * 0.97):                 # base bolts
        d.ellipse([px - w * 0.075 - 2, by - 2, px - w * 0.075 + 2, by + 2], fill=rgba(ROCK_L))
        d.ellipse([px + w * 0.075 - 2, by - 2, px + w * 0.075 + 2, by + 2], fill=rgba(ROCK_L))
    arm = [(px, h * 0.12), (px + w * 0.2, h * 0.09), (px + w * 0.26, h * 0.16)]
    d.line(arm, fill=rgba(CHITIN), width=6, joint="curve")
    cx, cy, rx, ry = arm[2][0] + w * 0.02, h * 0.52, w * 0.2, h * 0.24
    d.line([arm[2], (cx, cy - ry)], fill=rgba(lerp(MOSS, BG_FAR, 0.3)), width=4)   # the sling
    body = smooth_loop(cx, cy, rx, ry, 0.14, seed + 2)
    d.polygon(body, fill=rgba(lerp((98, 68, 54), SHELL_D, 0.4)))
    d.line(body + [body[0]], fill=rgba(INK, 225), width=3, joint="curve")
    d.arc([cx - rx, cy - ry, cx + rx, cy + ry], 205, 330, fill=rgba((176, 132, 100), 140), width=4)
    for rr, col in [(1.0, rgba((214, 206, 196), 190)), (0.6, rgba((214, 206, 196), 150)),
                    (0.24, rgba(SPORE, 245))]:      # chalked ring, then the lit centre
        d.ellipse([cx - rx * rr, cy - ry * rr, cx + rx * rr, cy + ry * rr], outline=col, width=3)
    add_glow(img, cx, cy, rx * 0.3, SPORE, 0.8, soft=0.7)
    for _ in range(9):                              # practice scars
        a = rng.uniform(0, 6.283)
        r0 = rng.uniform(0.3, 0.95)
        sx, sy = cx + math.cos(a) * rx * r0, cy + math.sin(a) * ry * r0
        d.line([sx, sy, sx + rng.uniform(-6, 6), sy + rng.uniform(-9, 9)],
               fill=rgba(lerp(INK, (200, 190, 180), 0.35), 170), width=2)
    return img


def tile_variant(S, base, dark, light, lip, seed):
    """One flagstone: mottled surface, lit top edge, shaded bottom edge, a dark joint at the
    right and bottom of the cell. The backdrop layer picks variants by cell hash, so they differ
    in tone and detail only — never silhouette — and read as one continuous floor."""
    n = value_noise((S, S), 20, seed, octaves=3)
    fine = value_noise((S, S), 4, seed + 13, octaves=2)
    ramp = 0.82 + 0.36 * (1 - np.arange(S) / S).reshape(S, 1)   # lit at the top of the flagstone
    col = tone((n * 0.75 + fine * 0.25) * ramp, dark, base, light)
    img = img_from(col)
    d = ImageDraw.Draw(img)
    rng = random.Random(seed)
    for _ in range(5):  # pitting
        px, py = rng.uniform(0, S), rng.uniform(4, S)
        r = rng.uniform(1.5, 4)
        d.ellipse([px - r, py - r, px + r, py + r], fill=rgba(dark, 110))
        d.arc([px - r, py - r, px + r, py + r], 200, 330, fill=rgba(light, 80), width=1)
    if lip:  # a mossy lip reads as growth along the joint, which is where it would actually be
        d.rectangle([0, 0, S, 2], fill=rgba(lip))
    d.line([0, S - 1, S, S - 1], fill=rgba(INK, 190), width=2)   # joint: what makes it read as
    d.line([S - 1, 0, S - 1, S], fill=rgba(INK, 150), width=2)   # paving rather than as noise
    d.line([0, 0, S, 0], fill=rgba(ROCK_HI, 70), width=1)
    return img


# ------------------------------------------------------------------ crawler
def crawler(cell, phase=0.0, breath=0.0, walk=True):
    """One 128 px cell of the cave crawler: five near-side legs in a stance/swing cycle, a plated
    shell over a glowing gut, a three-eye cluster, two swaying antennae. Facing right, feet on the
    cell bottom, body on the cell centre line (the player atlas's contract, so one flip rule)."""
    img = Image.new("RGBA", (cell, cell), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    S = cell / 128.0
    ground = cell - 3 * S
    cx = cell * 0.5
    cy = cell - 40 * S - breath * 2.5 * S
    rx, ry = 31 * S, 22 * S

    def leg(i, side):
        """hip -> knee -> foot. The knee is lifted well clear of the line so the bend reads."""
        t = (phase + i * 0.2 * side) % 1.0
        hx, hy = cx + (i - 2) * 11 * S, cy + ry * 0.55
        if not walk:  # resting: legs planted; only the breath moves
            return [(hx, hy), (hx + 13 * S * side, hy + (ground - hy) * 0.35),
                    (hx + 5 * S * side, ground)]
        swing, u = t < 0.4, (t / 0.4 if t < 0.4 else (t - 0.4) / 0.6)
        fx = hx + math.sin(math.pi * u) * 17 * S * side * (1 if swing else -0.55)
        fy = ground - (math.sin(math.pi * u) * 10 * S if swing else 0)
        return [(hx, hy), (hx + (fx - hx) * 0.45 + 12 * S * side, min(hy, fy) - 17 * S), (fx, fy)]

    for i in range(4):  # far-side legs, recessed behind the body
        d.line(leg(i, -1), fill=rgba(lerp(CHITIN, BG_FAR, 0.55)), width=max(3, int(5 * S)),
               joint="curve")
    for i in range(5):  # near-side legs: femur, tibia, foot pad
        pts = leg(i, 1)
        d.line(pts, fill=rgba(CHITIN), width=max(3, int(7 * S)), joint="curve")
        d.line([pts[0], pts[1]], fill=rgba(lerp(CHITIN, SHELL_L, 0.45), 150),
               width=max(1, int(3 * S)))
        d.line([pts[1], pts[2]], fill=rgba(lerp(CHITIN, SHELL_L, 0.3), 130),
               width=max(1, int(2 * S)))
        fx, fy = pts[2]
        d.ellipse([fx - 4 * S, fy - 2.5 * S, fx + 4 * S, fy + 2.5 * S], fill=rgba(CHITIN))

    shell = smooth_loop(cx, cy, rx, ry, 0.1, 4)
    d.polygon(shell, fill=rgba(SHELL_D))
    d.line(shell + [shell[0]], fill=rgba(INK, 235), width=max(2, int(2.5 * S)), joint="curve")
    d.line([p for p in shell if p[1] < cy], fill=rgba(SHELL_L, 160), width=max(2, int(3 * S)))
    for sc in (0.74, 0.5, 0.26):  # plate seams
        d.arc([cx - rx * sc, cy - ry * sc, cx + rx * sc, cy + ry * sc], 200, 340,
              fill=rgba(lerp(SHELL_M, INK, 0.25), 220), width=max(2, int(2 * S)))
    add_glow(img, cx, cy + ry * 0.85, rx * 0.55, SPORE, 0.3, soft=1.1)

    hx, hy = cx + rx * 0.92, cy + ry * 0.2
    d.ellipse([hx - 10 * S, hy - 8.5 * S, hx + 10 * S, hy + 8.5 * S], fill=rgba(lerp(SHELL_M, INK, 0.3)),
              outline=rgba(INK))
    d.arc([hx - 10 * S, hy - 8.5 * S, hx + 10 * S, hy + 8.5 * S], 200, 320,
          fill=rgba(SHELL_L, 130), width=max(2, int(2 * S)))
    for ex, ey in ((2, -3.5), (6.5, -1.5), (3.5, 2.5)):  # tight beads, not one bright blob
        px, py = hx + ex * S, hy + ey * S
        d.ellipse([px - 2 * S, py - 2 * S, px + 2 * S, py + 2 * S], fill=rgba(SPORE))
        add_glow(img, px, py, 4 * S, SPORE, 0.65, soft=0.6)
    for k, (bx, by) in enumerate(((5, -6), (0, -8))):  # antennae: whip-curved and tapering
        sway = math.sin(phase * math.tau + k * 1.7) * 6 * S if walk else breath * 5 * S
        seg = [(hx + (bx + 3 + 20 * t + sway * t * t) * S, hy + (by - 10 * t + 4 * t * t) * S)
               for t in (n / 5 for n in range(6))]
        for n, (a, b) in enumerate(zip(seg, seg[1:])):  # 3 px at the base to 1 px at the tip
            d.line([a, b], fill=rgba(CHITIN), width=max(1, int((3.5 - n * 0.6) * S)))
    return img


def crawler_dead(cell, t):
    """Death: the shell cracks, the glow leaks out through the cracks, the body sinks and fades."""
    img = crawler(cell, 0, 0, walk=False)
    d = ImageDraw.Draw(img)
    S = cell / 128.0
    cx, cy = cell * 0.5, cell - 40 * S
    for i in range(4):
        a = -0.9 + i * 0.5
        d.line([(cx + math.cos(a) * 8 * S, cy + math.sin(a) * 5 * S),
                (cx + math.cos(a) * 26 * S, cy + math.sin(a) * 17 * S)],
               fill=rgba(SPORE, int(230 * t)), width=max(2, int(3 * S)))
    add_glow(img, cx, cy, 14 * S * (1 + t * 1.5), SPORE, 0.7 * (1 - t))
    for k in range(3):  # spores already loose, drifting up
        add_glow(img, cx + (k - 1) * 14 * S, cy - 20 * S * (1 + t * 2.5), 5 * S, SPORE, 1 - t)
    img.putalpha(img.getchannel("A").point(lambda v: int(v * (1 - t * 0.95))))
    return img


# ------------------------------------------------------------------ output
# `sky` was a parallax haze band over the far wall; it flattened everything behind it, so the
# backdrop is drawn by the world itself (`WorldVisuals.FarPlane`): `backgr` far wall, `spires` hung
# from the ceiling over it, `void` below the floor line. All three are tiled surfaces, so they have
# to be standalone files even though the parallax is code and not a per-band node.
# `glow_*` are standalone because a PointLight2D refuses an AtlasTexture; a lamp wants a soft
# radial of its own, which is what these are.
SURFACES = {"wall": surf_wall, "backgr": surf_backgr, "ledge": surf_ledge,
            "spires": surf_spires, "void": surf_void, "cone": surf_cone,
            "glow_teal": lambda: tex_glow(128, SPORE), "glow_amber": lambda: tex_glow(128, AMBER),
            "spore": lambda: tex_glow(64, SPORE, (215, 255, 246), soft=1.3)}
TILE_MAT = [(ROCK_M, ROCK_D, ROCK_L, LIP),
            (lerp(ROCK_M, MOSS, 0.4), ROCK_D, lerp(ROCK_L, MOSS, 0.4), lerp(LIP, MOSS, 0.45)),
            (lerp(ROCK_M, (96, 76, 60), 0.5), (24, 20, 22), lerp(ROCK_L, (158, 132, 100), 0.5),
             lerp(LIP, (186, 156, 116), 0.5))]


class Sheet:
    """An atlas being painted, and its region table."""

    def __init__(self, name, w, h):
        self.name, self.w, self.h = name, w, h
        self.img = Image.new("RGBA", (w, h), (0, 0, 0, 0))
        self.regions = {}
        self.meta = {}

    def put(self, key, x, y, im):
        self.img.alpha_composite(im, (x, y))
        self.regions[key] = (x, y, im.width, im.height)

    def save(self):
        os.makedirs(ATL, exist_ok=True)
        p = os.path.join(ATL, self.name + ".png")
        self.img.save(p)
        print(f"  {os.path.relpath(p, ROOT):38s} {self.w}x{self.h}  {len(self.regions)} regions")


def build_surfaces():
    os.makedirs(TEX, exist_ok=True)
    for name, maker in list(SURFACES.items()) + [("vignette", lambda: tex_vignette(512))]:
        im = maker()
        im.save(os.path.join(TEX, name + ".png"))
        print(f"  {os.path.join('unearthed/assets/textures', name + '.png'):38s} "
              f"{im.width}x{im.height}")


def build_props():
    s = Sheet("props", 1680, 256)
    s.put("crystal", 0, 32, prop_crystal(128, 192, 2))
    s.put("shroom", 144, 32, prop_shroom(160, 192, 6))
    s.put("rubble", 320, 96, prop_rubble(160, 128, 8))
    s.put("torch", 496, 64, prop_torch(96, 160, 4))
    s.put("vine", 608, 0, prop_vine(128, 256, 12))
    s.put("pillar", 752, 0, prop_pillar(160, 256, 9))
    s.put("dummy", 928, 0, prop_dummy(176, 256, 5))
    s.put("spikes", 1120, 128, prop_spikes(192, 128, 7))
    s.put("spore", 1328, 160, tex_glow(64, SPORE, (215, 255, 246), soft=1.3))
    s.put("glow", 1408, 96, tex_glow(128, SPORE))
    s.put("glow_warm", 1552, 96, tex_glow(128, AMBER))
    s.save()
    return s


def build_tiles():
    S, cols = 48, 8
    s = Sheet("tiles", S * cols, S * len(TILE_MAT))
    for r, mat in enumerate(TILE_MAT):
        for c in range(cols):
            s.put(f"t{r}_{c}", c * S, r * S, tile_variant(S, *mat, seed=100 + r * 40 + c))
    s.meta = {"tile_size": S, "cols": cols, "rows": len(TILE_MAT)}
    s.save()
    return s


def build_crawler():
    S = 128
    s = Sheet("crawler", 8 * S, 3 * S)
    cells = [crawler(S, 0, math.sin(i / 8 * math.tau), walk=False) for i in range(8)]
    cells += [crawler(S, i / 8, 0, walk=True) for i in range(8)]
    cells += [crawler_dead(S, i / 5) for i in range(6)]
    for i, c in enumerate(cells):
        s.put(f"c{i}", i % 8 * S, i // 8 * S, c)
    s.meta = {"cell": S, "cols": 8, "rest": [0, 8], "walk": [8, 8], "dead": [16, 6]}
    s.save()
    return s


def write_regions(sheets):
    """`asset_regions.gd`: the table this script just painted, as GDScript. Anti-drift."""
    lines = ["class_name AssetRegions", "extends RefCounted",
             "## GENERATED by tools/gen_textures.py — do not edit by hand.",
             "## Region rects (px) inside each atlas, exactly as painted.",
             "## Crawler cells: rest 0-7 (breathing), walk 8-15 (cycle), dead 16-21 (fade-out);",
             "## row-major, `cols` per row. Feet on the cell bottom, body on the centre line,",
             "## facing right — the same contract player.png keeps.",
             "## Standalone seamless surfaces (wall/backgr/ledge/sky/spires/void) live in",
             "## assets/textures/ and are loaded whole: a tiled surface cannot be an atlas region."]
    for name in ("props", "tiles", "crawler"):
        lines.append(f"const {name.upper()} := {{")
        for k, (x, y, w, h) in sheets[name].regions.items():
            lines.append(f'\t"{k}": Rect2i({x}, {y}, {w}, {h}),')
        for k, v in sheets[name].meta.items():
            lit = ("Vector2i(" + ", ".join(str(i) for i in v) + ")") if isinstance(v, list) else str(v)
            lines.append(f'\t"{k}": {lit},')
        lines.append("}")
    with open(REGIONS_GD, "w") as f:
        f.write("\n".join(lines) + "\n")
    print(f"  {os.path.relpath(REGIONS_GD, ROOT)}")


BUILD = {"surfaces": build_surfaces, "props": build_props, "tiles": build_tiles,
         "crawler": build_crawler}


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--only", default="", help="comma list of: surfaces,props,tiles,crawler")
    args = ap.parse_args()
    want = set(filter(None, args.only.split(","))) or set(BUILD)
    sheets = {}
    for n in BUILD:
        if n in want:
            sheet = BUILD[n]()
            if sheet:
                sheets[n] = sheet
    if len(sheets) == 3:  # the region table is only rewritten from a complete run
        write_regions(sheets)


if __name__ == "__main__":
    main()
