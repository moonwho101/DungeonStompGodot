"""Paints the ROOM08 rotunda textures (and their normal maps) into Assets/ and registers them in
bin/textures.dat, in the same adventure / loot / arcane style as tools/cathedral_textures.py:

  rot_sigil    floor medallion: a summoning circle with an amber eight-point star, a ring of glowing
               cyan runes, a jewelled gold rim and a glowing gem at its heart
  rot_chest    shrine mural: an open treasure chest pouring gold light over a pile of coins
  rot_crystal  shrine mural: a cluster of glowing cyan and violet crystals on a stone pedestal
  rot_window   clerestory glass, a 2 x 2 atlas of loot icons: crown, key, gem and skull

The rotunda also reuses cath_vault, cath_rose, cath_gold, cath_carpet and cath_banner.
Everything is seeded, so rerunning reproduces the same files.

Usage:
  python tools/rotunda_textures.py
"""
import math
import os
import subprocess
import sys

import numpy as np
from PIL import Image, ImageDraw

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from cathedral_textures import (AMBER, ASSETS, CYAN, EMERALD, GOLD, LEAD, ROOT, RUBY, SIZE, WHITE,  # noqa: E402
                                Layer, arr, glow, normal_map, register, rotated, rune, tile_noise,
                                to_image, voronoi)


def sparkle(draw, x, y, r, fill):
    draw.polygon([(x, y - r), (x + r * 0.25, y - r * 0.25), (x + r, y), (x + r * 0.25, y + r * 0.25),
                  (x, y + r), (x - r * 0.25, y + r * 0.25), (x - r, y), (x - r * 0.25, y - r * 0.25)], fill=fill)


def c(v):
    return tuple(int(x) for x in v)


# ---------------------------------------------------------------- floor sigil

def sigil(rng):
    s = SIZE
    ys, xs = np.mgrid[0:s, 0:s].astype(np.float32)
    dx, dy = xs - s / 2, ys - s / 2
    r = np.hypot(dx, dy) / (s / 2)
    theta = np.arctan2(dy, dx)
    slate = tile_noise(rng, (s, s), (8, 8), 4)
    rgb = np.array([40, 36, 58], np.float32) * (0.75 + 0.5 * slate)[..., None]
    rgb += np.array([90, 40, 150], np.float32) * np.exp(-(r / 0.5) ** 2)[..., None] * 0.6
    height = 0.3 * slate

    # amber eight-point star: two overlapping squares, outlined with glowing lines
    star = Image.new('L', (s, s))
    d = ImageDraw.Draw(star)
    for rot in (0, 45):
        sq = [(s / 2 + 0.62 * s / 2 * math.cos(math.radians(rot + 45 + 90 * k)),
               s / 2 + 0.62 * s / 2 * math.sin(math.radians(rot + 45 + 90 * k))) for k in range(4)]
        d.polygon(sq, outline=255, width=7)
    d.ellipse((s / 2 - 0.3 * s / 2, s / 2 - 0.3 * s / 2, s / 2 + 0.3 * s / 2, s / 2 + 0.3 * s / 2), outline=255, width=5)
    m = np.clip(arr(star) / 255.0 + 0.8 * glow(star, 8), 0, 1)[..., None]
    rgb = rgb * (1 - m) + AMBER * 1.1 * m
    height -= 0.3 * arr(star) / 255.0

    # cyan rune ring
    band = (r > 0.7) & (r < 0.86)
    runes = Image.new('L', (s, s))
    d = ImageDraw.Draw(runes)
    d.ellipse((s / 2 - 0.7 * s / 2, s / 2 - 0.7 * s / 2, s / 2 + 0.7 * s / 2, s / 2 + 0.7 * s / 2), outline=255, width=3)
    d.ellipse((s / 2 - 0.86 * s / 2, s / 2 - 0.86 * s / 2, s / 2 + 0.86 * s / 2, s / 2 + 0.86 * s / 2), outline=255, width=3)
    for k in range(16):
        a = 2 * math.pi * k / 16
        rune(d, rng, s / 2 + math.cos(a) * 0.78 * s / 2, s / 2 + math.sin(a) * 0.78 * s / 2, 22, 4, 255)
    m = np.clip(arr(runes) / 255.0 + 0.7 * glow(runes, 5), 0, 1)[..., None]
    rgb = rgb * (1 - m) + CYAN * 1.1 * m
    height -= 0.3 * arr(runes) / 255.0

    # jewelled gold rim
    rim = r > 0.9
    seg = (theta + math.pi) / (2 * math.pi) * 24
    jewel = np.hypot((seg % 1 - 0.5) * 2 * math.pi * 0.95 / 24, r - 0.95) * (s / 2) < 10
    rgb[rim] = GOLD * (0.75 + 0.3 * slate[rim])[:, None]
    rgb[rim & jewel] = np.where((seg.astype(int) % 2 == 0)[..., None], RUBY, EMERALD)[rim & jewel]
    height[rim] = 0.7 + 0.3 * jewel[rim]

    # glowing heart gem
    core = r < 0.16
    rgb[(r > 0.16) & (r < 0.2)] = GOLD
    height[(r > 0.16) & (r < 0.2)] = 0.9
    facet = 0.75 + 0.25 * np.cos(6 * theta)
    rgb[core] = (CYAN * facet[..., None] * (1.2 - r[..., None] * 2))[core]
    rgb += np.array([255, 255, 255], np.float32) * np.exp(-(r / 0.05) ** 2)[..., None]
    height[core] = 0.6 + 0.2 * facet[core]
    rgb[r > 1.0] = LEAD
    return to_image(rgb), Image.fromarray(normal_map(height, 1.8))


