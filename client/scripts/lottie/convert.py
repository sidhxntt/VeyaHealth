"""SVG (CSS-animated) -> Lottie JSON.

Animation values come from Chrome (extract.js): per element CTM, opacity and
stroke-dashoffset at every frame. This script turns the static SVG structure into
Lottie layers and bakes those samples into reduced linear keyframes.

usage: python3 convert.py <svg> <extract.json> <out.json> [--scale 2.5]
"""
import base64, hashlib, io, json, math, re, sys
import xml.etree.ElementTree as ET
from PIL import Image, ImageFilter

SVGNS = '{http://www.w3.org/2000/svg}'
FORMAT = 'png' if '--png' in sys.argv else 'webp'
XLINK = '{http://www.w3.org/1999/xlink}href'
LEAVES = {'image', 'use', 'rect', 'circle', 'ellipse', 'path', 'line', 'polygon', 'polyline'}
SKIP = {'defs', 'style', 'mask', 'filter', 'linearGradient', 'radialGradient', 'pattern', 'title', 'desc', 'clipPath', 'symbol', 'metadata'}


def tag(e):
    return e.tag.split('}')[-1]


# ---------------------------------------------------------------- matrices
def mmul(m, n):
    a, b, c, d, e, f = m
    A, B, C, D, E, F = n
    return [a * A + c * B, b * A + d * B, a * C + c * D, b * C + d * D, a * E + c * F + e, b * E + d * F + f]


def minv(m):
    a, b, c, d, e, f = m
    det = a * d - b * c
    if abs(det) < 1e-12:
        return None
    return [d / det, -b / det, -c / det, a / det, (c * f - d * e) / det, (b * e - a * f) / det]


def T(x, y):
    return [1, 0, 0, 1, x, y]


def S(x, y):
    return [x, 0, 0, y, 0, 0]


def parse_transform(s):
    m = [1, 0, 0, 1, 0, 0]
    if not s:
        return m
    for name, args in re.findall(r'(\w+)\s*\(([^)]*)\)', s):
        v = [float(x) for x in re.split(r'[\s,]+', args.strip()) if x]
        if name == 'translate':
            n = T(v[0], v[1] if len(v) > 1 else 0)
        elif name == 'scale':
            n = S(v[0], v[1] if len(v) > 1 else v[0])
        elif name == 'rotate':
            r = math.radians(v[0])
            n = [math.cos(r), math.sin(r), -math.sin(r), math.cos(r), 0, 0]
            if len(v) == 3:
                n = mmul(mmul(T(v[1], v[2]), n), T(-v[1], -v[2]))
        elif name == 'matrix':
            n = v
        elif name == 'skewX':
            n = [1, 0, math.tan(math.radians(v[0])), 1, 0, 0]
        elif name == 'skewY':
            n = [1, math.tan(math.radians(v[0])), 0, 1, 0, 0]
        else:
            continue
        m = mmul(m, n)
    return m


def decompose(m):
    """World matrix -> Lottie (px, py, sx%, sy%, rot deg, skew deg), anchor at 0."""
    a, b, c, d, e, f = m
    sx = math.hypot(a, b)
    if sx < 1e-9:
        # Degenerate (scale 0): keep a vanishing scale so the layer disappears.
        return [e, f, 0.0, 0.0, 0.0, 0.0]
    th = math.atan2(b, a)
    cs, sn = math.cos(th), math.sin(th)
    # R(-th) * [[a c],[b d]] = [[sx u],[0 sy]]
    u = cs * c + sn * d
    sy = -sn * c + cs * d
    k = u / sy if abs(sy) > 1e-9 else 0.0
    return [e, f, sx * 100, sy * 100, math.degrees(th), -math.degrees(math.atan(k))]


# ---------------------------------------------------------------- colours
def parse_color(s):
    if not s or s in ('none', 'transparent'):
        return None
    s = s.strip()
    m = re.match(r'rgba?\(([^)]*)\)', s)
    if m:
        p = [float(x) for x in m.group(1).replace('/', ',').split(',')]
        return [p[0] / 255, p[1] / 255, p[2] / 255, p[3] if len(p) > 3 else 1.0]
    if s.startswith('#'):
        h = s[1:]
        if len(h) == 3:
            h = ''.join(ch * 2 for ch in h)
        return [int(h[0:2], 16) / 255, int(h[2:4], 16) / 255, int(h[4:6], 16) / 255, 1.0]
    named = {'white': '#ffffff', 'black': '#000000'}
    if s in named:
        return parse_color(named[s])
    return None


def url_id(s):
    m = re.search(r'url\(\s*["\']?#([^"\')]+)', s or '')
    return m.group(1) if m else None


