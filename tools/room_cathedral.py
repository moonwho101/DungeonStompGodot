"""Build ROOM14, the Drowned Cathedral: a cruciform Gothic cathedral from the dungeon's own blocks.

  * West front: the main ROOM05 arch under a gable with a great rose window.
  * Nave: six bays under a pointed rib vault (~950 high), with ridge rib and keystone bosses.
    Totem piers carry a pointed arcade opening into low side aisles; above it a triforium of
    spiral niches; slender teal shafts carry the ribs.
  * Aisles: flat-ceilinged, each bay with a tall stained-glass lancet; torches between them.
  * Colour (textures painted by tools/cathedral_textures.py): leaded-glass lancets with loot
    medallions (sword, shield, potion), arcane rune portals in the rose windows, a starry vault
    with gilded ribs, a glowing rune runner, skull and dragon-eye guild banners on the nave piers
    and a d20 altar frontal.
  * Crossing: four great piers lift a lantern tower (~1170) with blind lancets and a rosette
    ceiling; a stone corona chandelier and a hanging crystal float above the floor labyrinth.
  * Transepts: vaulted arms ending in the north and south arches, each under a rose gable.
  * Apse: a short choir ending in a ribbed pointed half-dome over an altar with a floating
    crystal and two obelisks.

The walkable floor is flat and continuous; everything above head height is decoration.

Usage:
  python tools/room_cathedral.py            # add/replace ROOM14 in bin/Objects.dat
  python tools/room_cathedral.py --dry-run  # only print the generator data
"""
import argparse
import math
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import room_builder as rb  # noqa: E402
from room_rotunda import (DOOR_OPENING, FY, Kit, WallFrame, annulus, arch_triangles, band,  # noqa: E402
                          box_ring, disc, regular, rot_xz)

NAME = 'ROOM14'

W, OUT = 220.0, 360.0                 # nave half width, aisle outer walls
WEST, WEXIT = -920.0, -923.0          # west front wall and exit
CX0, CX1, CXC = 280.0, 720.0, 500.0   # crossing / transepts span x CX0..CX1
TZ, TEXIT = 640.0, 643.0              # transept end walls and exits
AX, AR = 900.0, 220.0                 # apse centre and radius
DECAL_Y = FY + 1.0

AISLE_Y, TRI_Y, SPRING = 420.0, 440.0, 640.0
VR = 330.0                            # pointed vault: two arcs of radius VR
VOFF = VR - W
N_PROF = 5
TOWER_Y, TOWER_TOP = 960.0, 1170.0

PIERS = [280.0, 80.0, -120.0, -320.0, -520.0, -720.0, -920.0]
PIER_HALF = [48.0, 30.0, 30.0, 30.0, 30.0, 30.0, 30.0]
ARCH_SH, ARCH_PK = 300.0, 380.0
SPIRALS = ('corridor06', 'corridor07')


def wall_uv(s, y):
    # corridor03 is a 2:1 totem relief
    return (s / 520.0, (2000.0 - y) / 280.0)


# ---------------------------------------------------------------- helpers

def profile():
    """Pointed vault cross-section as (lateral, y), from +W over the apex to -W."""
    amax = math.acos(VOFF / VR)
    right = [(-VOFF + VR * math.cos(amax * i / N_PROF), SPRING + VR * math.sin(amax * i / N_PROF))
             for i in range(N_PROF + 1)]
    right[0] = (W, SPRING)
    right[-1] = (0.0, right[-1][1])
    return right + [(-lat, y) for lat, y in reversed(right[:-1])]


PROFILE = profile()
PEAK = PROFILE[N_PROF][1]


def inset(lat, y, d):
    """Moves a profile point d units into the vault (towards its arc centre)."""
    if abs(lat) < 1e-6:
        return (0.0, y - d)
    cx = -VOFF if lat > 0 else VOFF
    vx, vy = cx - lat, SPRING - y
    ln = math.hypot(vx, vy)
    return (lat + vx / ln * d, y + vy / ln * d)


def shifted(sub, dx=0.0, dz=0.0, mirror_z=False):
    out = []
    for tex, verts in sub.tris:
        out.append((tex, [(x + dx, y, (-z if mirror_z else z) + dz, u, v) for x, y, z, u, v in verts]))
    return out


