#!/usr/bin/env python3
"""Generates Factory Frontier building sprites, grass decor and the cloud-shadow texture.

Run from the game/ folder:  python3 tools/gen_sprites.py
Needs: pillow, numpy.  All art is authored at 16 px per footprint tile.

Convention: every machine is drawn facing EAST (inputs on the west edge, outputs on the
east edge, exactly like building_defs.luau).  Rotated variants are produced by drawing
through a coordinate transform, so lighting always comes from the top-left of the screen.
"""
import os
import math
import numpy as np
from PIL import Image

OUT = os.path.join(os.path.dirname(__file__), "..", "spr")
BLD = os.path.join(OUT, "buildings")
os.makedirs(BLD, exist_ok=True)


def C(h, a=255):
    h = h.lstrip("#")
    return (int(h[0:2], 16), int(h[2:4], 16), int(h[4:6], 16), a)


def shade(c, f):
    return (max(0, min(255, int(c[0] * f))), max(0, min(255, int(c[1] * f))),
            max(0, min(255, int(c[2] * f))), c[3])


def mix(a, b, t):
    return tuple(int(a[i] * (1 - t) + b[i] * t) for i in range(4))


OUTLINE = C("1b2622")
STEEL_L, STEEL_M, STEEL_D = C("b4c4c2"), C("7b9290"), C("485c5a")
IN_C, OUT_C = C("65d8ca"), C("ffb36a")      # same colours as the in-game port markers
AMBER, GOLD = C("f0b23c"), C("f6d36a")


class Cv:
    """East-frame canvas that draws through a rotation of k * 90 degrees clockwise."""

    def __init__(self, w, h, k=0):
        self.w, self.h, self.k = w, h, k
        self.fw, self.fh = (w, h) if k % 2 == 0 else (h, w)
        self.im = Image.new("RGBA", (self.fw, self.fh), (0, 0, 0, 0))
        self.p = self.im.load()

    # continuous transform of an east-frame point into the final frame
    def tp(self, x, y):
        w, h = self.w, self.h
        for _ in range(self.k % 4):
            x, y = h - y, x
            w, h = h, w
        return x, y

    def _put(self, x, y, c):
        if 0 <= x < self.fw and 0 <= y < self.fh:
            if c[3] == 255:
                self.p[x, y] = c
            else:  # alpha-over
                d = self.p[x, y]
                a = c[3] / 255.0
                oa = d[3] / 255.0
                na = a + oa * (1 - a)
                if na <= 0:
                    return
                self.p[x, y] = tuple(int((c[i] * a + d[i] * oa * (1 - a)) / na) for i in range(3)) + (int(na * 255),)

    def frect(self, x0, y0, x1, y1):
        ax, ay = self.tp(x0, y0)
        bx, by = self.tp(x1, y1)
        return int(round(min(ax, bx))), int(round(min(ay, by))), int(round(max(ax, bx))), int(round(max(ay, by)))

    def rect(self, x0, y0, x1, y1, c):
        a, b, cc, d = self.frect(x0, y0, x1, y1)
        for y in range(b, d):
            for x in range(a, cc):
                self._put(x, y, c)

    def bevel(self, x0, y0, x1, y1, hi, lo):
        """Highlight on the final-frame top/left edge, shadow on bottom/right."""
        a, b, c, d = self.frect(x0, y0, x1, y1)
        for x in range(a, c):
            self._put(x, b, hi)
            self._put(x, d - 1, lo)
        for y in range(b, d):
            self._put(a, y, hi)
            self._put(c - 1, y, lo)
        self._put(c - 1, b, mix(hi, lo, .5))
        self._put(a, d - 1, mix(hi, lo, .5))

    def circle(self, cx, cy, r, c, ring=None):
        fx, fy = self.tp(cx, cy)
        for y in range(int(fy - r - 1), int(fy + r + 2)):
            for x in range(int(fx - r - 1), int(fx + r + 2)):
                d = math.hypot(x + .5 - fx, y + .5 - fy)
                if d <= r:
                    self._put(x, y, c if (ring is None or d <= r - 1) else ring)

    def pt(self, x, y, c):
        fx, fy = self.tp(x + .5, y + .5)
        self._put(int(fx), int(fy), c)

    def upright_pt(self, x, y, c):  # final-frame pixel (never rotated)
        self._put(x, y, c)

    def save(self, path):
        self.im.save(path)


