# Pec deck / machine chest fly (reference: chest fly): seated tall with the back on the pad, shoulders down and
# back, a neutral grip on the upright handles with the arms out to the sides and a soft bend in the elbows. Bring
# the hands together in front of the chest in a wide arc, squeeze, and open again until the hands are level with
# the chest: no further.
import sys, math; sys.path.insert(0, '/home/claude/work'); sys.path.insert(0, '/home/claude/work/ex')
from exlib import *
from kit import *

ex = Exercise('pec-deck', ['chest', 'front-delts'])
N, T = rep(26, 8, 26, 6, order='up-first')         # t: 0 arms open, 1 hands together
H = ex.height / 1.91
SEAT, LEAN, RG = 0.47 * H, 4.0, 0.016
G = ex.grip_for(RG, tilt=0.0)

def torso():
    seat(ex, H, SEAT, lean_back=LEAN, feet_fwd=0.40, knee_out=0.42)
    for side in 'LR':
        d = rk.axis(ex.rig, f'clavicle.{side}'); rk.aim(ex.rig, f'clavicle.{side}', d + Vector((0, 0.08, -0.08)))
torso()
sh = ex.joint('upperarm01.L')
PX, PY = sh.x * 1.0, sh.y - 0.01                     # each arm swings about an upright axis over the shoulder
RAD = reach(ex, G, 'L', 0.90)                      # soft elbows: the hands stay this far from the shoulders
HZ = sh.z - 0.07 * H                               # hands just below shoulder height
OPEN, CLOSED = 84.0, math.degrees(math.asin((0.048 - PX) / RAD))      # degrees out from straight ahead
TOPZ = sh.z + 0.62 * H
pad = back_pad(ex, LEAN, SEAT + 0.17 * H, sh.z + 0.02, width=0.28)
seat_parts(ex, SEAT)
# the frame: a mast behind the pad, a yoke overhead, the two swing arms
py = pad.location.y + 0.12
ex.box('Mast', (0, py, TOPZ / 2), (0.1, 0.1, TOPZ))
ex.box('PadMount', (0, pad.location.y + 0.07, pad.location.z), (0.08, 0.1, 0.2))
ex.box('SeatArm', (0, py / 2, SEAT - 0.1), (0.07, abs(py) + 0.1, 0.05))
ex.box('Yoke', (0, (py + PY) / 2, TOPZ + 0.02), (0.12, abs(py - PY) + 0.12, 0.08))
ex.box('YokeBar', (0, PY, TOPZ + 0.02), (2 * PX + 0.14, 0.1, 0.08))
ex.box('Foot', (0, py / 2 + 0.1, 0.03), (0.1, abs(py) + 0.9, 0.06)); ex.box('FootT', (0, py + 0.5, 0.03), (0.7, 0.08, 0.06))
stack, plates = ex.weight_stack((0, py + 0.42, 0), height=TOPZ - 0.1, yaw=180)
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
    th = math.radians(lerp(OPEN, CLOSED, t))
    for side, sx in (('L', 1), ('R', -1)):
        arms[side].rotation_euler.z = sx * th
        C = Vector((sx * (PX + RAD * math.sin(th)), PY - RAD * math.cos(th), HZ))
        ex.hold(side, G, C, (0, 0, 1), (sx * 1.0, 0.45, -0.12))
    for i, pl in enumerate(plates[-5:]): pl.location.z = 0.16 * t

handL = lambda: ex.hands['L'].handle(G['L'])[0]
ex.run(pose, N, camera=dict(az=32, el=10, lens=46), stills=(0, 0.25, 0.5),
       shots=[('grip_open', 0.0, handL, (0.25, -0.38, 0.08)), ('grip_closed', 0.5, handL, (0.3, -0.34, 0.1)),
              ('grip_closed_top', 0.5, handL, (0.05, -0.25, 0.38)), ('back', 0.0, lambda: Vector((0.15, pad.location.y - 0.05, pad.location.z)), (0.6, 0.12, 0.05)),
              ('seat', 0.0, lambda: Vector((0.1, 0, SEAT)), (0.6, 0.3, 0.05))])