def rect(kit, frame, tex, s0, s1, y0, y1, uv=wall_uv):
    if s1 - s0 > 1e-6 and y1 - y0 > 1e-6:
        frame.surface(kit, tex, [(s0, y0), (s1, y0), (s1, y1), (s0, y1)], uv)


def pierced_wall(kit, frame, s0, s1, y0, y1, niches, depth=26.0, tex='corridor03'):
    """Wall rectangle with recessed pointed niches (c, half, sill, shoulder, peak, back texture)."""
    prev = s0
    for c, half, sill, sh, pk, back in niches:
        a, b = c - half, c + half
        rect(kit, frame, tex, prev, a, y0, y1)
        rect(kit, frame, tex, a, b, y0, sill)
        frame.surface(kit, tex, [(a, sh), (c, pk), (b, sh), (b, y1), (a, y1)], wall_uv)
        hole = [(a, sill), (b, sill), (b, sh), (c, pk), (a, sh)]
        frame.surface(kit, back, hole,
                      lambda s, y, a=a, b=b, sill=sill, pk=pk: ((s - a) / (b - a), (pk - y) / (pk - sill)), depth)
        for i in range(len(hole)):
            (sa, ya), (sb, yb) = hole[i], hole[(i + 1) % len(hole)]
            span = math.hypot(sb - sa, yb - ya) / 120.0
            kit.quad('entrance_uni1', frame.at(sa, ya) + (0.0, 0.0), frame.at(sb, yb) + (span, 0.0),
                     frame.at(sb, yb, depth) + (span, 0.3), frame.at(sa, ya, depth) + (0.0, 0.3))
        prev = b
    rect(kit, frame, tex, prev, s1, y0, y1)


def profile_s(frame, to_xz):
    """The vault profile in a wall's (s, y), ordered by descending s."""
    pts = [(frame.s_of(*to_xz(lat)), y) for lat, y in PROFILE]
    return pts if pts[0][0] > pts[-1][0] else list(reversed(pts))


def door_pts(frame, exit_pos, k):
    pts = []
    for lat, y in DOOR_OPENING:
        dx, dz = rot_xz(0.0, lat, k)
        pts.append((frame.s_of(exit_pos[0] + dx, exit_pos[1] + dz), y))
    return pts if pts[0][0] < pts[-1][0] else list(reversed(pts))


def rose(kit, frame, sc, yc, r):
    """Rose window: a rosette disc framed by a teal ring, 2 units proud of the wall."""
    n, ring = 16, r + 18.0
    centre = frame.at(sc, yc, -2.0)
    pts = [(math.cos(2 * math.pi * i / n), math.sin(2 * math.pi * i / n)) for i in range(n)]
    for i in range(n):
        (c0, s0), (c1, s1) = pts[i], pts[(i + 1) % n]
        kit.tri('cath_rose', centre + (0.5, 0.5),
                frame.at(sc + r * c0, yc + r * s0, -2.0) + (0.5 + c0 / 2, 0.5 - s0 / 2),
                frame.at(sc + r * c1, yc + r * s1, -2.0) + (0.5 + c1 / 2, 0.5 - s1 / 2))
        kit.quad('cath_gold', frame.at(sc + r * c0, yc + r * s0, -2.0) + (i / 4.0, 0.0),
                 frame.at(sc + r * c1, yc + r * s1, -2.0) + ((i + 1) / 4.0, 0.0),
                 frame.at(sc + ring * c1, yc + ring * s1, -2.0) + ((i + 1) / 4.0, 0.25),
                 frame.at(sc + ring * c0, yc + ring * s0, -2.0) + (i / 4.0, 0.25))


def vault(kit, mapfn, a0, a1, tex='cath_vault'):
    """Pointed barrel vault; mapfn(a, lat, y) -> (x, y, z), a runs along the vault's axis."""
    u = 0.0
    for (l0, y0), (l1, y1) in zip(PROFILE, PROFILE[1:]):
        du = math.hypot(l1 - l0, y1 - y0) / 200.0
        kit.quad(tex, mapfn(a0, l0, y0) + (u, a0 / 200.0), mapfn(a1, l0, y0) + (u, a1 / 200.0),
                 mapfn(a1, l1, y1) + (u + du, a1 / 200.0), mapfn(a0, l1, y1) + (u + du, a0 / 200.0))
        u += du