# ---------------------------------------------------------------- shared parts
def body(cv, x0, y0, x1, y1, base, rivets=True):
    cv.rect(x0, y0, x1, y1, OUTLINE)
    cv.rect(x0 + 1, y0 + 1, x1 - 1, y1 - 1, base)
    cv.bevel(x0 + 1, y0 + 1, x1 - 1, y1 - 1, shade(base, 1.28), shade(base, .68))
    if rivets:
        for (rx, ry) in ((x0 + 2, y0 + 2), (x1 - 3, y0 + 2), (x0 + 2, y1 - 3), (x1 - 3, y1 - 3)):
            cv.rect(rx, ry, rx + 1, ry + 1, shade(base, 1.45))


def nub_in(cv, y, tip=IN_C):
    cv.rect(0, y - 3, 4, y + 3, OUTLINE)
    cv.rect(0, y - 2, 3, y + 2, STEEL_M)
    cv.rect(0, y - 2, 1, y + 2, tip)


def nub_out(cv, x, y, tip=OUT_C):
    cv.rect(x - 4, y - 3, x, y + 3, OUTLINE)
    cv.rect(x - 3, y - 2, x, y + 2, STEEL_M)
    cv.rect(x - 1, y - 2, x, y + 2, tip)


def gear(cv, cx, cy, r, base, hole=None):
    n = 8
    for i in range(n):
        a = i * 2 * math.pi / n
        tx, ty = cx + math.cos(a) * (r + 1.2), cy + math.sin(a) * (r + 1.2)
        cv.circle(tx, ty, 1.3, base)
    cv.circle(cx, cy, r, base, ring=shade(base, .65))
    cv.circle(cx, cy, max(1.0, r * .38), hole or OUTLINE)


# ------------------------------------------------------------------- 1x1 art
def belt(k, surface, slat, rail, stud):
    cv = Cv(16, 16, k)
    cv.rect(0, 0, 16, 16, OUTLINE)
    cv.rect(0, 3, 16, 13, surface)
    # rails: lit one is whichever lands nearer the top/left of the final frame
    r1 = cv.frect(0, 0, 16, 3)
    r2 = cv.frect(0, 13, 16, 16)
    lit1 = (r1[0] + r1[1]) <= (r2[0] + r2[1])
    for rr, lit in (((0, 0, 16, 3), lit1), ((0, 13, 16, 16), not lit1)):
        base = shade(rail, 1.18 if lit else .78)
        cv.rect(*rr, base)
    # inner edge shadows to give the belt depth
    cv.rect(0, 3, 16, 4, shade(surface, .7))
    cv.rect(0, 12, 16, 13, shade(surface, .85))
    for x in (2, 10):
        cv.pt(x, 1, stud)
        cv.pt(x + 1, 1, shade(stud, .7))
        cv.pt(x, 14, stud)
        cv.pt(x + 1, 14, shade(stud, .7))
    # faint centre guide (the game animates moving slats on top)
    for x in range(0, 16, 4):
        cv.pt(x, 8, slat)
        cv.pt(x + 1, 8, slat)
    return cv


def art_splitter(k):
    cv = Cv(16, 16, k)
    body(cv, 0, 0, 16, 16, C("8b7c3f"))
    cv.rect(0, 5, 16, 11, OUTLINE)             # input -> east channel
    cv.rect(0, 6, 16, 10, C("33383a"))
    cv.rect(5, 5, 11, 16, OUTLINE)             # south channel
    cv.rect(6, 6, 10, 16, C("33383a"))
    cv.circle(8, 8, 3.4, C("f0d36a"), ring=C("a8842a"))
    cv.pt(7, 7, C("fff4c0"))
    cv.rect(0, 6, 1, 10, IN_C)
    cv.rect(15, 6, 16, 10, OUT_C)
    cv.rect(6, 15, 10, 16, OUT_C)
    return cv


def art_pipe():
    cv = Cv(16, 16, 0)
    cv.rect(0, 5, 16, 11, OUTLINE)
    cv.rect(5, 0, 11, 16, OUTLINE)
    cv.rect(0, 6, 16, 10, C("6f8e88"))
    cv.rect(6, 0, 10, 16, C("6f8e88"))
    cv.rect(0, 6, 16, 7, C("a9c7bf"))
    cv.rect(6, 0, 7, 16, C("a9c7bf"))
    cv.rect(0, 9, 16, 10, C("44605b"))
    cv.rect(9, 0, 10, 16, C("44605b"))
    for (x, y) in ((1, 5), (1, 10), (14, 5), (14, 10)):   # flanges
        cv.rect(x, y, x + 1, y + 1, STEEL_L)
    cv.rect(5, 5, 11, 11, OUTLINE)
    cv.rect(6, 6, 10, 10, C("86a69e"))
    cv.circle(8, 8, 1.6, C("2a3a36"))
    return cv


