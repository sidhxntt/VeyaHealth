# Hip abduction machine (reference: Hip-Abduction-Machine): seated with the pads on the outside of the knees and
# the feet on the rests, hands on the handles, the torso tipped a little forward from the hips with a flat back.
# Press the knees apart as far as the hips allow, pause, and bring them back slowly without letting the stack drop.
import sys, math; sys.path.insert(0, '/home/claude/work'); sys.path.insert(0, '/home/claude/work/ex')
from exlib import *
from kit import *

ex = Exercise('hip-abduction-machine', ['glutes', 'tfl'])
N, T = rep(24, 10, 28, 6, order='up-first')        # t: 0 knees together, 1 knees wide
H = ex.height / 1.91
SEAT, LEAN, RG = 0.52 * H, -13.0, 0.016
G = ex.grip_for(RG, tilt=0.0)
A0, A1 = 7.0, 37.0                                 # each thigh's angle out from straight ahead
HAND = {s: None for s in 'LR'}
jx = abs(ex.rest['upperleg01.L'].x)
HJ = {s: Vector((sx * jx, 0, SEAT + 0.09 * H)) for s, sx in (('L', 1), ('R', -1))}     # the hip joints (the levers turn about them)

def body(t):
    a = math.radians(lerp(A0, A1, t)); feet = {}
    for side, sx in (('L', 1), ('R', -1)):
        d = Vector((sx * math.sin(a), -math.cos(a), 0))
        K = HJ[side] + d * ex.L['thigh' + side]
        feet[side] = (K + (d * 0.10 + Vector((0, 0, -1))).normalized() * ex.L['shin' + side], d + Vector((0, 0, 0.6)), (d, 0))
    sit_on(ex, H, SEAT, seat_y=(-0.24, 0.2), hip_y=0.0, lean=-LEAN, feet=feet)
    for side, sx in (('L', 1), ('R', -1)):
        if HAND[side] is not None: ex.hold(side, G, HAND[side], (0, -1, 0), (sx * 0.4, 1, 0.3))
    ex.head_look((1, 0, 0), LEAN * 0.5)
    return a

