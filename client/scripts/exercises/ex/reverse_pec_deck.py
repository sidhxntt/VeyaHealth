# Reverse pec deck / rear delt fly (reference: How-to-PROPERLY): seated facing the machine with the chest on the
# pad, handles at shoulder height, arms long with a soft bend. Sweep the arms out wide and back until they are in
# line with the shoulders, without shrugging or pinching the shoulder blades hard, then return under control.
import sys, math; sys.path.insert(0, '/home/claude/work'); sys.path.insert(0, '/home/claude/work/ex')
from exlib import *
from kit import *

ex = Exercise('reverse-pec-deck', ['rear-delts', 'rear-shoulder'])
N, T = rep(26, 8, 26, 6, order='up-first')         # t: 0 hands in front, 1 arms out wide
H = ex.height / 1.91
SEAT, RG = 0.47 * H, 0.016
G = ex.grip_for(RG, tilt=0.0)

def torso():
    seat(ex, H, SEAT, lean_back=-2.0, feet_fwd=0.36, knee_out=0.5)
torso()
sh = ex.joint('upperarm01.L')
PX, PY = sh.x, sh.y - 0.01
RAD = reach(ex, G, 'L', 0.94)
HZ = sh.z - 0.015 * H
FRONT, WIDE = 3.0, 93.0
TOPZ = sh.z + 0.62 * H
# the chest pad, pressed back onto the chest
z0, z1 = SEAT + 0.24 * H, sh.z - 0.07 * H
P = ex.skin(); m = (abs(P[:, 0]) < 0.11) & (P[:, 2] > z0) & (P[:, 2] < z1)
pad = tbox(ex, 'PadChest', (0, float(P[m][:, 1].min()) - 0.09, (z0 + z1) / 2), (0.24, z1 - z0, 0.07), -90, ex.pad, 0.3)
ex.press(pad, (0, 1, 0), depth=0.004, skip=ARMS)
seat_parts(ex, SEAT)
py = pad.location.y - 0.12
ex.box('Mast', (0, py, TOPZ / 2), (0.1, 0.1, TOPZ))
ex.box('PadMount', (0, pad.location.y - 0.07, pad.location.z), (0.08, 0.1, 0.2))
ex.box('SeatArm', (0, py / 2, SEAT - 0.1), (0.07, abs(py) + 0.1, 0.05))
ex.box('Yoke', (0, (py + PY) / 2, TOPZ + 0.02), (0.12, abs(py - PY) + 0.12, 0.08))
ex.box('YokeBar', (0, PY, TOPZ + 0.02), (2 * PX + 0.14, 0.1, 0.08))
ex.box('Foot', (0, py / 2 - 0.2, 0.03), (0.1, abs(py) + 1.1, 0.06)); ex.box('FootB', (0, 0.3, 0.03), (0.5, 0.08, 0.06))
stack, plates = ex.weight_stack((0, py - 0.78, 0), height=TOPZ - 0.1)
lo, hi = G['L']['bottom'] - 0.014, G['L']['top'] + 0.014
arms = {}
for side, sx in (('L', 1), ('R', -1)):
    r = root(ex, f'Swing{side}'); r.location = (sx * PX, PY, 0); arms[side] = r
    on(r, ex.rod(f'Pivot{side}', (0, 0, TOPZ - 0.1), (0, 0, TOPZ + 0.02), 0.035, ex.metal))
    on(r, ex.rod(f'ArmTop{side}', (0, 0, TOPZ - 0.06), (0, -RAD, TOPZ - 0.06), 0.028, ex.metal))
    on(r, ex.rod(f'ArmDown{side}', (0, -RAD, TOPZ - 0.06), (0, -RAD, HZ + hi), 0.026, ex.metal))
    on(r, ex.rod(f'Handle{side}', (0, -RAD, HZ + lo), (0, -RAD, HZ + hi), RG, ex.dark, verts=32))
    on(r, ex.ball(f'HandleEnd{side}', RG * 1.05, ex.dark)).location = (0, -RAD, HZ + lo)

def pose(f):
    t = T(f); torso()
    th = math.radians(lerp(FRONT, WIDE, t))
    for side, sx in (('L', 1), ('R', -1)):
        arms[side].rotation_euler.z = sx * th
        C = Vector((sx * (PX + RAD * math.sin(th)), PY - RAD * math.cos(th), HZ))
        ex.hold(side, G, C, (0, 0, 1), (sx * 0.6, 0.5, -0.45))
    for i, pl in enumerate(plates[-5:]): pl.location.z = 0.16 * t

handL = lambda: ex.hands['L'].handle(G['L'])[0]
ex.run(pose, N, camera=dict(az=148, el=12, lens=46), stills=(0, 0.25, 0.5),
       shots=[('grip_front', 0.0, handL, (0.36, 0.22, 0.1)), ('grip_wide', 0.5, handL, (0.2, 0.4, 0.12)),
              ('grip_wide_front', 0.5, handL, (0.25, -0.36, 0.1)), ('chest', 0.5, lambda: Vector((0.12, pad.location.y + 0.05, pad.location.z)), (0.6, -0.1, 0.08))])
