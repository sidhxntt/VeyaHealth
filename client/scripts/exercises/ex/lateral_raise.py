# Lateral raise: dumbbells at the sides, elbows slightly bent; raise the arms out to the sides to shoulder height,
# leading with the elbows, then lower slowly.
import sys, math; sys.path.insert(0, '/home/claude/work')
from exlib import *

ex = Exercise('lateral-raise', ['side-delts'])
N, T = rep(22, 6, 28, 8, order='up-first')
H = ex.height / 1.91
dbs = {s: ex.dumbbell(f'DB{s}', handle=0.12, bell_r=0.045, bell_w=0.05) for s in 'LR'}

def pose(f):
    t = T(f)
    ex.reset()
    for side, sx in (('L', 1), ('R', -1)):
        r = ex.rest[f'foot.{side}']
        ex.leg(side, Vector((r.x, r.y, r.z)), (0, -1, 0), foot='flat')
        down = Vector((sx * 0.12, -0.08, -1)).normalized(); out = Vector((sx, -0.12, 0.02)).normalized()
        u = down.lerp(out, t).normalized()
        fdn = Vector((sx * 0.05, -0.22, -1)).normalized(); fout = Vector((sx, -0.3, -0.12)).normalized()
        ex.arm_dirs(side, u, fdn.lerp(fout, t).normalized())
        ex.hand(side, thumb_dir=(0, -1, 0), palm_dir=Vector((-sx, 0, 0)).lerp(Vector((0, 0, -1)), t), curl=(62, 78, 45), thumb=(20, 35, 30))
        ex.in_hand(dbs[side], side)

ex.run(pose, N, camera=dict(az=22, el=6, lens=50))