# ---------------------------------------------------------------- paths
def path_to_subpaths(d):
    """Returns list of (points, closed) where points is list of cubic segments
    [(p0, c1, c2, p1), ...]."""
    toks = re.findall(r'[MmLlHhVvCcSsQqTtAaZz]|[-+]?(?:\d*\.\d+|\d+\.?)(?:[eE][-+]?\d+)?', d)
    i = 0
    subs = []
    cur = None
    x = y = 0.0
    sx = sy = 0.0
    last_c = None
    last_q = None
    cmd = None

    def num():
        nonlocal i
        v = float(toks[i])
        i += 1
        return v

    def line(x0, y0, x1, y1):
        return ((x0, y0), (x0 + (x1 - x0) / 3, y0 + (y1 - y0) / 3), (x0 + 2 * (x1 - x0) / 3, y0 + 2 * (y1 - y0) / 3), (x1, y1))

    while i < len(toks):
        t = toks[i]
        if re.match(r'[A-Za-z]', t):
            cmd = t
            i += 1
            if cmd in 'Zz':
                if cur is not None:
                    if cur['segs'] and (abs(x - sx) > 1e-6 or abs(y - sy) > 1e-6):
                        cur['segs'].append(line(x, y, sx, sy))
                    cur['closed'] = True
                    subs.append(cur)
                    cur = None
                x, y = sx, sy
                last_c = last_q = None
                continue
        rel = cmd.islower()
        C = cmd.upper()
        if C == 'M':
            nx, ny = num(), num()
            if rel:
                nx += x; ny += y
            if cur is not None:
                subs.append(cur)
            cur = {'start': (nx, ny), 'segs': [], 'closed': False}
            x, y = sx, sy = nx, ny
            cmd = 'l' if rel else 'L'
            last_c = last_q = None
            continue
        if cur is None:
            cur = {'start': (x, y), 'segs': [], 'closed': False}
            sx, sy = x, y
        if C == 'L':
            nx, ny = num(), num()
            if rel:
                nx += x; ny += y
            cur['segs'].append(line(x, y, nx, ny)); x, y = nx, ny; last_c = last_q = None
        elif C == 'H':
            nx = num() + (x if rel else 0)
            cur['segs'].append(line(x, y, nx, y)); x = nx; last_c = last_q = None
        elif C == 'V':
            ny = num() + (y if rel else 0)
            cur['segs'].append(line(x, y, x, ny)); y = ny; last_c = last_q = None
        elif C == 'C':
            v = [num() for _ in range(6)]
            if rel:
                v = [v[0] + x, v[1] + y, v[2] + x, v[3] + y, v[4] + x, v[5] + y]
            cur['segs'].append(((x, y), (v[0], v[1]), (v[2], v[3]), (v[4], v[5])))
            last_c = (v[2], v[3]); last_q = None; x, y = v[4], v[5]
        elif C == 'S':
            v = [num() for _ in range(4)]
            if rel:
                v = [v[0] + x, v[1] + y, v[2] + x, v[3] + y]
            c1 = (2 * x - last_c[0], 2 * y - last_c[1]) if last_c else (x, y)
            cur['segs'].append(((x, y), c1, (v[0], v[1]), (v[2], v[3])))
            last_c = (v[0], v[1]); last_q = None; x, y = v[2], v[3]
        elif C in 'QT':
            if C == 'Q':
                v = [num() for _ in range(4)]
                if rel:
                    v = [v[0] + x, v[1] + y, v[2] + x, v[3] + y]
                q = (v[0], v[1]); end = (v[2], v[3])
            else:
                v = [num(), num()]
                if rel:
                    v = [v[0] + x, v[1] + y]
                q = (2 * x - last_q[0], 2 * y - last_q[1]) if last_q else (x, y)
                end = (v[0], v[1])
            c1 = (x + 2 / 3 * (q[0] - x), y + 2 / 3 * (q[1] - y))
            c2 = (end[0] + 2 / 3 * (q[0] - end[0]), end[1] + 2 / 3 * (q[1] - end[1]))
            cur['segs'].append(((x, y), c1, c2, end))
            last_q = q; last_c = None; x, y = end
        elif C == 'A':
            rx, ry, rot, laf, sf, nx, ny = num(), num(), num(), num(), num(), num(), num()
            if rel:
                nx += x; ny += y
            cur['segs'].extend(arc_to_cubic(x, y, rx, ry, rot, int(laf), int(sf), nx, ny))
            x, y = nx, ny; last_c = last_q = None
        else:
            raise ValueError('path cmd ' + cmd)
    if cur is not None:
        subs.append(cur)
    return [s for s in subs if s['segs']]


def arc_to_cubic(x1, y1, rx, ry, phi, fa, fs, x2, y2):
    if rx == 0 or ry == 0:
        return [((x1, y1), (x1, y1), (x2, y2), (x2, y2))]
    rx, ry = abs(rx), abs(ry)
    p = math.radians(phi)
    cp, sp = math.cos(p), math.sin(p)
    dx, dy = (x1 - x2) / 2, (y1 - y2) / 2
    x1p, y1p = cp * dx + sp * dy, -sp * dx + cp * dy
    lam = x1p ** 2 / rx ** 2 + y1p ** 2 / ry ** 2
    if lam > 1:
        rx *= math.sqrt(lam); ry *= math.sqrt(lam)
    num = rx ** 2 * ry ** 2 - rx ** 2 * y1p ** 2 - ry ** 2 * x1p ** 2
    den = rx ** 2 * y1p ** 2 + ry ** 2 * x1p ** 2
    co = math.sqrt(max(0, num / den)) * (-1 if fa == fs else 1)
    cxp, cyp = co * rx * y1p / ry, -co * ry * x1p / rx
    cx = cp * cxp - sp * cyp + (x1 + x2) / 2
    cy = sp * cxp + cp * cyp + (y1 + y2) / 2

    def ang(ux, uy, vx, vy):
        a = math.atan2(ux * vy - uy * vx, ux * vx + uy * vy)
        return a

    t1 = ang(1, 0, (x1p - cxp) / rx, (y1p - cyp) / ry)
    dt = ang((x1p - cxp) / rx, (y1p - cyp) / ry, (-x1p - cxp) / rx, (-y1p - cyp) / ry)
    if not fs and dt > 0:
        dt -= 2 * math.pi
    elif fs and dt < 0:
        dt += 2 * math.pi
    n = max(1, int(math.ceil(abs(dt) / (math.pi / 2) - 1e-9)))
    out = []
    step = dt / n
    k = 4 / 3 * math.tan(step / 4)

    def pt(t):
        return (cx + rx * math.cos(t) * cp - ry * math.sin(t) * sp, cy + rx * math.cos(t) * sp + ry * math.sin(t) * cp)

    def dpt(t):
        return (-rx * math.sin(t) * cp - ry * math.cos(t) * sp, -rx * math.sin(t) * sp + ry * math.cos(t) * cp)

    for j in range(n):
        a0, a1 = t1 + j * step, t1 + (j + 1) * step
        p0, p1 = pt(a0), pt(a1)
        d0, d1 = dpt(a0), dpt(a1)
        out.append((p0, (p0[0] + k * d0[0], p0[1] + k * d0[1]), (p1[0] - k * d1[0], p1[1] - k * d1[1]), p1))
    return out


