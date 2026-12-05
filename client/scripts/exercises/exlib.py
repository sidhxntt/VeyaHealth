# The exercise engine: one figure (male or female) in the house look, posed by direction and two-bone IK in armature
# space (the rig sits at the world origin, so armature space is world space), a kit of equipment, a camera that frames
# the whole movement, and a loop render encoded for the app (450 x 600 WebP on black) plus an MP4 preview.
#
# An exercise script calls:  ex = Exercise(slug, groups=['quads', 'glutes']); build equipment with ex.kit...;
# define pose(t, f) using ex helpers; ex.run(pose, frames, camera=dict(az=..., el=...)).
import bpy, sys, math, os, json, subprocess
sys.path.insert(0, '/home/claude/work')
import look, rigkit as rk
from mathutils import Vector, Matrix, Quaternion

W = '/home/claude/work/'
ARGS = sys.argv
GENDER = 'female' if '--female' in ARGS else 'male'
FIG = '_female' if GENDER == 'female' else ''
STILL = next((a.split('=')[1] for a in ARGS if a.startswith('--still=')), None)   # e.g. --still=0,0.5,1
OUT = W + 'out/'

def smooth(x):
    x = min(1.0, max(0.0, x)); return x * x * (3 - 2 * x)

def lerp(a, b, t):
    if isinstance(a, (tuple, list)): return Vector(a).lerp(Vector(b), t)
    if isinstance(a, Vector): return a.lerp(b, t)
    return a + (b - a) * t

def timeline(*phases):
    """phases: (frames, value_from, value_to) eased; returns (N, f -> value)."""
    N = sum(p[0] for p in phases)
    def at(f):
        f = f % N
        for n, a, b in phases:
            if f < n: return a + (b - a) * smooth(f / max(n - 1, 1)) if n > 1 else b
            f -= n
        return phases[-1][2]
    return N, at

def rep(down, hold_low, up, hold_high, order='down-first'):
    """A rep as t in [0, 1]: 0 the start position, 1 the far end of the movement."""
    if order == 'down-first':
        return timeline((down, 0, 1), (hold_low, 1, 1), (up, 1, 0), (hold_high, 0, 0))
    return timeline((up, 0, 1), (hold_high, 1, 1), (down, 1, 0), (hold_low, 0, 0))


def keys(*kf, cyclic=True):
    """Keyframes: (frame, {name: value}) ... ; returns (N, f -> dict) eased between neighbours. With cyclic, the
    last key's frame is the loop length and its values return to the first key's."""
    kf = sorted(kf, key=lambda k: k[0]); N = kf[-1][0]
    def at(f):
        f = f % N if cyclic else min(f, N)
        for (f0, a), (f1, b) in zip(kf, kf[1:]):
            if f0 <= f <= f1:
                t = smooth((f - f0) / max(f1 - f0, 1))
                out = dict(a)
                for k in b: out[k] = lerp(a.get(k, b[k]), b[k], t)
                return out
        return dict(kf[-1][1])
    return N, at

