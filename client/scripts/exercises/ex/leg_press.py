# Leg press (reference: Carve-your-Body): the machine in the video has a fixed footplate and a carriage that rides
# up angled rails, carrying the seat, the back pad, the shoulder pads and the handles by the head. Back, hips and
# head stay on the pads, hands on the handles, feet shoulder-width in the middle of the plate with the toes a little
# out. Lower until the knees are bent a little past 90 degrees with the hips still on the seat, then press until the
# legs are long but not locked.
import sys, math; sys.path.insert(0, '/home/claude/work'); sys.path.insert(0, '/home/claude/work/ex')
from exlib import *

ex = Exercise('leg-press', ['quads', 'glutes'])
N, T = rep(26, 6, 24, 8)                           # t: 0 legs long, 1 knees deep
H = ex.height / 1.91
ANG = 47.0                                         # the rails rise at this angle
REC = 90.0 - ANG
a = math.radians(ANG)
X = Vector((1, 0, 0)); R = Vector((0, math.cos(a), math.sin(a))); S = Vector((0, -math.sin(a), math.cos(a)))
QX = Quaternion(X, math.radians(-REC))             # takes a standing figure onto the back pad (and the floor onto the plate)
RG = 0.016
G = ex.grip_for(RG, tilt=0.0)
LEG = ex.L['thighL'] + ex.L['shinL']
FX, S_OFF = 0.150 * H, 0.42 * H                    # feet this far from the middle; ankles this far in front of the hips
AM = Vector((0, -0.55, 0.40))                      # between the ankles
jx = abs(ex.rest['upperleg01.L'].x)
def rise(frac): return math.sqrt((frac * LEG) ** 2 - S_OFF ** 2 - (FX - jx) ** 2)
H0, H1 = rise(0.965), rise(0.645)
HIP0 = AM - S * S_OFF + R * H0                     # the hip centre with the legs long
ANK = {s: AM + X * sx * FX for s, sx in (('L', 1), ('R', -1))}
FOOT = {s: Quaternion(R, math.radians(13 * sx)) @ (QX @ ex.foot_rest[s]) for s, sx in (('L', 1), ('R', -1))}
HC = {}                                            # handle centres (set once the pads are fitted)
AH = (S * math.cos(math.radians(20)) + R * math.sin(math.radians(20))).normalized()     # the handles point forward and a little up

def travel(t): return -(H0 - lerp(H0, H1, t))      # how far the carriage has come down the rails

def body(t, arms=True):
    ex.reset()
    ex.move_root(rot=((1, 0, 0), -REC))
    ex.move_root(delta=HIP0 + R * travel(t) - ex.hip_centre())
    for side, sx in (('L', 1), ('R', -1)):
        ex.leg(side, ANK[side], X * sx * 0.30 + S, foot=FOOT[side])
        if arms and HC:
            ex.hold(side, G, HC[side] + R * travel(t), -AH, X * sx * 1.0 - R * 0.55 + S * 0.1, palm=(-sx, 0, 0))

# ---- fit the pads to the figure (coordinates: x, u along S from the hips, v along R from the hips) ----
body(0, arms=False)
th = ex.joint('lowerleg01.L') - ex.joint('upperleg01.L')
TS = math.degrees(math.atan2(-th.dot(R), th.dot(S))) - 2.0     # the seat follows the thighs' underside with the legs long
NS = R * math.cos(math.radians(TS)) + S * math.sin(math.radians(TS))
print('seat tilt %.0f deg' % TS)
def local(t):
    body(t, arms=False); P = ex.skin(); h = np.array(HIP0 + R * travel(t))
    Q = P - h; return Q[:, 0], Q @ np.array(S), Q @ np.array(R), Q @ np.array(NS)
sh = None; back = []; seatv = []; solev = []; soleu = []
TT = [k / 12 for k in range(13)]
for t in TT:
    x, u, v, w = local(t)
    if sh is None:
        j = ex.joint('upperarm01.L') - (HIP0 + R * travel(t)); sh = (abs(j.x), j.dot(S), j.dot(R))
    back.append(float(u[(abs(x) < 0.17) & (v > -0.12) & (v < sh[2])].min()))
    so = (v < (AM - HIP0).dot(R) - travel(t) + 0.03); solev.append(float(v[so].min()) + travel(t)); soleu.append((float(u[so].min()) + float(u[so].max())) / 2)
    seatv.append(float(w[(abs(x) < 0.17) & (u < back[-1] + 0.25) & (v > -0.3)].min()))
