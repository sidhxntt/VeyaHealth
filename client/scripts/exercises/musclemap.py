# The muscle atlas: an écorché map for the CC0 figure, baked into its UV layout.
#
# Each muscle is a patch swept between two or more surface lines that run from its origin to its insertion. A line is a
# list of chart points: ('torso', z, deg), ('arm'|'fore'|'thigh'|'shin'|'neck', t, deg) or ('foot', t, deg). A chart
# point casts a ray from an axis out to the skin: the torso's vertical axis at height z, or a limb's axis at fraction t
# from its upper joint. deg runs round the axis: 0 front, 90 lateral (the side's outside), 180 back, -90 medial.
# Muscles are written for the left side (+X) and mirrored.
#
# The bake, per texel of the body's UVs (rest pose): which muscle it belongs to, where in it (u along the fibres,
# s across), how far from the next muscle. From those: height (bellies, the grooves between muscles, fibre lines),
# tendon (white aponeurosis), cavity (darkening in the grooves), and the muscle id map the highlight is cut from.
import bpy  # noqa: F401  (makes mathutils importable)
import numpy as np, json, sys, math, os
FIG = os.environ.get('FIG', '')
from mathutils import Vector
from mathutils.bvhtree import BVHTree
from scipy.spatial import cKDTree
from scipy import ndimage

W = '/home/claude/work/'
d = np.load(W + f'rest{FIG}.npz')
P, N, T = d['P'], d['N'], d['T']
J = {k[2:]: d[k] for k in d.files if k.startswith('J_')}
bvh = BVHTree.FromPolygons([Vector(p) for p in P], T.tolist())

# torso axis: centre of the body's depth at each height (|x| small)
_zs = np.linspace(0.8, 1.8, 101); _yc = []
for z in _zs:
    m = (np.abs(P[:, 0]) < 0.06) & (np.abs(P[:, 2] - z) < 0.025)
    _yc.append((P[m, 1].min() + P[m, 1].max()) / 2 if m.any() else 0.0)
_yc = ndimage.median_filter(np.array(_yc), 7, mode='nearest')

def jh(name): return J[name][0]

# Torso heights in the atlas are written on the male figure (1.91 m). Map them through the spine's joints so the
# same atlas lands in the same places on any figure (identity on the male).
_ZJ = ['upperleg02.L', 'root', 'spine04', 'spine03', 'spine02', 'spine01', 'neck01', 'head']
_ZM = [0.96, 1.044, 1.143, 1.209, 1.277, 1.426, 1.647, 1.751]
_ZF = [J[n][0][2] for n in _ZJ]
def zmap(z):
    if z <= _ZM[0]: return _ZF[0] + (z - _ZM[0]) * (_ZF[1] - _ZF[0]) / (_ZM[1] - _ZM[0])
    if z >= _ZM[-1]: return _ZF[-1] + (z - _ZM[-1]) * (_ZF[-1] - _ZF[-2]) / (_ZM[-1] - _ZM[-2])
    return float(np.interp(z, _ZM, _ZF))

SEG = {  # upper joint, lower joint (bone heads)
    'arm': ('upperarm01', 'lowerarm01'), 'fore': ('lowerarm01', 'wrist'),
    'thigh': ('upperleg02', 'lowerleg01'), 'shin': ('lowerleg01', 'foot'),
}

def frame(seg, side):
    if seg == 'neck':
        A, B = jh('neck01'), jh('head')
    else:
        a, b = SEG[seg]; A, B = jh(f'{a}.{side}'), jh(f'{b}.{side}')
    ax = (B - A) / np.linalg.norm(B - A)
    fr = np.array([0, -1.0, 0]); fr = fr - ax * fr.dot(ax); fr /= np.linalg.norm(fr)
    lat = np.cross(ax, fr); sx = 1 if side == 'L' else -1
    if lat[0] * sx < 0: lat = -lat
    if seg == 'neck': lat = np.array([sx, 0, 0.0]) - ax * ax[0] * sx; lat /= np.linalg.norm(lat)
    return A, B, ax, fr, lat

def ray(o, dr, maxd=0.6):
    hit = bvh.ray_cast(Vector(o), Vector(dr), maxd)
    if hit[0] is None: return None
    return np.array(hit[0]), np.array(hit[1])

