# Lat pulldown: seated with the thighs under the pads, hands wider than the shoulders on the bar; lean back slightly
# and pull the bar to the top of the chest, elbows driving down and back, then let it rise until the arms are long.
import sys, math; sys.path.insert(0, '/home/claude/work'); sys.path.insert(0, '/home/claude/work/ex')
from exlib import *
from seated import *

ex = Exercise('lat-pulldown', ['lats', 'biceps', 'rear-delts'])
N, T = rep(20, 6, 26, 8, order='up-first')
H = ex.height / 1.91
SEAT = 0.48
# frame: seat, knee pads, tall column in front, top pulley over the head, a weight stack behind the column
ex.box('Seat', (0, 0.02, SEAT - 0.04), (0.42, 0.42, 0.08), ex.pad, bevel=0.3)
ex.box('SeatPost', (0, 0.02, (SEAT - 0.08) / 2), (0.08, 0.08, SEAT - 0.08))
ex.box('KneePad', (0, -0.32 * H, SEAT + 0.2 * H), (0.46, 0.1, 0.09), ex.pad, bevel=0.4)
ex.box('KneeBar', (0, -0.32 * H, SEAT + 0.08 * H), (0.06, 0.06, 0.22 * H))
ex.box('Base', (0, -0.3, 0.03), (0.6, 1.4, 0.06))
COL_Y = -0.85 * H
stack, plates = ex.weight_stack((0, COL_Y, 0), height=2.3)
TOP = Vector((0, -0.02, 2.25))
ex.box('Arm', (0, (COL_Y - 0.0) / 2, 2.27), (0.1, abs(COL_Y) + 0.1, 0.08))
ex.pulley('PulleyTop', TOP, axis=(1, 0, 0), r=0.055)
ex.pulley('PulleyCol', (0, COL_Y, 2.22), axis=(1, 0, 0), r=0.055)
bar = ex.rod('Bar', (0, 0, -0.6), (0, 0, 0.6), 0.015)     # along its local Z
bar.rotation_mode = 'QUATERNION'
for z in (-0.48, 0.48):
    g = ex.rod('Grip', (0, 0, -0.07), (0, 0, 0.07), 0.019, ex.dark); g.parent = bar; g.matrix_parent_inverse = Matrix()
    g.location = Vector((0, 0, z)); g.rotation_euler = (0, 0, 0)
cab = ex.cable()

def pose(f):
    t = T(f)
    sit(ex, H, SEAT, hip_y=0.0, lean=-12 * t - 4, feet_fwd=0.5)
    ex.head_look((1, 0, 0), 8 * t)
    for side, sx in (('L', 1), ('R', -1)):
        sh = ex.joint(f'upperarm01.{side}')
        arm = ex.L['uarm' + side] + ex.L['farm' + side]
        hi = Vector((sx * 0.4 * H, sh.y - 0.04, sh.z + arm * 0.9))
        lo = Vector((sx * 0.36 * H, sh.y - 0.12 * H, sh.z + 0.05 * H))
        ex.arm(side, hi.lerp(lo, t), (sx, 0.5, -1))
        ex.hand(side, thumb_dir=(-sx, 0, 0), palm_dir=(0, -1, 0), curl=(62, 78, 45), thumb=(20, 35, 30), wrist_dir=(sx * 0.1, 0, 1))
    gl, gr = ex.grip('L'), ex.grip('R')
    c = (gl + gr) / 2 + Vector((0, 0.02, 0.0))
    bar.location = c; bar.rotation_quaternion = Vector((0, 0, 1)).rotation_difference((gl - gr).normalized())
    drop = (TOP.z - c.z) - 0.5
    ex.set_cable(cab, [c, TOP, Vector((0, COL_Y, 2.22)), Vector((0, COL_Y, 0.55 + drop * 0.5))])
    for i, pl in enumerate(plates[-4:]): pl.location.z = 0.1 + (8 + i) * 0.034 + max(0, drop) * 0.5

ex.run(pose, N, camera=dict(az=58, el=6, lens=46))