# ---------------------------------------------------------------- shrine murals (painted on the niches' 120 x 175 proportion)

MW, MH = 360, 525


def mural_base(rng, tint, glow_at, glow_colour, glow_r):
    ys, xs = np.mgrid[0:MH, 0:MW].astype(np.float32)
    stone = tile_noise(rng, (MH, MW), (10, 7), 4)
    rgb = tint * (0.75 + 0.5 * stone)[..., None]
    d = np.hypot(xs - glow_at[0], ys - glow_at[1])
    rgb += glow_colour * 0.55 * np.exp(-(d / glow_r) ** 2)[..., None]
    return rgb, stone


def finish_mural(rng, rgb, stone, relief, sparkles):
    img = to_image(rgb, (MW, MH))
    d = ImageDraw.Draw(img)
    for _ in range(sparkles):
        x, y = rng.uniform(40, MW - 40), rng.uniform(60, MH * 0.6)
        sparkle(d, x, y, rng.uniform(5, 13), (255, 250, 220))
    height = 0.3 * stone + 0.6 * relief
    return img.resize((SIZE, SIZE), Image.LANCZOS), Image.fromarray(normal_map(height, 2.0)).resize((SIZE, SIZE), Image.LANCZOS)


def chest(rng):
    rgb, stone = mural_base(rng, np.array([34, 28, 52], np.float32), (180, 320), GOLD, 190)
    rays = Image.new('L', (MW, MH))
    d = ImageDraw.Draw(rays)
    for a in (-38, -18, 0, 18, 38):
        t = math.radians(a)
        d.polygon([(165, 320), (195, 320), (180 + 520 * math.sin(t) + 30, 320 - 520 * math.cos(t)),
                   (180 + 520 * math.sin(t) - 30, 320 - 520 * math.cos(t))], fill=110)
    g = glow(rays, 12)[..., None]
    rgb = rgb * (1 - g) + np.array([255, 220, 120], np.float32) * g

    lay = Layer((MW, MH))
    wood, dark_wood = (115, 62, 30), (85, 45, 22)
    for _ in range(170):
        x = float(np.clip(rng.normal(180, 85), 30, 330))
        top = 470 - 70 * math.exp(-((x - 180) / 100) ** 2)
        y = rng.uniform(top, 515)
        shade = rng.uniform(0.75, 1.15)
        lay.ellipse((x - 13, y - 5, x + 13, y + 5), GOLD * shade, lead=0)
    lay.poly([(95, 330), (265, 330), (252, 245), (108, 245)], dark_wood, lead=3)
    lay.poly([(108, 245), (252, 245), (252, 256), (108, 256)], GOLD, lead=0)
    lay.poly([(110, 330), (250, 330), (244, 300), (116, 300)], (255, 235, 150), lead=0)
    for x in range(124, 240, 14):
        lay.ellipse((x - 9, 306 + (x % 3) * 4, x + 9, 314 + (x % 3) * 4), GOLD * 1.05, lead=0)
    lay.poly([(95, 330), (265, 330), (265, 440), (95, 440)], wood, lead=3)
    for x0 in (95, 172, 250):
        lay.poly([(x0, 330), (x0 + 15, 330), (x0 + 15, 440), (x0, 440)], GOLD * 0.9, lead=0)
    lay.poly([(95, 330), (265, 330), (265, 342), (95, 342)], GOLD, lead=0)
    lay.poly([(166, 352), (194, 352), (194, 386), (166, 386)], GOLD, lead=2)
    lay.ellipse((175, 360, 185, 370), (30, 15, 10), lead=0)
    lay.poly([(178, 368), (182, 368), (183, 380), (177, 380)], (30, 15, 10), lead=0)
    for x, y, col in ((150, 318, RUBY), (210, 316, EMERALD), (186, 322, CYAN)):
        lay.ellipse((x - 8, y - 8, x + 8, y + 8), col, lead=0)
    rgb, lead = lay.apply(rgb, np.zeros((MH, MW), np.float32))
    rgb = rgb * (1 - 0.6 * lead[..., None]) + LEAD * 0.6 * lead[..., None]
    return finish_mural(rng, rgb, stone, arr(lay.mask) / 255.0, 16)


