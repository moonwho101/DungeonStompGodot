"""Paints the ROOM14 cathedral textures (and their normal maps) into Assets/ and registers them
in bin/textures.dat. The theme is adventure, loot and arcane magic:

  cath_glass   leaded-glass lancet: a ruby/gold border around three loot medallions on violet
               glass (crossed sword, heater shield, health potion)
  cath_rose    arcane portal: a violet/cyan vortex inside a ring of glowing runes and a jewelled rim
  cath_vault   night-blue vault sown with gilded stars and faint constellations (tiles)
  cath_gold    gilded rib moulding: fillets and a bead-and-lozenge band, repeating every quarter
               of the texture's height so any thin slice holds the whole motif (tiles)
  cath_carpet  slate runner with gold edging and alternating cyan/amber glowing runes (tiles along u)
  cath_banner  guild banners: left half a skull over crossed axes, right half a dragon's eye
  cath_cloth   altar frontal: violet silk, gold border and a glowing d20 gem

Everything is seeded, so rerunning reproduces the same files.

Usage:
  python tools/cathedral_textures.py
"""
import math
import os
import re
import subprocess
import sys

import numpy as np
from PIL import Image, ImageDraw, ImageFilter, ImageFont

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
ASSETS = os.path.join(ROOT, 'Assets')
TEXTURES_DAT = os.path.join(ROOT, 'bin', 'textures.dat')
SIZE = 512

LEAD = np.array([34, 34, 40], np.float32)
RUBY = np.array([185, 24, 40], np.float32)
GOLD = np.array([236, 178, 52], np.float32)
EMERALD = np.array([24, 150, 84], np.float32)
AMBER = np.array([240, 130, 30], np.float32)
WHITE = np.array([228, 224, 205], np.float32)
VIOLET = np.array([96, 36, 140], np.float32)
CYAN = np.array([60, 230, 240], np.float32)


# ---------------------------------------------------------------- helpers

def tile_noise(rng, shape, cells, octaves=4):
    """Fractal value noise that tiles in both directions, roughly 0..1."""
    h, w = shape
    out = np.zeros(shape, np.float32)
    amp, total = 1.0, 0.0
    for o in range(octaves):
        cy, cx = max(1, cells[0] * 2 ** o), max(1, cells[1] * 2 ** o)
        grid = rng.random((cy, cx)).astype(np.float32)
        big = Image.fromarray(np.tile(grid, (3, 3))).resize((w * 3, h * 3), Image.BICUBIC)
        out += amp * np.asarray(big, np.float32)[h:2 * h, w:2 * w]
        total += amp
        amp *= 0.5
    return np.clip(out / total, 0.0, 1.0)


def voronoi(points, shape):
    """Index of the nearest point and the gap to the second nearest, per pixel."""
    h, w = shape
    ys, xs = np.mgrid[0:h, 0:w].astype(np.float32)
    idx = np.zeros(shape, np.int32)
    gap = np.zeros(shape, np.float32)
    pts = np.asarray(points, np.float32)
    for r0 in range(0, h, 64):
        py, px = ys[r0:r0 + 64, :, None], xs[r0:r0 + 64, :, None]
        d = np.hypot(px - pts[:, 0], py - pts[:, 1])
        part = np.argpartition(d, 1, axis=2)[:, :, :2]
        d0 = np.take_along_axis(d, part[:, :, :1], 2)[:, :, 0]
        d1 = np.take_along_axis(d, part[:, :, 1:2], 2)[:, :, 0]
        idx[r0:r0 + 64] = np.where(d1 < d0, part[:, :, 1], part[:, :, 0])
        gap[r0:r0 + 64] = np.abs(d1 - d0)
    return idx, gap


def normal_map(height, strength):
    dx = (np.roll(height, -1, 1) - np.roll(height, 1, 1)) * strength
    dy = (np.roll(height, -1, 0) - np.roll(height, 1, 0)) * strength
    n = np.stack([-dx, dy, np.ones_like(dx)], -1)
    n /= np.linalg.norm(n, axis=-1, keepdims=True)
    return ((n * 0.5 + 0.5) * 255).astype(np.uint8)


