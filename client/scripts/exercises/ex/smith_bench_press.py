# Smith machine bench press (reference: 5-Smith): flat bench, eyes under the bar, hands a little wider than the
# shoulders, shoulders down and back. Lower the bar to the lower chest with the elbows tucked (about 50 degrees from
# the body, forearms upright under the bar), then press until the arms are long.
import sys, math; sys.path.insert(0, '/home/claude/work'); sys.path.insert(0, '/home/claude/work/ex')
from exlib import *
from kit import *

ex = Exercise('smith-bench-press', ['chest', 'front-delts', 'triceps'])
N, T = rep(26, 6, 22, 8)                           # t: 0 arms long, 1 bar at the chest
H = ex.height / 1.91
RB = 0.0145; G = ex.grip_for(RB)
HX = 0.30 * H                                      # hands this far from the middle
HIPZ = 0.555 * H

def body(t, arms=True):
    ex.reset()
    ex.move_root(rot=((1, 0, 0), -90))             # on his back, head towards +Y
    ex.move_root(delta=Vector((0, 0, HIPZ)) - ex.hip_centre())
    for side, sx in (('L', 1), ('R', -1)):
        ex.leg(side, Vector((sx * 0.27 * H, -0.37 * H, ex.ankle_h)), (sx * 0.5, -0.5, 1), foot=((sx * 0.3, -1, 0), 0))
        d = rk.axis(ex.rig, f'clavicle.{side}'); rk.aim(ex.rig, f'clavicle.{side}', d + Vector((0, -0.10, -0.12)))   # shoulders down and back
        if arms: ex.hold(side, G, BAR(t) + Vector((sx * HX, 0, 0)), (-sx, 0, 0), (sx * 0.75, -0.62, -0.5), wrist=6)

body(0, arms=False)
sh = ex.joint('upperarm01.L')
BAR_Y = sh.y - 0.15 * H                           # over the lower chest
chest = ex.extent((0, 0, 1), lambda x, y, z: (abs(x) < 0.12) & (abs(y - BAR_Y) < 0.02))
LOW = chest + RB + 0.012
HIGH = sh.z + math.sqrt(reach(ex, G, 'L', 0.975) ** 2 - (HX - sh.x) ** 2 - (BAR_Y - sh.y) ** 2)
def BAR(t): return Vector((0, BAR_Y, lerp(HIGH, LOW, t)))

# the bench, pressed up under the body
hip = ex.hip_centre(); head = ex.extent((0, 1, 0), lambda x, y, z: z > 0)
y0, y1 = hip.y - 0.17 * H, head + 0.06
body(0)
pad = tbox(ex, 'BenchPad', (0, (y0 + y1) / 2, HIPZ - 0.25), (0.29, y1 - y0, 0.075), 0, ex.pad, 0.3)
ex.press(pad, (0, 0, 1), depth=0.005, skip=ARMS)
TOP = pad.location.z + 0.0375
ex.box('BenchBeam', (0, (y0 + y1) / 2, TOP - 0.1), (0.08, (y1 - y0) * 0.92, 0.05))
for yy in (y0 + 0.12, y1 - 0.12):
    ex.box(f'BenchLeg{round(yy * 100)}', (0, yy, (TOP - 0.12) / 2), (0.06, 0.06, TOP - 0.12))
    ex.box(f'BenchFoot{round(yy * 100)}', (0, yy, 0.02), (0.44, 0.07, 0.04))
smith = Smith(ex, BAR_Y, height=max(1.75, HIGH + 0.75))

def pose(f):
    t = T(f); body(t); smith.set(BAR(t).z)

handL = lambda: ex.hands['L'].handle(G['L'])[0]
ex.run(pose, N, camera=dict(az=52, el=24, lens=46), stills=(0, 0.25, 0.5),
       shots=[('grip_top', 0.0, handL, (0.2, -0.36, 0.16)), ('grip_low', 0.45, handL, (0.3, -0.3, 0.12)),
              ('grip_low_in', 0.45, handL, (-0.3, -0.25, 0.14)), ('chest', 0.45, lambda: Vector((0, BAR_Y, LOW)), (0.45, -0.3, 0.12)),
              ('back', 0.45, lambda: Vector((0.16, sh.y - 0.1, TOP + 0.03)), (0.6, -0.2, 0.06)), ('feet', 0.0, lambda: Vector((0.27, -0.4, 0.03)), (0.4, -0.45, 0.25))])