def rib(kit, mapfn, prof=PROFILE, half=10.0, d=16.0, tex='cath_gold'):
    """Rib following prof just under the vault; mapfn(off, lat, y), off across the rib."""
    u = 0.0
    for p, q in zip(prof, prof[1:]):
        pi, qi = inset(*p, d), inset(*q, d)
        du = math.hypot(q[0] - p[0], q[1] - p[1]) / 100.0
        kit.quad(tex, mapfn(-half, *pi) + (u, 0.0), mapfn(half, *pi) + (u, 0.25),
                 mapfn(half, *qi) + (u + du, 0.25), mapfn(-half, *qi) + (u + du, 0.0))
        for off in (-half, half):
            kit.quad(tex, mapfn(off, *p) + (u, 0.0), mapfn(off, *q) + (u + du, 0.0),
                     mapfn(off, *qi) + (u + du, 0.15), mapfn(off, *pi) + (u, 0.15))
        u += du


def ridge(kit, mapfn, a0, a1, half=10.0, d=16.0):
    """Ridge rib along the apex; mapfn(a, lat, y)."""
    ys = SPRING + math.sqrt(VR ** 2 - (half + VOFF) ** 2)
    yb = PEAK - d
    du = (a1 - a0) / 100.0
    kit.quad('cath_gold', mapfn(a0, -half, yb) + (0.0, 0.0), mapfn(a1, -half, yb) + (du, 0.0),
             mapfn(a1, half, yb) + (du, 0.25), mapfn(a0, half, yb) + (0.0, 0.25))
    for off in (-half, half):
        kit.quad('cath_gold', mapfn(a0, off, ys) + (0.0, 0.0), mapfn(a1, off, ys) + (du, 0.0),
                 mapfn(a1, off, yb) + (du, 0.15), mapfn(a0, off, yb) + (0.0, 0.15))


def boss(kit, x, z, y=PEAK - 17.0, r=26.0):
    sub = Kit()
    disc(sub, 'corridor10', regular(8, r), y, r)
    kit.tris += shifted(sub, x, z)


def capital(kit, cx, cz, h0, h1, y0, y1, tex='corridor05'):
    sq = ((1, 1), (-1, 1), (-1, -1), (1, -1))
    lo = [(cx + i * h0, cz + j * h0) for i, j in sq]
    hi = [(cx + i * h1, cz + j * h1) for i, j in sq]
    for i in range(4):
        n = (i + 1) % 4
        kit.quad(tex, (lo[i][0], y0, lo[i][1], 0.2, 0.97), (lo[n][0], y0, lo[n][1], 0.8, 0.97),
                 (hi[n][0], y1, hi[n][1], 0.97, 0.03), (hi[i][0], y1, hi[i][1], 0.03, 0.03))


def plinth(kit, cx, cz, half, y0, y1):
    top = box_ring(kit, 'entrance_uni2', cx, cz, 0.0, half, y0, y1)
    kit.fan('entrance_uni1', [(x, y1, z, x / 80.0, z / 80.0) for x, z in top])


def block(kit, side, top, x0, x1, z0, z1, y0, y1):
    c = [(x0, z0), (x1, z0), (x1, z1), (x0, z1)]
    for i in range(4):
        (ax, az), (bx, bz) = c[i], c[(i + 1) % 4]
        du = math.hypot(bx - ax, bz - az) / 100.0
        kit.quad(side, (ax, y0, az, 0.0, 1.0), (bx, y0, bz, du, 1.0), (bx, y1, bz, du, 0.0), (ax, y1, az, 0.0, 0.0))
    kit.fan(top, [(x, y1, z, x / 100.0, z / 100.0) for x, z in c])


