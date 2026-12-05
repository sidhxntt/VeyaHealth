# Push-up: hands a little wider than the shoulders, body in one straight line from head to heels; lower the chest
# to just above the floor, elbows about 45 degrees from the body, then press back up.
import sys, math; sys.path.insert(0, '/home/claude/work')
from exlib import *

ex = Exercise('push-up', ['chest', 'triceps', 'front-delts'])
N, T = rep(24, 4, 20, 10)
H = ex.height / 1.91
ex.mat(centre=(0, -0.15, 0), size=(0.7, 2.0))
ANK_Y, ANK_Z = 0.62 * H, 0.115 * H + 0.012
sh_rest = (ex.rest['upperarm01.L'] + ex.rest['upperarm01.R']) / 2
ank_rest = (ex.rest['foot.L'] + ex.rest['foot.R']) / 2
D = (sh_rest - ank_rest).length
ARM = ex.L['uarmL'] + ex.L['farmL']

def body_line(sh_z):
    """Rotate the straight body about the ankles so the shoulders sit at sh_z; returns the angle used."""
    a = math.degrees(math.asin(max(0.02, min(0.95, (sh_z - ANK_Z) / D))))
    ex.reset()
    ex.move_root(rot=((1, 0, 0), 90 - a), pivot=ank_rest)
    ank = (ex.joint('foot.L') + ex.joint('foot.R')) / 2
    ex.move_root(delta=Vector((0, ANK_Y, ANK_Z)) - ank)
    return a

def pose(f):
    t = T(f)
    top = 0.035 * H + 0.012 + ARM * 0.985
    sh_z = lerp(top, 0.2 * H, t)
    a = body_line(sh_z)
    ex.head_look((1, 0, 0), -8)
    for side, sx in (('L', 1), ('R', -1)):
        ex.set_foot(side, Vector((0, -0.35, -1)))
        sh = ex.joint(f'upperarm01.{side}')
        wrist = Vector((sh.x + sx * 0.08 * H, sh.y + 0.04, 0.012 + 0.035 * H))
        ex.arm(side, wrist, (sx * 0.75, 0.55, 0.4))
        ex.hand_flat(side, (sx * 0.12, -1, -0.02), (-sx, 0, 0))

ex.run(pose, N, camera=dict(az=42, el=16, lens=50))
