# Cable lateral raise (reference: Cable-Lateral-Raise): side-on to the column with the pulley set at hand height,
# the cable crossing in front of the body to the far hand. With a soft elbow and the shoulder kept down, raise the
# arm out to the side (a little in front of the body) until the hand is level with the shoulder, lower slowly.
import sys, math; sys.path.insert(0, '/home/claude/work'); sys.path.insert(0, '/home/claude/work/ex')
from exlib import *
from kit import *

ex = Exercise('cable-lateral-raise', ['side-delts:L'])
N, T = rep(24, 8, 30, 8, order='up-first')         # t: 0 hand low in front of the hips, 1 arm out at shoulder height
H = ex.height / 1.91
RG = 0.0155; G = ex.grip_for(RG)
wr = ex.rest['wrist.L']
col = Column2(ex, (-0.78 * H, -0.16 * H), dir=(1, 0, 0), pulley_z=wr.z - 0.02 * H)
dh = DHandle(ex, G['L'], RG)
RAD = reach(ex, G, 'L', 0.955)
D0 = Vector((-0.20, -0.33, -0.92)).normalized(); D1 = Vector((0.94, -0.30, -0.02)).normalized()
A0 = Vector((-0.75, -0.66, 0.0)).normalized(); A1 = Vector((0.0, -1, 0.14)).normalized()

def pose(f):
    t = T(f)
    ex.reset(); ex.move_root(rot=((1, 0, 0), 3)); stand(ex, width=0.03)
    ex.relaxed_arms()
    S0 = ex.joint('upperarm01.L')
    d = D0.slerp(D1, t); A = A0.slerp(A1, t); A = (A - d * A.dot(d)).normalized()
    ex.hold('L', G, S0 + d * RAD, A, (-0.1, 1, 0.25 + 0.5 * t), wrist=0)
    C, Ax = ex.hands['L'].handle(G['L'])
    Q = dh.update(C, Ax, col.P)
    col.update(Q)
    pose.clear = clearance(ex, Q, col.P, skip=('finger', 'wrist', 'metacarpal'))

handL = lambda: ex.hands['L'].handle(G['L'])[0]
if '--clear' in sys.argv:
    for f in range(0, N, 5): pose(f); print('CLEAR', f, round(T(f), 2), 'cable-body %d mm' % round(pose.clear * 1000), 'miss', round(ex.qa['miss'], 1))
    sys.exit()
ex.run(pose, N, camera=dict(az=14, el=6, lens=48), stills=(0, 0.2, 0.45),
       shots=[('grip_low', 0.0, handL, (0.25, -0.4, 0.1)), ('grip_low_side', 0.0, handL, (0.42, -0.05, 0.05)),
              ('grip_top', 0.45, handL, (0.1, -0.42, 0.12)), ('grip_top_under', 0.45, handL, (0.15, -0.25, -0.32))])