def ellipse_subpath(cx, cy, rx, ry):
    # Same start point and direction as SVG: (cx+rx, cy), clockwise on screen.
    k = 0.5522847498
    pts = [(cx + rx, cy), (cx, cy + ry), (cx - rx, cy), (cx, cy - ry)]
    tan = [(0, ry), (-rx, 0), (0, -ry), (rx, 0)]
    segs = []
    for j in range(4):
        p0, p1 = pts[j], pts[(j + 1) % 4]
        t0, t1 = tan[j], tan[(j + 1) % 4]
        segs.append((p0, (p0[0] + k * t0[0], p0[1] + k * t0[1]), (p1[0] - k * t1[0], p1[1] - k * t1[1]), p1))
    return [{'start': pts[0], 'segs': segs, 'closed': True}]


def rect_subpath(x, y, w, h, rx=0, ry=0):
    if rx or ry:
        rx = rx or ry; ry = ry or rx
        rx = min(rx, w / 2); ry = min(ry, h / 2)
        d = (f'M{x+rx},{y} H{x+w-rx} A{rx},{ry} 0 0 1 {x+w},{y+ry} V{y+h-ry} A{rx},{ry} 0 0 1 {x+w-rx},{y+h} '
             f'H{x+rx} A{rx},{ry} 0 0 1 {x},{y+h-ry} V{y+ry} A{rx},{ry} 0 0 1 {x+rx},{y} Z')
        return path_to_subpaths(d)
    return path_to_subpaths(f'M{x},{y} H{x+w} V{y+h} H{x} Z')


def subpath_to_lottie(sp, xf=None):
    def P(p):
        if xf:
            return xf(p)
        return p
    segs = sp['segs']
    v, ii, oo = [], [], []
    n = len(segs)
    closed = sp['closed']
    # Vertex j = start of segment j; for open paths add final end vertex.
    for j, (p0, c1, c2, p1) in enumerate(segs):
        q0 = P(p0)
        prev_c2 = P(segs[j - 1][2]) if (j > 0 or closed) else q0
        v.append(list(q0))
        oo.append([P(c1)[0] - q0[0], P(c1)[1] - q0[1]])
        ii.append([prev_c2[0] - q0[0], prev_c2[1] - q0[1]] if (j > 0 or closed) else [0, 0])
    if not closed:
        p0, c1, c2, p1 = segs[-1]
        q1 = P(p1)
        v.append(list(q1)); oo.append([0, 0]); ii.append([P(c2)[0] - q1[0], P(c2)[1] - q1[1]])
    r = lambda a: [[round(x, 3), round(y, 3)] for x, y in a]
    return {'ty': 'sh', 'ks': {'a': 0, 'k': {'i': r(ii), 'o': r(oo), 'v': r(v), 'c': closed}}}


# ---------------------------------------------------------------- keyframes
def reduce_series(vals, tol):
    """vals: list of floats. Returns list of kept indices (linear interpolation)."""
    n = len(vals)
    keep = [0]
    a = 0
    while a < n - 1:
        b = a + 1
        best = b
        while b < n:
            ok = True
            va, vb = vals[a], vals[b]
            for k in range(a + 1, b):
                t = (k - a) / (b - a)
                if abs(va + (vb - va) * t - vals[k]) > tol:
                    ok = False
                    break
            if not ok:
                break
            best = b
            b += 1
        keep.append(best)
        a = best
    return keep


def prop(vals, tol, dims=None, wrap=None, places=3):
    """vals: list of scalar or list values per frame -> Lottie property dict."""
    if dims is None:
        series = [vals]
    else:
        series = [[v[k] for v in vals] for k in range(dims)]
    if all(max(s) - min(s) <= tol for s in series):
        v0 = vals[0]
        if dims is None:
            return {'a': 0, 'k': round(v0, places)}
        return {'a': 0, 'k': [round(x, places) for x in v0]}
    keep = set()
    for s in series:
        keep.update(reduce_series(s, tol))
    keep = sorted(keep)
    kfs = []
    for j, idx in enumerate(keep):
        v = vals[idx]
        sv = [round(v, places)] if dims is None else [round(x, places) for x in v]
        kf = {'t': idx, 's': sv}
        if j < len(keep) - 1:
            kf['i'] = {'x': [1], 'y': [1]}
            kf['o'] = {'x': [0], 'y': [0]}
        kfs.append(kf)
    return {'a': 1, 'k': kfs}


