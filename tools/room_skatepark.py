"""Designs ROOM12, "the Undervault Skatepark": a stone skatepark carved out of the rock.

The whole floor is one continuous, smooth heightfield (shared vertices, no steps, ledges or gaps):
  * a flat stone deck (the "spine") runs from arch to arch through the middle, with coping strips
    along its edges; items, monsters and the exit portal always land on it,
  * on both sides the deck rolls into a long half-pipe valley whose bottom meanders, deepening
    into two bowls on each side, then sweeps up into a quarter pipe against the side walls,
  * at both ends the valleys curve up into quarter pipes against the end walls, so every
    channel is a closed, flowing bowl,
  * eight totem columns line the deck and hold the vaulted ceiling, which has rosettes over the
    four bowls.

Slopes stay under 45 degrees (where the player stands still) over most of the floor and steepen to
~58 at the lips, where the player slides back down like a skater. Nothing is steeper than 60, the
limit for ground.

Usage:
  python tools/room_skatepark.py            # add/replace ROOM12 in bin/Objects.dat
  python tools/room_skatepark.py --dry-run  # only print the generator data
"""
import argparse
import math
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import room_builder as rb  # noqa: E402
from room_observatory import offset_polygon  # noqa: E402
from room_rotunda import (DOOR_OPENING, FY, Kit, WallFrame, arch_triangles, box_ring, disc,  # noqa: E402
                          ear_clip, regular, rot_xz)

NAME = 'ROOM12'

E, EXIT, ZE = 720.0, 723.0, 620.0  # end walls at x = +-E (exits 3 beyond), side walls at z = +-ZE
SP = 180.0                         # half width of the flat deck
D, Q, LIP_SLOPE = 80.0, 60.0, 1.1  # valley depth, quarter pipe rise above the deck, lip steepness
BOWL_X, BOWL_R, BOWL_AMP = 330.0, 280.0, 0.2   # bowls deepen the valleys around x = +-BOWL_X
MEANDER, MEANDER_LEN = 0.06, 900.0
XR, WQ = 400.0, 140.0              # end quarter pipes start at |x| = XR and rise WQ at the walls
WALL_TOP, CEIL_Y, COVE_IN, BAND = 560.0, 600.0, 40.0, 40.0
DECAL_Y = FY + 1.0
COPING = 14.0

COLUMNS_X, COLUMN_Z, COL_HALF, COL_CAP = (-480.0, -160.0, 160.0, 480.0), SP - 20.0, 24.0, 520.0
ROSETTES = [(sx * BOWL_X, sz * 400.0) for sx in (1, -1) for sz in (1, -1)]

# Grid sample lines (denser where the surface bends most).
_OUT = [720, 695, 665, 630, 590, 545, 495, 450]
XS = sorted({float(s * v) for v in _OUT for s in (1, -1)} | {float(v) for v in range(-405, 406, 90)})
_ZS = [180, 205, 240, 285, 335, 390, 445, 500, 545, 585, 620]
ZS_POS = [float(z) for z in _ZS]


def smoothstep(a, b, x):
    t = min(1.0, max(0.0, (x - a) / (b - a)))
    return t * t * (3 - 2 * t)


def bump(d, r):
    return (1 + math.cos(math.pi * d / r)) / 2 if abs(d) < r else 0.0


def height(x, z):
    """Floor height above FY at (x, z)."""
    az = abs(z)
    if az <= SP:
        return 0.0
    u = (az - SP) / (ZE - SP)
    u0 = 0.5 + MEANDER * math.sin(2 * math.pi * x / MEANDER_LEN + (0.0 if z > 0 else math.pi))
    if u <= u0:
        ch = -D * (1 - math.cos(math.pi * u / u0)) / 2
    else:  # Hermite from the valley floor (flat) up to the lip (steep)
        t = (u - u0) / (1 - u0)
        m1 = LIP_SLOPE * (ZE - SP) * (1 - u0)
        ch = (2 * t ** 3 - 3 * t ** 2 + 1) * -D + (-2 * t ** 3 + 3 * t ** 2) * Q + (t ** 3 - t ** 2) * m1
    ch *= 1 + BOWL_AMP * bump(abs(x) - BOWL_X, BOWL_R)
    ramp = WQ * ((abs(x) - XR) / (E - XR)) ** 2 if abs(x) > XR else 0.0
    return ch + smoothstep(SP, SP + 120, az) * ramp


# ---------------------------------------------------------------- floor

