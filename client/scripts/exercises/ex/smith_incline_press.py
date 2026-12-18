# Smith machine incline press (reference: incline chest): bench at about 35 degrees, shoulders down and back
# against the pad, thumbs wrapped, wrists straight and stacked over the elbows. Lower the bar to the upper chest
# with the elbows a little tucked, then press straight up until the arms are long.
import sys, math; sys.path.insert(0, '/home/claude/work'); sys.path.insert(0, '/home/claude/work/ex')
from exlib import *
from kit import *

ex = Exercise('smith-incline-press', ['pec_clavicular', 'front-delts', 'triceps'])
N, T = rep(26, 6, 22, 8)                           # t: 0 arms long, 1 bar at the upper chest
H = ex.height / 1.91
INC = 35.0
R, S = axes(INC)                                   # along the back pad (towards the head), and out of it
RB = 0.0145; G = ex.grip_for(RB)
HX = 0.30 * H
HIP = Vector((0, 0, 0.53 * H))

def body(t, arms=True):
    ex.reset()
    ex.move_root(rot=((1, 0, 0), -(90 - INC)))
    ex.move_root(delta=HIP - ex.hip_centre())
    for side, sx in (('L', 1), ('R', -1)):
        ex.leg(side, Vector((sx * 0.25 * H, -0.47 * H, ex.ankle_h)), (sx * 0.5, -1, 0.8), foot=((sx * 0.25, -1, 0), 0))
        d = rk.axis(ex.rig, f'clavicle.{side}'); rk.aim(ex.rig, f'clavicle.{side}', d - R * 0.10 - S * 0.10)       # shoulders down and back
        if arms: ex.hold(side, G, BAR(t) + Vector((sx * HX, 0, 0)), (-sx, 0, 0), Vector((sx * 0.8, 0, 0)) - R * 0.5 - S * 0.5, wrist=5)

body(0, arms=False)
sh = ex.joint('upperarm01.L')
BAR_Y = sh.y - 0.045 * H                           # the bar comes down onto the upper chest
chest = ex.extent((0, 0, 1), lambda x, y, z: (abs(x) < 0.12) & (abs(y - BAR_Y) < 0.02))
LOW = chest + RB + 0.012
HIGH = sh.z + math.sqrt(reach(ex, G, 'L', 0.975) ** 2 - (HX - sh.x) ** 2 - (BAR_Y - sh.y) ** 2)
def BAR(t): return Vector((0, BAR_Y, lerp(HIGH, LOW, t)))

body(0)
P = ex.skin(); top = float((P @ np.array(R)).max()); low = float(HIP.dot(R)) - 0.06
c = R * ((top + low) / 2 + 0.02) + S * (HIP.dot(S) - 0.25)
back = tbox(ex, 'BenchBack', c, (0.29, top - low + 0.06, 0.07), INC, ex.pad, 0.3)
ex.press(back, S, depth=0.005, skip=ARMS)
st = tbox(ex, 'BenchSeat', (0, HIP.y - 0.15 * H, HIP.z - 0.3), (0.31, 0.33, 0.07), -12, ex.pad, 0.3)
ex.press(st, axes(-12)[1], depth=0.005)
# the bench's frame
bc = back.location - S * 0.06
ex.rod('BenchSpine', bc - R * 0.42, bc + R * 0.3, 0.03, ex.metal)
for p in (bc + R * 0.22, bc - R * 0.3):
    ex.rod(f'BenchLeg{round(p.y * 100)}', p, (0, p.y, 0.04), 0.028, ex.metal); ex.box(f'BenchFoot{round(p.y * 100)}', (0, p.y, 0.02), (0.46, 0.07, 0.04))
ex.rod('SeatStrut', st.location - Vector((0, 0, 0.04)), (0, st.location.y, 0.04), 0.028, ex.metal)
ex.box('BenchRail', (0, (bc.y + 0.22 * R.y + st.location.y) / 2, 0.03), (0.07, abs(bc.y + 0.22 * R.y - st.location.y) + 0.1, 0.05))
smith = Smith(ex, BAR_Y, height=max(1.9, HIGH + 0.55))

def pose(f):
    t = T(f); body(t); smith.set(BAR(t).z)

handL = lambda: ex.hands['L'].handle(G['L'])[0]
ex.run(pose, N, camera=dict(az=50, el=16, lens=46), stills=(0, 0.25, 0.5),
       shots=[('grip_top', 0.0, handL, (0.2, -0.36, 0.16)), ('grip_low', 0.45, handL, (0.3, -0.3, 0.12)),
              ('grip_low_in', 0.45, handL, (-0.3, -0.25, 0.14)), ('chest', 0.45, lambda: Vector((0, BAR_Y, LOW)), (0.45, -0.3, 0.12)),
              ('back', 0.45, lambda: back.location + S * 0.06 + Vector((0.15, 0, 0)), (0.6, -0.12, 0.0)), ('seat', 0.0, lambda: st.location + Vector((0.12, 0, 0.05)), (0.6, -0.2, 0.05))])
