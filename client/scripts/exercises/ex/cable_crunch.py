# Kneeling cable crunch (reference: STOP-Making-This): kneeling under the high pulley with the rope held by the
# head, hips stacked over the knees and kept there. Curl the ribs down towards the hips by rounding the spine,
# elbows towards the knees, then uncurl tall again: the hips do not sit back and the arms do not pull.
import sys, math; sys.path.insert(0, '/home/claude/work'); sys.path.insert(0, '/home/claude/work/ex')
from exlib import *
from kit import *

ex = Exercise('cable-crunch', ['abs'])
N, T = rep(24, 8, 28, 6)                           # t: 0 tall, 1 curled
H = ex.height / 1.91
RR = 0.013; G = ex.grip_for(RR, tilt=0.0)
PAD = 0.03
col = Column2(ex, (0, -1.0 * H), pulley_z=min(1.98, 1.02 * ex.height))
rope = Rope2(ex, G, RR, strand=0.30 * H)
ex.box('PadKnee', (0, 0.26 * H, PAD / 2), (0.62, 1.0 * H, PAD), ex.pad, 0.15)
KA = [0.062 * H, 0.05 * H]                         # knee and ankle joints above the pad when kneeling (fitted below)
headr = ex.rest['head']

def pose(f, fit=False):
    t = T(f); KZ, AZ = KA
    ex.reset()
    thigh, shin = ex.L['thighL'], ex.L['shinL']
    ex.move_root(delta=Vector((0, 0, PAD + KZ + thigh)) - ex.hip_centre())
    ex.move_root(rot=((1, 0, 0), 12 + 10 * t))       # a slight lean from the hips; they stay over the knees
    ex.bend_spine((1, 0, 0), -6 + 70 * t, weights=[1, 1.3, 1.5, 1.3, 1])
    ex.head_look((1, 0, 0), 4 + 26 * t)
    def legs():
        for side, sx in (('L', 1), ('R', -1)):
            h = ex.joint(f'upperleg01.{side}')
            ank = Vector((h.x + sx * 0.015, h.y + math.sqrt(shin ** 2 - (KZ - AZ) ** 2) + 0.01, PAD + AZ))
            ex.leg(side, ank, (0, -1, -0.6), foot=(0, 1, -0.22))
    legs()
    if fit: return
    for side, sx in (('L', 1), ('R', -1)):
        C = bone_point(ex, 'head', headr + Vector((sx * 0.128 * H, -0.10 * H, 0.085 * H)))       # the fists by the temples
        A = (col.P - C).normalized()
        ex.hold(side, G, C, A, (sx * 0.35, -0.5, -1), palm=(-sx, 0, 0))
    Q = rope.update(col.P, flip=True)
    col.update(Q)
    pose.gap = apart(ex)

# fit the kneeling height: knees 4 mm into the pad, the tops of the toes 2 mm
FEET = np.array([d.startswith(('foot', 'toe')) for d in ex._dom]); SHIN = np.array([d.startswith(('lowerleg', 'upperleg')) for d in ex._dom])
for _ in range(5):
    lowk, lowf = 9.0, 9.0
    for f in (0, N // 3):
        pose(f, fit=True); P = ex.skin(); lowk = min(lowk, float(P[SHIN][:, 2].min())); lowf = min(lowf, float(P[FEET][:, 2].min()))
    KA[0] += (PAD - 0.004) - lowk; KA[1] += (PAD - 0.002) - lowf
print('kneeling fit: knee joint %.0f mm, ankle joint %.0f mm above the pad' % (KA[0] * 1000, KA[1] * 1000))
handL = lambda: ex.hands['L'].handle(G['L'])[0]
if '--clear' in sys.argv:
    for f in range(0, N, 6): pose(f); print('CLEAR', f, round(T(f), 2), 'hands-head %d mm' % round(pose.gap * 1000), 'miss', round(ex.qa['miss'], 1))
    sys.exit()
ex.run(pose, N, camera=dict(az=78, el=6, lens=48), stills=(0, 0.25, 0.5),
       shots=[('grip_tall', 0.0, handL, (0.36, -0.2, 0.1)), ('grip_tall_front', 0.0, handL, (0.1, -0.4, 0.12)),
              ('grip_curled', 0.5, handL, (0.4, -0.1, 0.05)), ('knees', 0.5, lambda: Vector((0.15, 0.1, 0.06)), (0.5, -0.35, 0.12)),
              ('feet', 0.0, lambda: Vector((0.12, 0.5 * H, 0.06)), (0.5, 0.25, 0.14))])
