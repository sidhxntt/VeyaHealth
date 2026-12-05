# Reverse lunge: stand tall, step one foot back and lower until the back knee is just above the floor and the front
# knee is over the ankle; push through the front heel to step back up. Shown on the right leg stepping back.
import sys, math; sys.path.insert(0, '/home/claude/work')
from exlib import *

ex = Exercise('reverse-lunge', ['quads', 'glutes'])
H = ex.height / 1.91
N, K = keys((0, dict(s=0.0)), (26, dict(s=1.0)), (32, dict(s=1.0)), (56, dict(s=0.0)), (66, dict(s=0.0)))

def pose(f):
    s = K(f)['s']
    ex.reset()
    th = ex.L['thighL']; sh = ex.L['shinL']
    drop = 0.40 * H * smooth(min(1, s * 1.15))
    ex.move_root(delta=(0, 0.17 * H * s, -drop), rot=((1, 0, 0), 4 * s))
    ex.bend_spine((1, 0, 0), 2 * s)
    # front (left) foot stays planted
    rl = ex.rest['foot.L']
    ex.leg('L', Vector((rl.x, rl.y, rl.z)), (0.1, -1, 0), foot='flat')
    # back (right) foot travels back in an arc and lands on the ball of the foot
    rr = ex.rest['foot.R']
    back = Vector((rr.x, rr.y + 0.72 * H, 0.12 * H))
    p = Vector((rr.x, rr.y, rr.z)).lerp(back, smooth(min(1, s * 1.4)))
    p.z += 0.07 * H * math.sin(math.pi * min(1, s * 1.4))
    ex.leg('R', p, (0, -1, -0.6), foot=(Vector((0, -1, 0)), -55 * smooth(min(1, s * 1.6))))
    for side, sx in (('L', 1), ('R', -1)):
        swing = (-1 if side == 'L' else 1) * 0.15 * s
        d = Vector((sx * 0.12, swing, -1)).normalized()
        ex.arm_dirs(side, d, Vector((sx * 0.1, swing - 0.12, -1)).normalized())
        ex.hand(side, thumb_dir=(0, -1, 0), palm_dir=(-sx, 0, 0), curl=(14, 22, 12))

ex.run(pose, N, camera=dict(az=70, el=8, lens=50))