# ------------------------------------------------------------- multi-tile art
# --------------------------------------------------------------- fixed (no ports)

# ------------------------------------------------------------ sized machines
def art_extractor(k):          # 2x2, output (1,0) east
    cv = Cv(32, 32, k)
    base = C("5b7a52")
    body(cv, 0, 0, 32, 32, base)
    cv.rect(3, 3, 29, 29, shade(base, .72))
    for x in range(4, 27, 6):                       # hazard stripes
        cv.rect(x, 1, x + 3, 2, C("f0c04a"))
        cv.rect(x, 30, x + 3, 31, C("f0c04a"))
    cv.circle(14, 17, 9.5, C("2a3a30"), ring=OUTLINE)
    cv.circle(14, 17, 7.6, C("c9d3cf"), ring=STEEL_M)
    for (dx, dy) in ((-3, -4), (0, -5), (3, -3), (4, 0), (3, 3), (0, 5), (-3, 4), (-5, 0)):
        cv.pt(13 + dx, 16 + dy, STEEL_D)
    cv.circle(14, 17, 4.2, C("33433a"), ring=STEEL_D)
    cv.circle(14, 17, 1.8, C("1b2622"))
    cv.rect(22, 4, 32, 12, OUTLINE)                 # ore chute to the output port
    cv.rect(22, 5, 31, 11, C("7a5a3a"))
    cv.rect(24, 6, 31, 10, C("c78b4a"))
    cv.rect(24, 6, 31, 7, C("e0a868"))
    cv.rect(31, 5, 32, 11, OUT_C)
    return cv


def art_seller(k):             # 2x2, inputs (0,0) and (0,1)
    cv = Cv(32, 32, k)
    body(cv, 0, 0, 32, 32, C("3d7d68"))
    cv.rect(5, 4, 29, 28, C("2a5a4c"))
    for y in range(7, 26, 6):
        for x in range(8, 14, 3):
            cv.pt(x, y, C("4fa88a"))
            cv.pt(x + 1, y + 1, C("4fa88a"))
    cv.circle(18, 16, 8.2, GOLD, ring=C("b88a2a"))
    cv.circle(18, 16, 6.2, C("e8b948"))
    glyph = ["01110", "10000", "01110", "00001", "01110"]
    for gy, row in enumerate(glyph):
        for gx, ch in enumerate(row):
            if ch == "1":
                cx = int(cv.fw * 18 / 32) - 2 + gx if k % 2 == 0 else cv.fw // 2 - 2 + gx
                cy = int(cv.fh * 16 / 32) - 2 + gy if k % 2 == 0 else cv.fh // 2 - 2 + gy
                cv.upright_pt(cx, cy, C("7a5416"))
    nub_in(cv, 8)
    nub_in(cv, 24)
    return cv


def art_lab(k):                # 2x2, inputs (0,0) and (0,1)
    cv = Cv(32, 32, k)
    body(cv, 0, 0, 32, 32, C("65578f"))
    cv.rect(5, 4, 29, 28, C("3f3563"))
    cv.circle(17, 16, 9.5, C("cbd8ef"), ring=C("8f9fc8"))
    cv.circle(17, 16, 7.4, C("a7e6ea"))
    cv.circle(14.5, 13.5, 2.6, C("f4ffff"))
    for (x, y, c) in ((7, 6, "ff8a8a"), (7, 24, "8affc0"), (27, 6, "ffe27a"), (27, 24, "8ad0ff")):
        cv.rect(x, y, x + 2, y + 2, C(c))
    nub_in(cv, 8)
    nub_in(cv, 24)
    return cv