class Exercise:
    def __init__(self, slug, groups, palette='cool'):
        self.slug = slug
        bpy.ops.wm.open_mainfile(filepath=W + f'figure{FIG}.blend')
        self.scene = bpy.context.scene
        self.rig = bpy.data.objects['Rig']; self.body = bpy.data.objects['Body']
        maps = W + f'muscles_4096{FIG}'
        look.sculpt(self.body, maps)
        # posing re-evaluates the scene at every bone move: keep the heavy sculpt for the render only
        for m in ('Sub', 'Sculpt'): self.body.modifiers[m].show_viewport = False
        work = look.work_mask(maps, groups, W + f'work_{slug}{FIG}.png') if groups else None
        self.body.data.materials.clear()
        self.body.data.materials.append(look.muscle_material(maps, work, palette, bump=1.8))
        self.metal = look.metal('Metal', (0.17, 0.17, 0.19, 1), 0.32)
        self.dark = look.metal('Dark', (0.07, 0.07, 0.08, 1), 0.42)
        self.steel = look.metal('Steel', (0.62, 0.62, 0.64, 1), 0.22)
        self.pad = look.clay('Pad', (0.045, 0.045, 0.055, 1), 0.7)
        self.matm = look.clay('Mat', (0.09, 0.085, 0.12, 1), 0.85)
        self.wallm = look.clay('Wall', (0.11, 0.11, 0.13, 1), 0.9)
        rk.rest_pose(self.rig)
        # rest measurements
        R = lambda n: self.rig.data.bones[n].head_local.copy()
        self.rest = {n: R(n) for n in [b.name for b in self.rig.data.bones]}
        self.height = max((self.body.matrix_world @ v.co).z for v in self.body.data.vertices)
        self.L = {}
        for side in 'LR':
            self.L['thigh' + side] = (R(f'lowerleg01.{side}') - R(f'upperleg01.{side}')).length
            self.L['shin' + side] = (R(f'foot.{side}') - R(f'lowerleg01.{side}')).length
            self.L['uarm' + side] = (R(f'lowerarm01.{side}') - R(f'upperarm01.{side}')).length
            self.L['farm' + side] = (R(f'wrist.{side}') - R(f'lowerarm01.{side}')).length
        self.foot_rest = {s: (self.rig.data.bones[f'foot.{s}'].tail_local - R(f'foot.{s}')).normalized() for s in 'LR'}
        self.ankle_h = R('foot.L').z
        self.props = []          # (object, callable(f) or None)

    # ---------- posing ----------
    def reset(self):
        rk.rest_pose(self.rig)

    def move_root(self, delta=(0, 0, 0), rot=None, pivot=None):
        """Rotate the whole skeleton about a pivot (default: between the hips), then move it. rot: (axis, degrees) or
        a list of them, applied in order."""
        pv = Vector(pivot) if pivot is not None else self.hip_centre()
        if rot:
            for ax, deg in ([rot] if len(rot) == 2 and isinstance(rot[1], (int, float)) else rot):
                rk.rotate_about(self.rig, 'root', ax, math.radians(deg), pv)
        pb = self.rig.pose.bones['root']
        pb.matrix = Matrix.Translation(Vector(delta)) @ pb.matrix
        rk.upd()

    def bend_spine(self, axis, degrees, bones=('spine05', 'spine04', 'spine03', 'spine02', 'spine01'), weights=None):
        """Spread a bend (degrees about a world axis) over the spine, root to chest."""
        weights = weights or [1] * len(bones)
        tot = sum(weights)
        for b, w in zip(bones, weights):
            rk.rotate_about(self.rig, b, axis, math.radians(degrees * w / tot))

    def head_look(self, axis, degrees):
        for b, w in (('neck01', 0.3), ('neck02', 0.3), ('neck03', 0.2), ('head', 0.2)):
            rk.rotate_about(self.rig, b, axis, math.radians(degrees * w))

    def _two_bone(self, a1, a2, b1, b2, endbone, target, pole, L1, L2):
        S = rk.head(self.rig, a1); T = Vector(target)
        d = (T - S).length; dmax = (L1 + L2) * 0.9995
        dirv = (T - S).normalized()
        if d > dmax: d = dmax
        if d < abs(L1 - L2) + 1e-4: d = abs(L1 - L2) + 1e-4
        a = (L1 * L1 - L2 * L2 + d * d) / (2 * d); hh = math.sqrt(max(L1 * L1 - a * a, 0))
        p = Vector(pole); p = (p - dirv * p.dot(dirv)).normalized()
        K = S + dirv * a + p * hh
        rk.aim(self.rig, a1, K - S); rk.aim(self.rig, a2, K - S)
        rk.aim(self.rig, b1, (S + dirv * d) - K); rk.aim(self.rig, b2, (S + dirv * d) - K)
        return K

    def leg(self, side, ankle, knee_dir, foot=None, toe_curl=0):
        """Place the ankle (foot bone head) at a world point, knee bending towards knee_dir; foot: a world direction
        for heel->toe ('flat' keeps the sole on a level floor, or a (dir, pitch_deg) pair)."""
        K = self._two_bone(f'upperleg01.{side}', f'upperleg02.{side}', f'lowerleg01.{side}', f'lowerleg02.{side}',
                           f'foot.{side}', ankle, knee_dir, self.L['thigh' + side], self.L['shin' + side])
        if foot is not None:
            self.set_foot(side, foot)
        return K

    def set_foot(self, side, foot):
        r0 = self.foot_rest[side]
        if foot == 'flat':
            d = r0
        elif isinstance(foot, tuple) and len(foot) == 2 and not isinstance(foot[0], (int, float)):
            fwd, pitch = foot      # fwd: horizontal heading; pitch: degrees up from the rest slope
            fwd = Vector(fwd); fwd.z = 0; fwd.normalize()
            yaw = Vector((r0.x, r0.y, 0)).normalized().rotation_difference(fwd)
            d = yaw @ r0
            axis = d.cross(Vector((0, 0, 1))).normalized()
            d = Quaternion(axis, math.radians(pitch)) @ d
        else:
            d = Vector(foot)
        rk.aim(self.rig, f'foot.{side}', d)

    def arm(self, side, wrist, elbow_dir):
        return self._two_bone(f'upperarm01.{side}', f'upperarm02.{side}', f'lowerarm01.{side}', f'lowerarm02.{side}',
                              f'wrist.{side}', wrist, elbow_dir, self.L['uarm' + side], self.L['farm' + side])

    def hand(self, side, thumb_dir=None, palm_dir=None, curl=(20, 28, 14), thumb=(5, 12, 10), wrist_dir=None):
        """Orient the hand: forearm twist so the pinky->index line follows thumb_dir; the wrist along the forearm (or
        wrist_dir); fingers curled toward palm_dir. curl=(62, 78, 45) is a grip."""
        if thumb_dir is not None:
            rk.twist_split(self.rig, [f'lowerarm01.{side}', f'lowerarm02.{side}'], f'finger5-1.{side}', f'finger2-1.{side}', thumb_dir)
        fore = rk.axis(self.rig, f'lowerarm02.{side}')
        rk.aim(self.rig, f'wrist.{side}', wrist_dir if wrist_dir is not None else fore)
        lateral = (rk.head(self.rig, f'finger2-1.{side}') - rk.head(self.rig, f'finger5-1.{side}')).normalized()
        if palm_dir is None:
            palm_dir = lateral.cross(rk.axis(self.rig, f'wrist.{side}')) * (1 if side == 'L' else -1)
        for n in (2, 3, 4, 5):
            rk.curl_finger(self.rig, side, n, curl, lateral, Vector(palm_dir))
        rk.curl_finger(self.rig, side, 1, thumb, lateral, Vector(palm_dir))

    def grip(self, side):
        a = rk.head(self.rig, f'finger2-1.{side}'); b = rk.head(self.rig, f'finger5-1.{side}')
        return (a + b) / 2

    def palm_centre(self, side):
        return (rk.head(self.rig, f'finger3-1.{side}') + rk.head(self.rig, f'wrist.{side}')) / 2

    def joint(self, name):
        return rk.head(self.rig, name)

    def hip_centre(self):
        return (self.joint('upperleg01.L') + self.joint('upperleg01.R')) / 2

    def relaxed_arms(self, out=0.2, fwd=0.03):
        for side, sx in (('L', 1), ('R', -1)):
            rk.aim(self.rig, f'upperarm01.{side}', (sx * out, fwd, -1)); rk.aim(self.rig, f'upperarm02.{side}', (sx * out, fwd, -1))
            fore = Vector((sx * out * 0.7, -0.1, -1)).normalized()
            rk.aim(self.rig, f'lowerarm01.{side}', fore); rk.aim(self.rig, f'lowerarm02.{side}', fore)
            self.hand(side, thumb_dir=(0, -1, 0), palm_dir=(-sx, 0, 0), curl=(14, 22, 12))

    def lowest(self, step=11, region=None):
        """The lowest point of the posed body (for resting it on the floor or a bench)."""
        dg = bpy.context.evaluated_depsgraph_get(); ev = self.body.evaluated_get(dg); me = ev.to_mesh()
        zs = [(ev.matrix_world @ me.vertices[i].co) for i in range(0, len(me.vertices), step)]
        ev.to_mesh_clear()
        if region: zs = [p for p in zs if region(p)]
        return min(p.z for p in zs)

    def hand_flat(self, side, fwd, thumb_dir, palm_dir=(0, 0, -1)):
        """A hand flat on a surface: fingers along fwd, palm down."""
        rk.twist_split(self.rig, [f'lowerarm01.{side}', f'lowerarm02.{side}'], f'finger5-1.{side}', f'finger2-1.{side}', thumb_dir)
        rk.aim(self.rig, f'wrist.{side}', fwd)
        self.hand(side, palm_dir=palm_dir, curl=(4, 6, 3), thumb=(0, 4, 4), wrist_dir=fwd)

    def arm_dirs(self, side, upper, fore):
        for b in ('upperarm01', 'upperarm02'): rk.aim(self.rig, f'{b}.{side}', upper)
        for b in ('lowerarm01', 'lowerarm02'): rk.aim(self.rig, f'{b}.{side}', fore)

    def leg_dirs(self, side, thigh, shin):
        for b in ('upperleg01', 'upperleg02'): rk.aim(self.rig, f'{b}.{side}', thigh)
        for b in ('lowerleg01', 'lowerleg02'): rk.aim(self.rig, f'{b}.{side}', shin)

    # ---------- equipment ----------
    def box(self, name, loc, dims, mat=None, bevel=0.18):
        bpy.ops.mesh.primitive_cube_add(size=1, location=loc); o = bpy.context.object; o.name = name
        o.scale = dims; bpy.ops.object.transform_apply(scale=True)
        b = o.modifiers.new('B', 'BEVEL'); b.width = min(dims) * bevel; b.segments = 3
        o.data.materials.append(mat or self.metal)
        bpy.ops.object.shade_smooth(); return o

    def rod(self, name, a, b, r, mat=None, verts=24):
        a, b = Vector(a), Vector(b); d = b - a
        bpy.ops.mesh.primitive_cylinder_add(radius=r, depth=d.length, location=(a + b) / 2, vertices=verts)
        o = bpy.context.object; o.name = name
        o.rotation_euler = d.to_track_quat('Z', 'Y').to_euler(); o.data.materials.append(mat or self.steel)
        bpy.ops.object.shade_smooth(); return o

    def mat(self, centre=(0, -0.2, 0), size=(0.62, 1.8), yaw=0):
        o = self.box('Mat', (centre[0], centre[1], 0.006), (size[0], size[1], 0.012), self.matm, bevel=0.3)
        o.rotation_euler = (0, 0, math.radians(yaw)); return o

    def bench(self, loc=(0, 0, 0), length=1.15, height=0.45, width=0.3, yaw=0):
        """A flat bench, centre of the pad top at loc + height."""
        x, y, z = loc
        objs = [self.box('BenchPad', (0, 0, height - 0.045), (width, length, 0.09), self.pad, bevel=0.3),
                self.box('BenchFrame', (0, 0, height - 0.11), (0.08, length * 0.9, 0.05)),
                self.box('BenchLegA', (0, length * 0.38, (height - 0.12) / 2), (0.06, 0.06, height - 0.12)),
                self.box('BenchLegB', (0, -length * 0.38, (height - 0.12) / 2), (0.06, 0.06, height - 0.12)),
                self.box('BenchFootA', (0, length * 0.38, 0.02), (0.42, 0.07, 0.04)),
                self.box('BenchFootB', (0, -length * 0.38, 0.02), (0.42, 0.07, 0.04))]
        return self.group('Bench', objs, (x, y, z), yaw)

    def step(self, loc=(0, 0, 0), height=0.2, size=(0.8, 0.38), yaw=0):
        objs = [self.box('StepTop', (0, 0, height - 0.02), (size[0], size[1], 0.04), self.pad, bevel=0.3),
                self.box('StepBody', (0, 0, (height - 0.04) / 2), (size[0] * 0.92, size[1] * 0.9, height - 0.04), self.dark, bevel=0.1)]
        return self.group('Step', objs, loc, yaw)

    def wall(self, y=0.3, width=1.6, height=2.3):
        return self.box('Wall', (0, y + 0.05, height / 2), (width, 0.1, height), self.wallm, bevel=0.02)

    def group(self, name, objs, loc, yaw=0):
        e = bpy.data.objects.new(name, None); self.scene.collection.objects.link(e)
        for o in objs: o.parent = e
        e.location = loc; e.rotation_euler = (0, 0, math.radians(yaw))
        return e

    def dumbbell(self, name='DB', handle=0.13, bell_r=0.055, bell_w=0.06):
        """A hex-ish dumbbell along its local Z, centred on its handle."""
        bpy.ops.mesh.primitive_cylinder_add(radius=0.016, depth=handle + 2 * bell_w, vertices=20)
        h = bpy.context.object; h.name = name; h.data.materials.append(self.steel); bpy.ops.object.shade_smooth()
        h.rotation_mode = 'QUATERNION'
        for z in (-(handle / 2 + bell_w / 2), handle / 2 + bell_w / 2):
            bpy.ops.mesh.primitive_cylinder_add(radius=bell_r, depth=bell_w, vertices=6)
            b = bpy.context.object; b.data.materials.append(self.dark)
            bv = b.modifiers.new('B', 'BEVEL'); bv.width = 0.008; bv.segments = 2
            b.parent = h; b.matrix_parent_inverse = Matrix(); b.location = (0, 0, z)
        return h

    def in_hand(self, obj, side, axis_dir=None, offset=0.022):
        """Put a handle (its local Z) through the closed hand: centred on the grip, along the index->pinky line."""
        g = self.grip(side)
        a = rk.head(self.rig, f'finger2-1.{side}') - rk.head(self.rig, f'finger5-1.{side}')
        palm = self.palm_centre(side)
        into = (g - palm); into = into - a.normalized() * into.dot(a.normalized())
        obj.location = g + (into.normalized() * offset if into.length > 1e-6 else Vector())
        obj.rotation_quaternion = Vector((0, 0, 1)).rotation_difference((Vector(axis_dir) if axis_dir else a).normalized())

    def cable(self, name='Cable', radius=0.0065, mat=None):
        cd = bpy.data.curves.new(name, 'CURVE'); cd.dimensions = '3D'; cd.bevel_depth = radius; cd.bevel_resolution = 3
        sp = cd.splines.new('POLY')
        o = bpy.data.objects.new(name, cd); self.scene.collection.objects.link(o); cd.materials.append(mat or self.steel)
        o['sp'] = 0
        return o

    def set_cable(self, o, pts):
        sp = o.data.splines[0]
        if len(sp.points) != len(pts):
            o.data.splines.clear(); sp = o.data.splines.new('POLY'); sp.points.add(len(pts) - 1)
        for i, p in enumerate(pts): sp.points[i].co = (p[0], p[1], p[2], 1)

    def band(self, name='Band', radius=0.012):
        m = look.clay('BandMat', (0.36, 0.24, 0.66, 1), 0.55)
        cd = bpy.data.curves.new(name, 'CURVE'); cd.dimensions = '3D'; cd.bevel_depth = radius; cd.bevel_resolution = 2
        cd.splines.new('BEZIER')
        o = bpy.data.objects.new(name, cd); self.scene.collection.objects.link(o); cd.materials.append(m)
        o.scale = (1, 1, 0.45)   # a flat band
        return o

    def set_band(self, o, pts):
        o.data.splines.clear(); sp = o.data.splines.new('POLY'); sp.points.add(len(pts) - 1)
        for i, p in enumerate(pts): sp.points[i].co = (p[0], p[1], p[2], 1)
        o.scale = (1, 1, 1)

    def weight_stack(self, loc, yaw=0, plates=12, height=2.1, pulley_top=True):
        """A selectorised stack column: two posts, guide rods, plates; returns (group, moving plates, top pulley)."""
        H = height; o = []
        for x in (-0.22, 0.22): o.append(self.box(f'Post{x}', (x, 0, H / 2), (0.07, 0.07, H)))
        o.append(self.box('Top', (0, 0, H - 0.04), (0.56, 0.12, 0.08)))
        o.append(self.box('BaseFront', (0, 0.24, 0.03), (0.9, 0.08, 0.06)))
        o.append(self.box('BaseS1', (-0.4, 0.02, 0.03), (0.08, 0.62, 0.06))); o.append(self.box('BaseS2', (0.4, 0.02, 0.03), (0.08, 0.62, 0.06)))
        for x in (-0.09, 0.09): o.append(self.rod(f'Guide{x}', (x, 0, 0.08), (x, 0, H - 0.1), 0.011))
        pl = [self.box(f'Plate{i}', (0, 0, 0.1 + i * 0.034), (0.3, 0.16, 0.03), self.dark) for i in range(plates)]
        g = self.group('Stack', o + pl, loc, yaw)
        return g, pl

    def pulley(self, name, loc, axis=(1, 0, 0), r=0.05):
        bpy.ops.mesh.primitive_cylinder_add(radius=r, depth=0.03, location=loc, vertices=32)
        o = bpy.context.object; o.name = name
        o.rotation_euler = Vector((0, 0, 1)).rotation_difference(Vector(axis)).to_euler()
        o.data.materials.append(self.steel); bpy.ops.object.shade_smooth(); return o

    # ---------- camera, render ----------
    def frame_camera(self, pose, N, az=35, el=8, lens=45, margin=1.12, target=None, extra=()):
        """Aim from azimuth az (degrees from the figure's front, towards his left = +X... positive az swings the
        camera to the figure's left) and elevation el; pull back until the whole movement fits."""
        pts = []
        dg = bpy.context.evaluated_depsgraph_get()
        for f in sorted(set([0, N // 4, N // 2, 3 * N // 4, N - 1])):
            pose(f)
            ev = self.body.evaluated_get(dg); me = ev.to_mesh()
            vs = me.vertices
            for i in range(0, len(vs), 97): pts.append(ev.matrix_world @ vs[i].co)
            ev.to_mesh_clear()
            for o in self.scene.objects:
                if o.type == 'MESH' and o.name not in ('Body', 'Floor') and not o.name.startswith(('Mat', 'Wall', 'Band')) and o.visible_get():
                    for c in o.bound_box: pts.append(o.matrix_world @ Vector(c))
        pts += [Vector(p) for p in extra]
        if os.environ.get('FITDEBUG'):
            for o in self.scene.objects:
                if o.type in ('MESH', 'CURVE') and o.visible_get():
                    bb = [o.matrix_world @ Vector(c) for c in o.bound_box]
                    print('BB', o.name, [round(min(p[i] for p in bb), 2) for i in range(3)], [round(max(p[i] for p in bb), 2) for i in range(3)])
        lo = Vector((min(p.x for p in pts), min(p.y for p in pts), min(p.z for p in pts)))
        hi = Vector((max(p.x for p in pts), max(p.y for p in pts), max(p.z for p in pts)))
        c = Vector(target) if target else (lo + hi) / 2
        a, e = math.radians(az), math.radians(el)
        dirv = Vector((math.sin(a) * math.cos(e), -math.cos(a) * math.cos(e), math.sin(e)))   # from target to camera
        cam = look.stage(target=tuple(c), cam_from=tuple(c + dirv * 6), lens=lens, res=(450, 600), samples=7, dark=True)
        fast(self.scene)
        cam.data.sensor_fit = 'VERTICAL'; cam.data.sensor_height = 24
        # fit: with the camera's axes, find the distance that puts every point inside the frame
        q = cam.rotation_euler.to_quaternion()
        right = q @ Vector((1, 0, 0)); up = q @ Vector((0, 1, 0)); fwd = q @ Vector((0, 0, -1))
        tv = math.tan(math.atan(12 / lens)); th = tv * 450 / 600
        need = 0
        # re-centre on the projected box, then fit
        xs = [(p - c).dot(right) for p in pts]; ys = [(p - c).dot(up) for p in pts]
        c = c + right * (max(xs) + min(xs)) / 2 + up * (max(ys) + min(ys)) / 2
        worst = None
        for p in pts:
            r = p - c; x, y, z = r.dot(right), r.dot(up), r.dot(fwd)
            v = max(abs(x) / th - z, abs(y) / tv - z)   # z > 0: further from the camera
            if v > need: need, worst = v, p
        if os.environ.get('FITDEBUG'): print('WORST', worst, 'right', right, 'up', up, 'fwd', fwd)
        dist = need * margin
        if os.environ.get('FITDEBUG'): print('FIT', 'need', round(need, 3), 'c', c, 'tv', tv, 'th', th, 'n', len(pts), 'lens', cam.data.lens, 'fit', cam.data.sensor_fit)
        cam.location = c - fwd * dist
        self.cam = cam
        return cam

    def run(self, pose, N, camera=None, stills=None):
        camera = camera or {}
        self.frame_camera(pose, N, **camera)
        self.scene.render.fps = 24
        d = OUT + f'{self.slug}_{GENDER}/'
        os.makedirs(d, exist_ok=True)
        if STILL is not None:
            ts = [float(x) for x in STILL.split(',')]
            for i, t in enumerate(ts):
                pose(int(round(t * (N - 1))))
                self.scene.render.filepath = W + f'still_{self.slug}_{GENDER}_{i}.png'
                bpy.ops.render.render(write_still=True)
            return
        for f in range(N):
            pose(f)
            self.scene.render.filepath = d + f'f_{f:03d}.png'
            bpy.ops.render.render(write_still=True)
            print('frame', f, '/', N, flush=True)
        encode(self.slug, GENDER)

def fast(s, samples=None):
    """Render settings tuned for this look: textures kept between frames, few bounces, adaptive sampling."""
    c = s.cycles
    s.render.use_persistent_data = True
    c.max_bounces = 4; c.diffuse_bounces = 2; c.glossy_bounces = 2; c.transmission_bounces = 0
    c.volume_bounces = 0; c.transparent_max_bounces = 4; c.caustics_reflective = False; c.caustics_refractive = False
    c.use_adaptive_sampling = True; c.adaptive_threshold = 0.03
    if samples: c.samples = samples
    s.render.threads_mode = 'AUTO'

def encode(slug, gender, dirs=None):
    """450 x 600 WebP on black for the app, and an MP4 preview."""
    os.makedirs(OUT + 'app', exist_ok=True); os.makedirs(OUT + 'preview', exist_ok=True)
    src = OUT + f'{slug}_{gender}/f_%03d.png'
    if dirs:    # several loops joined (e.g. cat-cow then child's pose)
        lst = OUT + f'{slug}_{gender}.txt'
        with open(lst, 'w') as fh:
            for dd in dirs:
                for fn in sorted(os.listdir(OUT + dd)):
                    if fn.endswith('.png'): fh.write(f"file '{OUT + dd}/{fn}'\nduration {1/24:.6f}\n")
        inp = ['-f', 'concat', '-safe', '0', '-i', lst]
    else:
        inp = ['-framerate', '24', '-i', src]
    flt = 'color=c=black:s=450x600[bg];[bg][0:v]overlay=shortest=1,'
    subprocess.run(['ffmpeg', '-v', 'error', '-y', *inp, '-filter_complex', flt + 'format=yuv420p',
                    '-c:v', 'libwebp_anim', '-lossless', '0', '-quality', '72', '-loop', '0',
                    OUT + f'app/{slug}-{gender}.webp'], check=True)
    subprocess.run(['ffmpeg', '-v', 'error', '-y', *inp, '-filter_complex', flt + 'format=yuv420p',
                    '-c:v', 'libx264', '-crf', '20', OUT + f'preview/{slug}-{gender}.mp4'], check=True)
