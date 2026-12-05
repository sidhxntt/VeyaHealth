# Dumbbell floor press: lying on the back, knees bent, upper arms on the floor at about 45 degrees, forearms up;
# press the dumbbells up over the chest until the arms are straight, then lower until the elbows touch the floor.
import sys, math; sys.path.insert(0, '/home/claude/work')
from exlib import *

ex = Exercise('dumbbell-floor-press', ['chest', 'triceps', 'front-delts'])
N, T = rep(22, 6, 26, 8, order='up-first')
H = ex.height / 1.91
FLOOR = 0.012
ex.mat(centre=(0, 0.25, 0), size=(0.7, 2.0))
dbs = {s: ex.dumbbell(f'DB{s}', handle=0.13, bell_r=0.055, bell_w=0.06) for s in 'LR'}
Z0 = [None]

def pose(f):
    t = T(f)
    ex.reset()
    ex.move_root(rot=((1, 0, 0), -90))
    if Z0[0] is None:
        Z0[0] = ex.lowest(region=lambda p: abs(p.x) < 0.15) - FLOOR
    ex.move_root(delta=(0, 0, -Z0[0]))
    ex.head_look((1, 0, 0), 4)
    for side, sx in (('L', 1), ('R', -1)):
        ank = Vector((sx * 0.11 * H, -0.47 * H, FLOOR + ex.ankle_h))
        ex.leg(side, ank, (sx * 0.15, -0.3, 1), foot='flat')
        sh = ex.joint(f'upperarm01.{side}')
        ua = ex.L['uarm' + side]
        elbow_floor = sh + Vector((sx * ua * 0.72, -ua * 0.6, -0.0))
        elbow_floor.z = FLOOR + 0.04 * H
        low = elbow_floor + Vector((0, 0, ex.L['farm' + side] * 0.95))
        high = sh + Vector((sx * 0.02, -0.04, (ua + ex.L['farm' + side]) * 0.96))
        ex.arm(side, low.lerp(high, t), (sx, -0.3, -0.6))
        ex.hand(side, thumb_dir=(-sx, 0, 0), palm_dir=(0, -1, 0), curl=(62, 78, 45), thumb=(20, 35, 30), wrist_dir=(0, 0, 1))
        ex.in_hand(dbs[side], side, axis_dir=(1, 0, 0))

ex.run(pose, N, camera=dict(az=55, el=16, lens=50))
