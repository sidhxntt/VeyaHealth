# Glute bridge: lying on the back, knees bent, feet flat and hip-width; squeeze the glutes and lift the hips until
# knees, hips and shoulders are in a line; pause, lower slowly.
import sys, math; sys.path.insert(0, '/home/claude/work')
from exlib import *

ex = Exercise('glute-bridge', ['glutes', 'hamstrings'])
N, T = rep(22, 8, 24, 10, order='up-first')
H = ex.height / 1.91
ex.mat(centre=(0, 0.25, 0), size=(0.7, 2.0))
Z0 = [None]

def base(lift):
    ex.reset()
    ex.move_root(rot=((1, 0, 0), -90))                       # on the back, head towards +Y
    if Z0[0] is None:
        Z0[0] = ex.lowest() - 0.012
    ex.move_root(delta=(0, 0, -Z0[0]))
    sh = (ex.joint('upperarm01.L') + ex.joint('upperarm01.R')) / 2
    pivot = Vector((0, sh.y - 0.04, 0.012))
    ex.move_root(rot=((1, 0, 0), -lift), pivot=pivot)
    ex.head_look((1, 0, 0), lift * 0.9)                       # the head stays down

def pose(f):
    t = T(f)
    base(lerp(0, 33, t))
    hip0y = -0.0
    for side, sx in (('L', 1), ('R', -1)):
        ank = Vector((sx * 0.11 * H, hip0y - 0.47 * H, 0.012 + ex.ankle_h))
        ex.leg(side, ank, (sx * 0.15, -0.3, 1), foot='flat')
        ex.arm_dirs(side, (sx * 0.2, -1, -0.12), (sx * 0.2, -1, -0.02))
        ex.hand_flat(side, (sx * 0.1, -1, 0), (-sx * 0, 0, 1) if False else (0, -1, 0))

ex.run(pose, N, camera=dict(az=55, el=14, lens=50))
