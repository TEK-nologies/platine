"""Poulie de laiton à rayons : calque qui tourne avec le moteur."""
import sys, os, math
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from plate import *
setup(30, 30, 4, 96, args()[0])
brass = mat("laiton", (0.95, 0.76, 0.42), 0.22, metal=1)
dark = mat("creux", (0.12, 0.09, 0.05), 0.5, metal=1)
cyl(15, 15, 14, 0, 5, brass, bevel=1.5)
for k in range(3):
    a = k * 2 * math.pi / 3
    cyl(15 + 7.5 * math.cos(a), 15 + 7.5 * math.sin(a), 3.6, 4.6, 5.2, dark)
cyl(15, 15, 3, 5, 8, mat("axe", (0.8, 0.8, 0.83), 0.2, metal=1), bevel=1)
render()
