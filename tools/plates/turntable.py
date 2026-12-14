"""Socle de platine en acrylique transparent : le fond d'écran, le moteur et la courroie se voient à travers.
Usage : blender -b -P turntable.py -- <teinte> <echelle> <echantillons> <sortie.png>
"""
import sys, os, math
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from plate import *

W, H = 460, 360
TINTS = {   # (teinte, rugosité)
    "satin":     ((0.34, 0.36, 0.40), 0.05),   # fumé
    "walnut":    ((0.98, 0.66, 0.30), 0.05),   # ambre
    "aluminium": ((0.93, 0.98, 0.99), 0.03),   # cristal
    "ivory":     ((0.95, 0.96, 0.97), 0.42),   # givré
}
name, scale, samples, out = args()
tint, rough = TINTS[name]
sc = setup(W, H, float(scale), int(samples), out)
sc.cycles.film_transparent_glass = True     # le bureau se voit à travers le socle
sc.cycles.film_transparent_roughness = 0.2   # au-delà : givré, donc opaque

for o in sc.collection.objects:      # les boîtes à lumière se reflètent moins fort sur une surface plane
    if o.type == "LIGHT" and o.data.type == "AREA":
        o.data.energy *= 0.35
acrylic = mat("acrylique", tint, rough, transmission=0.96, ior=1.49, coat=0.4)
chrome = mat("chrome", (0.86, 0.87, 0.9), 0.14, metal=1)
brushed = add_bump(mat("alu", (0.74, 0.75, 0.78), 0.32, metal=1), scale=1, strength=0.25, stretch=(0.04, 1.6, 1))
rubber = mat("courroie", (0.03, 0.03, 0.035), 0.5)
black = mat("noir", (0.06, 0.06, 0.065), 0.4)
brass = mat("laiton", (0.93, 0.74, 0.40), 0.24, metal=1)

# dalle épaisse, un peu en retrait de la façade : son chant accroche la lumière
box(8, 12, 444, 320, 0, 34, acrylic, r=15, bevel=5)

# moteur et sous-plateau, pris dans la dalle (dessous, on les voit à travers)
cx, cy = 352, 96
cyl(cx, cy, 34, 2, 12, brushed, bevel=2)
cyl(cx, cy, 26, 12, 16, black, bevel=1.5)
for a in range(3):
    t = a * 2 * math.pi / 3 + 0.4
    screw(cx + 30 * math.cos(t), cy + 30 * math.sin(t), 12, 3, chrome, t)
px, py, R = 170, 185, 96
cyl(px, py, R, 3, 9, brushed, bevel=2)
# courroie : tangente au sous-plateau et à la poulie du moteur
def belt(c1, r1, c2, r2, z=18):
    d = math.hypot(c2[0] - c1[0], c2[1] - c1[1])
    base = math.atan2(c2[1] - c1[1], c2[0] - c1[0])
    off = math.acos((r1 - r2) / d)
    pts = []
    for i in range(49):
        a = base + off + (2 * math.pi - 2 * off) * i / 48
        pts.append((c1[0] + r1 * math.cos(a), c1[1] + r1 * math.sin(a), z))
    for i in range(17):
        a = base - off + 2 * off * i / 16
        pts.append((c2[0] + r2 * math.cos(a), c2[1] + r2 * math.sin(a), z))
    tube(pts, 2.6, rubber, closed=True)
belt((px, py), 122, (cx, cy), 12)
cyl(cx, cy, 5, 16, 19, chrome, bevel=1)

# pieds en métal tourné, sous la façade
for x in (52, 408):
    cyl(x, 16, 1, 0, 1, chrome)
    box(x - 23, 3, 46, 15, 6, 30, brushed, r=5, bevel=3)
    box(x - 20, 0, 40, 5, 6, 26, black, r=2)
render()
