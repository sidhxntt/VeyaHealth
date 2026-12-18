# The digital-twin preview: simplified organs as point clusters inside Veya's figure, and the packed data file.
# Organs are made here from deformed ellipsoids and tubes (no outside anatomy data), placed from the figure's own
# rig landmarks and the width and depth of its skin at each height, so they sit inside either figure.
#   python3 organs.py male|female   ->  twin_<gender>.json (one record: packed points, normals, ids, organ list)
import sys, json, base64, math
import numpy as np
g = sys.argv[1]; BODY_DOTS = 15000
d = np.load(f'body_{g}.npz'); B = d['P'].astype(float); BN = d['Nrm'].astype(float)
L = json.load(open(f'landmarks_{g}.json'))
rng = np.random.default_rng(11)
H = B[:, 2].max()
zP = L['spine05'][0][2]; zN = L['neck01'][0][2]; T = zN - zP
xs = L['upperarm01.L'][0][0]
k = T / 0.595                      # size against the male torso the numbers below were worked out on

def slab(z, half=0.006):
    m = np.abs(B[:, 2] - z) < half
    ax = np.sort(np.abs(B[m, 0]))
    w = ax[-1]
    gaps = np.where(np.diff(ax) > 0.02)[0]          # the gap between the trunk and a hanging arm
    if len(gaps): w = ax[gaps[0]]
    w = min(w, xs + 0.03)
    mm = m & (np.abs(B[:, 0]) <= w)
    return w, B[mm, 1].min(), B[mm, 1].max()
zs = np.linspace(zP - 0.06, zN + 0.02, 60); tab = np.array([slab(z) for z in zs])
def W(t): return float(np.interp(zP + t * T, zs, tab[:, 0]))
def Y(t):
    z = zP + t * T; a = float(np.interp(z, zs, tab[:, 1])); b = float(np.interp(z, zs, tab[:, 2]))
    return (a + b) / 2, (b - a) / 2          # centre and half-depth; the front is -y
def Z(t): return zP + t * T

def thin(P, target, *more):
    """Evenly spaced points: from many random candidates, keeps about `target` of them with no two closer than a
    set distance (dart throwing on a grid), so the dots sit like a regular weave and not in clumps and gaps.
    Returns the kept points and the same rows of any other arrays given."""
    from scipy.spatial import cKDTree
    span = P.max(0) - P.min(0); r = 0.9 * math.sqrt(max(span[0] * span[1], span[1] * span[2], span[0] * span[2]) / target)
    order = rng.permutation(len(P)); keep = None
    for _ in range(7):
        tree = cKDTree(P); alive = np.ones(len(P), bool); keep = []
        for i in order:
            if not alive[i]: continue
            keep.append(i); alive[tree.query_ball_point(P[i], r)] = False
        if abs(len(keep) - target) < 0.04 * target: break
        r *= math.sqrt(len(keep) / target)
    keep = np.array(keep)
    return (P[keep],) + tuple(m[keep] for m in more) if more else P[keep]

def ball(n, shell=1.0):
    """Candidates on the unit sphere (the organs are drawn as their surfaces): eight times what will be kept."""
    v = rng.normal(size=(n * 8, 3)); v /= np.linalg.norm(v, axis=1)[:, None]
    return v
def roty(p, deg):
    a = math.radians(deg); c, s = math.cos(a), math.sin(a)
    return np.stack([p[:, 0] * c + p[:, 2] * s, p[:, 1], -p[:, 0] * s + p[:, 2] * c], 1)
def tube(path, radius, n, wobble=0.0, waves=0.0):
    """Candidates on the wall of a tube round a path (m x 3), and the way each faces."""
    seg = np.linalg.norm(np.diff(path, axis=0), axis=1); cum = np.concatenate([[0], np.cumsum(seg)])
    s = rng.random(n) * cum[-1]; i = np.clip(np.searchsorted(cum, s) - 1, 0, len(seg) - 1)
    f = ((s - cum[i]) / seg[i])[:, None]; c = path[i] * (1 - f) + path[i + 1] * f
    tan = (path[i + 1] - path[i]) / seg[i][:, None]
    ref = np.where(np.abs(tan[:, [2]]) < 0.9, np.array([[0, 0, 1.0]]), np.array([[1.0, 0, 0]]))
    u = np.cross(tan, ref); u /= np.linalg.norm(u, axis=1)[:, None]; v = np.cross(tan, u)
    a = rng.random(n) * 2 * math.pi
    r = np.full(n, radius)
    if waves: r = r * (1 + wobble * np.sin(s / cum[-1] * waves * 2 * math.pi))
    out = u * np.cos(a)[:, None] + v * np.sin(a)[:, None]
    return c + out * r[:, None], out
