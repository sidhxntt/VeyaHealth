# Pallof press: stand side-on to a cable at chest height, handle held at the middle of the chest; press it straight
# out in front, not letting the body twist towards the cable, then bring it back.
import sys, math; sys.path.insert(0, '/home/claude/work')
from exlib import *

ex = Exercise('pallof-press', ['obliques', 'abs'])
N, T = rep(18, 14, 18, 10, order='up-first')
H = ex.height / 1.91
COL_X = 0.85
stack, plates = ex.weight_stack((COL_X + 0.15, -0.05, 0), yaw=90, height=2.1)
PZ = 1.32 * H
pul = ex.pulley('Pulley', (COL_X - 0.1, -0.2 * H, PZ), axis=(0, 0, 1), r=0.045)
ex.box('PulleyMount', (COL_X - 0.04, -0.2 * H, PZ), (0.1, 0.06, 0.08))
cab = ex.cable()
handle = ex.rod('Handle', (0, 0, -0.07), (0, 0, 0.07), 0.016, ex.dark)
handle.rotation_mode = 'QUATERNION'

def pose(f):
    t = T(f)
    ex.reset()
    for side, sx in (('L', 1), ('R', -1)):
        r = ex.rest[f'foot.{side}']
        ex.leg(side, Vector((r.x + sx * 0.06 * H, r.y, r.z)), (sx * 0.2, -1, 0), foot='flat')
    ex.move_root(delta=(0, 0, -0.03 * H))
    chest = ex.joint('spine01')
    near = Vector((0.0, chest.y - 0.3 * H, PZ - 0.02)); far = Vector((0.0, chest.y - 0.68 * H, PZ - 0.02))
    c = near.lerp(far, t)
    handle.location = c; handle.rotation_quaternion = Vector((0, 0, 1)).rotation_difference(Vector((0, 0, 1)))
    for side, sx in (('L', 1), ('R', -1)):
        ex.arm(side, c + Vector((sx * 0.02, 0.05, -0.01)), (sx, 0.2, -0.6))
        ex.hand(side, thumb_dir=(0, -0.3, 1), palm_dir=(-sx, 0, 0), curl=(62, 78, 45), thumb=(30, 40, 30))
    ex.set_cable(cab, [c + Vector((0.02, 0, 0)), Vector((COL_X - 0.1, -0.2 * H, PZ))])

ex.run(pose, N, camera=dict(az=-30, el=6, lens=46))