def cast(cp, side):
    kind = cp[0]
    if kind == 'torso':
        _, z, deg = cp; deg = deg if side == 'L' else -deg; z = zmap(z)
        th = math.radians(deg)
        o = np.array([0, np.interp(z, _zs, _yc), z]); dr = np.array([math.sin(th), -math.cos(th), 0])
    elif kind == 'xyz':
        _, p, n = cp
        r = ray(p + n * 0.07, -n, 0.16)
        if r is None:
            loc, nrm, _, _ = bvh.find_nearest(Vector(p)); return np.array(loc), np.array(nrm)
        return r
    else:
        _, t, deg = cp
        A, B, ax, fr, lat = frame(kind, side)
        th = math.radians(deg)
        o = A + (B - A) * t; dr = math.cos(th) * fr + math.sin(th) * lat
    r = ray(o, dr)
    if r is None: raise ValueError(f'no hit for {cp} {side}')
    return r

def lerp_cp(a, b, f, pa, pb):
    """A point a fraction f between chart points a and b (pa, pb their cast results)."""
    if a[0] == b[0] and a[0] != 'xyz':
        return (a[0],) + tuple(x + (y - x) * f for x, y in zip(a[1:], b[1:]))
    p = pa[0] + (pb[0] - pa[0]) * f; n = pa[1] + (pb[1] - pa[1]) * f
    return ('xyz', p, n / (np.linalg.norm(n) + 1e-9))

def densify(line, side, n):
    """n chart points along a line, evenly by arc length (approximately)."""
    hits = [cast(c, side) for c in line]
    seg = [np.linalg.norm(hits[i + 1][0] - hits[i][0]) for i in range(len(line) - 1)]
    cum = np.concatenate([[0], np.cumsum(seg)]); L = cum[-1]
    out = []
    for k in range(n):
        x = L * k / (n - 1); i = min(np.searchsorted(cum, x, 'right') - 1, len(seg) - 1)
        f = (x - cum[i]) / max(seg[i], 1e-9)
        out.append(lerp_cp(line[i], line[i + 1], f, hits[i], hits[i + 1]))
    return out, L

MUSCLES = []
def M(name, lines, tendon=(0.0, 0.0), bulk=1.0, kind='muscle', fibre=1.0, bands=(), sides='LR', group=None, soft=1.0):
    MUSCLES.append(dict(name=name, lines=lines, tendon=tendon, bulk=bulk, kind=kind, fibre=fibre, bands=bands,
                        sides=sides, group=group or name, soft=soft))

import atlas  # noqa: E402  (the muscle definitions, kept apart from the machinery)
atlas.define(M, female=bool(FIG))