def smooth(pts, n=240):
    """A rounded path through a few points (Catmull-Rom)."""
    p = np.array(pts, float); p = np.vstack([p[0], p, p[-1]]); out = []
    for i in range(1, len(p) - 2):
        for t in np.linspace(0, 1, n // (len(p) - 3), endpoint=False):
            out.append(0.5 * ((2 * p[i]) + (-p[i - 1] + p[i + 1]) * t + (2 * p[i - 1] - 5 * p[i] + 4 * p[i + 1] - p[i + 2]) * t * t
                              + (-p[i - 1] + 3 * p[i] - 3 * p[i + 1] + p[i + 2]) * t ** 3))
    return np.array(out + [p[-2]])

organs = []          # (name, points, the way each point faces)
def part(local, radii, centre, target, turn=0):
    """One piece of an organ: candidates on a deformed unit sphere, sized, turned and placed, thinned to an even
    `target` dots. Each dot faces away from the piece's middle."""
    p = local * np.asarray(radii, float)
    if turn: p = roty(p, turn)
    p = thin(p, target); n = p / np.linalg.norm(p, axis=1)[:, None]
    return p + np.asarray(centre, float), n
def organ(name, *parts):
    organs.append((name, np.vstack([a for a, _ in parts]), np.vstack([b for _, b in parts])))

# Brain: two hemispheres with folds, and the cerebellum under the back of them
hb, ht = np.array(L['head'][0]), np.array(L['head'][1]); hl = ht[2] - hb[2]; hk = hl / 0.166
zc = hb[2] + 0.60 * hl
m = np.abs(B[:, 2] - zc) < 0.012; yc = (B[m, 1].min() + B[m, 1].max()) / 2 + 0.006
p = ball(6000)
fold = np.sin(11 * p[:, 0] + 3 * np.sin(9 * p[:, 2] + 2)) * np.sin(10 * p[:, 1] + 3 * np.sin(8 * p[:, 0])) + 0.6 * np.sin(13 * p[:, 2] + 4 * p[:, 1])
p = p[(fold > 0.05) & (np.abs(p[:, 0]) > 0.05)]                                                  # the folds, and the gap between the halves
p[:, 2] = np.where(p[:, 2] < -0.45, -0.45 + (p[:, 2] + 0.45) * 0.45, p[:, 2])                   # a flatter underside
organ('Brain', part(p, np.array([0.064, 0.082, 0.060]) * hk, [0, yc, zc], 760),
      part(ball(200), np.array([0.044, 0.028, 0.021]) * hk, [0, yc + 0.047 * hk, zc - 0.047 * hk], 120))
# Thyroid: two lobes and the bridge between them, low on the front of the neck
zt = (L['clavicle.L'][1][2] + L['jaw'][1][2]) / 2            # between the collarbones and the chin
m = np.abs(B[:, 2] - zt) < 0.012; yf = B[m & (np.abs(B[:, 0]) < 0.03), 1].min() + 0.016
organ('Thyroid', *[part(ball(100), np.array([0.010, 0.008, 0.021]) * k, [sx * 0.017 * k, yf + 0.004, zt], 52) for sx in (-1, 1)],
      part(ball(60), np.array([0.011, 0.005, 0.006]) * k, [0, yf, zt - 0.008 * k], 18))
# Lungs: taller than wide, narrowing to the top, flat towards the middle; the left one makes room for the heart
Wc = min(0.74 * W(0.72), 0.27 * T); cy, cd = Y(0.76); lungs = []        # the rib cage, not the muscle over it
for sx in (-1, 1):
    p = ball(600)
    top = np.clip(p[:, 2], 0, 1); p[:, 0] *= 1 - 0.42 * top ** 1.4; p[:, 1] *= 1 - 0.35 * top ** 1.4
    p[:, 2] = np.where(p[:, 2] < -0.6, -0.6 + (p[:, 2] + 0.6) * 0.45, p[:, 2])                   # the base sits on the diaphragm
    inner = p[:, 0] * sx < 0; p[inner, 0] *= 0.62
    if sx > 0:                                                                                     # the notch for the heart
        notch = inner & (p[:, 2] < 0.05) & (p[:, 1] < 0.3)
        p[notch, 0] += 0.42 * (1 - np.abs(p[notch, 2] + 0.35) / 0.6).clip(0, 1)
    lungs.append(part(p, [0.37 * Wc, 0.50 * cd, 0.20 * T], [sx * 0.56 * Wc, cy + 0.06 * cd, Z(0.775)], 430))
organ('Lungs', *lungs)
# Heart: left of the middle, pointing down and to the left
p = ball(500); low = np.clip(-p[:, 2], 0, 1); p[:, 0] *= 1 - 0.5 * low; p[:, 1] *= 1 - 0.45 * low
organ('Heart', part(p, np.array([0.046, 0.038, 0.058]) * k, [0.13 * Wc, cy - 0.22 * cd, Z(0.70)], 340, turn=-32))
# Liver: a wedge under the right lung, thick on the right and thinning across the middle
Wa = min(0.80 * W(0.52), 0.25 * T); ay, ad = Y(0.52)
p = ball(700); taper = 1 - 0.55 * (p[:, 0] + 1) / 2; p[:, 2] *= taper; p[:, 1] *= 0.6 + 0.4 * taper
p[:, 2] += 0.28 * p[:, 0]
organ('Liver', part(p, [0.64 * Wa, 0.60 * ad, 0.105 * T], [-0.30 * Wa, ay - 0.08 * ad, Z(0.555)], 520))
# Stomach: a curved bag on the left, narrowing towards the middle at its lower end
p = ball(450); low = np.clip(-p[:, 2], 0, 1); p[:, 0] *= 1 - 0.5 * low; p[:, 1] *= 1 - 0.45 * low
p[:, 0] -= 0.55 * low ** 2
organ('Stomach', part(p, np.array([0.045, 0.036, 0.068]) * k, [0.44 * Wa, ay - 0.12 * ad, Z(0.505)], 300, turn=22))
# Pancreas: a thin strip behind the stomach, its tail rising to the left
p = ball(220); p[:, 2] += 0.9 * p[:, 0]; p[:, 1] *= 1 - 0.3 * (p[:, 0] + 1) / 2; p[:, 2] *= 1 - 0.25 * (p[:, 0] + 1) / 2
organ('Pancreas', part(p, [0.40 * Wa, 0.012 * k, 0.016 * k], [0.16 * Wa, ay + 0.18 * ad, Z(0.455)], 120))
# Kidneys: two beans against the back, the right one a little lower
ky, kd = Y(0.42); kid = []
for sx in (-1, 1):
    p = ball(240); p[:, 0] += -sx * 0.55 * (p[:, 2] ** 2 - 0.35)       # the ends curl towards the middle
    kid.append(part(p, np.array([0.024, 0.021, 0.050]) * k, [sx * 0.50 * Wa, ky + 0.42 * kd, Z(0.43 if sx > 0 else 0.415)], 150))
organ('Kidneys', *kid)
# Gut: the large intestine as a frame (up the right, across, down the left, in to the middle), the small one coiled inside
Wl = 0.80 * min(W(0.15), W(0.30)); gy, gd = Y(0.25)
colon = smooth([(-0.60 * Wl, gy - 0.05 * gd, Z(0.12)), (-0.66 * Wl, gy + 0.05 * gd, Z(0.26)), (-0.64 * Wl, gy - 0.05 * gd, Z(0.385)),
                (-0.30 * Wl, gy - 0.30 * gd, Z(0.36)), (0.0, gy - 0.36 * gd, Z(0.335)), (0.32 * Wl, gy - 0.30 * gd, Z(0.37)),
                (0.66 * Wl, gy - 0.05 * gd, Z(0.405)), (0.68 * Wl, gy + 0.08 * gd, Z(0.27)), (0.62 * Wl, gy, Z(0.14)),
                (0.34 * Wl, gy + 0.10 * gd, Z(0.075)), (0.08 * Wl, gy + 0.22 * gd, Z(0.05)), (0.0, gy + 0.30 * gd, Z(0.0))])
rows = 6; s = np.linspace(0, 1, 500)
coil = np.stack([0.40 * Wl * np.sin(math.pi * rows * s) * (1 - 0.25 * s),
                 gy - 0.12 * gd + 0.20 * gd * np.sin(2 * math.pi * rows * s * 0.5 + 1.0),
                 Z(0.315) - (Z(0.315) - Z(0.13)) * s], 1)
a, an = tube(colon, 0.021 * k, 9000, wobble=0.16, waves=34); a, an = thin(a, 760, an)
c, cn = tube(coil, 0.0125 * k, 9000); c, cn = thin(c, 700, cn)
organs.append(('Gut', np.vstack([a, c]), np.vstack([an, cn])))

# Eyes: the two eyeballs, where the rig keeps them
organ('Eyes', *[part(ball(60), np.full(3, 0.0125 * hk), L['eye.' + sd][0], 34) for sd in ('L', 'R')])
# Nose and throat: the airway from behind the nose down the back of the mouth to the top of the windpipe
ey, ez = L['eye.L'][0][1], L['eye.L'][0][2]
air = smooth([(0, ey + 0.012, ez - 0.030 * hk), (0, ey + 0.040, ez - 0.045 * hk), (0, ey + 0.066, ez - 0.075 * hk), (0, yf + 0.030, zt + 0.050 * k), (0, yf + 0.022, zt + 0.026 * k)])
a2, an2 = tube(air, 0.0095 * hk, 4000); a2, an2 = thin(a2, 110, an2)
organs.append(('Nose & throat', a2, an2))
# Bladder, low and to the front; behind it the womb with an ovary each side (her figure), or under it the prostate (his)
by, bd = Y(0.04)
organ('Bladder', part(ball(120), np.array([0.030, 0.026, 0.026]) * k, [0, by - 0.36 * bd, Z(0.035)], 90))
if g == 'female':
    p = ball(160); low = np.clip(-p[:, 2], 0, 1); p[:, 0] *= 1 - 0.5 * low; p[:, 1] *= 1 - 0.4 * low      # a pear, narrow end down
    organ('Womb & ovaries', part(p, np.array([0.024, 0.019, 0.034]) * k, [0, by + 0.02 * bd, Z(0.085)], 110),
          *[part(ball(50), np.array([0.013, 0.010, 0.010]) * k, [sx * 0.052 * k, by + 0.04 * bd, Z(0.115)], 30) for sx in (-1, 1)])
else:
    organ('Prostate', part(ball(70), np.array([0.017, 0.015, 0.014]) * k, [0, by - 0.20 * bd, Z(-0.035)], 46))
# Joints: a ball of dots inside each one, as big as the limb allows there; the neck and the lower back as the spine's own column
from scipy.spatial import cKDTree
skin = cKDTree(B)
def joint(name, bones, share=0.72, n=70):
    ps = []
    for b in bones:
        c = np.array(L[b][0]); r = share * float(np.mean(skin.query(c, 40)[0]))
        ps.append(part(ball(90), np.full(3, r), c, n))
    organ(name, *ps)
def column(name, pts, radius, n):
    path = smooth(pts, 60); a3, an3 = tube(path, radius, 3000); a3, an3 = thin(a3, n, an3); organs.append((name, a3, an3))
def back_of(z, inset):          # just inside the skin of the back at this height
    m = (np.abs(B[:, 2] - z) < 0.008) & (np.abs(B[:, 0]) < 0.03); return B[m, 1].max() - inset
nk0, nk1 = zN - 0.01, hb[2] + 0.01
column('Neck', [(0, back_of(z, 0.034 * k), z) for z in np.linspace(nk0, nk1, 4)], 0.013 * k, 80)
joint('Shoulders', ['upperarm01.L', 'upperarm01.R'], n=80)
column('Lower back', [(0, back_of(z, 0.040 * k), z) for z in np.linspace(Z(0.02), Z(0.36), 5)], 0.017 * k, 150)
joint('Wrists', ['wrist.L', 'wrist.R'], n=44)
joint('Knees', ['lowerleg01.L', 'lowerleg01.R'], n=90)
joint('Ankles', ['foot.L', 'foot.R'], n=56)

# every organ point should be inside the skin: its height's width and depth
for name, p, _ in organs:
    if name not in ('Lungs', 'Heart', 'Liver', 'Stomach', 'Pancreas', 'Kidneys', 'Gut', 'Bladder', 'Womb & ovaries', 'Prostate', 'Lower back'): continue
    t = (p[:, 2] - zP) / T; w = np.interp(p[:, 2], zs, tab[:, 0]); y0 = np.interp(p[:, 2], zs, tab[:, 1]); y1 = np.interp(p[:, 2], zs, tab[:, 2])
    out = (np.abs(p[:, 0]) > w - 0.008) | (p[:, 1] < y0 + 0.008) | (p[:, 1] > y1 - 0.008)
    print('%-9s %5d pts, outside or within 8 mm of the skin: %4d  x %.3f..%.3f t %.2f..%.2f' % (name, len(p), out.sum(), p[:, 0].min(), p[:, 0].max(), t.min(), t.max()))

# pack: the page's axes are x right, y up, z towards the viewer, origin at mid height; int16 at 30000 a metre
def page(p): return np.stack([p[:, 0], p[:, 2] - H / 2, -p[:, 1]], 1)
IDS = {'Brain': 1, 'Eyes': 2, 'Nose & throat': 3, 'Thyroid': 4, 'Lungs': 5, 'Heart': 6, 'Liver': 7, 'Stomach': 8, 'Pancreas': 9,
       'Kidneys': 10, 'Gut': 11, 'Bladder': 12, 'Womb & ovaries': 13, 'Prostate': 14, 'Neck': 15, 'Shoulders': 16, 'Lower back': 17,
       'Wrists': 18, 'Knees': 19, 'Ankles': 20}          # the same numbers as TwinPart in the app; 0 is the skin
PAIRED = {'Eyes', 'Lungs', 'Kidneys', 'Shoulders', 'Wrists', 'Knees', 'Ankles'}
turn = lambda v: np.stack([v[:, 0], v[:, 2], -v[:, 1]], 1)
B, BN = thin(B, BODY_DOTS, BN)                 # the skin: evenly spaced dots
pos = [page(B)]; nrm = [turn(BN)]; ids = [np.zeros(len(B), 'uint8')]; meta = []
def spot(q):
    c = (q.min(0) + q.max(0)) / 2; return [round(float(v), 4) for v in c] + [round(float(np.linalg.norm(q.max(0) - q.min(0)) / 2), 4)]
for name, p, pn in sorted(organs, key=lambda o: IDS[o[0]]):
    q = page(p); pos.append(q); nrm.append(turn(pn)); ids.append(np.full(len(q), IDS[name], 'uint8'))
    spots = [spot(q[q[:, 0] < 0]), spot(q[q[:, 0] >= 0])] if name in PAIRED else [spot(q)]      # one each side for the paired ones
    meta.append({'id': IDS[name], 'name': name, 'spots': spots, 'points': len(q)})
pos = np.vstack(pos); nrm = np.vstack(nrm); ids = np.concatenate(ids)
rnd = rng.integers(0, 256, len(pos)).astype('uint8')
P16 = np.round(pos * 30000).astype('<i2'); N8 = np.round(nrm * 127).astype('i1')
b64 = lambda a: base64.b64encode(a.tobytes()).decode()
rec = {'gender': g, 'count': int(len(pos)), 'body': int(len(B)), 'height': round(float(H), 4), 'scale': 30000,
       'pos': b64(P16), 'nrm': b64(N8), 'info': b64(np.stack([ids, rnd], 1)), 'organs': meta}
open(f'twin_{g}.json', 'w').write('[\n' + json.dumps(rec) + '\n]\n')
# The app's file (TwinCloud reads it), little-endian: "VTW1", count, skin count, height (m), number of parts; then for
# each part its id, number of spots, and each spot's x y z radius (m); then every dot's position (3 x int16, 30000 a
# metre, origin at mid height, y up, z towards the viewer), the way it faces (3 x int8), its part and a random byte.
import struct
out = b'VTW1' + struct.pack('<IIfI', len(pos), len(B), H, len(meta))
for o in meta:
    out += struct.pack('<BB', o['id'], len(o['spots']))
    for sp in o['spots']: out += struct.pack('<4f', *sp)
out += P16.tobytes() + N8.tobytes() + ids.tobytes() + rnd.tobytes()
open(f'twin-{g}.bin', 'wb').write(out)
np.savez(f'all_{g}.npz', pos=pos, ids=ids)
print(g, 'points', len(pos), 'json KB', len(json.dumps(rec)) // 1024, 'bin KB', len(out) // 1024, [(o['name'], o['points']) for o in meta])
