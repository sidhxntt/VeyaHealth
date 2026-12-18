# Smith machine Romanian deadlift (reference: Smith-Machine-Romanian): feet hip-width under the bar, an overhand
# grip just outside the legs, knees soft. Push the hips straight back with the back flat and the bar close to the
# legs until it is below the knees and the hamstrings are stretched, then drive the hips forward to stand tall.
import sys, math; sys.path.insert(0, '/home/claude/work'); sys.path.insert(0, '/home/claude/work/ex')
from exlib import *
from kit import *

ex = Exercise('smith-romanian-deadlift', ['hamstrings', 'glutes', 'lower-back'])
N, T = rep(28, 6, 24, 8)                           # t: 0 standing, 1 hinged
H = ex.height / 1.91
RB = 0.0145; G = ex.grip_for(RB)
HX = 0.225 * H
RCH = reach(ex, G, 'L', 0.985)
BAR_Y = -0.2

def torso(t):
    ex.reset()
    ex.move_root(delta=(0, 0.21 * H * t, -0.055 * H * t))
    ex.move_root(rot=((1, 0, 0), lerp(3, 70, t)))
    stand(ex, width=0.0, knee=(0.06, -1, 0))
    ex.head_look((1, 0, 0), -lerp(2, 38, t))        # the neck stays in line: eyes a little ahead on the floor
def bar_z(t):
    sh = ex.joint('upperarm01.L')
    return sh.z - math.sqrt(max(RCH ** 2 - (BAR_Y - sh.y) ** 2 - (HX - sh.x) ** 2, 1e-4))
# the bar's line: just in front of the furthest-forward point of the legs at the bar's height, all the way down
for _ in range(2):
    front = 0.0
    for k in range(13):
        torso(k / 12); z = bar_z(k / 12); P = ex.skin()
        m = (abs(P[:, 2] - z) < 0.03) & (abs(P[:, 0]) < 0.3) & np.array([d.startswith(LEGS) or d.startswith('pelvis') for d in ex._dom])
        if m.any(): front = min(front, float(P[m][:, 1].min()))
    BAR_Y = front - RB - 0.008
torso(0); Z0 = bar_z(0)
smith = Smith(ex, BAR_Y, height=2.0, plate_r=0.2, back=-1)

def pose(f):
    t = T(f); torso(t); z = bar_z(t); smith.set(z)
    for side, sx in (('L', 1), ('R', -1)):
        ex.hold(side, G, Vector((sx * HX, BAR_Y, z)), (-sx, 0, 0), (sx * 0.4, 1, 0.2), wrist=0)

handL = lambda: ex.hands['L'].handle(G['L'])[0]
ex.run(pose, N, camera=dict(az=112, el=8, lens=46), stills=(0, 0.25, 0.5),
       shots=[('grip_top', 0.0, handL, (0.3, -0.34, 0.1)), ('grip_low', 0.5, handL, (0.36, -0.22, 0.14)),
              ('legs_low', 0.5, lambda: Vector((0.1, BAR_Y, bar_z(1))), (0.55, -0.2, 0.08)), ('feet', 0.5, lambda: Vector((0.1, -0.05, 0.04)), (0.5, -0.4, 0.2))])
