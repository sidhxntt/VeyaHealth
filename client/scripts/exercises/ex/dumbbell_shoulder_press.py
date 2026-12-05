# Dumbbell shoulder press: dumbbells at shoulder height, palms forward, elbows under the wrists; press straight up
# until the arms are long overhead, then lower back to the shoulders.
import sys, math; sys.path.insert(0, '/home/claude/work')
from exlib import *

ex = Exercise('dumbbell-shoulder-press', ['front-delts', 'side-delts', 'triceps'])
N, T = rep(20, 6, 26, 8, order='up-first')
H = ex.height / 1.91
dbs = {s: ex.dumbbell(f'DB{s}', handle=0.13, bell_r=0.05, bell_w=0.055) for s in 'LR'}

def pose(f):
    t = T(f)
    ex.reset()
    for side, sx in (('L', 1), ('R', -1)):
        r = ex.rest[f'foot.{side}']
        ex.leg(side, Vector((r.x + sx * 0.03, r.y, r.z)), (0, -1, 0), foot='flat')
        sh = ex.joint(f'upperarm01.{side}')
        low = sh + Vector((sx * 0.2 * H, -0.06 * H, 0.04 * H))
        high = sh + Vector((sx * 0.1 * H, -0.03 * H, (ex.L['uarm' + side] + ex.L['farm' + side]) * 0.96))
        ex.arm(side, low.lerp(high, t), (sx, 0.15, -0.7))
        ex.hand(side, thumb_dir=(-sx, 0, 0), palm_dir=(0, -1, 0), curl=(62, 78, 45), thumb=(20, 35, 30), wrist_dir=(sx * 0.05, 0, 1))
        ex.in_hand(dbs[side], side, axis_dir=(1, 0, 0))

ex.run(pose, N, camera=dict(az=30, el=4, lens=50))
