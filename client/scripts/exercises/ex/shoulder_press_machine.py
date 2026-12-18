# Machine shoulder press (reference: The-PERFECT): seated with the back on the pad, shoulders down, an overhand
# grip on the handles at ear height with the wrists straight and the forearms upright, elbows a little in front of
# the body. Press up until the arms are long but not locked, lower under control to ear height.
import sys, math; sys.path.insert(0, '/home/claude/work'); sys.path.insert(0, '/home/claude/work/ex')
from exlib import *
from kit import *

ex = Exercise('shoulder-press-machine', ['front-delts', 'side-delts', 'triceps'])
N, T = rep(24, 6, 26, 8, order='up-first')         # t: 0 hands at ear height, 1 arms long
H = ex.height / 1.91
SEAT, LEAN, RG = 0.46 * H, 8.0, 0.016
G = ex.grip_for(RG)
HX = 0.30 * H

def torso():
    seat(ex, H, SEAT, lean_back=LEAN, feet_fwd=0.40, knee_out=0.3)
    for side in 'LR':
        d = rk.axis(ex.rig, f'clavicle.{side}'); rk.aim(ex.rig, f'clavicle.{side}', d + Vector((0, 0.0, -0.06)))
torso()
sh = ex.joint('upperarm01.L')
Y0 = sh.y - 0.05 * H                               # the handles sit just in front of the shoulders
Z0 = sh.z + 0.085 * H                              # ear height
Z1 = sh.z + math.sqrt(reach(ex, G, 'L', 0.955) ** 2 - (HX - sh.x) ** 2 - (Y0 - sh.y) ** 2)
pad = back_pad(ex, LEAN, SEAT + 0.17 * H, sh.z + 0.03, width=0.3)
seat_parts(ex, SEAT)
PIV = Vector((0, pad.location.y + 0.30, (Z0 + Z1) / 2))            # the levers' axle, behind the head
v0 = Vector((0, Y0 - PIV.y, Z0 - PIV.z)); SWING = -2 * math.atan2(abs(v0.z), abs(v0.y))
def handle_at(t, sx): return PIV + Quaternion((1, 0, 0), SWING * t) @ v0 + Vector((sx * HX, 0, 0))
TOPZ = PIV.z + 0.12
ex.box('Mast', (0, PIV.y, TOPZ / 2), (0.1, 0.1, TOPZ)); ex.rod('Axle', (-HX - 0.1, PIV.y, PIV.z), (HX + 0.1, PIV.y, PIV.z), 0.03, ex.metal)
ex.box('PadMount', (0, (pad.location.y + PIV.y) / 2 + 0.02, pad.location.z), (0.08, PIV.y - pad.location.y, 0.2))
ex.box('SeatArm', (0, PIV.y / 2, SEAT - 0.1), (0.07, abs(PIV.y) + 0.1, 0.05))
ex.box('Foot', (0, PIV.y / 2 + 0.15, 0.03), (0.1, abs(PIV.y) + 0.9, 0.06)); ex.box('FootT', (0, PIV.y + 0.5, 0.03), (0.7, 0.08, 0.06))
stack, plates = ex.weight_stack((0, PIV.y + 0.45, 0), height=max(1.7, TOPZ + 0.1), yaw=180)
lev = root(ex, 'Levers'); lev.location = PIV
lo, hi = G['L']['bottom'] - 0.014, G['L']['top'] + 0.014
for sx in (1, -1):
    x = sx * (HX + hi + 0.03)
    on(lev, ex.rod(f'Lever{sx}', (x, 0, 0), (x, v0.y - 0.0, v0.z), 0.026, ex.metal))
    on(lev, ex.rod(f'HandleBar{sx}', (x + sx * 0.02, v0.y, v0.z), (sx * (HX - hi + 0.0), v0.y, v0.z), 0.012, ex.metal))
    on(lev, ex.rod(f'Handle{sx}', (sx * (HX + lo), v0.y, v0.z), (sx * (HX + hi), v0.y, v0.z), RG, ex.dark, verts=32))
    on(lev, ex.ball(f'HandleEnd{sx}', RG * 0.99, ex.dark)).location = (sx * (HX + lo), v0.y, v0.z)

def pose(f):
    t = T(f); torso()
    lev.rotation_euler.x = SWING * t
    for side, sx in (('L', 1), ('R', -1)):
        ex.hold(side, G, handle_at(t, sx), (-sx, 0, 0), (sx * 0.7, -0.45, -1), wrist=4)
    for i, pl in enumerate(plates[-5:]): pl.location.z = 0.2 * t

handL = lambda: ex.hands['L'].handle(G['L'])[0]
ex.run(pose, N, camera=dict(az=30, el=8, lens=46), stills=(0, 0.2, 0.45),
       shots=[('grip_low', 0.0, handL, (0.2, -0.4, 0.05)), ('grip_low_back', 0.0, handL, (0.25, 0.38, 0.1)),
              ('grip_top', 0.45, handL, (0.25, -0.38, -0.05)), ('back', 0.0, lambda: Vector((0.15, pad.location.y - 0.05, pad.location.z)), (0.6, 0.12, 0.05))])
