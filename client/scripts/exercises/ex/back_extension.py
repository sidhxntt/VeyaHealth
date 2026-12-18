# 45-degree back extension (reference: Hyperextension-KNOW-THE): thighs on the pad with its top edge just below the
# hips, heels under the rollers, feet on the plate, hands by the head. Hinge at the hips with the back flat until
# the torso hangs, then squeeze the glutes and rise until the body is one straight line: no arching past it.
import sys, math; sys.path.insert(0, '/home/claude/work'); sys.path.insert(0, '/home/claude/work/ex')
from exlib import *
from kit import *

ex = Exercise('back-extension', ['lower-back', 'glutes', 'hamstrings'])
N, T = rep(26, 8, 26, 8)                           # t: 0 straight line, 1 hinged down
H = ex.height / 1.91
TILT = 45.0
Q = Quaternion((1, 0, 0), math.radians(TILT))
LEGD = Q @ Vector((0, 0, -1))                      # down the legs
FRONT = Q @ Vector((0, -1, 0))                     # the way the thighs' fronts face
HIP = Vector((0, 0, 0.98 * H))
headr = ex.rest['head']
LEG = ex.L['thighL'] + ex.L['shinL']

def body(t):
    ex.reset(); ex.move_root(delta=HIP - ex.hip_centre()); ex.move_root(rot=((1, 0, 0), TILT + 68 * t), pivot=HIP)
    for side, sx in (('L', 1), ('R', -1)):
        h = HIP + Vector((ex.rest[f'upperleg01.{side}'].x, 0, 0))
        ex.leg(side, h + LEGD * LEG * 0.995 + Vector((sx * 0.01, 0, 0)), FRONT, foot=Q @ ex.foot_rest[side])
    ex.head_look((1, 0, 0), -6 - 10 * t)
    for side, sx in (('L', 1), ('R', -1)):           # hands by the head, elbows wide, not pulling on it
        hp = lambda v: bone_point(ex, 'head', headr + Vector(v)) - bone_point(ex, 'head', headr)      # a direction fixed to the head
        w = bone_point(ex, 'head', headr + Vector((sx * 0.152 * H, 0.03 * H, 0.0)))
        ex.arm(side, w, hp((sx * 1, 0.25, -0.2)))
        ex.hand(side, palm_dir=hp((-sx, 0, 0)), wrist_dir=hp((sx * 0.08, 0.3, 1)), curl=(14, 20, 10))
    body.gap = apart(ex)

body(0)
# pads fitted to the legs: thighs, heels, soles
tc = HIP + LEGD * 0.25 * H + FRONT * 0.22
thigh = tbox(ex, 'PadThigh', tc, (0.42, 0.26 * H, 0.09), -TILT, ex.pad, 0.3)
ex.press(thigh, -FRONT, depth=0.005, only=LEGS)
ank = (ex.joint('foot.L') + ex.joint('foot.R')) / 2; ax = abs(ex.joint('foot.L').x)
rc = ank - LEGD * 0.085 * H - FRONT * 0.16
roller = ex.rod('RollerHeel', rc + Vector((-ax - 0.1, 0, 0)), rc + Vector((ax + 0.1, 0, 0)), 0.045, ex.pad, verts=40)
ex.press(roller, FRONT, depth=0.004, only=LEGS)
plate = tbox(ex, 'FootPlate', ank + LEGD * 0.2 + FRONT * 0.06, (0.44, 0.30, 0.02), TILT, ex.dark, 0.2)
ex.press(plate, -LEGD, depth=0.001, only=LEGS)
# the frame
pb = thigh.location + FRONT * 0.06; fb = plate.location + LEGD * 0.02; rr = roller.location
ex.rod('Beam', pb, fb + FRONT * 0.1, 0.035, ex.metal); ex.rod('BeamFoot', fb + FRONT * 0.1, fb, 0.03, ex.metal)
ex.rod('PadPost', pb, (0, pb.y - 0.05, 0.05), 0.035, ex.metal)
for sx in (1, -1): ex.rod(f'RollerArm{sx}', rr + Vector((sx * (ax + 0.12), 0, 0)), fb + Vector((sx * (ax + 0.12), 0, 0)) + FRONT * 0.1, 0.016, ex.metal)
ex.rod('RollerAxle', rr + Vector((-ax - 0.13, 0, 0)), rr + Vector((ax + 0.13, 0, 0)), 0.013, ex.metal)
ex.rod('FootTie', fb + FRONT * 0.1 + Vector((-ax - 0.13, 0, 0)), fb + FRONT * 0.1 + Vector((ax + 0.13, 0, 0)), 0.02, ex.metal)
ex.rod('RearPost', fb + FRONT * 0.1, (0, fb.y + 0.1, 0.05), 0.03, ex.metal)
ex.box('Base', (0, (pb.y - 0.05 + fb.y + 0.1) / 2, 0.03), (0.1, fb.y + 0.15 - pb.y + 0.2, 0.06))
ex.box('BaseF', (0, pb.y - 0.05, 0.03), (0.6, 0.08, 0.06)); ex.box('BaseB', (0, fb.y + 0.1, 0.03), (0.6, 0.08, 0.06))
for sx in (1, -1): ex.rod(f'SideHandle{sx}', pb + Vector((sx * 0.1, 0, 0)), pb + Vector((sx * 0.33, -0.12, 0.08)), 0.016, ex.metal)

def pose(f):
    body(T(f))

if '--clear' in sys.argv:
    for f in range(0, N, 6): pose(f); print('CLEAR', f, round(T(f), 2), 'hands-head %d mm' % round(body.gap * 1000))
    sys.exit()
ex.run(pose, N, camera=dict(az=76, el=6, lens=46), stills=(0, 0.25, 0.5),
       shots=[('thighs', 0.0, lambda: thigh.location + Vector((0.2, 0, 0.1)), (0.6, -0.2, 0.05)), ('thighs_low', 0.5, lambda: thigh.location + Vector((0.2, 0, 0.1)), (0.6, -0.2, 0.05)),
              ('heels', 0.5, lambda: roller.location + Vector((ax, 0, 0)), (0.5, 0.3, 0.1)), ('hands', 0.0, lambda: bone_point(ex, 'head', headr), (0.35, -0.4, 0.15))])
