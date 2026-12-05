# Incline push-up: hands on a bench, body in one straight line; lower the chest to the bench edge and press back up.
import sys, math; sys.path.insert(0, '/home/claude/work')
from exlib import *

ex = Exercise('incline-push-up', ['chest', 'triceps', 'front-delts'])
N, T = rep(24, 4, 20, 10)
H = ex.height / 1.91
BH = 0.45
ex.bench(loc=(0, -0.72 * H, 0), length=1.1, height=BH, yaw=90)
ANK_Y, ANK_Z = 0.55 * H, 0.115 * H
sh_rest = (ex.rest['upperarm01.L'] + ex.rest['upperarm01.R']) / 2
ank_rest = (ex.rest['foot.L'] + ex.rest['foot.R']) / 2
D = (sh_rest - ank_rest).length
ARM = ex.L['uarmL'] + ex.L['farmL']
EDGE_Y = -0.72 * H + 0.15

def pose(f):
    t = T(f)
    # shoulders: straight arms above the bench edge at the top, chest near the edge at the bottom
    hand_z = BH + 0.035 * H
    top_z = hand_z + ARM * 0.97 * 0.93
    sh_z = lerp(top_z, BH + 0.27 * H, t)
    a = math.degrees(math.asin(max(0.05, min(0.95, (sh_z - ANK_Z) / D))))
    ex.reset()
    ex.move_root(rot=((1, 0, 0), 90 - a), pivot=ank_rest)
    ank = (ex.joint('foot.L') + ex.joint('foot.R')) / 2
    ex.move_root(delta=Vector((0, ANK_Y, ANK_Z)) - ank)
    # slide along so the hands land on the bench edge
    sh = (ex.joint('upperarm01.L') + ex.joint('upperarm01.R')) / 2
    ex.head_look((1, 0, 0), -4)
    for side, sx in (('L', 1), ('R', -1)):
        ex.set_foot(side, Vector((0, -0.6, -1)))
        s = ex.joint(f'upperarm01.{side}')
        wrist = Vector((s.x + sx * 0.08 * H, EDGE_Y, hand_z))
        ex.arm(side, wrist, (sx * 0.75, 0.55, 0.4))
        ex.hand_flat(side, (sx * 0.12, -1, -0.02), (-sx, 0, 0))

ex.run(pose, N, camera=dict(az=50, el=12, lens=50))
