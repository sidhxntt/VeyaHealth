# Captain's chair knee raise (reference: Captains-Chair-Knee): forearms on the arm pads, hands on the handles, back
# against the pad, shoulders pressed down so the body hangs tall. Raise the knees to hip height or a little higher
# without swinging, pause, and lower the legs slowly until they hang long again.
import sys, math; sys.path.insert(0, '/home/claude/work'); sys.path.insert(0, '/home/claude/work/ex')
from exlib import *
from kit import *

ex = Exercise('captains-chair-knee-raise', ['abs', 'tfl'])
N, T = rep(24, 8, 28, 8, order='up-first')         # t: 0 legs hanging, 1 knees up
H = ex.height / 1.91
RG = 0.016; G = ex.grip_for(RG, tilt=0.0)
LIFT = 0.30                                        # how far the feet hang above the floor
HANDLE = {}

def body(t, arms=True):
    ex.reset(); ex.move_root(delta=(0, 0, LIFT))
    th = math.radians(lerp(4, 98, t)); kf = math.radians(lerp(6, 96, t)); ph = th - kf
    for side, sx in (('L', 1), ('R', -1)):
        h = ex.joint(f'upperleg01.{side}')
        K = h + Vector((sx * 0.01, -math.sin(th), -math.cos(th))) * ex.L['thigh' + side]
        ank = K + Vector((0, -math.sin(ph), -math.cos(ph))) * ex.L['shin' + side]
        ex.leg(side, ank, (0, -1, 0.2), foot=Quaternion((1, 0, 0), -ph + math.radians(16)) @ ex.foot_rest[side])
        d = rk.axis(ex.rig, f'clavicle.{side}'); rk.aim(ex.rig, f'clavicle.{side}', d + Vector((0, 0, -0.10)))      # shoulders pressed down
        if arms and HANDLE: ex.hold(side, G, HANDLE[side], (0, 0, 1), (sx * 0.12, 0.35, -1))
    ex.head_look((1, 0, 0), 2)

body(0, arms=False)
lo, hi = G['L']['bottom'] - 0.014, G['L']['top'] + 0.014
for side, sx in (('L', 1), ('R', -1)):
    S0 = ex.joint(f'upperarm01.{side}')
    E = S0 + Vector((sx * 0.07, 0.02, -1)).normalized() * ex.L['uarm' + side]
    HANDLE[side] = E + Vector((0, -1, 0.10)).normalized() * (ex.L['farm' + side] + 0.70 * float(G[side]['c'][1]))
body(0)
sh = ex.joint('upperarm01.L')
back = back_pad(ex, 0.0, sh.z - 0.42 * H, sh.z + 0.02, width=0.3)
for side, sx in (('L', 1), ('R', -1)):
    E = ex.joint(f'lowerarm01.{side}'); W = ex.joint(f'wrist.{side}')
    c = (E + W) / 2 + Vector((0, 0.03, -0.13))
    pad = tbox(ex, f'PadArm{side}', c, (0.115, (E - W).length + 0.06, 0.06), 0, ex.pad, 0.3)
    ex.press(pad, (0, 0, 1), depth=0.004, only=('lowerarm', 'upperarm'))
    pc = pad.location; h = HANDLE[side]
    ex.rod(f'Handle{side}', h + Vector((0, 0, lo)), h + Vector((0, 0, hi)), RG, ex.dark, verts=32)
    ex.ball(f'HandleEnd{side}', RG * 1.05, ex.dark).location = h + Vector((0, 0, hi))
    ex.rod(f'HandleStem{side}', h + Vector((0, 0, lo)), (h.x, h.y, pc.z - 0.05), 0.012, ex.metal)
    ex.rod(f'Rail{side}', (pc.x, h.y - 0.02, pc.z - 0.05), (pc.x, back.location.y + 0.1, pc.z - 0.05), 0.022, ex.metal)
    ex.box(f'Upright{side}', (pc.x, back.location.y + 0.1, (pc.z + 0.25) / 2), (0.06, 0.06, pc.z + 0.25))
    ex.box(f'Foot{side}', (pc.x, back.location.y - 0.22, 0.03), (0.07, 0.95, 0.06))
    ex.box(f'StepTab{side}', (pc.x - sx * 0.09, back.location.y - 0.55, 0.16), (0.14, 0.1, 0.025), ex.dark); ex.rod(f'StepPost{side}', (pc.x, back.location.y - 0.55, 0.16), (pc.x, back.location.y - 0.55, 0.05), 0.02, ex.metal)
px = abs(bpy.data.objects['PadArmL'].location.x); pz = bpy.data.objects['PadArmL'].location.z
ex.box('TopTie', (0, back.location.y + 0.1, pz + 0.22), (2 * px + 0.06, 0.06, 0.06)); ex.box('MidTie', (0, back.location.y + 0.1, back.location.z), (2 * px + 0.06, 0.05, 0.12))
ex.box('BackTie', (0, back.location.y + 0.22, 0.03), (2 * px + 0.07, 0.07, 0.06))

def pose(f):
    body(T(f))

handL = lambda: ex.hands['L'].handle(G['L'])[0]
ex.run(pose, N, camera=dict(az=40, el=6, lens=46), stills=(0, 0.2, 0.45),
       shots=[('grip', 0.0, handL, (0.25, -0.38, 0.12)), ('forearm', 0.0, lambda: (ex.joint('lowerarm01.L') + ex.joint('wrist.L')) / 2, (0.5, -0.1, 0.1)),
              ('back', 0.45, lambda: Vector((0.18, back.location.y - 0.05, back.location.z)), (0.6, 0.1, 0.05)), ('grip_in', 0.45, handL, (-0.3, -0.25, 0.2))])
