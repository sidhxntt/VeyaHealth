# One-arm dumbbell row: one knee and the same-side hand on a bench, back flat; pull the dumbbell up towards the hip,
# elbow close to the body, then lower until the arm is long. Shown rowing with the right arm.
import sys, math; sys.path.insert(0, '/home/claude/work')
from exlib import *

ex = Exercise('one-arm-dumbbell-row', ['lats:R', 'rear-delts:R', 'traps:R'])
N, T = rep(20, 6, 26, 8, order='up-first')
H = ex.height / 1.91
BENCH_H = 0.45
ex.bench(loc=(0.14 * H, 0.02, 0), length=1.3, height=BENCH_H)
db = ex.dumbbell('DB', handle=0.13, bell_r=0.06, bell_w=0.065)

def pose(f):
    t = T(f)
    ex.reset()
    # torso flat: head towards -Y, a little higher at the shoulders
    hip0 = ex.hip_centre()
    ex.move_root(rot=((1, 0, 0), 82), pivot=hip0)
    hip_z = BENCH_H + 0.05 + ex.L['thighL'] * 0.98
    ex.move_root(delta=Vector((0.02, 0.18 * H, hip_z)) - ex.hip_centre())
    ex.bend_spine((0, 1, 0), 0)
    ex.head_look((1, 0, 0), -12)
    # left knee and shin on the bench
    hipL = ex.joint('upperleg01.L')
    kneeL = Vector((hipL.x + 0.01, hipL.y + 0.02, BENCH_H + 0.05 * H))
    ex.leg('L', kneeL + Vector((0, ex.L['shinL'] * 0.97, 0.02)), (0, -1, -1), foot=Vector((0, 1, -0.2)))
    # right foot on the floor, out to the side
    hipR = ex.joint('upperleg01.R')
    ex.leg('R', Vector((hipR.x - 0.16 * H, hipR.y + 0.1 * H, ex.ankle_h)), (-0.2, -1, 0), foot='flat')
    # left hand on the bench under the shoulder
    shL = ex.joint('upperarm01.L')
    ex.arm('L', Vector((shL.x + 0.02, shL.y - 0.03, BENCH_H + 0.035 * H)), (0, 1, 0.3))
    ex.hand_flat('L', (0, -1, 0), (-1, 0, 0))
    # right arm rows
    shR = ex.joint('upperarm01.R')
    arm = ex.L['uarmR'] + ex.L['farmR']
    low = shR + Vector((0.0, -0.02, -arm * 0.97))
    high = shR + Vector((0.03, 0.2 * H, -0.2 * H))
    ex.arm('R', low.lerp(high, t), (-0.15, 0.6, 1))
    ex.hand('R', thumb_dir=(0, -1, 0), palm_dir=(1, 0, 0), curl=(62, 78, 45), thumb=(20, 35, 30))
    ex.in_hand(db, 'R', axis_dir=(0, 1, 0))

ex.run(pose, N, camera=dict(az=-60, el=12, lens=50))