def crystal(kit, cx, cz, ymid, r, top, bottom, sides=8):
    ring = [(cx + x, cz + z) for x, z in regular(sides, r, math.pi / sides)]
    up, down = (cx, ymid + top, cz, 0.5, 0.0), (cx, ymid - bottom, cz, 0.5, 1.0)
    for i, (x, z) in enumerate(ring):
        nx, nz = ring[(i + 1) % sides]
        kit.tri('entrance_uni1', up, (x, ymid, z, 0.0, 0.5), (nx, ymid, nz, 1.0, 0.5))
        kit.tri('corridor09', down, (nx, ymid, nz, 1.0, 0.5), (x, ymid, z, 0.0, 0.5))


# ---------------------------------------------------------------- the north half (mirrored to the south)

def north_half():
    kit = Kit()

    # nave arcade: pointed arches on totem piers, triforium niches above
    arcade = WallFrame((CX0, W), (WEST, W))   # s = CX0 - x
    outline = [(0.0, FY)]
    bays = []
    for i in range(len(PIERS) - 1):
        a, b = CX0 - PIERS[i] + PIER_HALF[i], CX0 - PIERS[i + 1] - PIER_HALF[i + 1]
        c = (a + b) / 2
        outline += [(a, FY), (a, ARCH_SH), (c, ARCH_PK), (b, ARCH_SH), (b, FY)]
        bays.append((a, b, c))
    L = CX0 - WEST
    outline += [(L, FY), (L, TRI_Y), (0.0, TRI_Y)]
    arcade.surface(kit, 'corridor03', outline, wall_uv)
    for a, b, c in bays:   # archivolt soffits
        for (s0, y0), (s1, y1) in (((a, ARCH_SH), (c, ARCH_PK)), ((c, ARCH_PK), (b, ARCH_SH))):
            kit.quad('entrance_uni1', arcade.at(s0, y0, -30.0) + (0.0, 0.0), arcade.at(s1, y1, -30.0) + (1.0, 0.0),
                     arcade.at(s1, y1, 30.0) + (1.0, 0.5), arcade.at(s0, y0, 30.0) + (0.0, 0.5))
    tri_niches = [(CX0 - (PIERS[i] + PIERS[i + 1]) / 2, 50.0, 470.0, 560.0, 605.0, SPIRALS[i % 2])
                  for i in range(len(PIERS) - 1)]
    pierced_wall(kit, arcade, 0.0, L, TRI_Y, SPRING, tri_niches, depth=24.0)

    for i, x in enumerate(PIERS[1:-1]):
        # heraldic banner on the nave face, hung from a gilded rod; red and blue alternate
        z, u0 = W - 31.0, 0.0 if i % 2 == 0 else 0.5
        kit.quad('cath_banner', (x - 28.0, 190.0, z, u0 + 0.5, 1.0), (x + 28.0, 190.0, z, u0, 1.0),
                 (x + 28.0, 400.0, z, u0, 0.0), (x - 28.0, 400.0, z, u0 + 0.5, 0.0))
        block(kit, 'cath_gold', 'cath_gold', x - 36.0, x + 36.0, W - 37.0, W - 31.0, 400.0, 407.0)
        plinth(kit, x, W, 40.0, FY, FY + 20)
        box_ring(kit, 'corridor03', x, W, 0.0, 30.0, FY + 20, AISLE_Y, 0.12, 0.38, 0.0, 2.0)
        capital(kit, x, W, 30.0, 40.0, AISLE_Y, TRI_Y)
        box_ring(kit, 'entrance_uni1', x, W - 10.0, 0.0, 10.0, TRI_Y, SPRING, 0.0, 0.2, 0.0, 2.0)  # vault shaft

    # aisle: ceiling and outer wall with a lancet per bay
    kit.quad('cath_vault', (WEST, AISLE_Y, W, WEST / 200, W / 200), (CX0, AISLE_Y, W, CX0 / 200, W / 200),
             (CX0, AISLE_Y, OUT, CX0 / 200, OUT / 200), (WEST, AISLE_Y, OUT, WEST / 200, OUT / 200))
    outer = WallFrame((CX0, OUT), (WEST, OUT))
    lancets = [(CX0 - (PIERS[i] + PIERS[i + 1]) / 2, 45.0, 130.0, 320.0, 370.0, 'cath_glass')
               for i in range(len(PIERS) - 1)]
    pierced_wall(kit, outer, 0.0, L, FY, AISLE_Y, lancets, depth=30.0)

    # transept arm
    tw = WallFrame((CX0, TZ), (CX0, W))       # s = TZ - z
    pierced_wall(kit, tw, 0.0, TZ - OUT, FY, SPRING, [((TZ - OUT) / 2, 45.0, 130.0, 470.0, 540.0, 'cath_glass')])
    rect(kit, tw, 'corridor03', TZ - OUT, TZ - W, AISLE_Y, SPRING)
    te = WallFrame((CX1, W), (CX1, TZ))       # s = z - W
    pierced_wall(kit, te, 0.0, TZ - W, FY, SPRING, [(500.0 - W, 45.0, 130.0, 470.0, 540.0, 'cath_glass')])

    def tmap(a, lat, y):
        return (CXC + lat, y, a)
    vault(kit, tmap, W, TZ)
    ridge(kit, tmap, W, TZ)
    for zr in (W + 10.0, 430.0):
        rib(kit, lambda off, lat, y, zr=zr: (CXC + lat, y, zr + off))
        boss(kit, CXC, zr)

    # crossing tower, north face: wall over the transept vault, then blind lancets
    tn = WallFrame((CX1, W), (CX0, W))        # s = CX1 - x
    tower_face(kit, tn, lambda lat: (CXC + lat, W))

    # choir wall with one tall lancet
    choir = WallFrame((AX, W), (CX1, W))      # s = AX - x
    pierced_wall(kit, choir, 0.0, AX - CX1, FY, SPRING, [((AX - CX1) / 2, 45.0, 130.0, 470.0, 540.0, 'cath_glass')])
    return kit