print('back plane %s  seat %s' % ([round(b * 1000) for b in back], [round(s * 1000) for s in seatv]))
BU = min(back) + 0.004                             # the back pad's face (pressed 4 mm at the tightest frame)
# the seat's cushion gives under the hips: its top follows the skin through the rep (pressed 5 mm), its base stays
SWT = [w + 0.005 for w in seatv]; SW = min(SWT)
cs, sn = math.cos(math.radians(TS)), math.sin(math.radians(TS))
def seat_v(u): return (SW - u * sn) / cs            # the seat's top at a distance u in front of the hips
SV = seat_v(BU)
x, u, v, w = local(0)
m = (abs(abs(x) - 0.145 * H) < 0.055 * H) & (v > sh[2] - 0.05) & (u > BU) & (u < BU + 0.17)
SHV = float(v[m].max()) - 0.004                    # underside of the shoulder pads
neck_v = float(v[(abs(x) < 0.03) & (u < BU + 0.12)].max())                              # top of the head
hm = (abs(x) < 0.07) & (v > neck_v - 0.16)
HU = float(u[hm].min()) + 0.003                    # the head cushion's face
HV = float(v[hm][np.argmin(u[hm])])
PV = min(solev) + 0.001                            # the plate's face: the soles rest on it through the whole rep
PU = soleu[0]

O = HIP0
def mp(x, u, v): return O + X * x + S * u + R * v
car = bpy.data.objects.new('CarriageRoot', None); ex.scene.collection.objects.link(car)
def on(o): o.parent = car; o.matrix_parent_inverse = Matrix(); return o
def mbox(name, c, dims, mat=None, bevel=0.18, tilt=0.0):
    """A box in the machine's own axes: dims = (across, along S, along R)."""
    o = ex.box(name, (0, 0, 0), dims, mat, bevel); o.rotation_euler = (math.radians(-REC + tilt), 0, 0); o.location = mp(*c); return o

TOPV = sh[2] + 0.02
on(mbox('BackPad', (0, BU - 0.035, (SV + TOPV) / 2 + 0.01), (0.33, 0.07, TOPV - SV + 0.02), ex.pad, 0.3))
uc = BU + 0.115; sc = mp(0, uc, seat_v(uc)) - NS * 0.035; SEAT_T = 0.07
seat = on(mbox('Seat', (0, 0, 0), (0.36, 0.27, SEAT_T), ex.pad, 0.3, tilt=TS)); seat.location = sc
on(mbox('PadHead', (0, HU - 0.03, HV), (0.2, 0.06, 0.16), ex.pad, 0.35))
on(mbox('HeadPlate', (0, BU - 0.085, (TOPV + HV) / 2 + 0.05), (0.2, 0.03, HV - TOPV + 0.2)))
if HU - 0.06 > BU - 0.07: on(mbox('HeadBlock', (0, (HU - 0.06 + BU - 0.07) / 2, HV), (0.1, HU - 0.06 - (BU - 0.07), 0.1)))
on(mbox('CarFrame', (0, BU - 0.085, (SV + TOPV) / 2 - 0.02), (0.5, 0.03, TOPV - SV + 0.12)))
on(mbox('SeatBracket', (0, 0, 0), (0.3, 0.3, 0.03), tilt=TS)).location = sc - NS * 0.05 - S * 0.03
RAIL_U, RAIL_X = BU - 0.15, 0.36
for sx in (1, -1):
    # the handle: a peg out of the front of the shoulder pad's bracket, beside the head
    side = 'L' if sx > 0 else 'R'
    base = mp(sx * (0.145 * H + 0.095), BU + 0.085, SHV + 0.105)
    c = HC[side] = base + AH * 0.075; lo, hi = G[side]['bottom'] - 0.012, G[side]['top'] + 0.012
    on(ex.rod(f'Handle{sx}', c - AH * hi, c - AH * lo, RG, ex.dark, verts=32))
    on(ex.rod(f'HandleStem{sx}', mp(sx * (0.145 * H + 0.095), BU - 0.07, SHV + 0.105 - 0.02), c - AH * hi, 0.011))
    on(ex.ball(f'HandleEnd{sx}', RG * 1.02, ex.dark)).location = c - AH * lo
body(0); P = ex.skin() - np.array(HIP0); x, u, v = P[:, 0], P @ np.array(S), P @ np.array(R)
ARMS = ('upperarm', 'lowerarm', 'wrist', 'finger', 'metacarpal')
arm = np.array([d.startswith(ARMS) for d in ex._dom])      # not the arm itself
m = (abs(abs(x) - 0.135 * H) < 0.05 * H) & (v > sh[2] - 0.05) & (u > BU + 0.02) & (u < BU + 0.15) & ~arm
SHP = float(v[m].max()) - 0.004                    # underside of the shoulder pads, with the hands on the handles
print('shoulder top: arms down %.0f mm, on the handles %.0f mm' % (SHV * 1000, SHP * 1000))
for sx in (1, -1):
    pad = on(mbox(f'PadShoulder{sx}', (sx * 0.158 * H, BU + 0.075, SHP + 0.04 + 0.03), (0.09, 0.17, 0.08), ex.pad, 0.35))
    moved = ex.press(pad, -R, depth=0.004, skip=ARMS)      # down onto the shoulder until it sits 4 mm in
    on(mbox(f'ShoulderArm{sx}', (sx * 0.158 * H, BU - 0.04, SHP + 0.08 - moved), (0.05, 0.12, 0.05)))
