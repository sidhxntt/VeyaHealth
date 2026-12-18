# Cable biceps curl (reference: The-PERFECT copy): a straight bar on the low pulley, standing close enough that the
# cable rises nearly upright, an underhand shoulder-width grip. Shoulders stay down, the upper arms stay locked by
# the sides; curl the bar up to the front of the shoulders and lower it all the way until the arms are long.
import sys, math; sys.path.insert(0, '/home/claude/work'); sys.path.insert(0, '/home/claude/work/ex')
from exlib import *
from kit import *

ex = Exercise('cable-biceps-curl', ['biceps', 'brachialis'])
N, T = rep(22, 8, 30, 8, order='up-first')         # t: 0 arms long, 1 bar at the shoulders
H = ex.height / 1.91
RB = 0.0145; G = ex.grip_for(RB)
col = Column2(ex, (0, -0.60 * H), pulley_z=0.2)
bar = root(ex, 'BarRoot')
HX = abs(ex.rest['upperarm01.L'].x) + 0.012 * H
on(bar, ex.rod('Bar', (-HX - 0.11, 0, 0), (HX + 0.11, 0, 0), RB, ex.steel, verts=32))
for sx in (1, -1): on(bar, ex.ball(f'BarEnd{sx}', RB * 1.25, ex.metal)).location = (sx * (HX + 0.11), 0, 0)
link = ex.ball('BarLink', 0.014, ex.metal); swivel = ex.strut('Swivel', 0.006, ex.metal)

def pose(f):
    t = T(f)
    ex.reset(); ex.move_root(rot=((1, 0, 0), 1.5 - 2 * t)); stand(ex, width=0.02)
    ex.head_look((1, 0, 0), -3)
    ang = math.radians(lerp(14, 138, t))            # the elbow's bend
    S0 = ex.joint('upperarm01.L')
    up = Vector((0, -0.07 - 0.03 * t, -1)).normalized()
    E = Vector((0, S0.y, S0.z)) + up * ex.L['uarmL']
    fd = up * math.cos(ang) + Vector((0, -1, 0)) * math.sin(ang)
    C = E + fd * (ex.L['farmL'] + 0.70 * float(G['L']['c'][1]))
    bar.location = C
    for side, sx in (('L', 1), ('R', -1)):
        ex.hold(side, G, C + Vector((sx * HX, 0, 0)), (sx, 0, 0), (sx * 0.12, 1, -0.25), wrist=-6 * t)
    Q = C + (col.P - C).normalized() * 0.075
    link.location = Q; ex.set_strut(swivel, C + (Q - C).normalized() * RB, Q)
    col.update(Q)

handL = lambda: ex.hands['L'].handle(G['L'])[0]
ex.run(pose, N, camera=dict(az=58, el=8, lens=48), stills=(0, 0.2, 0.42),
       shots=[('grip_low', 0.0, handL, (0.3, -0.34, 0.1)), ('grip_low_under', 0.0, handL, (0.1, -0.3, -0.3)),
              ('grip_top', 0.42, handL, (0.36, -0.2, 0.1)), ('grip_top_front', 0.42, handL, (0.05, -0.42, 0.1))])