def tower_face(kit, frame, to_xz):
    hole = profile_s(frame, to_xz)
    frame.surface(kit, 'corridor03', list(reversed(hole)) + [(frame.len, TOWER_Y), (0.0, TOWER_Y)], wall_uv)
    pierced_wall(kit, frame, 0.0, frame.len, TOWER_Y, TOWER_TOP,
                 [(110.0, 45.0, 990.0, 1090.0, 1130.0, 'corridor06'), (330.0, 45.0, 990.0, 1090.0, 1130.0, 'corridor07')])


# ---------------------------------------------------------------- the rest

def floor(kit):
    def flat(x0, x1, z0, z1, tex='corridor01', y=FY, scale=256.0):
        kit.quad(tex, (x0, y, z0, x0 / scale, z0 / scale), (x1, y, z0, x1 / scale, z0 / scale),
                 (x1, y, z1, x1 / scale, z1 / scale), (x0, y, z1, x0 / scale, z1 / scale))
    flat(WEST, CX0, -OUT, OUT)
    flat(CX0, CX1, -TZ, TZ)
    flat(CX1, AX, -W, W)
    arc = [(AX + AR * math.cos(math.radians(a)), AR * math.sin(math.radians(a))) for a in range(-90, 91, 15)]
    kit.fan('corridor01', [(AX, FY, 0.0, AX / 256, 0.0)] + [(x, FY, z, x / 256, z / 256) for x, z in arc])

    # labyrinth medallion under the crossing, runners to every door and the altar
    sub = Kit()
    disc(sub, 'corridor10', regular(16, 110.0), DECAL_Y, 110.0)
    for r0, r1 in ((150.0, 166.0), (198.0, 214.0)):
        annulus(sub, 'entrance_uni1', regular(16, r1), regular(16, r0), DECAL_Y, lambda x, z: (x / 80.0, z / 80.0))
    kit.tris += shifted(sub, CXC)
    r_out = 214.0 * math.cos(math.pi / 16)
    for x0, x1 in ((WEST, CXC - r_out), (CXC + r_out, 860.0)):
        # crimson runner: u runs along it (one repeat per 144 units), v spans its width
        kit.quad('cath_carpet', (x0, DECAL_Y, -36.0, x0 / 144.0, 1.0), (x1, DECAL_Y, -36.0, x1 / 144.0, 1.0),
                 (x1, DECAL_Y, 36.0, x1 / 144.0, 0.0), (x0, DECAL_Y, 36.0, x0 / 144.0, 0.0))
        for sz in (1, -1):
            flat(x0, x1, *sorted((sz * 36.0, sz * 46.0)), 'entrance_uni1', DECAL_Y, 100.0)
    for sz in (1, -1):
        z0, z1 = sorted((sz * r_out, sz * TZ))
        flat(CXC - 30.0, CXC + 30.0, z0, z1, 'entrance_uni2', DECAL_Y, 100.0)


