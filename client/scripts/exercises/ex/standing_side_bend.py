# Standing side bend: feet hip-width, one arm reaching overhead; bend sideways from the waist, sliding the other hand
# down the outside of the leg, hips still; come back up and switch sides.
import sys, math; sys.path.insert(0, '/home/claude/work')
from exlib import *

ex = Exercise('standing-side-bend', ['obliques'])
H = ex.height / 1.91
N, K = keys((0, dict(b=0.0)), (22, dict(b=1.0)), (30, dict(b=1.0)), (48, dict(b=0.0)), (52, dict(b=0.0)),
            (74, dict(b=-1.0)), (82, dict(b=-1.0)), (100, dict(b=0.0)), (104, dict(b=0.0)))

def pose(f):
    b = K(f)['b']                       # + bends to his right (towards -X)
    ex.reset()
    ex.move_root(delta=(0.02 * b, 0, -0.005))
    ex.bend_spine((0, 1, 0), -32 * b, weights=(0.5, 1, 1.2, 1.2, 1))
    ex.head_look((0, 1, 0), 8 * b)
    for side, sx in (('L', 1), ('R', -1)):
        r = ex.rest[f'foot.{side}']
        ex.leg(side, Vector((r.x + sx * 0.03, r.y, r.z)), (0, -1, 0), foot='flat')
        reach = (b > 0 and side == 'L') or (b < 0 and side == 'R')
        amt = abs(b) if reach else 0.0
        hang = Vector((sx * 0.12, 0.03, -1)).normalized()
        over = Vector((-sx * 0.55, 0.05, 1)).normalized()
        if amt > 0:
            u = hang.lerp(over, smooth(amt * 1.05)).normalized()
            ex.arm_dirs(side, u, (u + Vector((-sx * 0.25, 0, 0))).normalized())
            ex.hand(side, thumb_dir=(0, -1, 0), palm_dir=(-sx, 0, -0.3), curl=(10, 16, 8))
        else:
            # the other hand slides down the side of the thigh
            hip = ex.joint(f'upperleg01.{side}')
            w = Vector((hip.x + sx * 0.08 * H, hip.y + 0.01, hip.z - 0.28 * H - 0.12 * H * abs(b)))
            ex.arm(side, w, (sx * 0.4, 0.6, 0))
            ex.hand(side, thumb_dir=(0, -1, 0), palm_dir=(-sx, 0, 0), curl=(10, 14, 8))

ex.run(pose, N, camera=dict(az=18, el=6, lens=50))
