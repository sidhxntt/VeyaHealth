# Seated cable row: seated tall, feet on the footplate, knees soft, a V-handle at arm's length; pull it to the lower
# ribs, elbows close and shoulder blades squeezing, then reach forward until the arms are long, back still straight.
import sys, math; sys.path.insert(0, '/home/claude/work'); sys.path.insert(0, '/home/claude/work/ex')
from exlib import *
from seated import *

ex = Exercise('seated-cable-row', ['lats', 'traps', 'rear-delts'])
N, T = rep(20, 6, 26, 8, order='up-first')
H = ex.height / 1.91
SEAT = 0.42
ex.box('Rail', (0, -0.35, 0.18), (0.16, 2.2, 0.08))
ex.box('Seat', (0, 0.15, SEAT - 0.04), (0.38, 0.4, 0.08), ex.pad, bevel=0.3)
ex.box('SeatPost', (0, 0.15, (SEAT - 0.08 + 0.18) / 2), (0.08, 0.08, SEAT - 0.26))
FP_Y = -0.78 * H
ex.box('Footplate', (0, FP_Y, 0.36), (0.5, 0.05, 0.36), ex.dark, bevel=0.1)
stack, plates = ex.weight_stack((0, FP_Y - 0.42, 0), height=2.0)
PUL = Vector((0, FP_Y - 0.12, 0.62 * H))
ex.pulley('Pulley', PUL, axis=(1, 0, 0), r=0.05)
ex.box('PulleyArm', (0, FP_Y - 0.22, 0.62 * H), (0.08, 0.22, 0.07))
vh = ex.rod('VHandle', (0, 0, -0.06), (0, 0, 0.06), 0.016, ex.dark); vh.rotation_mode = 'QUATERNION'
cab = ex.cable()

def pose(f):
    t = T(f)
    sit(ex, H, SEAT, hip_y=0.15, lean=lerp(16, -4, t), feet=False)
    ex.head_look((1, 0, 0), -lerp(16, -4, t) * 0.7)
    for side, sx in (('L', 1), ('R', -1)):
        h = ex.joint(f'upperleg01.{side}')
        ex.leg(side, Vector((sx * 0.1 * H, FP_Y + 0.08, 0.36 + 0.04)), (sx * 0.1, -0.2, 1), foot=Vector((0, -0.3, 1)))
    shc = (ex.joint('upperarm01.L') + ex.joint('upperarm01.R')) / 2
    arm = ex.L['uarmL'] + ex.L['farmL']
    far = Vector((0, shc.y - arm * 0.95, shc.z - 0.12 * H))
    near = Vector((0, shc.y - 0.2 * H, shc.z - 0.27 * H))
    c = far.lerp(near, t)
    vh.location = c; vh.rotation_quaternion = Vector((0, 0, 1)).rotation_difference(Vector((0, 0.3, 1)))
    for side, sx in (('L', 1), ('R', -1)):
        ex.arm(side, c + Vector((sx * 0.035, 0.02, 0)), (sx, 0.6, -0.4))
        ex.hand(side, thumb_dir=(0, -0.3, 1), palm_dir=(-sx, 0, 0), curl=(62, 78, 45), thumb=(30, 40, 30))
    pull = (PUL - c).length
    ex.set_cable(cab, [c + Vector((0, -0.03, 0)), PUL, Vector((0, FP_Y - 0.42, 0.62 * H)), Vector((0, FP_Y - 0.42, 0.6 + max(0, 1.3 - pull) * 0.5))])
    for i, pl in enumerate(plates[-4:]): pl.location.z = 0.1 + (8 + i) * 0.034 + max(0, (0.9 - pull)) * 0.5

ex.run(pose, N, camera=dict(az=72, el=6, lens=46))