SPACING = 0.006
def sample_muscles():
    pts, nrm, ids, us, ss, meta = [], [], [], [], [], []
    for m in MUSCLES:
        for side in m['sides']:
            mid = len(meta); meta.append(dict(name=m['name'], side=side, group=m['group'], kind=m['kind'],
                                              tendon=m['tendon'], bulk=m['bulk'], fibre=m['fibre'], bands=list(m['bands']), soft=m['soft']))
            # lengths, to pick sample counts
            Ls = [densify(l, side, 6)[1] for l in m['lines']]
            nu = max(6, int(max(Ls) / SPACING) + 1)
            dens = [densify(l, side, nu)[0] for l in m['lines']]
            # width at the widest u, to pick samples across
            widths = []
            for k in range(0, nu, max(1, nu // 6)):
                hs = [cast(dl[k], side)[0] for dl in dens]
                widths.append(sum(np.linalg.norm(hs[i + 1] - hs[i]) for i in range(len(hs) - 1)))
            nl = len(dens) - 1
            ns_per = max(3, int(max(widths) / SPACING / nl) + 1)
            meta[-1]['width'] = float(max(widths)); meta[-1]['length'] = float(max(Ls))
            for k in range(nu):
                u = k / (nu - 1)
                for li in range(nl):
                    a, b = dens[li][k], dens[li + 1][k]
                    pa, pb = cast(a, side), cast(b, side)
                    for j in range(ns_per if li == nl - 1 else ns_per - 1):
                        f = j / (ns_per - 1)
                        cp = lerp_cp(a, b, f, pa, pb)
                        try: p, n = cast(cp, side)
                        except ValueError: continue
                        pts.append(p); nrm.append(n); ids.append(mid); us.append(u); ss.append((li + f) / nl)
    return (np.array(pts), np.array(nrm), np.array(ids), np.array(us), np.array(ss), meta)

def smoothstep(a, b, x):
    t = np.clip((x - a) / (b - a), 0, 1); return t * t * (3 - 2 * t)

def hash_noise(x, seed=0):
    """Smooth 1D value noise, vectorised."""
    i = np.floor(x); f = x - i
    def h(k): return np.modf(np.sin((k + seed * 17.13) * 127.1) * 43758.5453)[0] * 0.5 + 0.5
    return h(i) * (1 - f * f * (3 - 2 * f)) + h(i + 1) * (f * f * (3 - 2 * f))

def bake(res, out_prefix):
    r = np.load(W + f'raster_{res}{FIG}.npz'); pos, nrm, mask = r['pos'], r['nrm'], r['mask']
    S_p, S_n, S_id, S_u, S_s, meta = sample_muscles()
    print('samples', len(S_p), 'muscles', len(meta), flush=True)
    tree = cKDTree(S_p)
    idx = np.nonzero(mask.ravel())[0]
    X = pos.reshape(-1, 3)[idx]; XN = nrm.reshape(-1, 3)[idx]
    nm = len(meta)
    kind = np.array([m['kind'] for m in meta]); bulk = np.array([m['bulk'] for m in meta])
    t0 = np.array([m['tendon'][0] for m in meta]); t1 = np.array([m['tendon'][1] for m in meta])
    fib = np.array([m['fibre'] for m in meta]); width = np.array([m['width'] for m in meta])
    length = np.array([m['length'] for m in meta]); softv = np.array([m['soft'] for m in meta])
    H = np.zeros(len(X), np.float32); HM = np.zeros(len(X), np.float32); TEN = np.zeros(len(X), np.float32); CAV = np.zeros(len(X), np.float32)
    MID = np.full(len(X), 255, np.uint8); COV = np.zeros(len(X), np.float32)
    K = 16; CH = 400000
    for c0 in range(0, len(X), CH):
        x = X[c0:c0 + CH]; xn = XN[c0:c0 + CH]
        dist, nb = tree.query(x, K)
        # neighbours on the far side of a limb don't count
        agree = np.einsum('ikj,ij->ik', S_n[nb], xn)
        dist = dist + 0.08 * (agree < 0.25)
        o = np.argsort(dist, 1); dist = np.take_along_axis(dist, o, 1); nb = np.take_along_axis(nb, o, 1)
        nid = S_id[nb]
        m1 = nid[:, 0]; d1 = dist[:, 0]
        other = nid != m1[:, None]
        d2 = np.where(other.any(1), np.where(other, dist, 9).min(1), d1 + 0.03)
        m2 = np.where(other.any(1), nid[np.arange(len(nid)), np.argmax(other, 1)], m1)
        sg = np.minimum(softv[m1], softv[m2])   # a soft muscle softens every seam it touches
        same = ~other
        w = same / (dist + 0.002) ** 2
        u = (w * S_u[nb]).sum(1) / w.sum(1); s = (w * S_s[nb]).sum(1) / w.sum(1)
        cov = 1 - smoothstep(SPACING * 0.9, SPACING * 0.9 + 0.012, d1)
        e = (d2 - d1) / 2                      # distance to the boundary with the next muscle
        a0, a1 = t0[m1], t1[m1]
        # tendon zones at the ends, and whole tendon/fascia patches
        ten = np.maximum(1 - smoothstep(a0 - 0.03, a0 + 0.03, u) * (a0 > 0) - (a0 <= 0),
                         smoothstep(1 - a1 - 0.03, 1 - a1 + 0.03, u) * (a1 > 0))
        ten = np.clip(ten, 0, 1)
        ten = np.where(kind[m1] != 'muscle', 1.0, ten)
        # belly: rounded across, tapering into the tendons along
        along = smoothstep(a0 - 0.02, a0 + 0.25, u) * smoothstep(1 - a1 + 0.02, 1 - a1 - 0.25, u)
        along = np.where(a0 <= 0, smoothstep(-0.05, 0.22, u), along) if False else along
        acr = np.sin(np.pi * np.clip(s, 0, 1)) ** 0.9
        wid = np.clip(width[m1], 0.02, 0.25)
        belly = 0.0068 * bulk[m1] * (wid / 0.08) ** 0.5 * acr * (0.35 + 0.65 * along)
        belly = belly * (0.45 + 0.55 * softv[m1]) * (1 - 0.75 * ten) * (kind[m1] == 'muscle') + 0.0012 * bulk[m1] * (kind[m1] != 'muscle') * acr
        # grooves between muscles (narrow and deep where muscles meet, softer where a tendon sheet meets)
        gw = 0.0075
        groove = np.exp(-(e / (gw * (2 - sg))) ** 2) * sg
        gdepth = 0.0048
        # fibre lines along each muscle: s split into strands, wavy, broken up a little
        nstr = np.maximum(3, wid / 0.0085) * fib[m1]
        ss = s * nstr + 0.35 * (hash_noise(u * length[m1] * 22 + m1 * 3.1, 1) - 0.5)
        fl = np.abs(ss - np.round(ss))
        # strands come and go along their length, like the lines of a sculpted écorché
        str_amp = smoothstep(0.3, 0.7, hash_noise(u * length[m1] * 14 + np.round(ss) * 1.7, 2))
        fibre = np.exp(-(fl / 0.2) ** 2) * str_amp * softv[m1] * (1 - ten) * (kind[m1] == 'muscle') * smoothstep(0.0, 0.08, np.minimum(s, 1 - s))
        # tendinous bands across a muscle (rectus abdominis)
        band = np.zeros_like(u)
        for mi in np.unique(m1):
            for bu in meta[mi]['bands']:
                sel = m1 == mi
                band[sel] = np.maximum(band[sel], np.exp(-((u[sel] - bu) * length[mi] / 0.004) ** 2))
        H[c0:c0 + CH] = (belly - gdepth * groove - 0.003 * band) * cov
        HM[c0:c0 + CH] = -fibre * cov
        TEN[c0:c0 + CH] = np.maximum(ten * (1 - groove * 0.6), band * 0.9) * cov
        CAV[c0:c0 + CH] = np.clip(0.75 * sg * np.exp(-(e / (gw * 0.65)) ** 2) + 0.1 * fibre + 0.35 * band, 0, 1) * cov
        MID[c0:c0 + CH] = np.where(cov > 0.3, m1, 255)
        COV[c0:c0 + CH] = cov
        print('chunk', c0, flush=True)
    def full(v, fill=0):
        a = np.full(res * res, fill, v.dtype); a[idx] = v; return a.reshape(res, res)
    maps = dict(height=full(H), micro=full(HM), tendon=full(TEN), cavity=full(CAV), cover=full(COV))
    mid = full(MID, 255)
    # bleed past the UV island edges so filtering at seams doesn't pull in black
    di, (iy, ix) = ndimage.distance_transform_edt(~mask, return_indices=True)
    for k in maps: maps[k] = maps[k][iy, ix]
    mid = mid[iy, ix]
    # soften: round off every edge of the relief (about 4 mm), and the shading masks with it
    px = 2.0 * res / 4096
    # soft muscles get an extra smoothing of their whole area
    soft_ids = [i for i, m in enumerate(meta) if m['soft'] < 1]
    if soft_ids:
        sv = np.append(np.array([m['soft'] for m in meta], np.float32), 1.0)[np.minimum(mid, len(meta))]
        sm = np.clip(ndimage.gaussian_filter(1 - sv, 6 * px) / 0.65, 0, 1)   # 0.35 soft -> full smoothing
        for k, sig in (('height', 9), ('cavity', 6), ('tendon', 5)):
            maps[k] = maps[k] * (1 - sm) + ndimage.gaussian_filter(maps[k], sig * px) * sm
    maps['height'] = ndimage.gaussian_filter(maps['height'], 4.0 * px)
    maps['micro'] = ndimage.gaussian_filter(maps['micro'], 1.2 * px)
    maps['cavity'] = ndimage.gaussian_filter(maps['cavity'], 3.0 * px)
    maps['tendon'] = ndimage.gaussian_filter(maps['tendon'], 2.0 * px)
    hs = float(max(-maps['height'].min(), maps['height'].max()))
    np.savez_compressed(W + f'{out_prefix}.npz', **maps, mid=mid, hscale=hs)
    json.dump(dict(muscles=[dict(id=i, name=m['name'], side=m['side'], group=m['group']) for i, m in enumerate(meta)],
                   hscale=hs), open(W + f'{out_prefix}.json', 'w'), indent=1)
    from PIL import Image
    h16 = ((maps['height'] / hs * 0.5 + 0.5) * 65535).clip(0, 65535).astype(np.uint16)
    Image.fromarray(h16[::-1]).save(W + f'{out_prefix}_height.png')
    Image.fromarray(((maps['micro'] * 0.5 + 0.5) * 65535).clip(0, 65535).astype(np.uint16)[::-1]).save(W + f'{out_prefix}_micro.png')
    for k in ('tendon', 'cavity'):
        Image.fromarray((maps[k][::-1] * 255).clip(0, 255).astype(np.uint8)).save(W + f'{out_prefix}_{k}.png')
    Image.fromarray(mid[::-1]).save(W + f'{out_prefix}_id.png')
    print('baked', res, 'hscale', hs)
    return maps, mid, meta, (S_p, S_id)

if __name__ == '__main__':
    res = int(sys.argv[1]) if len(sys.argv) > 1 else 1024
    bake(res, f'muscles_{res}{FIG}')
