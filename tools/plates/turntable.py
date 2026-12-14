"""Socle de platine : un bloc d'aluminium aux bords adoucis, sur quatre pieds.
Usage : blender -b -P turntable.py -- <teinte> <echelle> <echantillons> <sortie.png>
"""
import sys, os
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from plate import *

W, H = 460, 360
name, scale, samples, out = args()
setup(W, H, float(scale), int(samples), out)
body = shell(name)
chrome = mat("chrome", (0.80, 0.81, 0.83), 0.22, metal=1)
black = mat("noir", (0.045, 0.045, 0.05), 0.45)

box(8, 12, 444, 320, 0, 34, body, r=18, bevel=5)
for x in (52, 408):
    box(x - 23, 3, 46, 15, 6, 30, chrome, r=5, bevel=3)
    box(x - 20, 0, 40, 5, 6, 26, black, r=2)
render()