def west_front(kit):
    wf = WallFrame((WEST, OUT), (WEST, -OUT))   # s = OUT - z
    L = 2 * OUT
    gable = profile_s(wf, lambda lat: (WEST, lat))
    outline = ([(0.0, FY)] + door_pts(wf, (WEXIT, 0.0), 2) + [(L, FY), (L, AISLE_Y), (OUT + W, AISLE_Y)]
               + gable + [(OUT - W, AISLE_Y), (0.0, AISLE_Y)])
    wf.surface(kit, 'corridor03', outline, wall_uv)
    rose(kit, wf, OUT, 760.0, 150.0)


def transept_end(kit, sz):
    frame = WallFrame((CX1, TZ), (CX0, TZ)) if sz > 0 else WallFrame((CX0, -TZ), (CX1, -TZ))
    exit_pos, k = ((CXC, TEXIT), 1) if sz > 0 else ((CXC, -TEXIT), 3)
    gable = profile_s(frame, lambda lat: (CXC + lat, sz * TZ))
    outline = [(0.0, FY)] + door_pts(frame, exit_pos, k) + [(frame.len, FY)] + gable
    frame.surface(kit, 'corridor03', outline, wall_uv)
    rose(kit, frame, frame.len / 2, 780.0, 105.0)


def nave_and_choir_vaults(kit):
    def nmap(a, lat, y):
        return (a, y, lat)
    vault(kit, nmap, WEST, CX0)
    ridge(kit, nmap, WEST, CX0)
    for x in PIERS[1:-1] + [CX0 - 10.0]:
        rib(kit, lambda off, lat, y, x=x: (x + off, y, lat))
        boss(kit, x, 0.0)
    vault(kit, nmap, CX1, AX)
    ridge(kit, nmap, CX1, AX)
    rib(kit, lambda off, lat, y: (CX1 + 10.0 + off, y, lat))
    boss(kit, CX1 + 10.0, 0.0)


def crossing(kit):
    for x in (CX0, CX1):
        for z in (-W, W):
            plinth(kit, x, z, 60.0, FY, FY + 30)
            box_ring(kit, 'corridor03', x, z, 0.0, 48.0, FY + 30, SPRING - 40, 0.12, 0.38, 0.0, 3.0)
            capital(kit, x, z, 48.0, 60.0, SPRING - 40, SPRING)
    tower_face(kit, WallFrame((CX0, W), (CX0, -W)), lambda lat: (CX0, lat))
    tower_face(kit, WallFrame((CX1, -W), (CX1, W)), lambda lat: (CX1, lat))
    kit.quad('corridor08', (CX0, TOWER_TOP, -W, 0, 0), (CX1, TOWER_TOP, -W, 2.2, 0),
             (CX1, TOWER_TOP, W, 2.2, 2.2), (CX0, TOWER_TOP, W, 0, 2.2))

    sub = Kit()
    disc(sub, 'corridor10', regular(16, 180.0), TOWER_TOP - 2.0, 180.0)
    annulus(sub, 'entrance_uni1', regular(16, 200.0), regular(16, 180.0), TOWER_TOP - 2.0,
            lambda x, z: (x / 80.0, z / 80.0))
    # corona chandelier with a hanging crystal
    c_out, c_in = regular(16, 170.0), regular(16, 140.0)
    annulus(sub, 'entrance_uni1', c_out, c_in, 560.0, lambda x, z: (x / 80.0, z / 80.0))
    annulus(sub, 'corridor08', c_out, c_in, 530.0, lambda x, z: (x / 80.0, z / 80.0))
    band(sub, 'corridor05', c_out, 530.0, c_out, 560.0)
    band(sub, 'entrance_uni2', c_in, 530.0, c_in, 560.0)
    for i in range(4):
        a = math.radians(45 + 90 * i)
        box_ring(sub, 'corridor08', 155 * math.cos(a), 155 * math.sin(a), a, 4.0, 560.0, TOWER_TOP - 2.0)
    box_ring(sub, 'corridor08', 0.0, 0.0, 0.0, 4.0, 700.0, TOWER_TOP - 2.0)
    crystal(sub, 0.0, 0.0, 580.0, 70.0, 120.0, 140.0)
    kit.tris += shifted(sub, CXC)