a0 = body(0)
levers = {}; LARM = ('upperarm', 'lowerarm', 'wrist', 'finger', 'metacarpal')
for side, sx in (('L', 1), ('R', -1)):
    d = Vector((sx * math.sin(a0), -math.cos(a0), 0)); n = Vector((sx * math.cos(a0), math.sin(a0), 0))
    K = ex.joint(f'lowerleg01.{side}'); ank = ex.joint(f'foot.{side}')
    lev = root(ex, f'Lever{side}'); lev.location = (HJ[side].x, HJ[side].y, 0); levers[side] = lev
    yaw = 180 + sx * math.degrees(a0)
    pad = tbox(ex, f'PadKnee{side}', K - d * 0.05 + n * 0.16 + Vector((0, 0, 0.0)), (0.17, 0.05, 0.15), 90, ex.pad, 0.3, yaw=yaw - 90 * 0)
    pad.rotation_euler = (0, 0, math.radians(yaw)); pad.dimensions = pad.dimensions
    ex.press(pad, -n, depth=0.001, skip=LARM)
    rest = tbox(ex, f'FootRest{side}', ank + d * 0.07 + Vector((0, 0, -0.16)), (0.12, 0.27, 0.02), 0, ex.dark, 0.2, yaw=yaw)
    low = 9.0                                           # the sole's lowest point through the whole rep
    for tt in (0, 0.25, 0.5, 0.75, 1):
        body(tt); Pf = ex.skin(); low = min(low, float(Pf[np.array([q.startswith(('foot.' + side, 'toe')) and q.endswith(side) for q in ex._dom])][:, 2].min()))
    body(0); rest.location.z = low - 0.0105
    pz = SEAT - 0.13
    pc, rc = pad.location.copy(), rest.location.copy()
    for o in (pad, rest,
              ex.rod(f'LevMain{side}', (HJ[side].x, HJ[side].y, pz), (pc.x + n.x * 0.05, pc.y + n.y * 0.05, pz), 0.024, ex.metal),
              ex.rod(f'LevUp{side}', (pc.x + n.x * 0.05, pc.y + n.y * 0.05, pz), pc + n * 0.05, 0.02, ex.metal),
              ex.rod(f'LevDown{side}', (pc.x + n.x * 0.05, pc.y + n.y * 0.05, pz), rc + n * 0.07 + Vector((0, 0, -0.01)), 0.02, ex.metal),
              ex.rod(f'LevFoot{side}', rc + n * 0.07 + Vector((0, 0, -0.01)), rc + Vector((0, 0, -0.01)), 0.014, ex.metal)):
        attach(lev, o)
    body(1); P = ex.skin(); body(0); keep = np.array([not q.startswith(LARM) for q in ex._dom])      # widest, so the thighs never reach the handles
    m = keep & (np.abs(P[:, 2] - SEAT - 0.05 * H) < 0.08) & (P[:, 1] > -0.09) & (P[:, 0] * sx > 0)
    hx = float(np.abs(P[m][:, 0]).max()) + 0.062
    HAND[side] = Vector((sx * hx, 0.035 * H, SEAT + 0.085 * H))
    lo, hi = G[side]['bottom'] - 0.014, G[side]['top'] + 0.014
    ex.rod(f'Handle{side}', HAND[side] + Vector((0, -hi, 0)), HAND[side] + Vector((0, -lo, 0)), RG, ex.dark, verts=32)
    ex.rod(f'HandleStem{side}', HAND[side] + Vector((0, -lo, 0)), (sx * hx, 0.2, SEAT - 0.07), 0.012, ex.metal)
    ex.ball(f'HandleEnd{side}', RG * 1.05, ex.dark).location = HAND[side] + Vector((0, -hi, 0))
ex.box('Seat', (0, -0.03, SEAT - 0.04), (0.42, 0.44, 0.08), ex.pad, 0.3)
ex.box('SeatFrame', (0, 0.02, SEAT - 0.1), (0.62, 0.3, 0.05)); ex.box('MainPost', (0, 0.05, (SEAT - 0.1) / 2), (0.1, 0.1, SEAT - 0.1))
bp = tbox(ex, 'BackRest', (0, 0.27, SEAT + 0.33 * H), (0.3, 0.5 * H, 0.07), 80, ex.pad, 0.3)
ex.box('BackPost', (0, 0.34, (SEAT + 0.3 * H) / 2), (0.08, 0.08, SEAT + 0.3 * H))
ex.box('Base', (0, 0.1, 0.03), (0.1, 0.8, 0.06)); ex.box('BaseS', (-0.4, 0.3, 0.03), (0.8, 0.08, 0.06)); ex.box('BaseF', (0, -0.25, 0.03), (0.5, 0.08, 0.06))
stack, plates = ex.weight_stack((-0.85, 0.3, 0), height=1.45, yaw=-90)

def pose(f):
    t = T(f); a = body(t)
    for side, sx in (('L', 1), ('R', -1)): levers[side].rotation_euler.z = sx * (a - a0)
    for pl in plates[-5:]: pl.location.z = 0.18 * t

handL = lambda: ex.hands['L'].handle(G['L'])[0]
kneeL = lambda: ex.joint('lowerleg01.L')
ex.run(pose, N, camera=dict(az=128, el=16, lens=46), stills=(0, 0.25, 0.5),
       shots=[('grip', 0.0, handL, (0.35, 0.25, 0.2)), ('pad_in', 0.0, kneeL, (0.35, -0.4, 0.2)),
              ('pad_out', 0.5, kneeL, (0.3, -0.42, 0.22)), ('foot', 0.5, lambda: ex.joint('foot.L'), (0.4, -0.35, 0.1))])