for sx in (1, -1):
    for vv in (SV + 0.08, TOPV - 0.05):
        on(mbox(f'Sleeve{sx}{round(vv * 100)}', (sx * RAIL_X, RAIL_U, vv), (0.085, 0.085, 0.14)))
        on(mbox(f'SleeveArm{sx}{round(vv * 100)}', (sx * (RAIL_X + 0.25) / 2, BU - 0.11, vv), (RAIL_X - 0.25 + 0.04, 0.04, 0.05)))
    hv = TOPV - 0.24
    on(ex.rod(f'Horn{sx}', mp(sx * 0.2, BU - 0.26, hv), mp(sx * 0.6, BU - 0.26, hv), 0.022, ex.steel))
    on(mbox(f'HornArm{sx}', (sx * 0.22, BU - 0.18, hv), (0.05, 0.19, 0.05)))
    for k in range(2):
        xx = sx * (0.46 + 0.055 * k)
        on(ex.rod(f'Plate{sx}{k}', mp(xx, BU - 0.26, hv), mp(xx + sx * 0.04, BU - 0.26, hv), 0.19, ex.dark, verts=48))
# fixed: rails, base, the footplate
v_lo = (0.06 - mp(0, RAIL_U, 0).z) / R.z; v_hi = TOPV + 0.30
for sx in (1, -1):
    ex.rod(f'Rail{sx}', mp(sx * RAIL_X, RAIL_U, v_lo), mp(sx * RAIL_X, RAIL_U, v_hi), 0.03, ex.steel)
    top = mp(sx * RAIL_X, RAIL_U, v_hi); low = mp(sx * RAIL_X, RAIL_U, v_lo)
    ex.box(f'RearPost{sx}', (top.x, top.y + 0.02, top.z / 2), (0.07, 0.07, top.z + 0.06))
    front = mp(0, PU, PV).y - 0.24
    ex.box(f'BaseRail{sx}', (top.x, (top.y + 0.1 + front) / 2, 0.03), (0.08, top.y + 0.1 - front, 0.06))
    for uu in (PU - 0.14, PU + 0.14):
        p = mp(sx * 0.2, uu, PV - 0.03); ex.rod(f'PlateLeg{sx}{round(uu * 100)}', p, (p.x, p.y - 0.02, 0.05), 0.022, ex.metal)
top = mp(0, RAIL_U, v_hi)
ex.box('RearTie', (0, top.y + 0.02, top.z + 0.0), (2 * RAIL_X + 0.07, 0.07, 0.07))
ex.box('BaseBackTie', (0, top.y + 0.06, 0.03), (2 * RAIL_X + 0.08, 0.08, 0.06))
ex.box('BaseFrontTie', (0, front + 0.04, 0.03), (2 * RAIL_X + 0.08, 0.08, 0.06))
ex.box('BaseMid', (0, mp(0, PU, PV - 0.03).y - 0.02, 0.03), (2 * RAIL_X + 0.08, 0.3, 0.06))
mbox('Footplate', (0, PU, PV - 0.015), (0.66, 0.50, 0.03), ex.dark, 0.2)
mbox('PlateRib', (0, PU, PV - 0.045), (0.5, 0.36, 0.03))

def pose(f):
    t = T(f)
    body(t)
    car.location = R * travel(t)
    rise = float(np.interp(t, TT, SWT)) - SW        # how far the cushion's top stands above its lowest
    seat.scale.z = (SEAT_T + rise) / SEAT_T; seat.location = sc + NS * rise / 2

handL = lambda: HC['L'] + R * travel(T(ex._f))
def at(pt):
    return lambda: pt() if callable(pt) else pt
_pose = pose
def pose(f):
    ex._f = f; _pose(f)
feet_pt = lambda: mp(0.1, PU, PV)
hips_pt = lambda: mp(0.12, BU + 0.08, SV + 0.03) + R * travel(T(ex._f))
shld_pt = lambda: mp(0.158 * H, BU + 0.08, SHP) + R * travel(T(ex._f))
ex.run(pose, N, camera=dict(az=34, el=18, lens=46, margin=1.06), stills=(0, 0.5, 1),
       shots=[('grip_out', 0.0, handL, (0.40, -0.12, 0.12)), ('grip_front', 0.0, handL, (-0.05, -0.38, 0.2)),
              ('grip_deep', 0.45, handL, (0.34, -0.26, 0.02)), ('shoulders', 0.45, shld_pt, (-0.22, -0.36, 0.16)), ('shoulders_back', 0.0, shld_pt, (0.16, 0.34, 0.30)),
              ('seat', 0.45, hips_pt, (0.62, 0.05, -0.05)), ('seat_long', 0.0, hips_pt, (0.62, 0.05, -0.05)),
              ('feet', 0.45, feet_pt, (0.55, 0.18, 0.2)), ('feet_long', 0.0, feet_pt, (0.5, -0.3, 0.35))])