def shade(height, strength=6.0, light=(-0.5, -0.6, 0.62)):
    """Baked relief lighting for metal: 0.4..1.3."""
    n = normal_map(height, strength).astype(np.float32) / 127.5 - 1.0
    lx, ly, lz = np.array(light) / np.linalg.norm(light)
    return np.clip(0.55 + 0.7 * (n[..., 0] * lx - n[..., 1] * ly + n[..., 2] * lz), 0.4, 1.3)


def to_image(rgb, size=(SIZE, SIZE)):
    img = Image.fromarray(np.clip(rgb, 0, 255).astype(np.uint8))
    return img if img.size == size else img.resize(size, Image.LANCZOS)


def arr(img):
    return np.asarray(img, np.float32)


def glow(mask_img, radius):
    """Soft halo (0..1) around a mask image."""
    return arr(mask_img.filter(ImageFilter.GaussianBlur(radius))) / 255.0


def rune(draw, rng, cx, cy, size, width, fill):
    """A random angular glyph: strokes between points of a 3x3 grid."""
    grid = [(cx + (i - 1) * size / 2, cy + (j - 1) * size / 1.6) for j in range(3) for i in range(3)]
    spine = rng.integers(0, 3)
    draw.line([grid[spine], grid[spine + 6]], fill=fill, width=width)
    for _ in range(int(rng.integers(2, 4))):
        a, b = rng.choice(9, 2, replace=False)
        draw.line([grid[a], grid[b]], fill=fill, width=width)


def rotated(points, cx, cy, deg):
    a = math.radians(deg)
    c, s = math.cos(a), math.sin(a)
    return [(cx + (x - cx) * c - (y - cy) * s, cy + (x - cx) * s + (y - cy) * c) for x, y in points]


class Layer:
    """Paint shapes in colour while also recording their coverage and leading."""

    def __init__(self, size):
        self.rgb = Image.new('RGB', size)
        self.mask = Image.new('L', size)
        self.lead = Image.new('L', size)
        self.d, self.dm, self.dl = ImageDraw.Draw(self.rgb), ImageDraw.Draw(self.mask), ImageDraw.Draw(self.lead)

    def poly(self, pts, colour, lead=4):
        self.d.polygon(pts, fill=tuple(int(c) for c in colour))
        self.dm.polygon(pts, fill=255)
        if lead:
            self.dl.polygon(pts, outline=255, width=lead)

    def ellipse(self, box, colour, lead=4):
        self.d.ellipse(box, fill=tuple(int(c) for c in colour))
        self.dm.ellipse(box, fill=255)
        if lead:
            self.dl.ellipse(box, outline=255, width=lead)

    def apply(self, rgb, lead):
        m = arr(self.mask)[..., None] / 255.0
        return rgb * (1 - m) + arr(self.rgb) * m, np.maximum(lead, arr(self.lead) / 255.0)


# ---------------------------------------------------------------- the textures

