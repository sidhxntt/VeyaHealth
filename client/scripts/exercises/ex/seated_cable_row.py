# Seated cable row (reference: Cable-Row-Form): sitting tall on the bench, feet on the footplate, knees soft, a
# V-handle in a neutral grip. Reach forward to a full stretch without the torso rocking, then pull the handle to the
# lower stomach, elbows close to the sides, shoulder blades squeezing together.
import sys, math; sys.path.insert(0, '/home/claude/work'); sys.path.insert(0, '/home/claude/work/ex')
from exlib import *
from seated import *
from column import Column

ex = Exercise('seated-cable-row', ['lats', 'teres_major', 'trapezius', 'rear-delts', 'infraspinatus'])
N, T = rep(20, 8, 28, 8, order='up-first')
H = ex.height / 1.91
SEAT, RG, HALF = 0.42, 0.015, 0.068                 # seat height, grip radius, half the gap between the two grips
G = ex.grip_for(RG, tilt=0.0)
TILT = math.radians(-66)                             # the footplate leans back this far from level
NP = Vector((0, -math.sin(TILT), math.cos(TILT)))    # its face looks at the lifter
LEG = (ex.L['thighL'] + ex.L['shinL'])

def feet_targets():
    out = {}
    for side, sx in (('L', 1), ('R', -1)):
        hip = ex.rest[f'upperleg01.{side}']
        ank = Vector((sx * 0.105 * H, 0.06 - LEG * 0.935, SEAT + 0.02 * H))
        fd = Quaternion(Vector((1, 0, 0)), TILT) @ ex.foot_rest[side]
        out[side] = (ank, (sx * 0.12, -0.2, 1), fd)
    return out
FEET = feet_targets()

def body(t):
    """t: 0 the stretch (arms long), 1 the handle at the stomach."""
    sit_on(ex, H, SEAT, seat_y=(-0.12, 0.34), seat_w=0.36, hip_y=0.10, lean=lerp(9, -4, t), feet=FEET)
    ex.bend_spine((1, 0, 0), lerp(4, -3, t), bones=('spine03', 'spine02', 'spine01'))
    for side, sx in (('L', 1), ('R', -1)):          # shoulder blades: forward in the stretch, squeezed at the pull
        d = rk.axis(ex.rig, f'clavicle.{side}')
        rk.aim(ex.rig, f'clavicle.{side}', d + Vector((0, lerp(-0.34, 0.26, t), -0.04 * t)))
    ex.head_look((1, 0, 0), lerp(-7, 3, t))

# ---- fit the machine to the figure ----
body(0)
feet = lambda x, y, z: (y < FEET['L'][0].y + 0.12) & (z > SEAT - 0.25)
sole = ex.extent(-NP, lambda x, y, z: (y < FEET['L'][0].y + 0.10) & (z > SEAT - 0.3) & (z < SEAT + 0.4) & (abs(x) < 0.3))
PLATE_C = (-NP) * (sole - 0.001 + 0.015)             # the plate's middle plane, along its normal
anky = FEET['L'][0]
# centre the plate on the feet: project the ankle onto the plate
pc = anky + (-NP) * ((sole - 0.001 + 0.015) - anky.dot(-NP)); pc.x = 0
plate = ex.box('Footplate', (0, 0, 0), (0.56, 0.03, 0.36), ex.dark, bevel=0.15)
plate.location = pc + Vector((0, 0, 0)) + (Quaternion(Vector((1, 0, 0)), TILT) @ Vector((0, -0.03, 0))) * 0
plate.rotation_euler = (TILT + math.radians(90), 0, 0)
GT, GB = G['L']['top'] + 0.012, G['L']['bottom'] - 0.012   # the grips reach just past the closed hand at each end
REACH = (ex.L['uarmL'] + ex.L['farmL']) * 0.955
LIFT = 0.0
for _ in range(3):                                   # raise the handle's path until it clears the thighs by 1 cm all the way
    body(0)
    shL = ex.joint('upperarm01.L'); sh = Vector((0, shL.y, shL.z))
    zs = SEAT + 0.295 * H + LIFT
    FAR = Vector((0, sh.y - math.sqrt(max((REACH + 0.075) ** 2 - (sh.z - zs) ** 2 - (shL.x - HALF) ** 2, 0.01)), zs))
    body(1)
    zn = SEAT + 0.27 * H + LIFT
    belly = ex.extent((0, 1, 0), lambda x, y, z: (abs(x) < 0.08) & (abs(z - zn) < 0.03) & (y > -0.3), sign=-1)
    NEAR = Vector((0, belly - 0.085, zn))
    need = 0.0
    for k in range(13):
        tt = k / 12; body(tt); Cb = FAR.lerp(NEAR, tt); P = ex.skin()
        m = (abs(abs(P[:, 0]) - HALF) < 0.045) & (abs(P[:, 1] - Cb.y) < 0.05) & (P[:, 2] < Cb.z)
        if m.any(): need = max(need, float(P[m][:, 2].max()) + 0.010 - (Cb.z + GB - 0.014))
    print('handle lift +%.0f mm' % (need * 1000))
    if need < 0.0005: break
    LIFT += need
