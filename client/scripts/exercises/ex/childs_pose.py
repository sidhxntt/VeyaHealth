# Child's pose: kneel, sit back towards the heels, fold forward with the arms reaching long on the floor, forehead
# down; breathe slowly into the back.
import sys, math; sys.path.insert(0, '/home/claude/work')
from exlib import *

ex = Exercise('childs-pose', ['lats', 'lower-back'])
H = ex.height / 1.91
FLOOR = 0.012
ex.mat(centre=(0, 0, 0), size=(0.7, 1.9))
N = 64
Z0 = [None]

def pose(f):
    b = 0.5 - 0.5 * math.cos(2 * math.pi * f / N)       # one breath
    ex.reset()
    # torso folded forward, head down towards -Y; hips back over the heels
    ex.move_root(rot=((1, 0, 0), 100 + 1.5 * b), pivot=ex.hip_centre())
    hip_z = FLOOR + 0.31 * H + 0.008 * b
    ex.move_root(delta=Vector((0, 0.32 * H, hip_z)) - ex.hip_centre())
    ex.bend_spine((1, 0, 0), 9 + 3 * b, weights=(0.4, 0.6, 1, 1, 1))
    ex.head_look((1, 0, 0), 14)
    for side, sx in (('L', 1), ('R', -1)):
        hip = ex.joint(f'upperleg01.{side}')
        th, sh = ex.L['thigh' + side], ex.L['shin' + side]
        dz = hip.z - (FLOOR + 0.05 * H)
        dy = math.sqrt(max(th * th - dz * dz, 0.01))
        knee = Vector((hip.x + sx * 0.05, hip.y - dy, FLOOR + 0.05 * H))
        ank = knee + Vector((0, sh * 0.97, 0.03))
        ex.leg(side, ank, (0, -1, -0.2), foot=Vector((0, 1, -0.2)))
        s = ex.joint(f'upperarm01.{side}')
        d = Vector((sx * 0.12, -1, -(s.z - FLOOR - 0.04) / 0.6)).normalized()
        ex.arm_dirs(side, d, Vector((sx * 0.08, -1, -0.05)).normalized())
        ex.hand_flat(side, (sx * 0.05, -1, 0), (-sx, 0, 0))

ex.run(pose, N, camera=dict(az=62, el=18, lens=50))