def crystal(rng):
    rgb, stone = mural_base(rng, np.array([30, 18, 54], np.float32), (180, 300), CYAN, 170)
    lay = Layer((MW, MH))
    lay.poly([(110, 525), (250, 525), (236, 446), (124, 446)], (82, 78, 98), lead=3)
    lay.poly([(112, 446), (248, 446), (240, 430), (120, 430)], (110, 106, 128), lead=3)
    shards = [(180, 432, 270, 34, 0, CYAN), (140, 436, 180, 26, -22, np.array([170, 90, 240], np.float32)),
              (222, 436, 195, 27, 20, np.array([170, 90, 240], np.float32)), (115, 438, 110, 18, -40, CYAN),
              (246, 438, 120, 18, 38, CYAN), (162, 436, 120, 16, -8, np.array([120, 250, 255], np.float32)),
              (200, 436, 135, 17, 10, np.array([200, 130, 255], np.float32))]
    halo = Image.new('L', (MW, MH))
    hd = ImageDraw.Draw(halo)
    for bx, by, h, w, tilt, col in shards:
        body = [(bx - w, by), (bx + w, by), (bx + w, by - h * 0.78), (bx, by - h), (bx - w, by - h * 0.78)]
        body = rotated(body, bx, by, tilt)
        left = rotated([(bx - w, by), (bx, by), (bx, by - h), (bx - w, by - h * 0.78)], bx, by, tilt)
        lay.poly(body, col * 0.7, lead=3)
        lay.poly(left, np.minimum(col * 1.15, 255), lead=0)
        hd.polygon(body, fill=255)
    g = glow(halo, 18)[..., None]
    rgb = rgb * (1 - 0.7 * g) + CYAN * 0.9 * g
    rgb, lead = lay.apply(rgb, np.zeros((MH, MW), np.float32))
    rgb = rgb * (1 - 0.7 * lead[..., None]) + np.array([20, 20, 40], np.float32) * 0.7 * lead[..., None]
    return finish_mural(rng, rgb, stone, arr(lay.mask) / 255.0, 22)


# ---------------------------------------------------------------- clerestory glass atlas

