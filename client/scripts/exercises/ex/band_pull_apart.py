# Band pull-apart: arms straight out in front at shoulder height holding a light band, hands shoulder-width; pull the
# band apart until it touches the chest, squeezing the shoulder blades, then return under control.
import sys, math; sys.path.insert(0, '/home/claude/work')
from exlib import *

ex = Exercise('band-pull-apart', ['rear-delts', 'traps', 'rear-shoulder'])
N, T = rep(20, 6, 24, 8, order='up-first')
H = ex.height / 1.91
band = ex.band(radius=0.017)

def pose(f):
    t = T(f)
    ex.reset()
    for side, sx in (('L', 1), ('R', -1)):
        r = ex.rest[f'foot.{side}']
        ex.leg(side, Vector((r.x, r.y, r.z)), (0, -1, 0), foot='flat')
        front = Vector((sx * 0.2, -1, 0.0)).normalized(); wide = Vector((sx, -0.12, 0.0)).normalized()
        d = front.lerp(wide, t).normalized()
        ex.arm_dirs(side, d, d)
        ex.hand(side, thumb_dir=(0, 0, 1) if False else Vector((-sx, 0, 0)).lerp(Vector((0, -1, 0)), t), palm_dir=(0, 0, -1), curl=(62, 78, 45), thumb=(20, 35, 30))
    gl, gr = ex.grip('L'), ex.grip('R')
    sag = 0.03 * (1 - t)
    pts = [gr + Vector((-0.03, 0, 0))] + [gr.lerp(gl, k / 6) + Vector((0, 0, -sag * math.sin(math.pi * k / 6))) for k in range(1, 6)] + [gl + Vector((0.03, 0, 0))]
    ex.set_band(band, pts)

ex.run(pose, N, camera=dict(az=118, el=14, lens=50))
