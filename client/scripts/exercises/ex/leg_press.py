# Leg press: back flat against the reclined pad, feet hip-width in the middle of the platform; lower the platform
# until the knees are bent to about 90 degrees, then press it away until the legs are straight but not locked.
import sys, math; sys.path.insert(0, '/home/claude/work')
from exlib import *

ex = Exercise('leg-press', ['quads', 'glutes'])
N, T = rep(24, 6, 22, 8)
H = ex.height / 1.91
SEAT_Z = 0.42
RECLINE = 48                                   # backrest angle back from vertical
SLED = Vector((0, -math.cos(math.radians(45)), math.sin(math.radians(45))))   # the platform travels up this line
# frame: base, seat, reclined back, two rails at 45 degrees, a sled with the foot platform and weight horns
ex.box('Base', (0, -0.55, 0.04), (0.9, 2.1, 0.08))
ex.box('Seat', (0, 0.05, SEAT_Z - 0.04), (0.46, 0.44, 0.08), ex.pad, bevel=0.3)
ex.box('SeatBlock', (0, 0.1, (SEAT_Z - 0.08) / 2 + 0.04), (0.3, 0.3, SEAT_Z - 0.16))
bk = ex.box('Backrest', (0, 0, 0), (0.46, 0.08, 0.8), ex.pad, bevel=0.3)
bk.rotation_euler = (math.radians(-RECLINE), 0, 0); bk.location = (0, 0.3 + 0.4 * math.sin(math.radians(RECLINE)), SEAT_Z + 0.4 * math.cos(math.radians(RECLINE)) - 0.02)
# the platform's line of travel, found from the seated figure's hips (measured once on a sitting pose)
def seat_figure():
    ex.reset()
    ex.move_root(rot=((1, 0, 0), -RECLINE))
    hip = ex.hip_centre()
    ex.move_root(delta=Vector((0, 0.12, SEAT_Z + 0.09 * H)) - hip)
seat_figure()
HIP = ex.hip_centre()
DOWN = Vector((0, -0.707, -0.707))           # perpendicular to the travel, under the sled
for x in (-0.3, 0.3):
    a0 = HIP + SLED * 0.45 + DOWN * 0.3 + Vector((x, 0, 0)); a1 = HIP + SLED * 1.45 + DOWN * 0.3 + Vector((x, 0, 0))
    ex.rod(f'Rail{x}', a0, a1, 0.03, ex.metal)
    ex.box(f'RailFoot{x}', (x, a1.y, a1.z / 2), (0.06, 0.06, a1.z))
    ex.box(f'RailFootLow{x}', (x, a0.y, a0.z / 2), (0.06, 0.06, a0.z))
sled = bpy.data.objects.new('Sled', None); ex.scene.collection.objects.link(sled)
plat = ex.box('Platform', (0, 0, 0), (0.72, 0.05, 0.6), ex.dark, bevel=0.1); plat.parent = sled
plat.rotation_euler = (math.radians(-45), 0, 0)
carriage = ex.box('Carriage', (0, 0, 0), (0.7, 0.3, 0.06)); carriage.parent = sled
carriage.location = DOWN * 0.25 + Vector((0, 0, 0)); carriage.rotation_euler = (math.radians(-45), 0, 0)
for x in (-0.36, 0.36):
    base = DOWN * 0.27
    horn = ex.rod(f'Horn{x}', base + Vector((x, 0, 0)), base + Vector((x * 1.55, 0, 0)), 0.022, ex.steel); horn.parent = sled
    for k in range(2):
        xx = x * (1.22 + 0.13 * k)
        pl = ex.rod(f'Plate{x}{k}', base + Vector((xx, 0, 0)), base + Vector((xx + x * 0.1, 0, 0)), 0.15, ex.dark, verts=40)
        pl.parent = sled

def pose(f):
    t = T(f)                                    # 0 legs long, 1 knees deep
    ex.reset()
    ex.move_root(rot=((1, 0, 0), -RECLINE))
    hip = ex.hip_centre()
    ex.move_root(delta=Vector((0, 0.12, SEAT_Z + 0.09 * H)) - hip)
    ex.head_look((1, 0, 0), RECLINE * 0.4)
    hip = ex.hip_centre()
    L = ex.L['thighL'] + ex.L['shinL']
    dist = lerp(L * 0.98, L * 0.58, t)
    centre = hip + SLED * dist
    plane_n = -SLED
    for side, sx in (('L', 1), ('R', -1)):
        ank = centre + Vector((sx * 0.13 * H, 0, 0)) + plane_n * 0.07
        ex.leg(side, ank, (sx * 0.2, -0.3, 1), foot=(Vector((0, 0.7, 0.7)).normalized()))
        # hands on the side handles by the hips
        hh = ex.joint(f'upperleg01.{side}')
        ex.arm(side, hh + Vector((sx * 0.2 * H, 0.04, 0.0)), (sx, 0.4, 0.3))
        ex.hand(side, thumb_dir=(0, -1, 0), palm_dir=(-sx, 0, 0), curl=(62, 78, 45), thumb=(25, 35, 30))
    sled.location = centre + plane_n * 0.0
    for x in (-0.32, 0.32): pass

ex.run(pose, N, camera=dict(az=62, el=14, lens=46))