def floor(kit):
    kit.quad('corridor01', (-E, FY, -SP, -E / 256, -SP / 256), (E, FY, -SP, E / 256, -SP / 256),
             (E, FY, SP, E / 256, SP / 256), (-E, FY, SP, -E / 256, SP / 256))
    for sz in (1, -1):
        kit.quad('entrance_uni2', (-E, DECAL_Y, sz * (SP - COPING), 0, 0), (E, DECAL_Y, sz * (SP - COPING), 2 * E / 60, 0),
                 (E, DECAL_Y, sz * SP, 2 * E / 60, 1), (-E, DECAL_Y, sz * SP, 0, 1))
        zs = [sz * z for z in ZS_POS]
        for i in range(len(XS) - 1):
            for j in range(len(zs) - 1):
                quad = [(XS[i], zs[j]), (XS[i + 1], zs[j]), (XS[i + 1], zs[j + 1]), (XS[i], zs[j + 1])]
                if sz < 0:
                    quad.reverse()
                pts = [(x, FY + height(x, z), z, x / 200.0, (z + height(x, z) * (1 if z > 0 else -1)) / 200.0)
                       for x, z in quad]
                kit.quad('entrance_uni1', *pts)


# ---------------------------------------------------------------- walls and ceiling

def wall(kit, frame, bottom, door=None):
    """bottom: [(s, y)] along the whole wall; door: (s_centre, sign, d0, d1) for the end walls,
    where the deck d0..d1 is flat and the arch opening is cut."""
    L = frame.len

    def uv(s, y):
        return (s / 520.0, (WALL_TOP - y) / 260.0)
    for (s0, y0), (s1, y1) in zip(bottom, bottom[1:]):
        if door and s0 >= door[2] - 1e-6 and s1 <= door[3] + 1e-6:
            continue
        kit.quad('entrance_uni2', frame.at(s0, y0) + (s0 / 90, 1), frame.at(s1, y1) + (s1 / 90, 1),
                 frame.at(s1, y1 + BAND) + (s1 / 90, 0), frame.at(s0, y0 + BAND) + (s0 / 90, 0))
    outline = []
    for s, y in bottom:
        if door and door[2] + 1e-6 < s < door[3] - 1e-6:
            continue
        if door and abs(s - door[2]) < 1e-6:
            c, sign = door[0], door[1]
            outline += [(s, y + BAND), (s, FY)]
            opening = DOOR_OPENING if sign > 0 else list(reversed(DOOR_OPENING))
            outline += [(c + sign * lat, yy) for lat, yy in opening]
            outline += [(door[3], FY), (door[3], FY + BAND)]
            continue
        if door and abs(s - door[3]) < 1e-6:
            continue
        outline.append((s, y + BAND))
    outline += [(L, WALL_TOP), (0.0, WALL_TOP)]
    frame.surface(kit, 'corridor03', outline, uv)


def walls(kit):
    zs = sorted([-z for z in ZS_POS] + ZS_POS)
    east = WallFrame((E, -ZE), (E, ZE))      # s = z + ZE
    wall(kit, east, [(z + ZE, FY + height(E, z)) for z in zs], (ZE, 1, ZE - SP, ZE + SP))
    west = WallFrame((-E, ZE), (-E, -ZE))    # s = ZE - z
    wall(kit, west, [(ZE - z, FY + height(-E, z)) for z in reversed(zs)], (ZE, -1, ZE - SP, ZE + SP))
    north = WallFrame((E, ZE), (-E, ZE))     # s = E - x
    wall(kit, north, [(E - x, FY + height(x, ZE)) for x in reversed(XS)])
    south = WallFrame((-E, -ZE), (E, -ZE))   # s = x + E
    wall(kit, south, [(x + E, FY + height(x, -ZE)) for x in XS])


def ceiling(kit):
    rect = [(E, -ZE), (E, ZE), (-E, ZE), (-E, -ZE)]
    inner = offset_polygon(rect, COVE_IN)
    for i in range(4):
        j = (i + 1) % 4
        span = math.hypot(rect[j][0] - rect[i][0], rect[j][1] - rect[i][1]) / 130.0
        kit.quad('corridor09', (rect[i][0], WALL_TOP, rect[i][1], 0.0, 1.0), (rect[j][0], WALL_TOP, rect[j][1], span, 1.0),
                 (inner[j][0], CEIL_Y, inner[j][1], span, 0.0), (inner[i][0], CEIL_Y, inner[i][1], 0.0, 0.0))
    kit.fan('corridor08', [(x, CEIL_Y, z, x / 200.0, z / 200.0) for x, z in inner])
    for cx, cz in ROSETTES:
        sub = Kit()
        disc(sub, 'corridor10', regular(12, 130.0), CEIL_Y - 2.0, 130.0)
        for tex, verts in sub.tris:
            kit.tris.append((tex, [(x + cx, y, z + cz, u, v) for x, y, z, u, v in verts]))