def apse(kit):
    n = 8
    angs = [math.radians(-90 + 180 * i / n) for i in range(n + 1)]
    pts = [(AX + AR * math.cos(a), AR * math.sin(a)) for a in angs]
    for i in range(n):
        frame = WallFrame(pts[i], pts[i + 1])
        rect(kit, frame, 'corridor03' if i % 2 else 'corridor09', 0.0, frame.len, FY, SPRING,
             lambda s, y: (s / 140.0, (SPRING - y) / 300.0))
    right = PROFILE[:N_PROF + 1]
    for i in range(n):
        a0, a1 = angs[i], angs[i + 1]
        for (l0, y0), (l1, y1) in zip(right, right[1:]):
            kit.quad('cath_vault', (AX + l0 * math.cos(a0), y0, l0 * math.sin(a0), i / 2.0, y0 / 200.0),
                     (AX + l0 * math.cos(a1), y0, l0 * math.sin(a1), (i + 1) / 2.0, y0 / 200.0),
                     (AX + l1 * math.cos(a1), y1, l1 * math.sin(a1), (i + 1) / 2.0, y1 / 200.0),
                     (AX + l1 * math.cos(a0), y1, l1 * math.sin(a0), i / 2.0, y1 / 200.0))
    for a in angs[1:-1]:
        def amap(off, lat, y, a=a):
            return (AX + lat * math.cos(a) - off * math.sin(a), y, lat * math.sin(a) + off * math.cos(a))
        rib(kit, amap, right)
        r = AR - 9.0
        box_ring(kit, 'entrance_uni1', AX + r * math.cos(a), r * math.sin(a), a, 8.0, FY, SPRING, 0.0, 0.2, 0.0, 3.0)
    boss(kit, AX, 0.0)

    # altar, its floating crystal and two obelisks
    block(kit, 'entrance_uni2', 'entrance_uni1', AX - 15.0, AX + 15.0, -50.0, 50.0, FY, FY + 45.0)
    kit.quad('cath_cloth', (AX - 16.0, FY + 6, 35.0, 1.0, 1.0), (AX - 16.0, FY + 6, -35.0, 0.0, 1.0),
             (AX - 16.0, FY + 41, -35.0, 0.0, 0.0), (AX - 16.0, FY + 41, 35.0, 1.0, 0.0))
    crystal(kit, AX, 0.0, 300.0, 45.0, 90.0, 90.0)
    for sz in (1, -1):
        plinth(kit, AX, sz * 160.0, 24.0, FY, FY + 20)
        box_ring(kit, 'corridor03', AX, sz * 160.0, 0.0, 14.0, FY + 20, 300.0, 0.12, 0.38, 0.0, 2.0)
        apex = (AX, 345.0, sz * 160.0, 0.5, 0.0)
        sq = [(AX + i * 14.0, sz * 160.0 + j * 14.0) for i, j in ((1, 1), (-1, 1), (-1, -1), (1, -1))]
        for i in range(4):
            (x0, z0), (x1, z1) = sq[i], sq[(i + 1) % 4]
            kit.tri('corridor05', apex, (x0, 300.0, z0, 0.0, 1.0), (x1, 300.0, z1, 1.0, 1.0))
        crystal(kit, AX, sz * 160.0, 390.0, 16.0, 26.0, 26.0, 6)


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
        corners = [rot_xz(dx, lat, k) for dx, lat in ((-3.0, lat0), (0.0, lat0), (0.0, lat1), (-3.0, lat1))]
        kit.quad('corridor01', *[(ex + x, FY, ez + z, (ex + x) / 256.0, (ez + z) / 256.0) for x, z in corners])


