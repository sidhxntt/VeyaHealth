# Seated calf raise (reference: Seated-Calf-Raise): seated with the knees under the pads and the balls of the feet
# on the foot bar, heels free, hands on the lever's handles. Let the heels sink for a full stretch, then rise as
# high as possible onto the balls of the feet, pause, and lower slowly: the whole range, every rep.
import sys, math; sys.path.insert(0, '/home/claude/work'); sys.path.insert(0, '/home/claude/work/ex')
from exlib import *
from kit import *

ex = Exercise('seated-calf-raise', ['calves'])
N, T = rep(22, 8, 26, 10, order='up-first')        # t: 0 heels low, 1 heels high
H = ex.height / 1.91
RG, RBAR = 0.016, 0.022
G = ex.grip_for(RG)
fb = ex.rig.data.bones['foot.L']; FOOT = (fb.tail_local - fb.head_local).length          # ankle to the ball of the foot
S0 = math.degrees(math.asin(-ex.foot_rest['L'].z))                                         # the foot bone's own slope
PIT0, PIT1 = -16.0, 30.0                           # heel below / above level
BARZ = 0.17                                        # top of the foot bar
jx = abs(ex.rest['upperleg01.L'].x)
BALL_Y = -0.50 * H
SEAT = BARZ + 0.075 * H + ex.L['shinL'] - 0.09 * H - 0.01
REST = {}; HANDLE0 = {}

def body(t, arms=True):
    pit = lerp(PIT0, PIT1, t); feet = {}; sg = math.radians(S0 + pit)
    fd = Vector((0, -math.cos(sg), -math.sin(sg)))
    for side, sx in (('L', 1), ('R', -1)):
        ball = Vector((sx * (jx + 0.02 * H), BALL_Y, BARZ + 0.028 * H + body.lift.get((side, round(t, 3)), 0.0)))
        feet[side] = (ball - fd * FOOT, (0, -0.3, 1), fd)
    sit_on(ex, H, SEAT, seat_y=(-0.2, 0.2), hip_y=0.0, lean=-4, feet=feet)
    ex.head_look((1, 0, 0), 2)
    if arms and HANDLE0:
        for side, sx in (('L', 1), ('R', -1)):
            ex.hold(side, G, follow(side) @ HANDLE0[side], (-sx, 0, 0), (sx * 0.6, 0.6, -0.3), wrist=0)
body.lift = {}

def thigh_m(side): return ex.rig.pose.bones[f'upperleg02.{side}'].matrix.copy()
def follow(side): return thigh_m(side) @ REST[side]

def fit_feet(t):
    """Raise or lower each ankle until the ball of the foot rests on the bar (1 mm in)."""
    for _ in range(3):
        body(t, arms=False); P = ex.skin()
        for side, sx in (('L', 1), ('R', -1)):
            m = (P[:, 0] * sx > 0) & (abs(P[:, 1] - BALL_Y) < RBAR) & (P[:, 2] < BARZ + 0.12)
            surf = BARZ - RBAR + np.sqrt(np.maximum(RBAR ** 2 - (P[m][:, 1] - BALL_Y) ** 2, 0))
            gap = float((P[m][:, 2] - surf).min())
            body.lift[(side, round(t, 3))] = body.lift.get((side, round(t, 3)), 0.0) - gap - 0.001