def art_smelter(k):            # 2x2, in (0,0) west, out (1,0) east
    cv = Cv(32, 32, k)
    body(cv, 0, 0, 32, 32, C("8d5a3e"))
    cv.rect(4, 9, 28, 28, C("3a2b26"))
    cv.rect(6, 11, 26, 26, C("ff8a2a"))
    cv.rect(8, 13, 24, 24, C("ffc74a"))
    cv.rect(11, 16, 21, 22, C("fff0a0"))
    for x in range(8, 25, 4):
        cv.rect(x, 11, x + 1, 26, C("4a3a34"))
    for cx in (9, 23):                               # twin chimneys
        cv.circle(cx, 5, 2.8, C("2a2220"), ring=OUTLINE)
    cv.rect(4, 27, 28, 29, shade(C("8d5a3e"), .7))
    nub_in(cv, 8)
    nub_out(cv, 32, 8)
    return cv


def art_assembler(k):          # 3x2, inputs (0,0),(0,1) west, output (2,0) east
    cv = Cv(48, 32, k)
    body(cv, 0, 0, 48, 32, C("4a789c"))
    cv.rect(5, 4, 43, 28, C("2c4a63"))
    gear(cv, 24, 16, 6.2, C("dfe8ea"))
    gear(cv, 12, 17, 3.6, C("c9a05a"))
    gear(cv, 36, 17, 3.6, C("c9a05a"))
    cv.rect(8, 6, 40, 8, C("3b6482"))
    cv.rect(7, 6, 9, 8, C("f0c04a"))
    cv.rect(39, 24, 41, 26, C("f0c04a"))
    nub_in(cv, 8)
    nub_in(cv, 24)
    nub_out(cv, 48, 8)
    return cv


def art_foundry(k):            # 3x3, inputs (0,0),(0,2), outputs (2,0),(2,2)
    cv = Cv(48, 48, k)
    body(cv, 0, 0, 48, 48, C("86503a"))
    cv.rect(6, 5, 42, 43, C("2e2220"))
    cv.circle(24, 24, 14.5, C("4a3430"), ring=OUTLINE)
    cv.circle(24, 24, 12.2, C("ff7a22"))
    cv.circle(24, 24, 9.0, C("ffb83a"))
    cv.circle(23, 23, 5.2, C("fff0a0"))
    for (cx, cy) in ((10, 9), (38, 9), (10, 39), (38, 39)):
        cv.circle(cx, cy, 3.2, C("3a2f2c"), ring=OUTLINE)
    cv.rect(18, 20, 20, 22, C("ffffff80"))
    nub_in(cv, 8)
    nub_in(cv, 40)
    nub_out(cv, 48, 8, tip=C("c9d3d1"))
    nub_out(cv, 48, 40, tip=C("7a7470"))
    return cv


def art_assembly_plant(k):     # 4x3, inputs (0,0),(0,2), output (3,1)
    cv = Cv(64, 48, k)
    body(cv, 0, 0, 64, 48, C("3f6f8f"))
    cv.rect(6, 5, 58, 43, C("29455a"))
    for x in (9, 23, 37, 51 - 2):
        cv.rect(x, 8, x + 12, 16, OUTLINE)
        cv.rect(x + 1, 9, x + 11, 15, C("7fc4e0"))
        cv.rect(x + 1, 9, x + 5, 12, C("cfeefa"))
    gear(cv, 32, 31, 6.4, C("e0e8ea"))
    gear(cv, 17, 32, 4.0, C("c9a05a"))
    gear(cv, 47, 32, 4.0, C("c9a05a"))
    cv.rect(8, 21, 56, 23, C("3b6482"))
    cv.rect(56, 21, 58, 23, C("f0c04a"))
    nub_in(cv, 8)
    nub_in(cv, 40)
    nub_out(cv, 64, 24)
    return cv


def art_sorting_hub(k):        # 3x4, inputs x=0 y0..3, outputs x=2 y0..3
    cv = Cv(48, 64, k)
    body(cv, 0, 0, 48, 64, C("7d7342"))
    cv.rect(5, 3, 43, 61, C("3a3820"))
    lanes = [(8, C("c78b4a")), (24, C("c9d3d1")), (40, C("f0c04a")), (56, C("7a7470"))]
    for y, col in lanes:
        cv.rect(5, y - 3, 43, y + 4, OUTLINE)
        cv.rect(6, y - 2, 42, y + 3, C("2e3234"))
        cv.rect(6, y - 2, 42, y - 1, C("454b4e"))
        cv.circle(38, y + .5, 2.6, col, ring=OUTLINE)
        cv.circle(10, y + .5, 1.8, C("65d8ca"))
        nub_in(cv, y)
        nub_out(cv, 48, y, tip=col)
    for y in (16, 32, 48):
        cv.rect(14, y - 1, 34, y + 1, C("6a6034"))
        cv.rect(14, y - 1, 34, y, C("a09658"))
    return cv