def build_room():
    kit = Kit()
    floor(kit)
    half = north_half()
    kit.tris += half.tris + shifted(half, mirror_z=True)
    west_front(kit)
    transept_end(kit, 1)
    transept_end(kit, -1)
    nave_and_choir_vaults(kit)
    crossing(kit)
    apse(kit)
    doorways(kit)
    order = {}
    for tex, _ in kit.tris:
        order.setdefault(tex, len(order))
    kit.tris.sort(key=lambda t: order[t[0]])
    return kit.tris


# ---------------------------------------------------------------- generator data

def exits():
    return [((WEXIT, 0.0), 2, 'DIR_W'), ((CXC, TEXIT), 1, 'DIR_N'), ((CXC, -TEXIT), 3, 'DIR_S')]


def room_lights():
    """(x, y, z, r, g, b, type): fixed lights the generators always place with this room. The game
    draws a light 40 units above its y. An arcane glow fills the altar's floating crystal, cyan
    glows fill the obelisk crystals and a warm spotlight falls from the apse vault onto the altar."""
    return [(AX, 260.0, 0.0, 11.0, 4.0, 14.0, 'flicker'),
            (AX, 350.0, 160.0, 3.0, 12.0, 13.0, 'flicker'),
            (AX, 350.0, -160.0, 3.0, 12.0, 13.0, 'flicker'),
            (AX - 40.0, 560.0, 0.0, 1.0, 0.75, 0.35, 'Spotlight')]


def floor_slots():
    return [(-780.0, 0.0), (-580.0, 120.0), (-380.0, -120.0), (-180.0, 120.0), (20.0, -120.0), (180.0, 0.0),
            (500.0, 0.0), (500.0, 420.0), (500.0, -420.0), (780.0, 0.0), (-420.0, 290.0), (-20.0, -290.0),
            (620.0, -160.0)]


def torch_positions():
    """(x, z, rot): nave face of every pier, aisle walls between the lancets, west front,
    transept side walls and the apse."""
    out = []
    for x in PIERS[1:-1]:
        x = int(x)
        out += [(x, int(W - 50), 90), (x, -int(W - 50), 270), (x, int(OUT - 20), 90), (x, -int(OUT - 20), 270)]
    out += [(int(WEST + 20), 290, 180), (int(WEST + 20), -290, 180),
            (int(CX0 + 20), 600, 180), (int(CX1 - 20), 600, 0), (int(CX0 + 20), -600, 180), (int(CX1 - 20), -600, 0)]
    a = math.radians(33.75)
    r = AR * math.cos(math.pi / 16) - 20.0
    out += [(int(round(AX + r * math.cos(a))), int(round(r * math.sin(a))), 34),
            (int(round(AX + r * math.cos(a))), -int(round(r * math.sin(a))), 326)]
    return out


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument('--objects', default=rb.OBJECTS_DAT, help='path to Objects.dat')
    ap.add_argument('--dry-run', action='store_true', help="report only, don't write Objects.dat")
    args = ap.parse_args()

    tris = build_room()
    min_x, min_y, min_z, max_x, max_y, max_z = rb.bounds(tris)
    print('%s: %d triangles, y %.1f..%.1f' % (NAME, len(tris), min_y, max_y))
    print('  BOUNDING_BOXES_FULL: [%d, %d, %d, %d]' % (math.floor(min_x), math.floor(min_z), math.ceil(max_x), math.ceil(max_z)))
    for (x, z), _, d in exits():
        print('  exit: {"pos": [%g, %g], "out": %s}' % (x, z, d))
    print('  FLOOR_SLOTS: %s' % ', '.join('[%.1f, %.1f]' % s for s in floor_slots()))
    print('  TORCH_POSITIONS: %s' % ', '.join('[%d, %d, %d]' % t for t in torch_positions()))
    print('  ROOM_LIGHTS: %s' % ', '.join('[%.1f, %.1f, %.1f, %.1f, %.2f, %.2f, "%s"]' % l for l in room_lights()))
    if not args.dry_run:
        action, obj_id = rb.write_object(args.objects, NAME, tris)
        print('  %s OBJECT %d %s in %s' % (action, obj_id, NAME, args.objects))


if __name__ == '__main__':
    main()
