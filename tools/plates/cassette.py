"""Platine cassette : coffret en aluminium, logements noirs, commandes en métal.
Usage : blender -b -P cassette.py -- <teinte> <echelle> <echantillons> <sortie.png>
"""
import sys, os, math, random
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from plate import *

W, H = 540, 450
name, scale, samples, out = args()
setup(W, H, float(scale), int(samples), out)

body = shell(name)
black = mat("noir", (0.055, 0.055, 0.062), 0.45)
floor = mat("fond", (0.09, 0.09, 0.10), 0.6)
chrome = mat("chrome", (0.80, 0.81, 0.83), 0.22, metal=1)
brushed = add_bump(mat("alu", (0.70, 0.71, 0.74), 0.36, metal=1), scale=1, strength=0.2, stretch=(0.04, 1.6, 1))

box(9, 36, 522, 404, 0, 2, floor, r=14)

# ---- coque : dessus translucide, percé des logements
top = box(8, 34, 524, 408, 20, 32, body, r=14, bevel=4)
cut(top, 24, 152, 362, 244, 0, 60, r=12)                       # puits de la cassette
cut(top, 22, 48, 366, 76, 0, 60, r=6)                          # clavier
for mx, my in ((404, 316), (404, 228)):
    cut(top, mx - 5, my - 5, 122, 86, 0, 60, r=7)
cut(top, 412, 189, 96, 13, 0, 60, r=6)
cut(top, 403, 144, 66, 26, 0, 60, r=3)
walls = box(8, 34, 524, 408, 4, 20, body, r=14, bevel=1)
cut(walls, 14, 40, 512, 396, 0, 60, r=10)
lip = box(8, 10, 524, 30, 4, 22, body, r=12, bevel=4)
box(12, 13, 516, 26, 0, 4, floor, r=9)

# ---- logements opaques
def pocket(x, y, w, h, r, z=19, rim=True):
    box(x, y, w, h, 6, z, black, r=r)
    ring = box(x - 2, y - 2, w + 4, h + 4, 8, 32.6, black, r=r + 2, bevel=1.2)
    cut(ring, x + 1, y + 1, w - 2, h - 2, 0, 60, r=max(r - 1, 1))

pocket(24, 152, 362, 244, 12)
pocket(22, 48, 366, 76, 6)
pocket(412, 189, 96, 13, 6, z=16)
pocket(403, 144, 66, 26, 3, z=20)
for cx, cy in ((135, 286), (275, 286)):                      # broches d'entraînement
    cyl(cx, cy, 9, 19, 26, chrome, bevel=2)
    for i in range(3):
        a = i * 2 * math.pi / 3
        box(cx - 1.5 + 9 * math.cos(a), cy - 1.5 + 9 * math.sin(a), 3, 3, 19, 25, chrome)
for x in (70, 310):                                           # charnières
    box(x, 393, 30, 9, 30, 40, chrome, r=3, bevel=2)

# boîtiers des vumètres, en alu brossé
for mx, my in ((404, 316), (404, 228)):
    bez = box(mx - 5, my - 5, 122, 86, 10, 37, brushed, r=7, bevel=2.5)
    cut(bez, mx + 1, my + 1, 110, 74, 20, 60, r=4)
    box(mx, my, 112, 76, 10, 21, black, r=4)

# collerettes du sélecteur, de la remise à zéro et du bouton de niveau
cyl(500, 157, 11, 30, 34, chrome, bevel=1.5)
cyl(500, 157, 8.5, 34, 34.3, black)
cyl(460, 84, 31, 31, 34, brushed, bevel=1.5)

# tranche avant : prise casque, fentes
cyl(107, 23, 9, 20, 25, chrome, bevel=1.5)
cyl(107, 23, 5, 25, 25.3, black)
for i in range(3):
    box(330, 17 + i * 5, 120, 2.4, 21, 23.2, black, r=1.1)
for x, y in ((22, 24), (518, 24)):
    screw(x, y, 21, 4.2, chrome, x / 90)
for x, y in ((18, 430), (522, 430), (18, 138), (522, 46)):
    screw(x, y, 31.5, 4.6, chrome, (x + y) / 100)
for x in (46, 494):                                           # pieds
    box(x - 20, 2, 40, 10, 0, 10, black, r=3, bevel=2)

render()