TS = sorted(set(round(T(f), 3) for f in range(N)))
for t in TS: fit_feet(t)
body(0, arms=False)
for side in 'LR': REST[side] = thigh_m(side).inverted()
ex.rod('FootBar', (-jx - 0.2, BALL_Y, BARZ - RBAR), (jx + 0.2, BALL_Y, BARZ - RBAR), RBAR, ex.dark, verts=40)
for sx in (1, -1): ex.box(f'BarPost{sx}', (sx * (jx + 0.19), BALL_Y, (BARZ - RBAR) / 2), (0.05, 0.05, BARZ - RBAR))
ex.box('Seat', (0, 0.0, SEAT - 0.04), (0.40, 0.36, 0.08), ex.pad, 0.3); ex.box('SeatPost', (0, 0.02, (SEAT - 0.08) / 2), (0.08, 0.08, SEAT - 0.08))
pads = {}; PIV = Vector((0, BALL_Y - 0.42, 0.52 * H))
lo, hi = G['L']['bottom'] - 0.014, G['L']['top'] + 0.014
parts = {s: [] for s in 'LR'}
for side, sx in (('L', 1), ('R', -1)):
    K = ex.joint(f'lowerleg01.{side}')
    pad = ex.rod(f'PadThigh{side}', (K.x - 0.075, K.y + 0.085 * H, K.z + 0.22), (K.x + 0.075, K.y + 0.085 * H, K.z + 0.22), 0.05, ex.pad, verts=40)
    ex.press(pad, (0, 0, -1), depth=0.004, skip=ARMS)
    c = pad.location.copy(); HANDLE0[side] = c + Vector((0, -0.03 * H, 0.20 * H)); h = HANDLE0[side]
    top = c + Vector((0, 0, 0.11)); out = top + Vector((sx * 0.16, 0, 0))
    parts[side] = [pad, ex.rod(f'PadStem{side}', c + Vector((0, 0, 0.04)), top, 0.016, ex.metal),
                   ex.rod(f'PadBeam{side}', top, out, 0.02, ex.metal),
                   ex.rod(f'HandlePost{side}', top, h + Vector((-sx * (lo - 0.018), 0, 0)), 0.011, ex.metal),
                   ex.rod(f'Handle{side}', h + Vector((-sx * hi, 0, 0)), h + Vector((-sx * (lo - 0.026), 0, 0)), RG, ex.dark, verts=32)]
    OUT0 = {} if side == 'L' else OUT0; OUT0[side] = out
    for o in parts[side]: o['w0'] = [list(r) for r in o.matrix_world]
arm = {s: ex.strut(f'LeverArm{s}', 0.022, ex.metal) for s in 'LR'}
ex.box('PivotPost', (0, PIV.y, PIV.z / 2), (0.5, 0.07, PIV.z)); ex.rod('PivotAxle', (-jx - 0.3, PIV.y, PIV.z), (jx + 0.3, PIV.y, PIV.z), 0.03, ex.metal)
for sx in (1, -1): ex.rod(f'Horn{sx}', (sx * 0.1, PIV.y - 0.1, PIV.z + 0.12), (sx * 0.34, PIV.y - 0.1, PIV.z + 0.12), 0.022, ex.steel); ex.rod(f'HornPlate{sx}', (sx * 0.24, PIV.y - 0.1, PIV.z + 0.12), (sx * 0.28, PIV.y - 0.1, PIV.z + 0.12), 0.16, ex.dark, verts=48)
ex.box('Base', (0, (PIV.y + 0.2) / 2, 0.03), (0.1, 0.2 - PIV.y + 0.1, 0.06)); ex.box('BaseB', (0, 0.15, 0.03), (0.5, 0.08, 0.06))

def pose(f):
    t = round(T(f), 3); body(t)
    for side, sx in (('L', 1), ('R', -1)):
        M = follow(side)
        for o in parts[side]: o.matrix_world = M @ Matrix(o['w0'])
        ex.set_strut(arm[side], Vector((OUT0[side].x, PIV.y, PIV.z)), M @ OUT0[side])

handL = lambda: ex.hands['L'].handle(G['L'])[0]
ex.run(pose, N, camera=dict(az=64, el=8, lens=46), stills=(0, 0.2, 0.42),
       shots=[('grip', 0.0, handL, (0.3, -0.3, 0.2)), ('knee_pad', 0.42, lambda: ex.joint('lowerleg01.L') + Vector((0, 0.05, 0.08)), (0.5, -0.15, 0.1)),
              ('foot_low', 0.0, lambda: Vector((jx, BALL_Y + 0.05, BARZ + 0.03)), (0.45, -0.1, 0.05)), ('foot_high', 0.42, lambda: Vector((jx, BALL_Y + 0.05, BARZ + 0.05)), (0.45, -0.1, 0.05))])
