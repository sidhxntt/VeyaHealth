# Precise hands. A grip is solved once against the real skin of the hand: the handle (a cylinder) is seated against
# the palm, then each finger joint closes until its skin touches the handle, and the thumb wraps from the other side
# until it meets the handle or the fingers. The result is stored in the hand's own frame, so every frame of an
# exercise re-uses it exactly: the hand is put on the handle (position and full orientation), never the reverse.
#
#   h = Hand(rig, body, 'L');  g = h.solve(radius=0.015)        # once, in the rest pose
#   err = h.hold(g, C, A, palm, arm)                             # each frame: handle centre C, axis A (pinky ->
#                                                                # index), the way the palm faces, arm = IK callback
#   C, A = h.handle(g)                                           # or: where a free handle (dumbbell) sits in the hand
import bpy, math, numpy as np
from mathutils import Vector, Matrix, Quaternion
from scipy.spatial import cKDTree
import rigkit as rk

FINGERS = (2, 3, 4, 5)

class Hand:
    def __init__(self, rig, body, side):
        self.rig, self.body, self.side = rig, body, side
        self.s = -1 if side == 'L' else 1            # palm normal = s * (lat x fwd)
        vg = {g.index: g.name for g in body.vertex_groups}
        dom = {}
        for v in body.data.vertices:
            gs = sorted(v.groups, key=lambda g: -g.weight)
            if gs: dom.setdefault(vg[gs[0].group], []).append(v.index)
        self.dom = {k[:-2]: np.array(v) for k, v in dom.items() if k.endswith('.' + side)}

    # ---- measuring ----
    def verts(self, names):
        return np.concatenate([self.dom.get(n, np.zeros(0, int)) for n in names]).astype(int)

    def skin(self):
        dg = bpy.context.evaluated_depsgraph_get(); ev = self.body.evaluated_get(dg); me = ev.to_mesh()
        co = np.empty(len(me.vertices) * 3); me.vertices.foreach_get('co', co); ev.to_mesh_clear()
        return co.reshape(-1, 3)

    def frame(self):
        """The hand's frame: origin at the wrist joint; columns lat (pinky -> index), fwd (to the fingers), lat x fwd."""
        h = lambda n: rk.head(self.rig, f'{n}.{self.side}')
        o = h('wrist'); k2 = h('finger2-1'); k5 = h('finger5-1'); k3 = h('finger3-1')
        lat = (k2 - k5).normalized(); fwd = k3 - o; fwd = (fwd - lat * fwd.dot(lat)).normalized()
        return o, Matrix((lat, fwd, lat.cross(fwd))).transposed()

    # ---- solving a grip ----
    def solve(self, radius, tilt=8.0, u_off=None, axial=0.0, half_len=0.2, squeeze=0.0012,
              thumb='wrap', thumb_dir=(0.45, 0.08, 0.89), max_curl=(80, 110, 85), log=None):
        """radius: the handle's. tilt: degrees the handle runs diagonally across the palm (pinky end nearer the
        wrist). u_off: metres forward of the knuckle line. thumb: 'wrap' (round the handle) or 'along' (beside the
        index finger, as on a rope or when pressing)."""
        rig, S = self.rig, self.side
        # the handle lies in the crease of the palm, behind the knuckles, so the fingers can hook round it
        if u_off is None: u_off = -(radius + 0.012) * math.tan(math.radians(31))
        o, B = self.frame(); lat, fwd, n = (Vector(B.col[i]) for i in range(3)); palm = n * self.s
        # fingers side by side (the rest pose has them spread)
        for f in FINGERS:
            for seg in (1, 2, 3):
                nm = f'finger{f}-{seg}.{S}'; d = rk.axis(rig, nm); rk.aim(rig, nm, d - lat * d.dot(lat))
        # thumb swung round in front of the palm
        td = thumb_dir
        rk.aim(rig, f'finger1-1.{S}', lat * td[0] + fwd * td[1] + palm * td[2])
        # the handle, seated against the palm
        t = math.radians(tilt)
        a = (lat * math.cos(t) + fwd * math.sin(t)).normalized(); an = np.array(a)
        k2 = rk.head(rig, f'finger2-1.{S}'); k5 = rk.head(rig, f'finger5-1.{S}')
        p0 = (k2 + k5) / 2 + fwd * u_off + lat * axial

        def gap(c, idx, P):
            X = P[idx] - np.array(c); tt = X @ an; m = np.abs(tt) <= half_len
            if not m.any(): return 9.0
            return float(np.linalg.norm(X[m] - np.outer(tt[m], an), axis=1).min()) - radius

        P = self.skin()
        palm_idx = self.verts(['metacarpal1', 'metacarpal2', 'metacarpal3', 'metacarpal4', 'finger1-1', 'wrist'] +
                              [f'finger{f}-1' for f in FINGERS])
        s = 0.08
        while s > 0 and gap(p0 + palm * (s - 0.0005), palm_idx, P) >= -squeeze: s -= 0.0005
        c = p0 + palm * s
        flex = fwd.cross(palm); ax = a if a.dot(flex) > 0 else -a

        def chain_close(names, axes, test, maxdeg, rates, step=2.0):
            """Close a chain of joints as far as it goes with the skin never inside anything: first all together
            (in the hand's natural proportions), then each joint on its own, tip first, twice round."""
            pbs = [rig.pose.bones[nm] for nm in names]
            base = [pb.matrix_basis.copy() for pb in pbs]
            ang = [0.0] * len(names)
            def put(angles):
                for pb, mb in zip(pbs, base): pb.matrix_basis = mb.copy()
                rk.upd()
                for nm, axv, dg in zip(names, axes, angles):
                    if dg: rk.rotate_about(rig, nm, axv, math.radians(dg))
            def ok(angles):
                put(angles); return test(self.skin())
            if not ok(ang):
                # starts pressed in: open the whole chain until it clears
                for k in range(1, 30):
                    trial = [-step * k * r for r in rates]
                    if ok(trial): ang = trial; break
            # knuckle first, then the middle joint, then the tip: each stops when any part of the chain touches,
            # so every segment ends up lying on the handle; a second round takes up any slack
            for _ in range(2):
                for j in range(len(names)):
                    lo, hi = ang[j], None
                    while lo + step <= maxdeg[j]:
                        trial = list(ang); trial[j] = lo + step
                        if ok(trial): lo += step
                        else: hi = lo + step; break
                    if hi is not None:
                        for _ in range(5):
                            mid = (lo + hi) / 2; trial = list(ang); trial[j] = mid
                            if ok(trial): lo = mid
                            else: hi = mid
                    ang[j] = lo
            put(ang); return [round(x, 1) for x in ang]

        report = {}
        for f in FINGERS:
            idx = self.verts([f'finger{f}-{k}' for k in (1, 2, 3)])
            report[f'finger{f}'] = chain_close([f'finger{f}-{k}.{S}' for k in (1, 2, 3)], [ax] * 3,
                                               lambda P, idx=idx: gap(c, idx, P) >= -squeeze, max_curl, (1.0, 1.3, 0.8))
        # thumb: closes round the other side until it meets the handle or the fingers
        others = self.verts([f'finger{f}-{k}' for f in FINGERS for k in (2, 3)])
        tidx = self.verts(['finger1-2', 'finger1-3'])
        def thumb_ok(P):
            if gap(c, self.verts(['finger1-1', 'finger1-2', 'finger1-3']), P) < -squeeze: return False
            return cKDTree(P[others]).query(P[tidx])[0].min() > 0.002
        if thumb == 'wrap':
            # start as a straight thumb standing out of the palm on the wrist side of the handle, clear of the
            # index finger along the handle, then close it round
            out = (palm - a * palm.dot(a)).normalized()
            for seg in (2, 3): rk.aim(rig, f'finger1-{seg}.{S}', out)
            need = 0.024
            def axial_off(): return (rk.head(rig, f'finger1-3.{S}') - rk.head(rig, f'finger2-1.{S}')).dot(a)
            off = axial_off()
            rk.rotate_about(rig, f'finger1-1.{S}', fwd, math.radians(2.5)); sgn = 1 if axial_off() > off else -1
            rk.rotate_about(rig, f'finger1-1.{S}', fwd, math.radians(-2.5))
            for k in range(20):
                off = axial_off()
                if off >= need: break
                rk.rotate_about(rig, f'finger1-1.{S}', fwd, math.radians(2.5) * sgn)
            report['thumb_axial_mm'] = round(off * 1000, 1)
            tip = rk.tail(rig, f'finger1-3.{S}'); hd = rk.head(rig, f'finger1-2.{S}')
            def tipdist(sign):
                q = Quaternion(a * sign, math.radians(10)); pp = hd + q @ (tip - hd)
                x = pp - c; return (x - a * x.dot(a)).length
            axt = a if tipdist(1) < tipdist(-1) else -a
            report['thumb'] = chain_close([f'finger1-{k}.{S}' for k in (1, 2, 3)], [axt] * 3, thumb_ok,
                                          (30, 85, 75), (0.3, 1.0, 0.8))
        else:
            # along the handle: the thumb lies beside the index finger, pointing along the hand
            for seg in (2, 3):
                rk.aim(rig, f'finger1-{seg}.{S}', fwd * 0.92 + palm * 0.25 + lat * 0.12)
            for k in range(25):
                if thumb_ok(self.skin()): break
                rk.rotate_about(rig, f'finger1-1.{S}', fwd, math.radians(2) * self.s)
        # how well it sits: the gap between each finger segment's skin and the handle (negative = pressed in)
        P = self.skin()
        gaps = {f'finger{f}-{seg}': round(gap(c, self.verts([f'finger{f}-{seg}']), P) * 1000, 2)
                for f in (1,) + FINGERS for seg in (1, 2, 3)}
        gaps['palm'] = round(gap(c, palm_idx, P) * 1000, 2)
        # how far the closed hand reaches along the handle each way from the grip's centre (for knobs and collars)
        hv = self.verts([f'finger{f}-{k}' for f in (1,) + FINGERS for k in (1, 2, 3)] + ['metacarpal1', 'metacarpal4'])
        tt = (P[hv] - np.array(c)) @ an
        o, B = self.frame()
        Bt = B.transposed()
        g = dict(radius=radius, c=Bt @ (c - o), a=Bt @ a, top=float(tt.max()), bottom=float(tt.min()),
                 basis={pb.name: pb.matrix_basis.copy() for pb in rig.pose.bones
                        if pb.name.endswith('.' + S) and pb.name.startswith('finger')},
                 curl=report, gaps_mm=gaps)
        if log: log(f'grip {S} r={radius*1000:.0f}mm  curl {report}  gaps(mm) {gaps}')
        return g

    # ---- using a grip ----
    def apply(self, g):
        for name, mb in g['basis'].items():
            self.rig.pose.bones[name].matrix_basis = mb.copy()
        rk.upd()

    def handle(self, g):
        """Where the handle is, for the hand as it is posed now: (centre, axis)."""
        o, B = self.frame()
        return o + B @ g['c'], (B @ g['a']).normalized()

    def _target(self, g, A, palm):
        """The rotation (hand frame -> world) that lays the grip's axis along A with the palm facing `palm`."""
        e1 = Vector(g['a']).normalized(); e3 = Vector((0, 0, self.s)); e3 = (e3 - e1 * e3.dot(e1)).normalized()
        L = Matrix((e1, e3.cross(e1), e3)).transposed()
        E1 = Vector(A).normalized(); E3 = Vector(palm); E3 = (E3 - E1 * E3.dot(E1)).normalized()
        W = Matrix((E1, E3.cross(E1), E3)).transposed()
        return W @ L.transposed()

    def orient(self, R):
        """Turn the hand to the frame R: the twist goes into the forearm, the rest into the wrist. Returns the wrist's
        bend in degrees (over about 60 looks strained)."""
        rig, S = self.rig, self.side
        o, B = self.frame(); Q = (R @ B.transposed()).to_quaternion()
        f = rk.axis(rig, f'lowerarm02.{S}')
        tw = 2 * math.atan2(Vector((Q.x, Q.y, Q.z)).dot(f), Q.w); tw = (tw + math.pi) % (2 * math.pi) - math.pi
        for b in ('lowerarm01', 'lowerarm02'):
            rk.rotate_about(rig, f'{b}.{S}', rk.axis(rig, f'{b}.{S}'), tw / 2)
        o, B = self.frame(); Q = (R @ B.transposed()).to_quaternion(); ax, ang = Q.to_axis_angle()
        if abs(ang) > 1e-7: rk.rotate_about(rig, f'wrist.{S}', ax, ang)
        return math.degrees(abs(ang))

    def hold(self, g, C, A, palm, arm):
        """Put the hand on a handle at C along A (pinky -> index), palm facing `palm`. arm(wrist_point) does the
        arm's IK. Returns (miss in mm, wrist bend in degrees)."""
        R = self._target(g, A, palm); C = Vector(C)
        aim_at = C - R @ Vector(g['c']); fix = Vector()
        for _ in range(3):                       # the arm's bones aren't quite straight: correct the small miss
            arm(aim_at + fix)
            bend = self.orient(R)
            c, _ = self.handle(g); miss = C - c
            if miss.length < 5e-5: break
            fix += miss
        self.apply(g)
        c, _ = self.handle(g)
        return (c - C).length * 1000, bend

    def penetration(self, g, half_len=0.2):
        """Deepest the hand's skin sits inside the handle now, in mm (0 = none)."""
        c, a = self.handle(g); an = np.array(a)
        idx = self.verts([f'finger{f}-{k}' for f in (1,) + FINGERS for k in (1, 2, 3)] +
                         ['metacarpal1', 'metacarpal2', 'metacarpal3', 'metacarpal4'])
        X = self.skin()[idx] - np.array(c); tt = X @ an; m = np.abs(tt) <= half_len
        d = np.linalg.norm(X[m] - np.outer(tt[m], an), axis=1).min() - g['radius']
        return round(max(0.0, -d) * 1000, 2)
