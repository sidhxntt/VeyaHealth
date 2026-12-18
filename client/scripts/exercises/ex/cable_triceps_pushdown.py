# Cable triceps pushdown (reference: The-Perfect-Triceps): a straight bar on the high pulley, an overhand grip with
# the wrists straight, a slight lean forward from the hips, shoulders down. The elbows stay pinned by the sides:
# only the forearms move. Press down until the arms are straight, return until the forearms are just above level.
import sys, math; sys.path.insert(0, '/home/claude/work'); sys.path.insert(0, '/home/claude/work/ex')
from exlib import *
from kit import *

ex = Exercise('cable-triceps-pushdown', ['triceps'])
N, T = rep(22, 8, 28, 8)                           # t: 0 forearms up, 1 arms straight
H = ex.height / 1.91
RB = 0.0145; G = ex.grip_for(RB)
col = Column2(ex, (0, -0.66 * H), pulley_z=min(1.98, 1.03 * ex.height))
bar = root(ex, 'BarRoot')
HX = 0.155 * H
on(bar, ex.rod('Bar', (-HX - 0.1, 0, 0), (HX + 0.1, 0, 0), RB, ex.steel, verts=32))
for sx in (1, -1): on(bar, ex.ball(f'BarEnd{sx}', RB * 1.25, ex.metal)).location = (sx * (HX + 0.1), 0, 0)
link = ex.ball('BarLink', 0.014, ex.metal); swivel = ex.strut('Swivel', 0.006, ex.metal)
LEAN = 11.0

def pose(f):
    t = T(f)
    ex.reset(); ex.move_root(delta=(0, 0.05 * H, -0.025 * H)); ex.move_root(rot=((1, 0, 0), LEAN)); stand(ex, width=0.03, knee=(0.12, -1, 0))
    ex.head_look((1, 0, 0), -LEAN * 0.6)
    ang = math.radians(lerp(104, 7, t))
    S0 = ex.joint('upperarm01.L')
    up = Vector((0, -0.10, -1)).normalized()
    E = Vector((0, S0.y, S0.z)) + up * ex.L['uarmL']
    fd = up * math.cos(ang) + Vector((0, -1, 0.0)).normalized() * math.sin(ang)
    C = E + fd * (ex.L['farmL'] + 0.70 * float(G['L']['c'][1]))
    bar.location = C
    for side, sx in (('L', 1), ('R', -1)):
        ex.hold(side, G, C + Vector((sx * HX, 0, 0)), (-sx, 0, 0), (sx * 0.25, 1, -0.2), wrist=3)
    Q = C + (col.P - C).normalized() * 0.075
    link.location = Q; ex.set_strut(swivel, C + (Q - C).normalized() * RB, Q)
    col.update(Q)

handL = lambda: ex.hands['L'].handle(G['L'])[0]
ex.run(pose, N, camera=dict(az=122, el=8, lens=48), stills=(0, 0.25, 0.45),
       shots=[('grip_top', 0.0, handL, (0.3, -0.3, 0.14)), ('grip_top_under', 0.0, handL, (0.25, 0.25, -0.25)),
              ('grip_low', 0.45, handL, (0.36, -0.2, 0.1)), ('grip_low_front', 0.45, handL, (0.05, -0.42, 0.05))])