def windows(rng):
    s = SIZE
    ys, xs = np.mgrid[0:s, 0:s].astype(np.float32)
    pts = rng.random((260, 2)) * s
    idx, gap = voronoi(pts, (s, s))
    glass = [np.array(v, np.float32) for v in ([150, 22, 38], [30, 62, 170], [90, 40, 150], [24, 120, 70])]
    cell = (pts[:, 0] // 256).astype(int) + 2 * (pts[:, 1] // 256).astype(int)
    rgb = np.stack(glass)[cell][idx] * (0.8 + 0.3 * tile_noise(rng, (s, s), (24, 2), 3))[..., None]
    lx, ly = xs % 256, ys % 256
    border = (lx < 16) | (lx > 239) | (ly < 16) | (ly > 239)
    rgb[border] = GOLD * 0.9
    lead = ((np.abs(lx - 16) < 2.5) | (np.abs(lx - 239) < 2.5) | (np.abs(ly - 16) < 2.5) | (np.abs(ly - 239) < 2.5)
            | (lx < 3) | (lx > 252) | (ly < 3) | (ly > 252)).astype(np.float32)
    lead = np.maximum(lead, np.clip((2.0 - gap) / 1.2, 0, 1) * ~border)

    lay = Layer((s, s))

    def P(ox, oy, pts_):
        return [(ox + x, oy + y) for x, y in pts_]

    def E(ox, oy, x0, y0, x1, y1):
        return (ox + x0, oy + y0, ox + x1, oy + y1)

    ox, oy = 0, 0   # crown on ruby glass
    lay.poly(P(ox, oy, [(64, 165), (64, 90), (96, 132), (128, 70), (160, 132), (192, 90), (192, 165)]), GOLD)
    lay.poly(P(ox, oy, [(60, 160), (196, 160), (196, 196), (60, 196)]), GOLD * 0.85)
    for x, y, rr, col in ((64, 86, 9, WHITE), (128, 66, 10, WHITE), (192, 86, 9, WHITE), (128, 178, 11, RUBY),
                          (90, 178, 8, EMERALD), (166, 178, 8, EMERALD)):
        lay.ellipse(E(ox, oy, x - rr, y - rr, x + rr, y + rr), col)
    ox, oy = 256, 0  # key on blue glass
    key = [(100, 52, 156, 108)]
    lay.ellipse(E(ox, oy, 76, 40, 150, 114), GOLD)
    lay.ellipse(E(ox, oy, 96, 60, 130, 94), glass[1])
    shaft = rotated(P(ox, oy, [(104, 112), (122, 112), (122, 222), (104, 222)]), ox + 113, oy + 128, -35)
    lay.poly(shaft, GOLD)
    for ty in (190, 210):
        lay.poly(rotated(P(ox, oy, [(122, ty - 8), (150, ty - 8), (150, ty + 6), (122, ty + 6)]), ox + 113, oy + 128, -35),
                 GOLD * 0.9)
    del key
    ox, oy = 0, 256  # gem on violet glass
    tones = (np.array([90, 230, 245], np.float32), np.array([50, 170, 210], np.float32), np.array([30, 120, 170], np.float32))
    lay.poly(P(ox, oy, [(100, 92), (156, 92), (166, 122), (90, 122)]), tones[0])
    lay.poly(P(ox, oy, [(72, 92), (100, 92), (90, 122), (48, 122)]), tones[1])
    lay.poly(P(ox, oy, [(156, 92), (184, 92), (208, 122), (166, 122)]), tones[1])
    lay.poly(P(ox, oy, [(48, 122), (128, 122), (128, 212)]), tones[1])
    lay.poly(P(ox, oy, [(128, 122), (208, 122), (128, 212)]), tones[2])
    lay.ellipse(E(ox, oy, 104, 98, 118, 112), WHITE, lead=0)
    ox, oy = 256, 256  # skull on green glass
    bone = (232, 226, 205)
    lay.ellipse(E(ox, oy, 74, 52, 182, 164), bone)
    lay.poly(P(ox, oy, [(98, 148), (158, 148), (150, 204), (106, 204)]), bone)
    lay.ellipse(E(ox, oy, 88, 96, 122, 132), (120, 20, 30))
    lay.ellipse(E(ox, oy, 134, 96, 168, 132), (120, 20, 30))
    lay.poly(P(ox, oy, [(128, 138), (138, 158), (118, 158)]), (40, 30, 30))
    for tx in (110, 122, 134, 146):
        lay.poly(P(ox, oy, [(tx - 4, 176), (tx + 4, 176), (tx + 4, 202), (tx - 4, 202)]), (190, 184, 165), lead=2)

    rgb, lead = lay.apply(rgb, lead)
    piece = 0.85 + 0.3 * rng.random(len(pts)).astype(np.float32)
    glow_c = 0.9 + 0.25 * np.exp(-(((lx - 128) ** 2 + (ly - 128) ** 2) / (2 * 90.0 ** 2)))
    rgb = rgb * (piece[idx] * glow_c)[..., None]
    rgb = rgb * (1 - lead[..., None]) + LEAD * lead[..., None]
    return to_image(rgb), Image.fromarray(normal_map(lead, 1.5))


TEXTURES = [('rot_sigil', sigil), ('rot_chest', chest), ('rot_crystal', crystal), ('rot_window', windows)]


def main():
    for i, (name, painter) in enumerate(TEXTURES):
        img, nm = painter(np.random.default_rng(1500 + i))
        img.save(os.path.join(ASSETS, name + '.jpg'), quality=90)
        nm.save(os.path.join(ASSETS, name + '_nm.jpg'), quality=92)
        print('wrote Assets/%s.jpg (+ _nm)' % name)
    print('registered %d new aliases in bin/textures.dat' % register([n for n, _ in TEXTURES]))
    subprocess.run([sys.executable, os.path.join(ROOT, 'tools', 'generate_asset_index.py')], check=True)


if __name__ == '__main__':
    main()
