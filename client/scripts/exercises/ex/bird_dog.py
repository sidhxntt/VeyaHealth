# Bird dog: on hands and knees, hands under shoulders, knees under hips; reach one arm forward and the opposite leg
# back until both are level with the body, hips square; return and switch.
import sys, math; sys.path.insert(0, '/home/claude/work')
from exlib import *

ex = Exercise('bird-dog', ['lower-back', 'glutes', 'abs'])
H = ex.height / 1.91
ex.mat(centre=(0, 0, 0), size=(0.7, 1.9))
N, K = keys((0, dict(a=0.0, b=0.0)), (20, dict(a=1.0, b=0.0)), (28, dict(a=1.0, b=0.0)), (46, dict(a=0.0, b=0.0)),
            (50, dict(a=0.0, b=0.0)), (70, dict(a=0.0, b=1.0)), (78, dict(a=0.0, b=1.0)), (96, dict(a=0.0, b=0.0)),
            (100, dict(a=0.0, b=0.0)))
FLOOR = 0.012

def quadruped():
    ex.reset()
    th = ex.L['thighL']; arm = ex.L['uarmL'] + ex.L['farmL']
    hip_z = FLOOR + 0.05 * H + th
    sh_z = FLOOR + 0.035 * H + arm * 0.98
    hip0 = ex.hip_centre(); sh0 = (ex.rest['upperarm01.L'] + ex.rest['upperarm01.R']) / 2
    D = (sh0 - hip0).length
    a = math.degrees(math.asin((sh_z - hip_z) / D))
    ex.move_root(rot=((1, 0, 0), 90 - a), pivot=hip0)
    ex.move_root(delta=Vector((0, 0.3 * H, hip_z)) - ex.hip_centre())

def pose(f):
    k = K(f)
    quadruped()
    ex.head_look((1, 0, 0), -10)
    for side, sx in (('L', 1), ('R', -1)):
        arm_t = k['b'] if side == 'L' else k['a']
        leg_t = k['a'] if side == 'L' else k['b']
        sh = ex.joint(f'upperarm01.{side}')
        if arm_t < 1e-3:
            ex.arm(side, Vector((sh.x + sx * 0.02, sh.y - 0.02, FLOOR + 0.035 * H)), (0, 1, 0.2))
            ex.hand_flat(side, (0, -1, 0), (-sx, 0, 0))
        else:
            down = (Vector((sh.x + sx * 0.02, sh.y - 0.02, FLOOR + 0.035 * H)) - sh).normalized()
            fwd = Vector((sx * 0.04, -1, 0.04)).normalized()
            d = down.lerp(fwd, arm_t).normalized()
            ex.arm_dirs(side, d, d)
            ex.hand(side, thumb_dir=(-sx, 0, 0), palm_dir=(0, 0, -1), curl=(8, 12, 6))
        hip = ex.joint(f'upperleg01.{side}')
        th, shn = ex.L['thigh' + side], ex.L['shin' + side]
        knee = Vector((hip.x, hip.y + 0.02, FLOOR + 0.05 * H))
        kneel_ank = knee + Vector((0, shn * 0.97, 0.03))
        back = hip + Vector((0, (th + shn) * 0.97, 0.03))
        ank = kneel_ank.lerp(back, leg_t)
        ex.leg(side, ank, Vector((0, -1, -1)).lerp(Vector((0, 0, -1)), leg_t), foot=Vector((0, 1, -0.25)).lerp(Vector((0, 0.6, -1)), leg_t))

ex.run(pose, N, camera=dict(az=55, el=14, lens=50))
