# Plank: forearms on the floor, elbows under the shoulders, body in one straight line, abs braced; hold and breathe.
import sys, math; sys.path.insert(0, '/home/claude/work')
from exlib import *

ex = Exercise('plank', ['abs', 'obliques'])
N = 56
H = ex.height / 1.91
ex.mat(centre=(0, -0.15, 0), size=(0.7, 2.0))
ANK_Y, ANK_Z = 0.62 * H, 0.115 * H + 0.012
sh_rest = (ex.rest['upperarm01.L'] + ex.rest['upperarm01.R']) / 2
ank_rest = (ex.rest['foot.L'] + ex.rest['foot.R']) / 2
D = (sh_rest - ank_rest).length

def pose(f):
    b = math.sin(2 * math.pi * f / N)           # one slow breath per loop
    sh_z = 0.012 + 0.045 * H + ex.L['uarmL'] * 0.98 + 0.004 * b
    a = math.degrees(math.asin((sh_z - ANK_Z) / D))
    ex.reset()
    ex.move_root(rot=((1, 0, 0), 90 - a), pivot=ank_rest)
    ank = (ex.joint('foot.L') + ex.joint('foot.R')) / 2
    ex.move_root(delta=Vector((0, ANK_Y, ANK_Z)) - ank)
    ex.bend_spine((1, 0, 0), -0.8 * b, bones=('spine03', 'spine02', 'spine01'))
    ex.head_look((1, 0, 0), 4)
    for side, sx in (('L', 1), ('R', -1)):
        ex.set_foot(side, Vector((0, -0.35, -1)))
        sh = ex.joint(f'upperarm01.{side}')
        elbow = Vector((sh.x + sx * 0.01, sh.y + 0.01, 0.012 + 0.045 * H))
        fore = Vector((-sx * 0.22, -1, 0.0)).normalized()
        ex.arm_dirs(side, (elbow - sh).normalized(), fore)
        ex.hand_flat(side, fore, (-sx, 0, 0))

ex.run(pose, N, camera=dict(az=42, el=16, lens=50))