def art_geothermal():          # 3x3, no ports
    cv = Cv(48, 48, 0)
    body(cv, 0, 0, 48, 48, C("5a4a42"))
    cv.rect(2, 2, 46, 46, C("3a302c"))
    for (x, y, r) in ((8, 8, 4), (40, 9, 3.2), (39, 40, 4.4), (9, 39, 3)):
        cv.circle(x, y, r, C("6a5c54"), ring=C("2a2220"))
    cv.rect(10, 12, 38, 36, OUTLINE)
    cv.rect(11, 13, 37, 35, C("b8683f"))
    cv.rect(11, 13, 37, 16, C("dd8d5c"))
    cv.rect(11, 32, 37, 35, C("8a4a2c"))
    cv.circle(24, 24, 8.2, C("2a2220"), ring=OUTLINE)
    cv.circle(24, 24, 6.4, C("ff8a2a"))
    cv.circle(24, 24, 3.8, C("ffd36a"))
    cv.rect(13, 38, 35, 41, C("c7c1b8"))
    cv.rect(13, 38, 35, 39, C("eee9de"))
    for x in (15, 21, 27, 33):
        cv.rect(x, 18, x + 2, 20, C("f3b27c"))
    return cv


def art_solar():               # 4x3, no ports
    cv = Cv(64, 48, 0)
    body(cv, 0, 0, 64, 48, C("6a7c82"))
    cv.rect(2, 2, 62, 46, C("1c3550"))
    for r in range(3):
        for c in range(4):
            x0 = 4 + c * 14
            y0 = 4 + r * 14
            cv.rect(x0, y0, x0 + 12, y0 + 12, C("0f2238"))
            cv.rect(x0 + 1, y0 + 1, x0 + 11, y0 + 11, C("2f6aa3"))
            cv.rect(x0 + 1, y0 + 1, x0 + 11, y0 + 3, C("4f94cf"))
            cv.rect(x0 + 6, y0 + 1, x0 + 7, y0 + 11, C("1f4c78"))
            for gy in (y0 + 4, y0 + 8):
                cv.rect(x0 + 1, gy, x0 + 11, gy + 1, C("1f4c78"))
            cv.pt(x0 + 2, y0 + 2, C("d6efff"))
    return cv


def art_battery():             # 3x2, no ports; gauge well interior = x 9..39, y 11..21
    cv = Cv(48, 32, 0)
    body(cv, 0, 0, 48, 32, C("3e8a82"))
    cv.rect(3, 3, 45, 29, C("245650"))
    for x in (8, 32):
        cv.rect(x, 1, x + 8, 4, OUTLINE)
        cv.rect(x + 1, 1, x + 7, 3, C("e0e8e4"))
    cv.rect(8, 10, 40, 22, OUTLINE)
    cv.rect(9, 11, 39, 21, C("12302c"))
    for x in range(14, 39, 5):
        cv.rect(x, 11, x + 1, 21, C("1c4640"))
    for x in (5, 43):
        for y in (6, 26):
            cv.rect(x - 1, y - 1, x + 1, y + 1, C("c7d6d2"))
    cv.rect(10, 24, 38, 27, C("163a35"))
    return cv


# ------------------------------------------------------------------ exporting
def export(name, fn, rotations):
    """Write <name>.png (east) plus <name>_south/_west/_north.png when rotations is True."""
    fn(0).save(os.path.join(BLD, name + ".png"))
    if rotations:
        for k, face in ((1, "south"), (2, "west"), (3, "north")):
            fn(k).save(os.path.join(BLD, f"{name}_{face}.png"))


def main():
    export("conveyor", lambda k: belt(k, C("2f3a3d"), C("43524f"), C("6f8785"), C("c9d3cf")), True)
    export("fast_belt", lambda k: belt(k, C("1d4850"), C("2f7f8c"), C("3f8f9a"), C("f0c04a")), True)
    export("extractor", art_extractor, True)
    export("seller", art_seller, True)
    export("lab", art_lab, True)
    export("smelter", art_smelter, True)
    export("assembler", art_assembler, True)
    export("splitter", art_splitter, True)
    export("foundry", art_foundry, True)
    export("assembly_plant", art_assembly_plant, True)
    export("sorting_hub", art_sorting_hub, True)
    art_pipe().save(os.path.join(BLD, "pipe.png"))
    art_geothermal().save(os.path.join(BLD, "geothermal_plant.png"))
    art_solar().save(os.path.join(BLD, "solar_array.png"))
    art_battery().save(os.path.join(BLD, "battery_bank.png"))
    make_decor()
    make_clouds()
    print("sprites written to", os.path.normpath(OUT))


