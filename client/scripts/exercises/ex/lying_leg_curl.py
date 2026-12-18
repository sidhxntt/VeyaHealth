# Lying leg curl (reference: Hammer-Strength-Select): face down on the angled bench with the hips on its crest,
# the knees just past the edge of the pad in line with the pivot, the roller on the back of the legs just above
# the heels, hands on the handles. Curl the heels up towards the hips without the hips lifting, lower slowly.
import sys, math; sys.path.insert(0, '/home/claude/work'); sys.path.insert(0, '/home/claude/work/ex')
from exlib import *
from kit import *

ex = Exercise('lying-leg-curl', ['hamstrings'])
N, T = rep(22, 8, 28, 8, order='up-first')         # t: 0 legs long, 1 heels up
H = ex.height / 1.91
RG, RR = 0.016, 0.055
G = ex.grip_for(RG)
TOR, THI = 8.0, 12.0                               # the torso slopes down towards the head, the thighs towards the knees
HIP = Vector((0, 0, 0.86 * H))
FLEX0, FLEX1 = 8.0, 112.0
HAND = None
d0 = Vector((0, math.cos(math.radians(THI)), -math.sin(math.radians(THI))))

def body(t):
    ex.reset(); ex.move_root(rot=((1, 0, 0), 90 + TOR)); ex.move_root(delta=HIP - ex.hip_centre())
    fl = math.radians(lerp(FLEX0, FLEX1, t)); sd = Quaternion((1, 0, 0), fl) @ d0
    beta = math.atan2(sd.y, -sd.z)
    for side, sx in (('L', 1), ('R', -1)):
        h = ex.joint(f'upperleg01.{side}')
        K = h + (d0 + Vector((sx * 0.02, 0, 0))).normalized() * ex.L['thigh' + side]
        ex.leg(side, K + sd * ex.L['shin' + side], (0, 0.2, -1), foot=Quaternion((1, 0, 0), beta + math.radians(6)) @ ex.foot_rest[side])
        if HAND is not None: ex.hold(side, G, HAND + Vector((sx * HX, 0, 0)), (-sx, 0, 0), (sx * 1, 0.25, 0.1), wrist=0)
    ex.head_look((1, 0, 0), -14)
    return fl

fl0 = body(0)
sh = ex.joint('upperarm01.L'); hip = ex.hip_centre()
K = (ex.joint('lowerleg01.L') + ex.joint('lowerleg01.R')) / 2; KX = abs(ex.joint('lowerleg01.L').x)
HX = 0.23 * H; HAND = Vector((0, sh.y - 0.13 * H, sh.z - 0.40 * H))
body(0)
# pads pressed up under the trunk and the thighs
Yt, Zt = axes(TOR); Yh, Zh = axes(-THI)
y_chest = sh.y - 0.02
c1 = Vector((0, (hip.y + y_chest) / 2, hip.z - 0.3)); L1 = (hip.y - y_chest) / Yt.y
chest = tbox(ex, 'PadTrunk', c1, (0.34, L1, 0.08), TOR, ex.pad, 0.3); ex.press(chest, Zt, depth=0.005, skip=ARMS)
y_knee = K.y - 0.07 * H
c2 = Vector((0, (hip.y + y_knee) / 2, hip.z - 0.32)); L2 = (y_knee - hip.y) / Yh.y
thigh = tbox(ex, 'PadThigh', c2, (0.38, L2, 0.08), -THI, ex.pad, 0.3); ex.press(thigh, Zh, depth=0.005)
# the roller and its lever, pivoting at the knees
sd0 = Quaternion((1, 0, 0), fl0) @ d0; b0 = math.atan2(sd0.y, -sd0.z); npost = Vector((0, math.cos(b0), math.sin(b0)))
lever = root(ex, 'Lever'); lever.location = K
st = K + sd0 * ex.L['shinL'] * 0.86
roller = ex.rod('RollerHeel', st + npost * 0.14 + Vector((-KX - 0.13, 0, 0)), st + npost * 0.14 + Vector((KX + 0.13, 0, 0)), RR, ex.pad, verts=40)
ex.press(roller, -npost, depth=0.004)
rc = roller.location.copy(); attach(lever, roller)
for sx in (1, -1):
    x = sx * (KX + 0.17)
    attach(lever, ex.rod(f'LeverArm{sx}', (x, K.y, K.z), (x, rc.y, rc.z), 0.022, ex.metal))
    ex.rod(f'PivotDisc{sx}', (x - sx * 0.02, K.y, K.z), (x + sx * 0.03, K.y, K.z), 0.06, ex.metal, verts=40)
    ex.box(f'PivotPost{sx}', (x, K.y - 0.02, (K.z + 0.02) / 2), (0.06, 0.07, K.z + 0.02))
    lo, hi = G['L']['bottom'] - 0.014, G['L']['top'] + 0.014
    ex.rod(f'Handle{sx}', HAND + Vector((sx * (HX + lo), 0, 0)), HAND + Vector((sx * (HX + hi), 0, 0)), RG, ex.dark, verts=32)
    ex.rod(f'HandleStem{sx}', HAND + Vector((sx * (HX + lo), 0, 0)), HAND + Vector((0, 0.05, 0)), 0.012, ex.metal)
    ex.ball(f'HandleEnd{sx}', RG * 1.05, ex.dark).location = HAND + Vector((sx * (HX + hi), 0, 0))
attach(lever, ex.rod('RollerAxle', (-KX - 0.19, rc.y, rc.z), (KX + 0.19, rc.y, rc.z), 0.014, ex.metal))
zc = min(chest.location.z, thigh.location.z)
ex.box('Spine', (0, (y_chest + y_knee) / 2, zc - 0.13), (0.1, y_knee - y_chest, 0.07))
for yy in (hip.y + 0.25 * (y_chest - hip.y) * 2, hip.y + 0.1): ex.box(f'Post{round(yy * 100)}', (0, yy, (zc - 0.13) / 2), (0.09, 0.09, zc - 0.13))
ex.rod('HandlePost', HAND + Vector((0, 0.05, 0)), (0, HAND.y + 0.05, 0.05), 0.02, ex.metal)
ex.box('Base', (0, (HAND.y + K.y) / 2, 0.03), (0.1, K.y - HAND.y + 0.3, 0.06)); ex.box('BaseT', (0, K.y - 0.02, 0.03), (2 * KX + 0.5, 0.08, 0.06)); ex.box('BaseH', (0, HAND.y + 0.05, 0.03), (0.6, 0.08, 0.06))
stack, plates = ex.weight_stack((-0.78, hip.y, 0), height=1.5, yaw=-90)

def pose(f):
    t = T(f); fl = body(t)
    lever.rotation_euler.x = fl - fl0
    for pl in plates[-5:]: pl.location.z = 0.2 * t

handL = lambda: ex.hands['L'].handle(G['L'])[0]
heel = lambda: Vector(bpy.data.objects['RollerHeel'].matrix_world.translation) + Vector((KX, 0, 0))
ex.run(pose, N, camera=dict(az=112, el=14, lens=46), stills=(0, 0.2, 0.42),
       shots=[('grip', 0.0, handL, (0.4, -0.25, 0.1)), ('roller_low', 0.0, heel, (0.5, 0.25, 0.15)),
              ('roller_top', 0.42, heel, (0.5, 0.2, 0.1)), ('hips', 0.42, lambda: hip + Vector((0.2, 0, -0.08)), (0.6, 0.1, 0.0))])