def unwrap(deg):
    out = []
    off = 0
    for j, v in enumerate(deg):
        if j:
            while v + off - out[-1] > 180:
                off -= 360
            while v + off - out[-1] < -180:
                off += 360
        out.append(v + off)
    return out


def transform_ks(mats, ops):
    dec = [decompose(m) for m in mats]
    # Keep scale sign continuity: if a frame flips both, prefer the rotation.
    px = [d[0] for d in dec]
    py = [d[1] for d in dec]
    sc = [[d[2], d[3], 100] for d in dec]
    rot = unwrap([d[4] for d in dec])
    sk = [d[5] for d in dec]
    return {
        'o': prop([o * 100 for o in ops], 0.8, places=1),
        'r': prop(rot, 0.2, places=2),
        'p': {'s': True, 'x': prop(px, 0.12, places=2), 'y': prop(py, 0.12, places=2)},
        'a': {'a': 0, 'k': [0, 0, 0]},
        's': prop(sc, 0.25, dims=3, places=2),
        'sk': prop(sk, 0.2, places=2),
        'sa': {'a': 0, 'k': 0},
    }


# ---------------------------------------------------------------- converter
class Converter:
    def __init__(self, svg_path, ex_path, scale=2.5):
        self.tree = ET.parse(svg_path)
        self.root = self.tree.getroot()
        self.els = list(self.root.iter())
        self.parent = {c: p for p in self.els for c in p}
        self.index = {id(e): i for i, e in enumerate(self.els)}
        self.ids = {e.get('id'): e for e in self.els if e.get('id')}
        self.ex = json.load(open(ex_path))
        assert self.ex['count'] == len(self.els), (self.ex['count'], len(self.els))
        self.frames = self.ex['frames'] + 1
        self.fps = self.ex['fps']
        vb = [float(v) for v in re.split(r'[\s,]+', self.root.get('viewBox').strip())]
        self.W, self.H = vb[2], vb[3]
        # getCTM() maps to the viewport, so the comp uses the outer width/height.
        if re.match(r'^[\d.]+$', self.root.get('width') or '') and re.match(r'^[\d.]+$', self.root.get('height') or ''):
            self.W, self.H = float(self.root.get('width')), float(self.root.get('height'))
        self.scale = scale
        self.assets = []
        self.img_cache = {}
        self.comp_n = 0

    # -- data access
    def per(self, e):
        return self.ex['per'][str(self.index[id(e)])]

    def style(self, e):
        return self.ex['styles'][str(self.index[id(e)])]

    def ctms(self, e):
        out = []
        for m in self.per(e)['m']:
            out.append(m if m else [1, 0, 0, 1, 0, 0])
        return out

    def op_chain(self, e, stop=None):
        """Product of computed opacity of e and its ancestors (up to, not including, stop)."""
        res = [1.0] * self.frames
        n = e
        while n is not None and n is not stop:
            if tag(n) in SKIP:
                break
            if str(self.index[id(n)]) in self.ex['per']:
                o = self.per(n)['o']
                res = [a * b for a, b in zip(res, o)]
            n = self.parent.get(n)
        return res

    def attr(self, e, name, default=None):
        v = e.get(name)
        if v is None:
            st = e.get('style') or ''
            m = re.search(r'(?:^|;)\s*' + re.escape(name) + r'\s*:\s*([^;]+)', st)
            if m:
                v = m.group(1).strip()
        return default if v is None else v

    def num(self, e, name, default=0.0):
        v = self.attr(e, name)
        if v is None:
            return default
        return float(re.sub(r'px$', '', v))

    # -- images
    def image_data(self, e):
        href = e.get(XLINK) or e.get('href')
        if href.startswith('#'):
            return self.image_data(self.ids[href[1:]])
        m = re.match(r'data:image/[a-z+]+;base64,(.*)', href, re.S)
        return base64.b64decode(m.group(1))

    def image_asset(self, raw, target_w, shadow=None):
        key = hashlib.md5(raw).hexdigest() + f'_{target_w}_{shadow}'
        if key in self.img_cache:
            return self.img_cache[key]
        im = Image.open(io.BytesIO(raw)).convert('RGBA')
        pw, ph = im.size
        tw = max(4, min(pw, int(math.ceil(target_w))))
        if tw < pw:
            im = im.resize((tw, max(1, round(ph * tw / pw))), Image.LANCZOS)
        pad = 0
        if shadow:
            sigma_px, alpha = shadow
            sigma = sigma_px * im.size[0] / pw
            pad = int(math.ceil(sigma * 3)) + 1
            a = im.getchannel('A')
            canvas = Image.new('L', (im.size[0] + 2 * pad, im.size[1] + 2 * pad), 0)
            canvas.paste(a, (pad, pad))
            canvas = canvas.filter(ImageFilter.GaussianBlur(sigma))
            canvas = canvas.point(lambda v: int(v * alpha))
            im = Image.new('RGBA', canvas.size, (0, 0, 0, 0))
            im.putalpha(canvas)
        buf = io.BytesIO()
        if FORMAT == 'png':
            im.save(buf, 'PNG', optimize=True)
        else:
            im.save(buf, 'WEBP', quality=86, method=6)
        aid = f'img_{len(self.assets)}'
        self.assets.append({'id': aid, 'w': im.size[0], 'h': im.size[1], 'u': '', 'p': f'data:image/{FORMAT};base64,' + base64.b64encode(buf.getvalue()).decode(), 'e': 1})
        res = (aid, im.size[0], im.size[1], pad, pw, ph)
        self.img_cache[key] = res
        return res

    # -- tree walk -> drawables (paint order, bottom first)
    def walk(self, e, in_mask=False):
        t = tag(e)
        if t in SKIP:
            return []
        st = self.style(e) if str(self.index[id(e)]) in self.ex['styles'] else None
        if st and (st['disp'] == 'none'):
            return []
        mask_id = url_id(e.get('mask') or self.attr(e, 'mask'))
        if mask_id and not in_mask:
            content = self.walk_plain(e)
            return [{'kind': 'matte', 'content': content, 'mask': self.ids[mask_id], 'host': e}]
        filt_id = url_id(e.get('filter'))
        if filt_id and t not in LEAVES:
            f = self.ids[filt_id]
            content = self.walk_plain(e)
            if f.find(SVGNS + 'feOffset') is not None:
                return [{'kind': 'shadow', 'content': content, 'host': e, 'filter': f}] + content
            return content
        return self.walk_plain(e, in_mask)

    def walk_plain(self, e, in_mask=False):
        t = tag(e)
        if t in LEAVES:
            return [{'kind': 'leaf', 'el': e}]
        out = []
        for c in e:
            out.extend(self.walk(c, in_mask))
        return out

    # -- layers
    def leaf_world(self, e, host=None):
        ctm = self.ctms(e)
        if host is not None:
            hc = self.ctms(host)
            ctm = [mmul(h, c) for h, c in zip(hc, ctm)]
        return ctm

    def base_layer(self, ty, name, mats, ops):
        return {'ddd': 0, 'ty': ty, 'nm': name, 'sr': 1, 'ks': transform_ks(mats, ops), 'ao': 0,
                'ip': 0, 'op': self.frames - 1, 'st': 0, 'bm': 0}

    def world_scale(self, mats):
        return max(math.sqrt(abs(m[0] * m[3] - m[1] * m[2])) for m in mats) or 1

    def image_layer(self, e, mats, ops, shadow=None, name='image'):
        """e: <image>, <use> of image. mats: user-space world matrices for e's coordinates."""
        if tag(e) == 'use':
            ref = self.ids[(e.get(XLINK) or e.get('href'))[1:]]
            x = self.num(e, 'x') + self.num(ref, 'x')
            y = self.num(e, 'y') + self.num(ref, 'y')
            w, h = self.num(ref, 'width'), self.num(ref, 'height')
            raw = self.image_data(ref)
        else:
            x, y, w, h = self.num(e, 'x'), self.num(e, 'y'), self.num(e, 'width'), self.num(e, 'height')
            raw = self.image_data(e)
        return self.image_layer_raw(raw, x, y, w, h, mats, ops, shadow, name)

    def image_layer_raw(self, raw, x, y, w, h, mats, ops, shadow=None, name='image'):
        sc = self.world_scale(mats)
        target = w * sc * self.scale * (0.5 if shadow else 1)
        sh = None
        if shadow:
            sigma_world, alpha = shadow
            # sigma in native image pixels
            pw0 = Image.open(io.BytesIO(raw)).size[0]
            sh = (sigma_world / (sc * w / pw0), alpha)
        aid, aw, ah, pad, pw, ph = self.image_asset(raw, target, sh)
        inner_w = aw - 2 * pad
        inner_h = ah - 2 * pad
        sx, sy = w / inner_w, h / inner_h
        local = mmul(T(x - pad * sx, y - pad * sy), S(sx, sy))
        lm = [mmul(m, local) for m in mats]
        L = self.base_layer(2, name, lm, ops)
        L['refId'] = aid
        return L

    def gradient(self, gid, bbox):
        g = self.ids[gid]
        stops = []
        for s in g.iter(SVGNS + 'stop'):
            off = s.get('offset', '0')
            off = float(off[:-1]) / 100 if off.endswith('%') else float(off)
            col = parse_color(self.attr(s, 'stop-color', '#000')) or [0, 0, 0, 1]
            stops.append((off, col, float(self.attr(s, 'stop-opacity', '1'))))
        return g, stops

    def gradient_item(self, gid, alpha_scale=1.0):
        g, stops = self.gradient(gid, None)
        n = len(stops)
        k = []
        for off, col, so in stops:
            k += [round(off, 4), round(col[0], 4), round(col[1], 4), round(col[2], 4)]
        for off, col, so in stops:
            k += [round(off, 4), round(so * alpha_scale, 4)]
        unit_bbox = (g.get('gradientUnits') or 'objectBoundingBox') == 'objectBoundingBox'
        if tag(g) == 'linearGradient':
            pt = lambda a, d: float(a[:-1]) / 100 if a and a.endswith('%') else float(a if a is not None else d)
            s = [pt(g.get('x1'), 0), pt(g.get('y1'), 0)]
            e = [pt(g.get('x2'), 1), pt(g.get('y2'), 0)]
            t = 1
        else:
            pt = lambda a, d: float(a[:-1]) / 100 if a and a.endswith('%') else float(a if a is not None else d)
            cx, cy, r = pt(g.get('cx'), .5), pt(g.get('cy'), .5), pt(g.get('r'), .5)
            s, e, t = [cx, cy], [cx + r, cy], 2
        item = {'ty': 'gf', 'o': {'a': 0, 'k': 100}, 'r': 1, 'bm': 0, 'g': {'p': n, 'k': {'a': 0, 'k': k}},
                's': {'a': 0, 'k': s}, 'e': {'a': 0, 'k': e}, 't': t, 'h': {'a': 0, 'k': 0}, 'a': {'a': 0, 'k': 0}, 'nm': 'gf'}
        return item, unit_bbox

    def geometry(self, e):
        t = tag(e)
        if t == 'rect':
            x, y, w, h = self.num(e, 'x'), self.num(e, 'y'), self.num(e, 'width'), self.num(e, 'height')
            rx, ry = self.num(e, 'rx'), self.num(e, 'ry')
            return rect_subpath(x, y, w, h, rx, ry), (x, y, w, h)
        if t == 'circle':
            cx, cy, r = self.num(e, 'cx'), self.num(e, 'cy'), self.num(e, 'r')
            return ellipse_subpath(cx, cy, r, r), (cx - r, cy - r, 2 * r, 2 * r)
        if t == 'ellipse':
            cx, cy, rx, ry = self.num(e, 'cx'), self.num(e, 'cy'), self.num(e, 'rx'), self.num(e, 'ry')
            return ellipse_subpath(cx, cy, rx, ry), (cx - rx, cy - ry, 2 * rx, 2 * ry)
        if t == 'line':
            x1, y1, x2, y2 = self.num(e, 'x1'), self.num(e, 'y1'), self.num(e, 'x2'), self.num(e, 'y2')
            return path_to_subpaths(f'M{x1},{y1} L{x2},{y2}'), None
        if t in ('polygon', 'polyline'):
            pts = re.findall(r'[-+]?(?:\d*\.\d+|\d+\.?)(?:[eE][-+]?\d+)?', e.get('points'))
            d = 'M' + ' L'.join(f'{pts[k]},{pts[k+1]}' for k in range(0, len(pts), 2)) + (' Z' if t == 'polygon' else '')
            return path_to_subpaths(d), None
        if t == 'path':
            sps = path_to_subpaths(e.get('d'))
            xs = [p[0] for sp in sps for seg in sp['segs'] for p in seg]
            ys = [p[1] for sp in sps for seg in sp['segs'] for p in seg]
            return sps, (min(xs), min(ys), max(xs) - min(xs), max(ys) - min(ys))
        raise ValueError(t)

    def shape_layer(self, e, mats, ops, as_matte=False, invert_color=False):
        st = self.style(e)
        sps, bbox = self.geometry(e)
        items = []
        groups = []
        fill_raw = st['fill']
        stroke_raw = st['stroke']
        filt_id = url_id(e.get('filter'))
        blur = None
        if filt_id:
            gb = self.ids[filt_id].find(SVGNS + 'feGaussianBlur')
            if gb is not None:
                blur = float(gb.get('stdDeviation'))
        gid = url_id(fill_raw)
        if gid and tag(self.ids[gid]) == 'pattern':
            return self.pattern_layer(e, self.ids[gid], bbox, mats, ops)
        # --- fill
        if gid:
            gitem, unit = self.gradient_item(gid, st['fo'])
            if unit and bbox:
                bx, by, bw, bh = bbox
                xf = lambda p: ((p[0] - bx) / bw if bw else 0, (p[1] - by) / bh if bh else 0)
                shp = [subpath_to_lottie(sp, xf) for sp in sps]
                tr = {'ty': 'tr', 'p': {'a': 0, 'k': [bx, by]}, 'a': {'a': 0, 'k': [0, 0]}, 's': {'a': 0, 'k': [bw * 100, bh * 100]},
                      'r': {'a': 0, 'k': 0}, 'o': {'a': 0, 'k': 100}, 'sk': {'a': 0, 'k': 0}, 'sa': {'a': 0, 'k': 0}, 'nm': 'tr'}
                groups.append({'ty': 'gr', 'it': shp + [gitem, tr], 'nm': 'grad'})
            else:
                groups.append({'ty': 'gr', 'it': [subpath_to_lottie(sp) for sp in sps] + [gitem, self.ident_tr()], 'nm': 'grad'})
        else:
            col = parse_color(fill_raw)
            if col:
                if invert_color:
                    col = [1, 1, 1, col[3]]
                alpha = col[3] * st['fo']
                if blur and tag(e) == 'circle':
                    groups.append(self.blurred_circle(e, col, alpha, blur))
                else:
                    groups.append({'ty': 'gr', 'it': [subpath_to_lottie(sp) for sp in sps] + [
                        {'ty': 'fl', 'c': {'a': 0, 'k': col[:3] + [1]}, 'o': {'a': 0, 'k': round(alpha * 100, 2)}, 'r': 2 if st['fr'] == 'evenodd' else 1, 'bm': 0, 'nm': 'fl'},
                        self.ident_tr()], 'nm': 'fill'})
        # --- stroke
        scol = parse_color(stroke_raw)
        if scol and st['sw'] > 0:
            alpha = scol[3] * st['so']
            lc = {'butt': 1, 'round': 2, 'square': 3}.get(st['lc'], 1)
            lj = {'miter': 1, 'round': 2, 'bevel': 3}.get(st['lj'], 1)
            it = [subpath_to_lottie(sp) for sp in sps]
            path_len = e.get('pathLength')
            da = [float(v) for v in re.findall(r'[\d.]+', st['da'])] if st['da'] not in ('none', '') else []
            trim = None
            if da and path_len:
                trim = self.trim_from_dash(e, da, float(path_len))
            strokes = []
            if blur:
                strokes.append((st['sw'] + 2.2 * blur, alpha * 0.35))
                strokes.append((st['sw'], alpha * 0.8))
            else:
                strokes.append((st['sw'], alpha))
            if trim:
                it.append(trim)
            for w, a in strokes:
                sitem = {'ty': 'st', 'c': {'a': 0, 'k': scol[:3] + [1]}, 'o': {'a': 0, 'k': round(a * 100, 2)}, 'w': {'a': 0, 'k': w},
                         'lc': lc, 'lj': lj, 'ml': 4, 'bm': 0, 'nm': 'st'}
                if da and not path_len:
                    sitem['d'] = [{'n': 'd', 'nm': 'dash', 'v': {'a': 0, 'k': da[0]}},
                                  {'n': 'g', 'nm': 'gap', 'v': {'a': 0, 'k': da[1] if len(da) > 1 else da[0]}},
                                  {'n': 'o', 'nm': 'offset', 'v': {'a': 0, 'k': 0}}]
                it.append(sitem)
            it.append(self.ident_tr())
            groups.append({'ty': 'gr', 'it': it, 'nm': 'stroke'})
        if not groups:
            return None
        L = self.base_layer(4, tag(e), mats, ops)
        L['shapes'] = list(reversed(groups))  # Lottie: first item draws on top
        return L

    def ident_tr(self):
        return {'ty': 'tr', 'p': {'a': 0, 'k': [0, 0]}, 'a': {'a': 0, 'k': [0, 0]}, 's': {'a': 0, 'k': [100, 100]},
                'r': {'a': 0, 'k': 0}, 'o': {'a': 0, 'k': 100}, 'sk': {'a': 0, 'k': 0}, 'sa': {'a': 0, 'k': 0}, 'nm': 'tr'}

    def blurred_circle(self, e, col, alpha, sigma):
        cx, cy, r = self.num(e, 'cx'), self.num(e, 'cy'), self.num(e, 'r')
        R = r + 2.6 * sigma
        Phi = lambda z: 0.5 * (1 + math.erf(z / math.sqrt(2)))
        ds = sorted(set([0, max(0, r - 1.6 * sigma), max(0, r - 0.6 * sigma), r, r + 0.7 * sigma, r + 1.5 * sigma, R]))
        k = []
        for d in ds:
            k += [round(d / R, 4)] + [round(c, 4) for c in col[:3]]
        for d in ds:
            # 2D blurred disc: slight correction so small discs don't stay fully opaque
            peak = Phi(r / sigma) - Phi(-r / sigma) if r < 2 * sigma else 1
            k += [round(d / R, 4), round(alpha * Phi((r - d) / sigma) * (peak if d == 0 else 1), 4)]
        gf = {'ty': 'gf', 'o': {'a': 0, 'k': 100}, 'r': 1, 'bm': 0, 'g': {'p': len(ds), 'k': {'a': 0, 'k': k}},
              's': {'a': 0, 'k': [cx, cy]}, 'e': {'a': 0, 'k': [cx + R, cy]}, 't': 2, 'h': {'a': 0, 'k': 0}, 'a': {'a': 0, 'k': 0}, 'nm': 'blur'}
        return {'ty': 'gr', 'it': [subpath_to_lottie(sp) for sp in ellipse_subpath(cx, cy, R, R)] + [gf, self.ident_tr()], 'nm': 'blurred'}

    def trim_from_dash(self, e, da, L):
        D = da[0]
        G = da[1] if len(da) > 1 else da[0]
        P = D + G
        ss, ee = [], []
        for off in self.per(e)['d']:
            best = (0, 0)
            # dashes start at k*P - off
            kmin = math.floor((0 + off - D) / P) - 1
            for k in range(kmin, kmin + 4):
                a = k * P - off
                b = a + D
                a2, b2 = max(a, 0), min(b, L)
                if b2 - a2 > best[1] - best[0]:
                    best = (a2, b2)
            ss.append(best[0] / L * 100)
            ee.append(best[1] / L * 100)
        return {'ty': 'tm', 's': prop(ss, 0.05), 'e': prop(ee, 0.05), 'o': {'a': 0, 'k': 0}, 'm': 1, 'nm': 'trim'}

    def pattern_layer(self, e, pat, bbox, mats, ops):
        bx, by, bw, bh = bbox
        use = pat.find(SVGNS + 'use')
        ref = self.ids[(use.get(XLINK) or use.get('href'))[1:]]
        pt = parse_transform(use.get('transform'))
        unit = (pat.get('patternContentUnits') == 'objectBoundingBox')
        base = mmul(T(bx, by), S(bw, bh)) if unit else [1, 0, 0, 1, 0, 0]
        local = mmul(base, pt)
        lm = [mmul(m, local) for m in mats]
        raw = self.image_data(ref)
        return self.image_layer_raw(raw, self.num(ref, 'x'), self.num(ref, 'y'), self.num(ref, 'width'), self.num(ref, 'height'), lm, ops, name='pattern')

    def blend_of(self, e):
        n = e
        while n is not None and tag(n) not in SKIP:
            k = str(self.index[id(n)])
            if k in self.ex['styles'] and self.ex['styles'][k]['bm'] == 'multiply':
                return 1
            n = self.parent.get(n)
        return 0

    def leaf_layers(self, e, host=None, opstop=None, shadow=None, as_matte=False, invert_color=False):
        res = self._leaf_layers(e, host, opstop, shadow, as_matte, invert_color)
        if not shadow:
            for L in res:
                L['bm'] = self.blend_of(e)
        return res

    def _leaf_layers(self, e, host=None, opstop=None, shadow=None, as_matte=False, invert_color=False):
        mats = self.leaf_world(e, host)
        ops = self.op_chain(e, opstop)
        if host is not None:
            pass
        t = tag(e)
        if all(o < 0.002 for o in ops):
            return []
        if t == 'image' or (t == 'use' and tag(self.ids[(e.get(XLINK) or e.get('href'))[1:]]) == 'image'):
            return [self.image_layer(e, mats, ops, shadow=shadow, name=(e.get('class') or t))]
        if t == 'use':
            return []
        if shadow:
            return []
        L = self.shape_layer(e, mats, ops, as_matte, invert_color)
        if L:
            L['nm'] = e.get('class') or t
        return [L] if L else []

    def layers_for(self, drawables, host=None, opstop=None, invert_color=False):
        """Returns Lottie layers, top first."""
        out = []
        for d in drawables:
            if d['kind'] == 'leaf':
                out.extend(self.leaf_layers(d['el'], host, opstop, invert_color=invert_color))
            elif d['kind'] == 'shadow':
                f = d['filter']
                hc = self.ctms(d['host'])[0]
                dy = float(f.find(SVGNS + 'feOffset').get('dy', '0'))
                dx = float(f.find(SVGNS + 'feOffset').get('dx', '0'))
                sd = float(f.find(SVGNS + 'feGaussianBlur').get('stdDeviation'))
                cm = [x for x in f.findall(SVGNS + 'feColorMatrix') if x.get('in') != 'SourceAlpha']
                alpha = float(cm[-1].get('values').split()[-2]) if cm else 0.25
                off = (hc[0] * dx + hc[2] * dy, hc[1] * dx + hc[3] * dy)
                hs = math.sqrt(abs(hc[0] * hc[3] - hc[1] * hc[2]))
                for c in d['content']:
                    if c['kind'] != 'leaf':
                        continue
                    e = c['el']
                    t = tag(e)
                    if t not in ('image', 'use'):
                        continue
                    mats = [mmul(T(*off), m) for m in self.leaf_world(e, host)]
                    ops = self.op_chain(e, opstop)
                    out.append(self.image_layer(e, mats, ops, shadow=(sd * hs, alpha), name='shadow'))
            elif d['kind'] == 'matte':
                out.extend(self.matte_layers(d, host, opstop))
        return out

    def precomp(self, layers, name):
        self.comp_n += 1
        cid = f'comp_{self.comp_n}'
        # Reverse back to top-first order is already done by caller.
        for k, L in enumerate(layers):
            L['ind'] = k + 1
        self.assets.append({'id': cid, 'nm': name, 'layers': layers})
        ident = [[1, 0, 0, 1, 0, 0]] * self.frames
        P = self.base_layer(0, name, ident, [1.0] * self.frames)
        P['refId'] = cid
        P['w'] = int(round(self.W))
        P['h'] = int(round(self.H))
        return P

    def matte_layers(self, d, host, opstop):
        content = self.layers_for(list(reversed(d['content'])), host, opstop)
        content = list(content)
        if not content:
            return []
        mask = d['mask']
        hostel = d['host']
        mtype = 'alpha' if ('alpha' in (mask.get('mask-type') or '') or 'mask-type:alpha' in (mask.get('style') or '').replace(' ', '')) else 'luminance'
        mdraw = []
        for c in mask:
            mdraw.extend(self.walk(c, in_mask=True))
        inverted = False
        if mtype == 'luminance' and mdraw:
            first = mdraw[0]['el'] if mdraw[0]['kind'] == 'leaf' else None
            fc = parse_color(self.style(first)['fill']) if first is not None else None
            if first is not None and tag(first) == 'rect' and fc and fc[:3] == [1, 1, 1] \
                    and self.num(first, 'width') >= self.num(mask, 'width', 1e9) * 0.99:
                inverted = True
                mdraw = mdraw[1:]
        # Mask contents live in the masked element's user space.
        mlayers = []
        for c in reversed(mdraw):
            if c['kind'] != 'leaf':
                continue
            e = c['el']
            mats = [mmul(h, m) for h, m in zip(self.ctms(hostel), self.ctms(e))]
            ops = self.op_chain(e, mask)
            t = tag(e)
            if t in ('image', 'use'):
                mlayers.append(self.image_layer(e, mats, ops, name='matte'))
            else:
                L = self.shape_layer(e, mats, ops, True, invert_color=inverted)
                if L:
                    mlayers.append(L)
        if not mlayers:
            return content
        matte = mlayers[0] if len(mlayers) == 1 else self.precomp(mlayers, 'matte')
        body = content[0] if len(content) == 1 else self.precomp(content, 'masked')
        matte['td'] = 1
        body['tt'] = 2 if inverted else 1
        return [matte, body]

    def convert(self, name):
        drawables = self.walk(self.root)
        layers = self.layers_for(list(reversed(drawables)))
        for k, L in enumerate(layers):
            L['ind'] = k + 1
        return {'v': '5.7.4', 'fr': self.fps, 'ip': 0, 'op': self.frames - 1, 'w': int(round(self.W)), 'h': int(round(self.H)),
                'nm': name, 'ddd': 0, 'assets': self.assets, 'layers': layers, 'markers': []}


if __name__ == '__main__':
    svg, ex, out = sys.argv[1:4]
    scale = 2.5
    if '--scale' in sys.argv:
        scale = float(sys.argv[sys.argv.index('--scale') + 1])
    c = Converter(svg, ex, scale)
    data = c.convert(out.split('/')[-1].replace('.json', ''))
    s = json.dumps(data, separators=(',', ':'))
    open(out, 'w').write(s)
    print(out, f'{len(s)/1024:.0f} KB', 'layers', len(data['layers']), 'assets', len(data['assets']))