# ------------------------------------------------------------- grass decoration
def make_decor():
    rng = np.random.default_rng(7)

    def tile():
        return Image.new("RGBA", (16, 16), (0, 0, 0, 0))

    def put(im, x, y, c):
        if 0 <= x < 16 and 0 <= y < 16:
            im.putpixel((x, y), c)

    # tufts of taller grass: a fan of three leaning blades
    for i in range(3):
        im = tile()
        for _ in range(2 if i == 0 else 3):
            bx, by = int(rng.integers(3, 13)), int(rng.integers(9, 14))
            for lean in (-1, 0, 1):
                h = int(rng.integers(3, 6))
                for j in range(h):
                    x = bx + lean * ((j + 1) // 2)
                    col = C("3f9a47") if j < h - 2 else (C("6fcf5c") if j < h - 1 else C("b4f58a"))
                    put(im, x, by - j, col)
            put(im, bx, by + 1, C("2f7a3a"))
        im.save(os.path.join(OUT, f"deco_tuft_{i + 1}.png"))
    # flowers
    for name, petal, core in (("white", "fafaf2", "f0c43a"), ("yellow", "ffd84a", "d98a1a"), ("pink", "ff9fc4", "ffe27a")):
        im = tile()
        for (fx, fy) in ((4, 5), (11, 9), (7, 12)):
            put(im, fx, fy + 1, C("2f7a3a"))
            put(im, fx, fy + 2, C("2f7a3a"))
            for (dx, dy) in ((1, 0), (-1, 0), (0, 1), (0, -1)):
                put(im, fx + dx, fy + dy, C(petal))
            put(im, fx, fy, C(core))
        im.save(os.path.join(OUT, f"deco_flower_{name}.png"))
    # pebbles
    im = tile()
    for (px, py, r) in ((4, 9, 2), (10, 5, 1), (11, 11, 2)):
        for y in range(-r, r + 1):
            for x in range(-r, r + 1):
                if x * x + y * y <= r * r + 1:
                    put(im, px + x, py + y, C("a9aea6") if (x + y) < 1 else C("757c76"))
        put(im, px - 1, py - 1, C("dfe3da"))
    im.save(os.path.join(OUT, "deco_stones.png"))


# ---------------------------------------------------------------- cloud shadows
def periodic_noise(n, seed, exponent):
    """Tileable fractal noise built in the frequency domain (periodic by construction)."""
    rng = np.random.default_rng(seed)
    white = rng.standard_normal((n, n))
    f = np.fft.fft2(white)
    fy = np.fft.fftfreq(n)[:, None]
    fx = np.fft.fftfreq(n)[None, :]
    r = np.sqrt(fx * fx + fy * fy)
    r[0, 0] = 1.0
    f *= 1.0 / (r ** exponent)
    f[0, 0] = 0
    out = np.real(np.fft.ifft2(f))
    out = (out - out.min()) / (out.max() - out.min())
    return out


def smoothstep(a, b, x):
    t = np.clip((x - a) / (b - a), 0, 1)
    return t * t * (3 - 2 * t)


def make_clouds():
    n = 512
    for idx, (seed, expo, lo, hi, peak) in enumerate(((11, 2.0, 0.50, 0.78, 116), (29, 1.8, 0.56, 0.84, 84)), start=1):
        base = periodic_noise(n, seed, expo)
        detail = periodic_noise(n, seed + 100, 1.6)
        field = base * 0.86 + detail * 0.14
        a = smoothstep(lo, hi, field)
        alpha = (a ** 1.15 * peak).astype(np.uint8)
        img = np.zeros((n, n, 4), dtype=np.uint8)
        img[..., 0], img[..., 1], img[..., 2] = 12, 28, 38     # cool, slightly blue shadow
        img[..., 3] = alpha
        Image.fromarray(img, "RGBA").save(os.path.join(OUT, f"cloud_shadow_{idx}.png"))


if __name__ == "__main__":
    main()
