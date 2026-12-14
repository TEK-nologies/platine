import sys, os
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from plate import *
setup(40, 40, 3, 96, args()[0])
n = mat("nylon", (0.95, 0.93, 0.86), 0.38)
gear(20, 20, 19, 16, 0, 6, n)
render()
