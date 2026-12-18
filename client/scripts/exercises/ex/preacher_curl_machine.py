# Machine preacher curl (reference: The-PERFECT-Machine): seated with the chest against the pad and the backs of
# the upper arms flat on it, elbows in line with the shoulders and with the machine's pivot, an underhand grip with
# the wrists straight. Curl up until the forearms are upright, squeeze, and lower until the arms are almost long.
import sys, math; sys.path.insert(0, '/home/claude/work'); sys.path.insert(0, '/home/claude/work/ex')
from exlib import *
from kit import *

ex = Exercise('preacher-curl-machine', ['biceps', 'brachialis'])
N, T = rep(22, 8, 30, 8, order='up-first')         # t: 0 arms almost long, 1 forearms up
H = ex.height / 1.91
SEAT, LEAN, RG = 0.47 * H, 10.0, 0.0155
G = ex.grip_for(RG)
SLOPE = 36.0                                       # the upper arms point this far below level
u = Vector((0, -math.cos(math.radians(SLOPE)), -math.sin(math.radians(SLOPE))))
F0, F1 = 14.0, 118.0                               # the elbow's bend
HXE = None

def torso():
    seat(ex, H, SEAT, lean_back=-LEAN, feet_fwd=0.30, knee_out=0.34)
    ex.head_look((1, 0, 0), -LEAN * 0.3)
def hand_at(t, sx):
    fl = math.radians(lerp(F0, F1, t)); fd = Quaternion((1, 0, 0), -fl) @ u
    return EL + Vector((sx * HX, 0, 0)) + fd * FORE
def pose_arms(t):
    for side, sx in (('L', 1), ('R', -1)):
        ex.hold(side, G, hand_at(t, sx), (sx, 0, 0), u + Vector((sx * 0.05, 0, -0.4)), wrist=0)
Yl, Zl = axes(SLOPE); pad = None
# sit as close as the chest allows: the pad lies under the upper arms and the chest only just touches its top edge
for LEAN, top in ((10.0, 0.58), (10.0, 0.66), (10.0, 0.72), (10.0, 0.78), (10.0, 0.84), (6.0, 0.84)):
    if pad is not None: bpy.data.objects.remove(pad)
    torso()
    sh = ex.joint('upperarm01.L'); HX = sh.x - 0.01 * H
    EL = Vector((0, sh.y, sh.z)) + u * ex.L['uarmL']; FORE = ex.L['farmL'] + 0.70 * float(G['L']['c'][1])
    pose_arms(0)
    mid = Vector((0, sh.y, sh.z)) + u * ex.L['uarmL'] * (top + 1.09) / 2
    pad = tbox(ex, 'PadArms', mid - Zl * 0.16, (2 * HX + 0.20, ex.L['uarmL'] * (1.09 - top), 0.07), SLOPE, ex.pad, 0.3)
    ex.press(pad, Zl, depth=0.004, only=('upperarm',))
    chest = ex.depth_in(pad, skip=ARMS) * 1000; print('lean %.0f, pad from %.2f: chest %.1f mm in' % (LEAN, top, chest))
    if chest <= 6.0: break
lever = root(ex, 'Lever'); lever.location = EL
C0 = hand_at(0, 1); lo, hi = G['L']['bottom'] - 0.014, G['L']['top'] + 0.014
for sx in (1, -1):
    c = hand_at(0, sx)
    attach(lever, ex.rod(f'Handle{sx}', c + Vector((sx * lo, 0, 0)), c + Vector((sx * hi, 0, 0)), RG, ex.dark, verts=32))
    x = sx * (HX + hi + 0.045)
    attach(lever, ex.rod(f'LeverArm{sx}', (x, EL.y, EL.z), (x, c.y, c.z), 0.022, ex.metal))
    ex.rod(f'PivotDisc{sx}', (x - sx * 0.02, EL.y, EL.z), (x + sx * 0.03, EL.y, EL.z), 0.055, ex.metal, verts=40)
    ex.rod(f'PivotPost{sx}', (x, EL.y, EL.z), (x, EL.y + 0.05, 0.05), 0.024, ex.metal)
attach(lever, ex.rod('HandleBar', (-HX - hi - 0.05, C0.y, C0.z), (HX + hi + 0.05, C0.y, C0.z), 0.012, ex.metal))
seat_parts(ex, SEAT)
pc = pad.location - Zl * 0.05
ex.rod('PadPost', pc, (0, pc.y, 0.05), 0.035, ex.metal)
ex.box('Base', (0, (pc.y + 0.2) / 2, 0.03), (0.1, 0.2 - pc.y + 0.3, 0.06)); ex.box('BaseB', (0, 0.25, 0.03), (0.5, 0.08, 0.06))
def pose(f):
    t = T(f); torso(); pose_arms(t)
    lever.rotation_euler.x = -math.radians(lerp(F0, F1, t) - F0)

handL = lambda: ex.hands['L'].handle(G['L'])[0]
elbow = lambda: ex.joint('lowerarm01.L')
ex.run(pose, N, camera=dict(az=48, el=12, lens=46), stills=(0, 0.2, 0.42),
       shots=[('grip_low', 0.0, handL, (0.3, -0.3, 0.18)), ('grip_top', 0.42, handL, (0.3, -0.3, 0.1)),
              ('arm_on_pad', 0.42, elbow, (0.5, -0.05, 0.12)), ('chest', 0.0, lambda: Vector((0.12, sh.y - 0.1, sh.z - 0.12)), (0.55, 0.15, 0.1))])
