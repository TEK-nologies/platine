"""Poste de radio : coffret de bakélite marbrée, tissu tissé, enjoliveurs chromés.
Usage : blender -b -P radio.py -- <teinte> <echelle> <echantillons> <sortie.png>
"""
import sys, os, math, random
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from plate import *

W, H = 500, 380
LOOKS = {   # (marbrure du coffret, fils du tissu, cuir de la poignée)
    "satin":     ([(0.015, 0.015, 0.018), (0.04, 0.035, 0.035), (0.10, 0.085, 0.08)], (0.38, 0.36, 0.33), (0.62, 0.55, 0.40), (0.05, 0.05, 0.05)),
    "walnut":    ([(0.13, 0.03, 0.015), (0.40, 0.12, 0.035), (0.80, 0.42, 0.12)], (0.80, 0.62, 0.36), (0.42, 0.24, 0.10), (0.33, 0.16, 0.07)),
    "aluminium": ([(0.02, 0.20, 0.17), (0.10, 0.44, 0.36), (0.55, 0.78, 0.64)], (0.86, 0.84, 0.74), (0.45, 0.55, 0.50), (0.10, 0.10, 0.10)),
    "ivory":     ([(0.72, 0.62, 0.44), (0.90, 0.83, 0.66), (0.97, 0.93, 0.82)], (0.55, 0.14, 0.10), (0.85, 0.70, 0.48), (0.55, 0.29, 0.14)),
}
name, scale, samples, out = args()
marble, thread_a, thread_b, leather_c = LOOKS[name]
setup(W, H, float(scale), int(samples), out)
random.seed(3)

bakelite = add_mottle(mat("bakelite", marble[1], 0.10, coat=0.6), marble, scale=0.011, distortion=3.5)
chrome = mat("chrome", (0.88, 0.89, 0.92), 0.12, metal=1)
black = mat("noir", (0.035, 0.03, 0.028), 0.55)
a = mat("fil_a", thread_a, 0.75)
b = mat("fil_b", thread_b, 0.75)
leather = add_bump(mat("cuir", leather_c, 0.5), scale=0.45, strength=0.9, distance=2.5)
stitch = mat("couture", (0.85, 0.72, 0.50), 0.7)

def cabinet_outline(x, y, w, h, top, bottom, seg=16):
    pts = []
    for cx, cy, r, a0 in ((x + w - top, y + h - top, top, 0), (x + top, y + h - top, top, 90),
                          (x + bottom, y + bottom, bottom, 180), (x + w - bottom, y + bottom, bottom, 270)):
        for i in range(seg + 1):
            t = math.radians(a0 + 90 * i / seg)
            pts.append((cx + r * math.cos(t), cy + r * math.sin(t)))
    return pts

body = prism(cabinet_outline(14, 24, 472, 296, 56, 20), 0, 46, bakelite, bevel=13, seg=8)

def pocket(x, y, w, h, r, floor, depth=14, frame=4):
    cut(body, x, y, w, h, 46 - depth, 80, r=r)
    box(x, y, w, h, 46 - depth - 3, 46 - depth + 0.4, floor, r=r)
    ring = box(x - frame, y - frame, w + 2 * frame, h + 2 * frame, 44, 49, chrome, r=r + frame, bevel=2)
    cut(ring, x, y, w, h, 0, 80, r=r)

# haut-parleur : tissu tissé (chaîne et trame) derrière trois joncs chromés
gx, gy, gw, gh = 36, 200, 342, 102
pocket(gx, gy, gw, gh, 16, black)
step = 3.4
for i in range(int(gw / step)):
    x = gx + 1.5 + i * step
    tube([(x, gy + k * step / 2, 34.6 + 0.9 * math.sin((k + 2 * i) * math.pi / 2)) for k in range(int(gh / step * 2) + 1)],
         1.25, a if i % 7 else b)
for j in range(int(gh / step)):
    y = gy + 1.5 + j * step
    tube([(gx + k * step / 2, y, 34.6 - 0.9 * math.sin((k + 2 * j) * math.pi / 2)) for k in range(int(gw / step * 2) + 1)],
         1.25, b)
for y in (227, 251, 275):
    tube([(gx - 1, y, 45), (gx + gw + 1, y, 45)], 2.6, chrome)

# œil magique, cadran, logement des touches
# le coin du coffret est arrondi : ici la façade est posée dessus, sans creuser
box(390, 200, 74, 96, 40, 46.6, black, r=14, bevel=1)
ring = box(386, 196, 82, 104, 40, 49, chrome, r=18, bevel=2)
cut(ring, 390, 200, 74, 96, 0, 80, r=14)
cyl(427, 257, 28, 46, 49, chrome, bevel=1.5)
cyl(427, 257, 22, 49, 49.3, black)
pocket(34, 109, 432, 79, 8, black, depth=10, frame=5)
pocket(148, 42, 204, 49, 8, black, depth=9, frame=3)
for cx in (80, 420):
    cyl(cx, 67, 35, 44, 48, chrome, bevel=2)
    cyl(cx, 67, 29, 48, 48.4, black)

# poignée de cuir cousue et ses chapes
def strap(dy, z, r, m, dash=False):
    p0, p1, p2, p3 = (160, 322), (178, 366), (322, 366), (340, 322)
    pts = []
    for i in range(65):
        t = i / 64
        u = 1 - t
        pts.append((u**3 * p0[0] + 3 * u * u * t * p1[0] + 3 * u * t * t * p2[0] + t**3 * p3[0],
                    u**3 * p0[1] + 3 * u * u * t * p1[1] + 3 * u * t * t * p2[1] + t**3 * p3[1] + dy, z))
    if dash:
        for i in range(2, 62, 3):
            tube(pts[i:i + 3], r, m)
    else:
        tube(pts, r, m)

strap(0, 22, 7.5, leather)
strap(-4.2, 29, 0.7, stitch, dash=True)
strap(4.2, 29, 0.7, stitch, dash=True)
for x in (160, 340):
    box(x - 13, 315, 26, 14, 18, 40, chrome, r=4, bevel=3)
    screw(x, 323, 40, 3, chrome, x / 70)
# antenne télescopique et pieds
base, tip = (446, 316), (492, 374)
for i, r in enumerate((2.8, 2.0, 1.3)):
    p = tuple(base[k] + (tip[k] - base[k]) * i / 3 for k in range(2))
    q = tuple(base[k] + (tip[k] - base[k]) * (i + 1) / 3 for k in range(2))
    tube([(p[0], p[1], 24), (q[0], q[1], 24)], r, chrome)
cyl(492, 374, 3.6, 21, 27, chrome, bevel=2)
cyl(446, 317, 8, 14, 30, chrome, bevel=2)
for x in (52, 408):
    prism([(x, 28), (x + 6, 11), (x + 34, 11), (x + 40, 28)], 8, 34, chrome, bevel=3)
render()