ex.box('Seat', (0, 0.11, SEAT - 0.04), (0.34, 0.5, 0.08), ex.pad, bevel=0.3)
ex.box('Rail', (0, (pc.y - 0.5 + 0.4) / 2, SEAT - 0.13), (0.09, abs(pc.y - 0.5) + 0.4, 0.07))
for y in (0.25, -0.05): ex.box(f'SeatLeg{y}', (0, y, (SEAT - 0.16) / 2), (0.07, 0.07, SEAT - 0.16))
ex.box('SeatFoot', (0, 0.25, 0.025), (0.5, 0.07, 0.05))
ex.box('PlatePost', (0, pc.y - 0.06, (pc.z) / 2), (0.07, 0.07, pc.z))
col = Column(ex, y=pc.y - 0.5, pulley_z=FAR.z - 0.05, height=1.9)
# the V-handle: two upright grips joined to a ring in front
vh = bpy.data.objects.new('VHandle', None); ex.scene.collection.objects.link(vh); vh.rotation_mode = 'QUATERNION'
def part(o): o.parent = vh; o.matrix_parent_inverse = Matrix(); return o
APEX = Vector((0, -0.17, 0))
ZE = {1: GT, -1: GB}
for sx in (1, -1):
    part(ex.rod(f'VGrip{sx}', (sx * HALF, 0, GB), (sx * HALF, 0, GT), RG, ex.dark, verts=32))
    for sz in (1, -1):
        part(ex.rod(f'VArm{sx}{sz}', (sx * HALF, 0, ZE[sz]), (sx * 0.012, APEX.y, sz * 0.012), 0.008))
        part(ex.ball(f'VEnd{sx}{sz}', 0.012, ex.steel)).location = (sx * HALF, 0, ZE[sz])
part(ex.ball('VRing', 0.02, ex.steel)).location = APEX

def pose(f):
    t = T(f)
    body(t)
    C = FAR.lerp(NEAR, t)
    to_pulley = (col.P - C).normalized()
    q = Vector((0, -1, 0)).rotation_difference(to_pulley)
    vh.location = C; vh.rotation_quaternion = q
    up = q @ Vector((0, 0, 1))
    for side, sx in (('L', 1), ('R', -1)):
        ex.hold(side, G, C + q @ Vector((sx * HALF, 0, 0)), up, (sx * 0.55, 0.5, -0.75 + 0.3 * t), palm=(-sx, 0, 0))
    col.update(C + q @ APEX)

handL = lambda: ex.hands['L'].handle(G['L'])[0]
ex.run(pose, N, camera=dict(az=118, el=10, lens=46),
       shots=[('far_side', 0.0, lambda: FAR, (0.42, 0.05, 0.10)), ('far_top', 0.0, lambda: FAR, (0.05, 0.18, 0.42)),
              ('near_side', 0.45, lambda: NEAR, (0.42, -0.12, 0.10)), ('near_front', 0.45, lambda: NEAR, (0.12, -0.42, 0.14)),
              ('feet', 0.45, lambda: Vector((0.12, pc.y + 0.05, pc.z)), (0.55, 0.25, 0.1)), ('seat', 0.45, lambda: Vector((0.1, 0.12, SEAT)), (0.6, 0.3, 0.06))])
