# Cat-cow: on hands and knees; breathe out and round the back up towards the ceiling, head dropping (cat); breathe in
# and let the belly sink, chest forward, gaze slightly up (cow). Slow and smooth.
import sys, math; sys.path.insert(0, '/home/claude/work'); sys.path.insert(0, '/home/claude/work/ex')
from exlib import *
from quad import *

ex = Exercise('cat-cow', ['lower-back', 'abs'])
H = ex.height / 1.91
ex.mat(centre=(0, 0, 0), size=(0.7, 1.9))
N, K = keys((0, dict(c=0.0)), (24, dict(c=1.0)), (32, dict(c=1.0)), (56, dict(c=0.0)), (80, dict(c=-1.0)), (88, dict(c=-1.0)), (112, dict(c=0.0)))
hands = {}

def pose(f):
    c = -K(f)['c']                        # keys: +1 cat (rounded), -1 cow (arched); the rig's sign is the other way
    quadruped(ex, H)
    # spinal flexion: positive rounds the back up (in this lying orientation the axis is -X)
    ex.move_root(rot=((1, 0, 0), 6 * c))
    ex.bend_spine((1, 0, 0), -26 * c, weights=(0.8, 1, 1, 1, 0.7))
    ex.head_look((1, 0, 0), -30 * c - 10)
    kneel_legs(ex, H)
    for side, sx in (('L', 1), ('R', -1)):
        if side not in hands:
            sh = ex.joint(f'upperarm01.{side}')
            hands[side] = Vector((sh.x + sx * 0.02, sh.y - 0.02, 0.012 + 0.035 * H))
        plant_hand(ex, side, sx, H, under=hands[side])

ex.run(pose, N, camera=dict(az=72, el=10, lens=50))
