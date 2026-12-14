"""Platine cassette en plastique translucide teinté : on voit la carte, les engrenages et la courroie.
Usage : blender -b -P cassette.py -- <teinte> <echelle> <echantillons> <sortie.png>
"""
import sys, os, math, random
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from plate import *

W, H = 540, 450
TINTS = {   # (teinte du plastique, rugosité)
    "satin":     ((0.66, 0.68, 0.72), 0.06),   # fumé
    "walnut":    ((1.0, 0.64, 0.40), 0.06),   # orange
    "aluminium": ((0.58, 0.83, 1.0), 0.06),   # bleu
    "ivory":     ((0.95, 0.97, 0.98), 0.08),   # cristal
}
tint_name, scale, samples, out = args()
tint, rough = TINTS[tint_name]
setup(W, H, float(scale), int(samples), out)
random.seed(7)

plastic = mat("plastique", tint, rough, transmission=0.94, ior=1.47, coat=0.3)
plastic_front = mat("tranche", tuple(c * 0.8 for c in tint), 0.18, transmission=0.85, ior=1.47)
black = mat("noir", (0.055, 0.055, 0.062), 0.45)
floor = mat("fond", (0.09, 0.09, 0.10), 0.6)
pcb = mat("carte", (0.10, 0.48, 0.34), 0.38)
copper = mat("cuivre", (0.92, 0.66, 0.36), 0.3, metal=1)
chrome = mat("chrome", (0.86, 0.87, 0.9), 0.18, metal=1)
brushed = add_bump(mat("alu", (0.74, 0.75, 0.78), 0.34, metal=1), scale=1, strength=0.25, stretch=(0.04, 1.6, 1))
rubber = mat("courroie", (0.045, 0.045, 0.05), 0.55)
white_nylon = mat("nylon", (0.93, 0.91, 0.84), 0.4)
chip = mat("puce", (0.07, 0.07, 0.08), 0.35)
caps = [mat("condo%d" % i, c, 0.3, coat=0.5) for i, c in enumerate(((0.12, 0.2, 0.55), (0.06, 0.06, 0.07), (0.55, 0.1, 0.08)))]

# ---- châssis intérieur : fond, carte imprimée et mécanique, vus à travers le plastique
box(9, 36, 522, 404, 0, 2, floor, r=14)
box(16, 40, 508, 396, 2, 5, pcb, r=8)
for _ in range(150):   # pistes de cuivre
    x, y = random.uniform(24, 505), random.uniform(48, 420)
    pts = [(x, y, 5.4)]
    for _ in range(random.randint(2, 4)):
        if random.random() < 0.5: x += random.uniform(-60, 60)
        else: y += random.uniform(-40, 40)
        x, y = min(max(x, 22), 518), min(max(y, 46), 430)
        pts.append((x, y, 5.4))
    tube(pts, 0.7, copper)
    cyl(x, y, 1.8, 5, 6, copper)
for _ in range(90):    # composants
    x, y = random.uniform(30, 500), random.uniform(50, 425)
    k = random.random()
    if k < 0.4:
        r = random.uniform(3.5, 7)
        cyl(x, y, r, 5, 5 + r * 1.7, random.choice(caps), bevel=1)
        cyl(x, y, r * 0.75, 5 + r * 1.7, 5.4 + r * 1.7, chrome)
    elif k < 0.75:
        box(x, y, 10, 4.2, 5, 8.6, mat("res", (0.82, 0.68, 0.45), 0.4), r=2, bevel=1)
        for j, c in enumerate(((0.5, 0.2, 0.1), (0.1, 0.1, 0.1), (0.8, 0.1, 0.1))):
            box(x + 2 + j * 2.4, y - 0.1, 1.2, 4.4, 5, 8.8, mat("bague", c, 0.4))
    else:
        w, h = random.choice(((30, 14), (18, 18), (40, 12)))
        box(x, y, w, h, 5, 10, chip, r=1, bevel=0.8)
        for i in range(int(w // 4)):
            box(x + 1.5 + i * 4, y - 3, 1.4, h + 6, 5, 6.2, chrome)
# transmission : volant d'inertie, poulies, courroie et engrenages dans les zones visibles
def wheel(cx, cy, r):
    cyl(cx, cy, r, 7, 15, chrome, bevel=2)
    cyl(cx, cy, r * 0.82, 15, 15.6, brushed)
    cyl(cx, cy, r * 0.2, 15, 19, chrome, bevel=1)

wheel(418, 421, 15)
wheel(505, 132, 15)
# Les engrenages sont des calques à part dans l'app (ils tournent avec la musique) : ici, leurs axes.
for gx, gy in ((358, 421), (383, 413), (516, 180), (396, 138)):
    cyl(gx, gy, 3.5, 7, 16, chrome, bevel=1)
tube([(418, 436, 12), (434, 428, 12), (519, 140, 12), (520, 128, 12), (508, 117, 12), (492, 122, 12),
      (406, 410, 12), (403, 424, 12), (408, 433, 12)], 1.6, rubber)

# ---- coque : dessus translucide, percé des logements
top = box(8, 34, 524, 408, 20, 32, plastic, r=14, bevel=4)
cut(top, 24, 152, 362, 244, 0, 60, r=12)                       # puits de la cassette
cut(top, 22, 48, 366, 76, 0, 60, r=6)                          # clavier
for mx, my in ((404, 316), (404, 228)):
    cut(top, mx - 5, my - 5, 122, 86, 0, 60, r=7)
cut(top, 412, 189, 96, 13, 0, 60, r=6)
cut(top, 403, 144, 66, 26, 0, 60, r=3)
walls = box(8, 34, 524, 408, 4, 20, plastic_front, r=14, bevel=1)
cut(walls, 14, 40, 512, 396, 0, 60, r=10)
lip = box(8, 10, 524, 30, 4, 22, plastic_front, r=12, bevel=4)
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

# éclairage intérieur : la mécanique doit se lire à travers le plastique
for x, y in ((450, 410), (330, 425), (450, 150), (505, 250), (200, 140), (40, 420), (40, 130)):
    l = bpy.data.lights.new("int", "POINT")
    l.energy = 60000
    l.color = (0.92, 0.96, 1.0)
    l.shadow_soft_size = 12
    o = bpy.data.objects.new("int", l)
    o.location = (x, y, 19)
    o.visible_camera = o.visible_transmission = o.visible_glossy = False
    bpy.context.scene.collection.objects.link(o)

render()
