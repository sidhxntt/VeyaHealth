# Chest press machine: seat set so the handles are level with the middle of the chest, back against the pad; press
# the handles forward until the arms are straight but not locked, then let them come back slowly.
import sys, math; sys.path.insert(0, '/home/claude/work'); sys.path.insert(0, '/home/claude/work/ex')
from exlib import *
from seated import *

ex = Exercise('chest-press-machine', ['chest', 'triceps', 'front-delts'])
N, T = rep(20, 6, 26, 8, order='up-first')
H = ex.height / 1.91
SEAT = 0.46
BACK_Y = 0.2
ex.box('Seat', (0, 0.02, SEAT - 0.04), (0.42, 0.42, 0.08), ex.pad, bevel=0.3)
ex.box('SeatPost', (0, 0.02, (SEAT - 0.08) / 2), (0.08, 0.08, SEAT - 0.08))
ex.box('Back', (0, BACK_Y + 0.06, SEAT + 0.42 * H), (0.42, 0.08, 0.72 * H), ex.pad, bevel=0.3)
ex.box('BackPost', (0, BACK_Y + 0.16, SEAT + 0.25 * H), (0.08, 0.08, 0.95 * H + 0.3))
for sx in (1, -1):
    ex.box(f'PivotPost{sx}', (sx * 0.46 * H, BACK_Y + 0.05, (SEAT + 0.83 * H) / 2), (0.07, 0.07, SEAT + 0.83 * H))
ex.box('Base', (0, 0.1, 0.03), (0.7, 0.8, 0.06))
stack, plates = ex.weight_stack((0.62, BACK_Y + 0.2, 0), yaw=0, height=1.7)
PIV = Vector((0, BACK_Y + 0.2, SEAT + 0.95 * H + 0.15))
arms = {s: ex.box(f'Lever{s}', (0, 0, 0), (0.05, 0.05, 1.0)) for s in 'LR'}
for o in arms.values(): o.rotation_mode = 'QUATERNION'
hdl = {s: ex.rod(f'Handle{s}', (0, 0, -0.07), (0, 0, 0.07), 0.018, ex.dark) for s in 'LR'}
for o in hdl.values(): o.rotation_mode = 'QUATERNION'

def pose(f):
    t = T(f)
    sit(ex, H, SEAT, hip_y=0.0, lean=-6, feet_fwd=0.42)
    for side, sx in (('L', 1), ('R', -1)):
        sh = ex.joint(f'upperarm01.{side}')
        arm = ex.L['uarm' + side] + ex.L['farm' + side]
        near = Vector((sx * 0.24 * H, sh.y - 0.08 * H, sh.z - 0.06 * H))
        far = Vector((sx * 0.17 * H, sh.y - arm * 0.92, sh.z - 0.05 * H))
        w = near.lerp(far, t)
        ex.arm(side, w, (sx, 0.4, -0.5))
        ex.hand(side, thumb_dir=(0, 0, 1), palm_dir=(-sx * 0.3, -1, 0), curl=(62, 78, 45), thumb=(25, 35, 30))
        g = ex.grip(side)
        hdl[side].location = g; hdl[side].rotation_quaternion = Vector((0, 0, 1)).rotation_difference(Vector((0, 0, 1)))
        # a lever from the pivot over the back down to the handle
        a = Vector((sx * 0.46 * H, BACK_Y + 0.05, sh.z + 0.03 * H)); b = g + Vector((sx * 0.03, 0, 0.07))
        o = arms[side]; o.location = (a + b) / 2; o.scale = (1, 1, (b - a).length)
        o.rotation_quaternion = Vector((0, 0, 1)).rotation_difference((b - a).normalized())
    for i, pl in enumerate(plates[-4:]): pl.location.z = 0.1 + (8 + i) * 0.034 + 0.25 * t

ex.run(pose, N, camera=dict(az=50, el=8, lens=46))
