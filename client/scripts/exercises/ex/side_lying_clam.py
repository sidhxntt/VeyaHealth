# Side-lying clam: lie on one side, head resting on the lower arm, hips and knees bent, feet together; keeping the
# feet touching and the hips stacked, lift the top knee, pause, lower slowly. Shown lying on the left side.
import sys, math; sys.path.insert(0, '/home/claude/work')
from exlib import *

ex = Exercise('side-lying-clam', ['glute_med:R', 'glute_max:R'])
H = ex.height / 1.91
FLOOR = 0.012
ex.mat(centre=(0.15, 0, 0), size=(1.9, 0.7), yaw=0)
N, T = rep(20, 10, 22, 8, order='up-first')
Z0 = [None]

def pose(f):
    t = T(f)
    ex.reset()
    # on the left side: rotate about the forward axis so his left goes down, head towards +X
    ex.move_root(rot=((0, 1, 0), 90))
    # legs: hips bent 45 degrees, knees about 90, feet together behind
    feet_dir = Vector((-1, 0, 0))                    # along the body towards the feet
    fwd = Vector((0, -1, 0))                          # his front
    for side in ('L', 'R'):
        hip = ex.joint(f'upperleg01.{side}')
        th, sh = ex.L['thigh' + side], ex.L['shin' + side]
        thigh_d = (feet_dir * math.cos(math.radians(45)) + fwd * math.sin(math.radians(45))).normalized()
        knee0 = hip + thigh_d * th
        shin_d = (feet_dir * math.cos(math.radians(50)) - fwd * math.sin(math.radians(50))).normalized()
        ank0 = knee0 + shin_d * sh * 0.98
        if side == 'L':
            ex.leg('L', ank0, thigh_d, foot=(Vector((0, 0, -1)) * 0 + (feet_dir * 0.3 + fwd)).normalized() if False else None)
            ex.set_foot('L', (feet_dir * 0.6 + Vector((0, -0.1, 0)) + Vector((0, 0, 0))).normalized())
            ankL = ex.joint('foot.L')
        else:
            ank = ankL + Vector((0, 0, (hip - ex.joint('upperleg01.L')).z))
            # the knee lifts by rotating about the hip-ankle line
            axis = (ank - hip).normalized()
            kd = Quaternion(axis, math.radians(-55 * t)) @ thigh_d
            ex.leg('R', ank, kd)
            ex.set_foot('R', (feet_dir * 0.6 + Vector((0, -0.1, 0))).normalized())
    # bottom arm under the head, top hand on the floor in front of the chest
    ex.arm_dirs('L', Vector((1, -0.15, 0)).normalized(), Vector((0.2, -1, 0)).normalized())
    ex.hand('L', thumb_dir=(0, 0, 1), palm_dir=(0, 0, -1), curl=(15, 20, 10))
    sh = ex.joint('upperarm01.R')
    ex.arm('R', Vector((sh.x - 0.02, sh.y - 0.2 * H, FLOOR + 0.035 * H)), (0, 0.3, 1))
    ex.hand_flat('R', (0.3, -1, 0), (1, 0, 0))
    ex.head_look((0, 1, 0), 10)
    # rest on the mat: measured once on the full pose, then the whole figure moves down
    if Z0[0] is None:
        Z0[0] = ex.lowest() - FLOOR
    ex.move_root(delta=(0, 0, -Z0[0]))

ex.run(pose, N, camera=dict(az=-20, el=48, lens=50))