def stained_glass(rng):
    """Painted on a 360 x 960 canvas (the lancets' 90 x 240 proportion) then squeezed to 512."""
    h, w = 960, 360
    ys, xs = np.mgrid[0:h, 0:w].astype(np.float32)
    pts = rng.random((240, 2)) * [w, h]
    idx, gap = voronoi(pts, (h, w))
    hues = np.array([[70, 30, 140], [50, 24, 110], [30, 70, 130], [90, 40, 160]], np.float32)
    rgb = hues[rng.integers(0, len(hues), len(pts))][idx]
    border = (xs < 42) | (xs > w - 42)
    band = (ys // 60).astype(int) % 2 == 0
    rgb[border & band] = RUBY
    rgb[border & ~band] = GOLD * 0.95
    lead = ((np.abs(xs - 42) < 3) | (np.abs(xs - (w - 42)) < 3) | (border & (ys % 60 < 3))).astype(np.float32)

    lay = Layer((w, h))
    cx = w / 2
    for cy, fill in ((210, RUBY * 0.8), (480, EMERALD), (750, np.array([30, 70, 170], np.float32))):
        lay.ellipse((cx - 118, cy - 118, cx + 118, cy + 118), GOLD * 0.9)
        lay.ellipse((cx - 104, cy - 104, cx + 104, cy + 104), fill)
    # crossed sword
    cy = 210
    blade = rotated([(cx - 11, cy + 45), (cx + 11, cy + 45), (cx + 11, cy - 60), (cx, cy - 85), (cx - 11, cy - 60)], cx, cy, 40)
    lay.poly(blade, WHITE * 0.95)
    lay.poly(rotated([(cx - 45, cy + 45), (cx + 45, cy + 45), (cx + 45, cy + 58), (cx - 45, cy + 58)], cx, cy, 40), GOLD)
    lay.poly(rotated([(cx - 8, cy + 58), (cx + 8, cy + 58), (cx + 8, cy + 85), (cx - 8, cy + 85)], cx, cy, 40), (110, 60, 30))
    px, py = rotated([(cx, cy + 95)], cx, cy, 40)[0]
    lay.ellipse((px - 13, py - 13, px + 13, py + 13), GOLD)
    # heater shield with a chevron
    cy = 480
    shield = [(cx - 62, cy - 70), (cx + 62, cy - 70), (cx + 62, cy - 5), (cx + 30, cy + 55), (cx, cy + 80),
              (cx - 30, cy + 55), (cx - 62, cy - 5)]
    lay.poly(shield, (40, 80, 190))
    lay.poly([(cx - 62, cy + 5), (cx, cy - 45), (cx + 62, cy + 5), (cx + 62, cy + 35), (cx, cy - 15), (cx - 62, cy + 35)], GOLD)
    lay.ellipse((cx - 16, cy + 25, cx + 16, cy + 57), WHITE * 0.9)
    # health potion
    cy = 750
    lay.ellipse((cx - 62, cy - 30, cx + 62, cy + 92), (200, 220, 230))
    lay.ellipse((cx - 54, cy - 5, cx + 54, cy + 84), (230, 30, 50), lead=0)
    lay.poly([(cx - 20, cy - 80), (cx + 20, cy - 80), (cx + 20, cy - 25), (cx - 20, cy - 25)], (200, 220, 230))
    lay.poly([(cx - 26, cy - 102), (cx + 26, cy - 102), (cx + 26, cy - 78), (cx - 26, cy - 78)], (140, 85, 40))
    lay.ellipse((cx - 38, cy + 8, cx - 18, cy + 40), WHITE, lead=0)
    rgb, lead = lay.apply(rgb, lead)

    piece = 0.85 + 0.3 * rng.random(len(pts)).astype(np.float32)
    streak = tile_noise(rng, (h, w), (2, 24), 3)
    rgb = rgb * (piece[idx] * (0.82 + 0.36 * streak) * (0.9 + 0.25 * np.exp(-((xs - cx) / (w * 0.55)) ** 2)))[..., None]
    lead = np.maximum(lead, np.clip((2.2 - gap) / 1.2, 0.0, 1.0))
    rgb = rgb * (1 - lead[..., None]) + LEAD * lead[..., None]
    height = lead + 0.05 * tile_noise(rng, (h, w), (8, 4), 2)
    return to_image(rgb), Image.fromarray(normal_map(height, 1.5)).resize((SIZE, SIZE), Image.LANCZOS)


def portal(rng):
    s = SIZE
    ys, xs = np.mgrid[0:s, 0:s].astype(np.float32)
    dx, dy = xs - s / 2, ys - s / 2
    r = np.hypot(dx, dy) / (s / 2)
    theta = np.arctan2(dy, dx)
    swirl = 0.5 + 0.5 * np.sin(theta * 3 + r * 14 + 2 * tile_noise(rng, (s, s), (4, 4), 3))
    rgb = (np.array([110, 30, 190], np.float32) * (1 - swirl)[..., None] + CYAN * swirl[..., None]) \
        * np.clip(1.4 - 1.6 * r, 0.25, 1.4)[..., None]
    core = np.exp(-(r / 0.12) ** 2)
    rgb = rgb * (1 - core[..., None]) + np.array([240, 250, 255], np.float32) * core[..., None]
    height = np.zeros((s, s), np.float32)

    band = (r > 0.58) & (r < 0.82)
    stone = np.array([38, 34, 52], np.float32) * (0.8 + 0.4 * tile_noise(rng, (s, s), (8, 8), 3))[..., None]
    rgb[band] = stone[band]
    runes = Image.new('L', (s, s))
    d = ImageDraw.Draw(runes)
    for k in range(14):
        a = 2 * math.pi * k / 14
        rune(d, rng, s / 2 + math.cos(a) * s * 0.35, s / 2 + math.sin(a) * s * 0.35, 30, 5, 255)
    rm, halo = arr(runes) / 255.0, glow(runes, 6)
    lit = band[..., None] * np.clip(rm + 0.8 * halo, 0, 1)[..., None]
    rgb = rgb * (1 - lit) + CYAN * 1.1 * lit
    height = np.where(band, 0.4 - 0.3 * rm, height)

    for r0, r1 in ((0.55, 0.58), (0.82, 0.86)):
        ring = (r > r0) & (r < r1)
        rgb[ring] = GOLD * 0.95
        height[ring] = 0.8
    seg = (theta + math.pi) / (2 * math.pi) * 24
    rim = r >= 0.86
    jewel = np.hypot((seg % 1 - 0.5) * 2 * math.pi * 0.93 / 24, r - 0.93) * (s / 2) < 14
    rgb[rim] = GOLD[None] * 0.8
    rgb[rim & jewel] = np.where((seg.astype(int) % 2 == 0)[..., None], RUBY, EMERALD)[rim & jewel]
    height[rim] = 0.6 + 0.4 * jewel[rim]
    rgb[r > 1.0] = LEAD
    return to_image(rgb), Image.fromarray(normal_map(height, 2.0))


def starry_vault(rng):
    s = SIZE
    ys, xs = np.mgrid[0:s, 0:s].astype(np.float32)
    plaster = tile_noise(rng, (s, s), (4, 4), 5)
    rgb = np.array([22, 34, 100], np.float32) * (0.75 + 0.5 * plaster)[..., None]
    lines = Image.new('L', (s, s))
    d = ImageDraw.Draw(lines)
    centres = [((c + 0.5 * (row % 2)) * s / 4 + s / 8, row * s / 4 + s / 8) for row in range(4) for c in range(4)]
    for (x0, y0), (x1, y1) in zip(centres, centres[1:]):
        if abs(x1 - x0) < s / 3:
            d.line([(x0, y0), (x1, y1)], fill=90, width=2)
    rgb += (arr(lines) / 255.0)[..., None] * np.array([90, 140, 220], np.float32)
    height = 0.3 * plaster
    for cx, cy in centres:
        ddx = (xs - cx + s / 2) % s - s / 2
        ddy = (ys - cy + s / 2) % s - s / 2
        r = np.hypot(ddx, ddy)
        star = r < 6 + 13 * np.abs(np.cos(2.5 * np.arctan2(ddy, ddx))) ** 4
        rgb[star] = GOLD * (1.15 - r[star][:, None] / 28)
        height = np.where(star, 1.0, height)
    for _ in range(90):
        x, y = rng.integers(0, s, 2)
        rgb[max(0, y - 1):y + 2, max(0, x - 1):x + 2] = GOLD * 0.75
    return to_image(rgb), Image.fromarray(normal_map(height, 2.0))


def gilded(rng):
    s = SIZE
    ys, xs = np.mgrid[0:s, 0:s].astype(np.float32)
    v = ys % 128
    height = np.full((s, s), 0.4, np.float32)
    height[(v < 10) | (v > 117)] = 0.85
    height[(v >= 10) & (v < 16) | (v > 111) & (v <= 117)] = 0.1
    bead = np.hypot((xs % 64) - 32, v - 64)
    height = np.where(bead < 22, 0.4 + 0.6 * np.sqrt(np.clip(1 - (bead / 22) ** 2, 0, 1)), height)
    lozenge = (np.abs(((xs + 32) % 64) - 32) + np.abs(v - 64) * 1.4 < 22) & (bead >= 22)
    height = np.where(lozenge, 0.75, height)
    brush = tile_noise(rng, (s, s), (64, 2), 2)
    rgb = GOLD * (0.82 + 0.25 * brush)[..., None] * shade(height)[..., None] * np.array([1.0, 0.96, 0.85], np.float32)
    return to_image(rgb), Image.fromarray(normal_map(height, 3.0))


def rune_runner(rng):
    s = SIZE
    ys, xs = np.mgrid[0:s, 0:s].astype(np.float32)
    slate = tile_noise(rng, (s, s), (16, 16), 4)
    rgb = np.array([46, 42, 60], np.float32) * (0.75 + 0.5 * slate)[..., None]
    height = 0.3 * slate
    edge = np.minimum(ys, s - 1 - ys)
    gold_band = (edge > 20) & (edge < 40)
    rgb[gold_band] = GOLD * 0.85
    rgb[edge <= 20] = np.array([28, 26, 36], np.float32)
    height = np.where(gold_band, 0.8, height)
    # glowing runes in diamonds, alternating cyan and amber, four per repeat
    lit_c, lit_a = Image.new('L', (s, s)), Image.new('L', (s, s))
    for k in range(4):
        cx = k * 128 + 64
        img = lit_c if k % 2 == 0 else lit_a
        d = ImageDraw.Draw(img)
        d.polygon([(cx, 256 - 120), (cx + 58, 256), (cx, 256 + 120), (cx - 58, 256)], outline=200, width=4)
        rune(d, rng, cx, 256, 44, 7, 255)
    for img, colour in ((lit_c, CYAN), (lit_a, AMBER * 1.1)):
        m = np.clip(arr(img) / 255.0 + 0.7 * glow(img, 7), 0, 1)[..., None]
        rgb = rgb * (1 - m) + colour * m
        height -= 0.25 * arr(img) / 255.0
    return to_image(rgb), Image.fromarray(normal_map(height, 1.4))


def banner_half(rng, field, emblem):
    """One 256 x 512 banner, painted on 256 x 920 (the banners' 56 x 200 proportion)."""
    h, w = 920, 256
    ys, xs = np.mgrid[0:h, 0:w].astype(np.float32)
    weave = tile_noise(rng, (h, w), (90, 30), 2)
    rgb = field * (0.88 + 0.2 * weave)[..., None]
    border = (xs < 18) | (xs > w - 19) | (ys < 40)
    rgb[border] = GOLD * 0.9
    lay = Layer((w, h))
    cx, cy = w / 2, 380
    if emblem == 'skull':
        for ang in (40, -40):
            lay.poly(rotated([(cx - 7, cy - 150), (cx + 7, cy - 150), (cx + 7, cy + 150), (cx - 7, cy + 150)], cx, cy, ang),
                     (120, 70, 35), lead=0)
            head = [(cx + 6, cy - 150), (cx + 60, cy - 175), (cx + 70, cy - 130), (cx + 60, cy - 85), (cx + 6, cy - 110)]
            lay.poly(rotated(head, cx, cy, ang), (200, 205, 215), lead=0)
        lay.ellipse((cx - 72, cy - 95, cx + 72, cy + 45), (235, 228, 205), lead=0)
        lay.poly([(cx - 46, cy + 20), (cx + 46, cy + 20), (cx + 40, cy + 80), (cx - 40, cy + 80)], (235, 228, 205), lead=0)
        for ex in (-32, 32):
            lay.ellipse((cx + ex - 23, cy - 40, cx + ex + 23, cy + 6), (25, 10, 15), lead=0)
            lay.ellipse((cx + ex - 6, cy - 23, cx + ex + 6, cy - 11), (255, 90, 40), lead=0)
        lay.poly([(cx, cy + 12), (cx + 11, cy + 34), (cx - 11, cy + 34)], (25, 10, 15), lead=0)
        for tx in range(-30, 31, 15):
            lay.poly([(cx + tx - 2, cy + 50), (cx + tx + 2, cy + 50), (cx + tx + 2, cy + 80), (cx + tx - 2, cy + 80)],
                     (60, 40, 40), lead=0)
    else:
        eye = [(cx + 95 * t, cy - 62 * (1 - t * t)) for t in np.linspace(-1, 1, 25)]
        eye += [(cx + 95 * t, cy + 62 * (1 - t * t)) for t in np.linspace(1, -1, 25)]
        lay.ellipse((cx - 110, cy - 110, cx + 110, cy + 110), GOLD * 0.9, lead=0)
        lay.ellipse((cx - 100, cy - 100, cx + 100, cy + 100), field * 0.55, lead=0)
        lay.poly(eye, (250, 190, 40), lead=0)
        lay.ellipse((cx - 50, cy - 50, cx + 50, cy + 50), (240, 120, 20), lead=0)
        lay.poly([(cx, cy - 58), (cx + 11, cy), (cx, cy + 58), (cx - 11, cy)], (15, 10, 10), lead=0)
        lay.ellipse((cx - 30, cy - 34, cx - 16, cy - 20), (255, 250, 230), lead=0)
        for k, sy in enumerate((560, 620, 680)):
            lay.poly([(cx - 40 + 10 * k, sy), (cx, sy + 30), (cx + 40 - 10 * k, sy)], GOLD, lead=0)
    rgb, _ = lay.apply(rgb, np.zeros((h, w), np.float32))
    fringe = ys > h - 70
    rgb[fringe] = GOLD * (0.7 + 0.3 * (np.sin(xs * 0.9) > 0))[fringe][:, None]
    folds = 0.86 + 0.14 * np.sin(xs / w * 2 * math.pi * 2.5 + 0.6)
    rgb *= folds[..., None]
    height = 0.4 * weave + 0.4 * (border | fringe) + 0.3 * arr(lay.mask) / 255.0 \
        + 0.2 * np.sin(xs / w * 2 * math.pi * 2.5 + 0.6)
    return to_image(rgb, (256, 512)), Image.fromarray(normal_map(height, 2.0)).resize((256, 512), Image.LANCZOS)


def banners(rng):
    left, left_n = banner_half(rng, np.array([150, 16, 28], np.float32), 'skull')
    right, right_n = banner_half(rng, np.array([20, 90, 70], np.float32), 'eye')
    img, nm = Image.new('RGB', (SIZE, SIZE)), Image.new('RGB', (SIZE, SIZE))
    for src, dst in ((left, img), (left_n, nm)):
        dst.paste(src, (0, 0))
    for src, dst in ((right, img), (right_n, nm)):
        dst.paste(src, (256, 0))
    return img, nm


def d20_cloth(rng):
    s = SIZE
    ys, xs = np.mgrid[0:s, 0:s].astype(np.float32)
    sheen = tile_noise(rng, (s, s), (3, 16), 3)
    rgb = VIOLET * (0.8 + 0.4 * sheen)[..., None]
    edge = np.minimum(np.minimum(xs, s - 1 - xs), np.minimum(ys, s - 1 - ys))
    rgb[edge < 40] = GOLD * 0.9
    rgb[(edge >= 40) & (edge < 48)] = VIOLET * 0.45

    cx, cy, R = s / 2, s / 2, 165
    hexa = [(cx + R * math.cos(math.radians(-90 + 60 * i)), cy + R * math.sin(math.radians(-90 + 60 * i))) for i in range(6)]
    inner = [(cx + R * 0.55 * math.cos(math.radians(a)), cy + R * 0.55 * math.sin(math.radians(a))) for a in (-90, 30, 150)]
    halo = Image.new('L', (s, s))
    ImageDraw.Draw(halo).polygon(hexa, fill=255)
    g = glow(halo, 22)[..., None]
    rgb = rgb * (1 - 0.8 * g) + CYAN * 0.8 * g
    lay = Layer((s, s))
    tones = [(30, 150, 170), (20, 110, 140), (50, 190, 200)]
    for i in range(6):
        lay.poly([hexa[i], hexa[(i + 1) % 6], inner[(i + (i % 2)) // 2 % 3]], tones[i % 2], lead=5)
    for j in (1, 3, 5):
        lay.poly([hexa[j], inner[(j - 1) // 2], inner[(j + 1) // 2 % 3]], tones[1], lead=5)
    lay.poly(inner, tones[2], lead=5)
    rgb, lead = lay.apply(rgb, np.zeros((s, s), np.float32))
    rgb = rgb * (1 - lead[..., None]) + GOLD * lead[..., None]
    text = Image.new('L', (s, s))
    ImageDraw.Draw(text).text((cx, cy + 12), '20', fill=255, anchor='mm', font=ImageFont.load_default(size=58))
    t = arr(text)[..., None] / 255.0
    rgb = rgb * (1 - t) + np.array([255, 245, 200], np.float32) * t
    height = 0.3 * sheen + 0.6 * (edge < 40) + 0.5 * arr(lay.mask) / 255.0 + 0.3 * lead + 0.2 * t[..., 0]
    return to_image(rgb), Image.fromarray(normal_map(height, 1.5))


TEXTURES = [('cath_glass', stained_glass), ('cath_rose', portal), ('cath_vault', starry_vault),
            ('cath_gold', gilded), ('cath_carpet', rune_runner), ('cath_banner', banners), ('cath_cloth', d20_cloth)]


# ---------------------------------------------------------------- registration

def register(names):
    with open(TEXTURES_DAT, 'r', encoding='latin-1', newline='') as f:
        text = f.read()
    nl = '\r\n' if '\r\n' in text else '\n'
    head, sep, tail = text.partition('END_FILE')
    next_id = max(int(m) for m in re.findall(r'^Alias\s+(\d+)', head, re.M)) + 1
    added = []
    for name in names:
        for alias in (name, name + '_nm'):
            if re.search(r'^Alias\s+\d+\s+%s\s' % re.escape(alias), head, re.M):
                continue
            added.append('AddTexture  ..\\Assets\\%s.jpg%sAlias  %d   %s           OPAQUE  WHOLE  stonemain%s'
                         % (alias, nl, next_id, alias, nl))
            next_id += 1
    if added:
        head = head.rstrip() + nl + nl + nl.join(added) + nl
        with open(TEXTURES_DAT, 'w', encoding='latin-1', newline='') as f:
            f.write(head + sep + tail)
    return len(added)


def main():
    for i, (name, painter) in enumerate(TEXTURES):
        img, nm = painter(np.random.default_rng(1400 + i))
        img.save(os.path.join(ASSETS, name + '.jpg'), quality=90)
        nm.save(os.path.join(ASSETS, name + '_nm.jpg'), quality=92)
        print('wrote Assets/%s.jpg (+ _nm)' % name)
    print('registered %d new aliases in bin/textures.dat' % register([n for n, _ in TEXTURES]))
    subprocess.run([sys.executable, os.path.join(ROOT, 'tools', 'generate_asset_index.py')], check=True)


if __name__ == '__main__':
    main()
