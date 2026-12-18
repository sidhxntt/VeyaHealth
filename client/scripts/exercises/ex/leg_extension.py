# Leg extension (reference: The-PERFECT-Leg): seated back against the pad, the knees at the edge of the seat in
# line with the machine's pivot, the roller on the front of the shins just above the ankles, hands on the side
# handles. Straighten the knees until the legs are long, pause, and lower under control to a right angle.
import sys, math; sys.path.insert(0, '/home/claude/work'); sys.path.insert(0, '/home/claude/work/ex')
from exlib import *
from kit import *

ex = Exercise('leg-extension', ['quads'])
N, T = rep(22, 8, 28, 8, order='up-first')         # t: 0 knees bent, 1 legs long
H = ex.height / 1.91
SEAT, LEAN, RG, RR = 0.60 * H, 18.0, 0.016, 0.055
G = ex.grip_for(RG, tilt=0.0)
PH0, PH1 = 0.0, 80.0                              # the shin's angle forward of straight down
DROP = [0.0]
HAND = {s: None for s in 'LR'}

def body(t, settle=False):
    ex.reset()
    hipc = Vector((0, 0, SEAT + 0.09 * H + DROP[0]))
    ex.move_root(delta=hipc - ex.hip_centre()); ex.move_root(rot=((1, 0, 0), -LEAN), pivot=hipc)
    ph = math.radians(lerp(PH0, PH1, t))
    def legs():
        for side, sx in (('L', 1), ('R', -1)):
            h = ex.joint(f'upperleg01.{side}')
            K = h + Vector((sx * 0.02, -1, 0.03)).normalized() * ex.L['thigh' + side]
            ank = K + Vector((0, -math.sin(ph), -math.cos(ph))) * ex.L['shin' + side]
            ex.leg(side, ank, (0, -0.3, 1), foot=Quaternion((1, 0, 0), -ph - math.radians(8)) @ ex.foot_rest[side])
    legs()
    if settle:
        DROP[0] += ex.settle((0, 0, 1), (0, 0, SEAT), region=lambda x, y, z: (abs(x) < 0.21) & (y > -0.30 * H) & (y < 0.2), press=0.005); legs()
    for side, sx in (('L', 1), ('R', -1)):
        if HAND[side] is not None: ex.hold(side, G, HAND[side], (0, -1, 0), (sx * 0.3, 1, 0.3))
    return ph

for _ in range(4): body(0, settle=True)
ph0 = body(0)
K = (ex.joint('lowerleg01.L') + ex.joint('lowerleg01.R')) / 2; KX = abs(ex.joint('lowerleg01.L').x)
sd = Vector((0, -math.sin(ph0), -math.cos(ph0))); nf = Vector((0, -math.cos(ph0), math.sin(ph0)))     # down the shin, and out of its front
lever = root(ex, 'Lever'); lever.location = K
station = K + sd * ex.L['shinL'] * 0.76
roller = ex.rod('RollerShin', station + nf * 0.14 + Vector((-KX - 0.13, 0, 0)), station + nf * 0.14 + Vector((KX + 0.13, 0, 0)), RR, ex.pad, verts=40)
ex.press(roller, -nf, depth=0.004)
rc = roller.location.copy(); attach(lever, roller)
for sx in (1, -1):
    x = sx * (KX + 0.16)
    attach(lever, ex.rod(f'LeverArm{sx}', (x, K.y, K.z), (x, rc.y, rc.z), 0.022, ex.metal))
    ex.rod(f'PivotDisc{sx}', (x - sx * 0.02, K.y, K.z), (x + sx * 0.03, K.y, K.z), 0.06, ex.metal, verts=40)
attach(lever, ex.rod('RollerAxle', (-KX - 0.18, rc.y, rc.z), (KX + 0.18, rc.y, rc.z), 0.014, ex.metal))
# seat, back pad, handles, frame
seat_front = K.y + 0.125 * H
ex.box('Seat', (0, (seat_front + 0.2) / 2, SEAT - 0.04), (0.44, 0.2 - seat_front, 0.08), ex.pad, 0.3)
sh = ex.joint('upperarm01.L')
pad = back_pad(ex, LEAN, SEAT + 0.16 * H, sh.z + 0.02, width=0.32)
for side, sx in (('L', 1), ('R', -1)):
    hx = max(0.265 * H, float(np.abs(ex.skin()[:, 0][(np.abs(ex.skin()[:, 2] - SEAT - 0.07 * H) < 0.06) & (ex.skin()[:, 1] > -0.2) & np.array([not d.startswith(ARMS) for d in ex._dom])]).max()) + 0.062)
    HAND[side] = Vector((sx * hx, -0.03 * H, SEAT + 0.055 * H))
    lo, hi = G[side]['bottom'] - 0.014, G[side]['top'] + 0.014
    ex.rod(f'Handle{side}', HAND[side] + Vector((0, -hi, 0)), HAND[side] + Vector((0, -lo, 0)), RG, ex.dark, verts=32)
    ex.rod(f'HandleStem{side}', HAND[side] + Vector((0, -lo, 0)), (sx * hx, 0.16, SEAT - 0.06), 0.012, ex.metal)
    ex.ball(f'HandleEnd{side}', RG * 1.05, ex.dark).location = HAND[side] + Vector((0, -hi, 0))
ex.box('SeatFrame', (0, 0.05, SEAT - 0.1), (2 * (KX + 0.2), 0.34, 0.05))
for sx in (1, -1): ex.box(f'PivotPost{sx}', (sx * (KX + 0.2), K.y + 0.04, (K.z + 0.04) / 2), (0.06, 0.07, K.z + 0.04))
ex.box('MainPost', (0, 0.12, (SEAT - 0.1) / 2), (0.1, 0.1, SEAT - 0.1)); ex.box('PadMount', (0, pad.location.y + 0.08, pad.location.z), (0.08, 0.12, 0.2))
ex.box('BackPost', (0, pad.location.y + 0.16, (pad.location.z + 0.1) / 2), (0.08, 0.08, pad.location.z + 0.1))
ex.box('Base', (0, (pad.location.y + 0.5 + K.y) / 2, 0.03), (0.1, pad.location.y + 0.5 - K.y + 0.2, 0.06)); ex.box('BaseF', (0, K.y + 0.04, 0.03), (2 * (KX + 0.2) + 0.1, 0.08, 0.06))
stack, plates = ex.weight_stack((0, pad.location.y + 0.62, 0), height=1.45, yaw=180)

def pose(f):
    t = T(f); ph = body(t)
    lever.rotation_euler.x = -(ph - ph0)
    for pl in plates[-5:]: pl.location.z = 0.2 * t

handL = lambda: ex.hands['L'].handle(G['L'])[0]
shin = lambda: Vector((KX, 0, 0)) + lever.matrix_world @ (lever.matrix_world.inverted() @ rc) if False else Vector(bpy.data.objects['RollerShin'].matrix_world.translation) + Vector((KX, 0, 0))
ex.run(pose, N, camera=dict(az=52, el=10, lens=46), stills=(0, 0.2, 0.42),
       shots=[('grip', 0.0, handL, (0.35, -0.25, 0.2)), ('roller_low', 0.0, shin, (0.5, -0.25, 0.1)),
              ('roller_top', 0.42, shin, (0.5, -0.1, 0.25)), ('seat', 0.42, lambda: Vector((0.2, -0.1, SEAT)), (0.6, -0.3, 0.02))])
