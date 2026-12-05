# March in place: stand tall and march, lifting each knee to about hip height, the opposite arm swinging forward.
import sys, math; sys.path.insert(0, '/home/claude/work')
from exlib import *

ex = Exercise('march-in-place', ['quads', 'calves'])
H = ex.height / 1.91
N = 48                                   # two steps a second, four steps a loop

def pose(f):
    ph = 2 * math.pi * f / (N / 2)       # one stride = both legs
    ex.reset()
    ex.move_root(delta=(0, 0, 0.008 * math.cos(2 * ph)))
    for side, sx, off in (('L', 1, 0.0), ('R', -1, math.pi)):
        lift = max(0.0, math.sin(ph + off)) ** 1.3
        r = ex.rest[f'foot.{side}']
        hip = ex.joint(f'upperleg01.{side}')
        th, sh = ex.L['thigh' + side], ex.L['shin' + side]
        # thigh rises towards level, shin hangs: ankle under the knee
        ang = math.radians(78) * lift
        knee = hip + Vector((0, -th * math.sin(ang), -th * math.cos(ang)))
        ank_up = knee + Vector((0, 0.04, -sh))
        ank = Vector((r.x, r.y, r.z)).lerp(ank_up, min(1, lift * 1.02)) if lift > 0 else Vector((r.x, r.y, r.z))
        ex.leg(side, ank, (0, -1, 0), foot='flat' if lift < 0.02 else (Vector((0, -1, 0)), -18 * lift))
        # opposite arm swings forward with this leg
        s = math.sin(ph + off + math.pi)
        up = Vector((sx * 0.1, -0.55 * s, -1)).normalized()
        fo = Vector((sx * 0.05, -0.55 * s - 0.9 * max(0, s) - 0.25, -1 + 0.7 * max(0, s))).normalized()
        ex.arm_dirs(side, up, fo)
        ex.hand(side, thumb_dir=(0, -1, 0.3), palm_dir=(-sx, 0, 0), curl=(40, 55, 30), thumb=(10, 20, 15))

ex.run(pose, N, camera=dict(az=55, el=8, lens=50))
