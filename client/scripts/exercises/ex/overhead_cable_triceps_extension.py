# Overhead cable triceps extension (reference: The-PERFECT-Low): a rope on a pulley set about chest height, facing
# away from the column in a split stance with a lean forward and the back straight. The elbows stay tucked in and
# pointing forward by the head; lower the rope behind the head for a full stretch, then straighten the arms.
import sys, math; sys.path.insert(0, '/home/claude/work'); sys.path.insert(0, '/home/claude/work/ex')
from exlib import *
from kit import *

ex = Exercise('overhead-cable-triceps-extension', ['triceps'])
N, T = rep(24, 8, 28, 8, order='up-first')         # t: 0 rope behind the head, 1 arms long
H = ex.height / 1.91
RR = 0.013; G = ex.grip_for(RR, tilt=0.0)
col = Column2(ex, (0, 0.80 * H), dir=(0, -1, 0), pulley_z=1.52 * H)
rope = Rope2(ex, G, RR, strand=0.27 * H)
LEAN = 24.0
QL = Quaternion((1, 0, 0), math.radians(LEAN))

def pose(f):
    t = T(f)
    ex.reset(); ex.move_root(delta=(0, -0.02 * H, -0.045 * H)); ex.move_root(rot=((1, 0, 0), LEAN))
    for side, sx, y in (('L', 1, -0.24), ('R', -1, 0.26)):
        r = ex.rest[f'foot.{side}']
        ex.leg(side, Vector((r.x + sx * 0.02, y * H, r.z)), (sx * 0.1, -1, 0.1), foot='flat')
    ex.head_look((1, 0, 0), 14)          # chin tucked: the rope passes behind the head
    ang = math.radians(lerp(118, 12, t))
    for side, sx in (('L', 1), ('R', -1)):
        S0 = ex.joint(f'upperarm01.{side}')
        u = (QL @ Vector((sx * 0.10, -0.22 + 0.16 * t, 1))).normalized()       # the upper arm: up by the head, elbow forward
        b = (Vector((0, 1, 0)) - u * u.y).normalized()                          # square to it, towards the back
        E = S0 + u * ex.L['uarm' + side]
        fd = u * math.cos(ang) + (b + Vector((-sx * 0.16, 0, 0))).normalized() * math.sin(ang)
        C = E + fd * (ex.L['farm' + side] + 0.70 * float(G[side]['c'][1]))
        away = (C - col.P); A = (away - fd * away.dot(fd)).normalized()       # thumbs away from the pulley, square to the forearm
        ex.hold(side, G, C, A, u * 1.0 + Vector((sx * 0.25, -0.3, 0)))
    Q = rope.update(col.P)
    col.update(Q)
    pose.clear = min(clearance(ex, Q, col.P, skip=ARMS), clearance(ex, Q, ex.hands['L'].handle(G['L'])[0], skip=ARMS))

handL = lambda: ex.hands['L'].handle(G['L'])[0]
both = lambda: (ex.hands['L'].handle(G['L'])[0] + ex.hands['R'].handle(G['R'])[0]) / 2
if '--clear' in sys.argv:
    for f in range(0, N, 4): pose(f); print('CLEAR', f, round(T(f), 2), round(pose.clear * 1000), 'mm')
    sys.exit()
ex.run(pose, N, camera=dict(az=118, el=8, lens=48), stills=(0, 0.25, 0.45),
       shots=[('grip_low_back', 0.0, both, (0.3, 0.35, 0.1)), ('grip_low_side', 0.0, handL, (0.42, 0.0, 0.05)),
              ('grip_top', 0.45, both, (0.3, 0.3, 0.12)), ('grip_top_side', 0.45, handL, (0.42, -0.05, 0.0))])