def columns(kit):
    for cx in COLUMNS_X:
        for sz in (1, -1):
            cz = sz * COLUMN_Z
            top = box_ring(kit, 'entrance_uni2', cx, cz, 0.0, 34.0, FY, FY + 24)
            kit.fan('entrance_uni1', [(x, FY + 24, z, x / 80.0, z / 80.0) for x, z in top])
            box_ring(kit, 'corridor03', cx, cz, 0.0, COL_HALF, FY + 24, COL_CAP, 0.12, 0.38, 0.0, 2.0)
            sq = ((1, 1), (-1, 1), (-1, -1), (1, -1))
            lo = [(cx + i * COL_HALF, cz + j * COL_HALF) for i, j in sq]
            hi = [(cx + i * 46.0, cz + j * 46.0) for i, j in sq]
            for i in range(4):
                n = (i + 1) % 4
                kit.quad('corridor05', (lo[i][0], COL_CAP, lo[i][1], 0.2, 0.97), (lo[n][0], COL_CAP, lo[n][1], 0.8, 0.97),
                         (hi[n][0], CEIL_Y, hi[n][1], 0.97, 0.03), (hi[i][0], CEIL_Y, hi[i][1], 0.03, 0.03))


def doorways(kit):
    arch = arch_triangles()
    lat0, lat1 = DOOR_OPENING[0][0], DOOR_OPENING[-1][0]
    for (ex, ez), k, _ in exits():
        for tex, verts in arch:
            out = []
            for x, y, z, u, v in verts:
                x, z = rot_xz(x, z, k)
                out.append((x + ex, y, z + ez, u, v))
            kit.tris.append((tex, out))
        corners = [rot_xz(dx, lat, k) for dx, lat in ((-(EXIT - E), lat0), (0.0, lat0), (0.0, lat1), (-(EXIT - E), lat1))]
        kit.quad('corridor01', *[(ex + x, FY, ez + z, (ex + x) / 256.0, (ez + z) / 256.0) for x, z in corners])


def build_room():
    kit = Kit()
    floor(kit)
    walls(kit)
    ceiling(kit)
    columns(kit)
    doorways(kit)
    order = {}
    for tex, _ in kit.tris:
        order.setdefault(tex, len(order))
    kit.tris.sort(key=lambda t: order[t[0]])
    return kit.tris


# ---------------------------------------------------------------- generator data

def exits():
    return [((EXIT, 0.0), 0, 'DIR_E'), ((-EXIT, 0.0), 2, 'DIR_W')]


def floor_slots():
    """All on the flat deck, clear of the columns."""
    return [(0.0, 0.0), (240.0, 0.0), (-240.0, 0.0), (420.0, 0.0), (-420.0, 0.0),
            (320.0, 100.0), (-320.0, -100.0), (80.0, -100.0), (-80.0, 100.0), (600.0, 80.0), (-600.0, -80.0)]


def torch_positions():
    """(x, z, rot): on the deck-facing side of every column, 20 units off its face."""
    out = []
    for cx in COLUMNS_X:
        for sz in (1, -1):
            out.append((int(cx), int(sz * (COLUMN_Z - COL_HALF - 20)), 90 if sz > 0 else 270))
    return out


def max_walkable_slope():
    worst = 0.0
    for x in range(-700, 701, 10):
        for z in range(190, 600, 5):
            for sz in (1, -1):
                gx = (height(x + 1, sz * z) - height(x - 1, sz * z)) / 2
                gz = (height(x, sz * (z + 1)) - height(x, sz * (z - 1))) / 2
                worst = max(worst, math.degrees(math.atan(math.hypot(gx, gz))))
    return worst


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument('--objects', default=rb.OBJECTS_DAT, help='path to Objects.dat')
    ap.add_argument('--dry-run', action='store_true', help="report only, don't write Objects.dat")
    args = ap.parse_args()

    tris = build_room()
    min_x, min_y, min_z, max_x, max_y, max_z = rb.bounds(tris)
    print('%s: %d triangles, y %.1f..%.1f, steepest floor %.0f deg' % (NAME, len(tris), min_y, max_y, max_walkable_slope()))
    print('  BOUNDING_BOXES_FULL: [%d, %d, %d, %d]' % (math.floor(min_x), math.floor(min_z), math.ceil(max_x), math.ceil(max_z)))
    for (x, z), _, d in exits():
        print('  exit: {"pos": [%g, %g], "out": %s}' % (x, z, d))
    print('  FLOOR_SLOTS: %s' % ', '.join('[%.1f, %.1f]' % s for s in floor_slots()))
    print('  TORCH_POSITIONS: %s' % ', '.join('[%d, %d, %d]' % t for t in torch_positions()))
    if not args.dry_run:
        action, obj_id = rb.write_object(args.objects, NAME, tris)
        print('  %s OBJECT %d %s in %s' % (action, obj_id, NAME, args.objects))


if __name__ == '__main__':
    main()
