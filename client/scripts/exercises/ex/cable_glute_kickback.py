# Cable glute kickback (reference: The-PERFECT-Cable): an ankle strap on the low pulley, facing the column with the
# hands on it, hinged forward from the hips with the back flat and the standing knee soft. Drive the strapped leg
# back and up from the hip until the glute is squeezed, without arching the lower back, then bring it forward slowly.
import sys, math; sys.path.insert(0, '/home/claude/work'); sys.path.insert(0, '/home/claude/work/ex')
from exlib import *
from kit import *

ex = Exercise('cable-glute-kickback', ['glutes:L'])
N, T = rep(22, 8, 28, 8, order='up-first')         # t: 0 leg forward, 1 leg back
H = ex.height / 1.91
RG = 0.016; G = ex.grip_for(RG)
HINGE = 38.0
LEG = (ex.L['thighL'] + ex.L['shinL']) * 0.965
HXB = 0.20 * H
GRAB = None

def body(t, arms=True):
    ex.reset(); ex.move_root(delta=(0, 0.10 * H, -0.03 * H)); ex.move_root(rot=((1, 0, 0), HINGE))
    r = ex.rest['foot.R']; ex.leg('R', Vector((r.x, r.y, r.z)), (-0.12, -1, 0), foot='flat')
    hip = ex.joint('upperleg01.L'); th = math.radians(lerp(-13, 50, t))
    ank = hip + Vector((0.015, math.sin(th), -math.cos(th))) * LEG
    ex.leg('L', ank, (0.05, -1, -0.2), foot=Quaternion((1, 0, 0), th * 0.75) @ ex.foot_rest['L'])
    ex.head_look((1, 0, 0), -HINGE * 0.45)
    if arms and GRAB is not None:
        for side, sx in (('L', 1), ('R', -1)):
            ex.hold(side, G, GRAB + Vector((sx * HXB, 0, 0)), (-sx, 0, 0), (sx * 0.7, 0.3, -1), wrist=4)

body(0, arms=False)
sh = ex.joint('upperarm01.L')
GRAB = Vector((0, sh.y - 0.50 * H, sh.z - 0.10 * H))
col = Column2(ex, (0, GRAB.y - 0.15), pulley_z=0.12, height=max(1.9, sh.z + 0.5))
ex.rod('GrabBar', (-HXB - 0.1, GRAB.y, GRAB.z), (HXB + 0.1, GRAB.y, GRAB.z), RG, ex.dark, verts=32)
for sx in (1, -1): ex.rod(f'GrabArm{sx}', (sx * (HXB + 0.09), GRAB.y, GRAB.z), (sx * 0.22, GRAB.y - 0.15, GRAB.z), 0.013, ex.metal)
# the ankle strap: fitted round the shin just above the ankle
def cuff_at():
    a = rk.axis(ex.rig, 'lowerleg02.L').normalized(); c = ex.joint('foot.L') - a * 0.05; return c, a
body(0); c, a = cuff_at(); P = ex.skin() - np.array(c); ax = P @ np.array(a); rad = np.linalg.norm(P - np.outer(ax, np.array(a)), axis=1)
CR = float(rad[(abs(ax) < 0.024) & (rad < 0.09)].max()) + 0.0025
cuff = ex.strut('WrapCuff', CR, ex.pad, verts=40); ring = ex.ball('CuffRing', 0.012, ex.steel)

def pose(f):
    t = T(f); body(t)
    c, a = cuff_at(); ex.set_strut(cuff, c - a * 0.024, c + a * 0.024)
    v = col.P - c; v = (v - a * v.dot(a)).normalized(); Q = c + v * (CR + 0.012)
    ring.location = Q; col.update(Q)

handL = lambda: ex.hands['L'].handle(G['L'])[0]
ex.run(pose, N, camera=dict(az=105, el=8, lens=48), stills=(0, 0.2, 0.42),
       shots=[('grip', 0.0, handL, (0.25, 0.36, 0.14)), ('grip_front', 0.42, handL, (0.3, -0.05, 0.25)),
              ('cuff_fwd', 0.0, lambda: cuff_at()[0], (0.45, 0.1, 0.12)), ('cuff_back', 0.42, lambda: cuff_at()[0], (0.45, 0.1, 0.1)),
              ('foot_down', 0.0, lambda: Vector(ex.rest['foot.R']), (-0.45, -0.3, 0.2))])
