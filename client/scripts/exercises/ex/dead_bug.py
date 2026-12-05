# Dead bug: on the back, arms straight up, hips and knees at 90 degrees; lower one arm overhead and the opposite leg
# out long, low back kept on the floor; return and switch sides.
import sys, math; sys.path.insert(0, '/home/claude/work')
from exlib import *

ex = Exercise('dead-bug', ['abs'])
H = ex.height / 1.91
ex.mat(centre=(0, 0.25, 0), size=(0.7, 2.0))
N, K = keys((0, dict(a=0.0, b=0.0)), (20, dict(a=1.0, b=0.0)), (25, dict(a=1.0, b=0.0)), (43, dict(a=0.0, b=0.0)),
            (47, dict(a=0.0, b=0.0)), (67, dict(a=0.0, b=1.0)), (72, dict(a=0.0, b=1.0)), (90, dict(a=0.0, b=0.0)),
            (94, dict(a=0.0, b=0.0)))
Z0 = [None]

def pose(f):
    k = K(f)
    ex.reset()
    ex.move_root(rot=((1, 0, 0), -90))
    if Z0[0] is None: Z0[0] = ex.lowest() - 0.012
    ex.move_root(delta=(0, 0, -Z0[0]))
    ex.head_look((1, 0, 0), 4)
    # a: right arm + left leg extend; b: left arm + right leg
    for side, sx in (('L', 1), ('R', -1)):
        arm_t = k['b'] if side == 'L' else k['a']
        leg_t = k['a'] if side == 'L' else k['b']
        up = Vector((sx * 0.05, 0.0, 1)).normalized(); over = Vector((sx * 0.1, 1, 0.12)).normalized()
        d = up.lerp(over, arm_t).normalized()
        ex.arm_dirs(side, d, d)
        ex.hand(side, thumb_dir=up.rotation_difference(d) @ Vector((0, 1, 0)), palm_dir=(-sx, 0, 0), curl=(14, 20, 10))
        hip = ex.joint(f'upperleg01.{side}')
        th, sh = ex.L['thigh' + side], ex.L['shin' + side]
        knee = hip + Vector((0, -0.02, th))
        tab = knee + Vector((0, -sh, 0))                      # tabletop: shin level
        long = hip + Vector((0, -(th + sh) * 0.97, 0.14 * H))
        ank = tab.lerp(long, leg_t)
        ex.leg(side, ank, Vector((0, -0.2, 1)), foot=(Vector((0, -1, 0)), 25 * (1 - leg_t) - 10 * leg_t))

ex.run(pose, N, camera=dict(az=55, el=16, lens=50))
