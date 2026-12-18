# Shared kit for the gym set: tilted pads, the Smith machine, small helpers. The figure faces -Y; X is his left.
import math
from exlib import *

ARMS = ('upperarm', 'lowerarm', 'wrist', 'finger', 'metacarpal')
LEGS = ('upperleg', 'lowerleg', 'foot', 'toe')

def tbox(ex, name, loc, dims, tilt=0.0, mat=None, bevel=0.18, yaw=0.0):
    """A box turned about X by tilt degrees (then about Z by yaw): its local Z is the pad's normal."""
    o = ex.box(name, (0, 0, 0), dims, mat, bevel); o.rotation_euler = (math.radians(tilt), 0, math.radians(yaw)); o.location = Vector(loc); return o

def axes(tilt):
    """World directions of a tbox's local Y and Z for this tilt."""
    a = math.radians(tilt); return Vector((0, math.cos(a), math.sin(a))), Vector((0, -math.sin(a), math.cos(a)))

def reach(ex, G, side='L', frac=1.0):
    """Shoulder to the middle of a gripped handle with the arm straight (times frac)."""
    return (ex.L['uarm' + side] + ex.L['farm' + side] + 0.70 * float(G[side]['c'][1])) * frac

def root(ex, name='Root'):
    e = bpy.data.objects.new(name, None); ex.scene.collection.objects.link(e); return e

def on(parent, o):
    o.parent = parent; o.matrix_parent_inverse = Matrix(); return o

def stand(ex, width=0.0, toe=0.0, knee=(0.1, -1, 0), y=0.0):
    """Both feet flat on the floor at their rest spacing (+width each side), toes turned out by toe degrees."""
    for side, sx in (('L', 1), ('R', -1)):
        r = ex.rest[f'foot.{side}']
        ft = 'flat' if not toe else ((sx * math.sin(math.radians(toe)), -math.cos(math.radians(toe)), 0), 0)
        ex.leg(side, Vector((r.x + sx * width, r.y + y, r.z)), (sx * knee[0], knee[1], knee[2]), foot=ft)

class Smith:
    """A Smith machine: the bar rides two upright guide rods at y. set(z) puts the bar at a height."""
    def __init__(self, ex, y, post_x=0.66, height=2.15, rb=0.0145, plate_r=0.19, plates=1, depth=0.55, back=1):
        self.ex = ex; self.y = y; self.rb = rb
        for sx in (1, -1):
            x = sx * post_x
            ex.rod(f'Guide{sx}', (x, y, 0.06), (x, y, height - 0.04), 0.016, ex.steel)
            ex.box(f'SmithPost{sx}', (x, y + back * depth, height / 2), (0.07, 0.07, height))
            ex.box(f'SmithBase{sx}', (x, y + back * depth / 2, 0.03), (0.09, depth + 0.3, 0.06))
            ex.box(f'SmithTop{sx}', (x, y + back * depth / 2, height - 0.035), (0.07, depth + 0.16, 0.07))
        ex.box('SmithTie', (0, y + back * depth, height - 0.035), (2 * post_x + 0.07, 0.07, 0.07))
        ex.box('SmithTieLow', (0, y + back * (depth + 0.11), 0.03), (2 * post_x + 0.09, 0.08, 0.06))
        self.root = root(ex, 'SmithBar'); self.root.location = (0, y, 1.0)
        on(self.root, ex.rod('Bar', (-post_x - 0.34, 0, 0), (post_x + 0.34, 0, 0), rb, ex.steel, verts=32))
        for sx in (1, -1):
            x = sx * post_x
            on(self.root, ex.box(f'Slider{sx}', (x, 0, 0), (0.075, 0.075, 0.13)))
            on(self.root, ex.rod(f'Sleeve{sx}', (x + sx * 0.06, 0, 0), (x + sx * 0.33, 0, 0), 0.025, ex.steel))
            for k in range(plates):
                x0 = x + sx * (0.09 + 0.05 * k)
                on(self.root, ex.rod(f'SmithPlate{sx}{k}', (x0, 0, 0), (x0 + sx * 0.04, 0, 0), plate_r, ex.dark, verts=56))
            on(self.root, ex.rod(f'Collar{sx}', (x + sx * (0.09 + 0.05 * plates), 0, 0), (x + sx * (0.12 + 0.05 * plates), 0, 0), 0.034, ex.metal))
    def set(self, z): self.root.location.z = z

from seated import sit_on

def seat(ex, H, top, lean_back=0.0, feet_fwd=0.42, knee_out=0.2, hip_y=0.0, feet=None):
    """Sit on a seat whose top is at `top`, torso leaning back by lean_back degrees."""
    sit_on(ex, H, top, seat_y=(-0.22, 0.2), hip_y=hip_y, lean=-lean_back, feet_fwd=feet_fwd, knee_out=knee_out, feet=feet)

def seat_parts(ex, top, post=True, y=-0.01, w=0.40, d=0.42):
    o = [ex.box('Seat', (0, y, top - 0.04), (w, d, 0.08), ex.pad, bevel=0.3)]
    if post: o.append(ex.box('SeatPost', (0, y, (top - 0.08) / 2), (0.08, 0.08, top - 0.08)))
    return o

def back_pad(ex, lean_back, z0, z1, width=0.3, depth=0.004, skip=ARMS, name='BackPad', thick=0.07):
    """A back pad behind the seated figure, from height z0 to z1, pressed onto the back."""
    P = ex.skin(); m = (abs(P[:, 0]) < width / 2) & (P[:, 2] > z0) & (P[:, 2] < z1)
    yb = float(P[m][:, 1].max()); tilt = 90.0 - lean_back; Yl, Zl = axes(tilt)
    pad = tbox(ex, name, Vector((0, yb + 0.09, (z0 + z1) / 2)), (width, (z1 - z0) / abs(Yl.z), thick), tilt, ex.pad, 0.3)
    ex.press(pad, Zl, depth=depth, skip=skip)
    return pad

class Column2:
    """A cable column that can face any way. base: where it stands; dir: the horizontal direction from the column
    towards the user (the pulley is on that face). update(Q) runs the cable from Q over the pulley and up the
    column to the stack, and lifts the top plates by the cable drawn out."""
    def __init__(self, ex, base, dir=(0, 1, 0), pulley_z=0.2, height=2.15, lifted=5):
        self.ex = ex; d = Vector(dir); d.z = 0; d.normalize(); self.d = d
        yaw = math.degrees(math.atan2(-d.x, d.y)); base = Vector((base[0], base[1], 0)); self.base = base
        self.stack, self.plates = ex.weight_stack(base, height=height, yaw=yaw)
        side = Vector((d.y, -d.x, 0)); up = Vector((0, 0, pulley_z))
        tbox(ex, 'Carriage', base + d * 0.065 + up, (0.12, 0.05, 0.16), 0, ex.metal, yaw=yaw)
        for k in (-1, 1): tbox(ex, f'Cheek{k}', base + d * 0.12 + side * 0.024 * k + up, (0.008, 0.11, 0.1), 0, ex.metal, 0.3, yaw=yaw)
        self.r = 0.042; self.P = base + d * 0.13 + up
        ex.pulley('Pulley', self.P, axis=tuple(side), r=self.r)
        self.top = base + Vector((0, 0, height - 0.14)); ex.pulley('PulleyTopC', self.top, axis=tuple(side), r=0.045)
        self.cab = ex.cable(); self.lifted = lifted; self.rest = None

    def update(self, Q):
        Q = Vector(Q); ex = self.ex; L = (Q - self.P).length
        if self.rest is None: self.rest = L
        lift = max(0.0, L - self.rest); n = len(self.plates)
        a = self.P - self.d * self.r
        ex.set_cable(self.cab, [Q, self.P, a, Vector((a.x, a.y, self.top.z)), self.top + Vector((0, 0, 0.045)),
                                self.base + Vector((0, 0, 0.1 + n * 0.034 + lift))])
        for i, pl in enumerate(self.plates[-self.lifted:]): pl.location.z = lift
        return lift

class DHandle:
    """A stirrup handle: a grip the hand holds, two straps from its ends to the link where the cable ends.
    update(C, A, Q): the grip's centre and axis (from the hand), and the point the cable comes from."""
    def __init__(self, ex, g, radius, name='D', drop=0.115):
        self.ex = ex; self.half = max(abs(g['top']), abs(g['bottom'])) + 0.026; self.drop = drop
        self.mid = (g['top'] + g['bottom']) / 2
        self.grip = ex.strut(name + 'Grip', radius, ex.dark, verts=32)
        self.straps = [ex.strut(f'{name}Strap{k}', 0.0055, ex.metal) for k in range(2)]
        self.ends = [ex.ball(f'{name}End{k}', radius * 1.25, ex.metal) for k in range(2)]
        self.link = ex.ball(name + 'Link', 0.012, ex.steel)

    def update(self, C, A, Q):
        C, A, Q = Vector(C), Vector(A).normalized(), Vector(Q); C = C + A * self.mid
        v = (Q - C); v = v - A * v.dot(A); v.normalize()
        a, b = C - A * self.half, C + A * self.half; apex = C + v * self.drop
        self.ex.set_strut(self.grip, a, b)
        for o, e in zip(self.straps, (a, b)): self.ex.set_strut(o, e, apex)
        for o, e in zip(self.ends, (a, b)): o.location = e
        self.link.location = apex
        return apex

def clearance(ex, a, b, skip=()):
    """How close the skin comes to the segment a-b (metres)."""
    P = ex.skin(); a = np.array(a); b = np.array(b); ab = b - a
    if skip:
        keep = np.array([not d.startswith(tuple(skip)) for d in ex._dom]); P = P[keep]
    t = np.clip(((P - a) @ ab) / (ab @ ab), 0, 1)
    return float(np.linalg.norm(P - (a + t[:, None] * ab), axis=1).min())

class Rope2:
    """A two-ended rope attachment held in both fists (knobs past the thumb side), meeting at a ring on the cable."""
    def __init__(self, ex, G, radius=0.013, strand=0.29):
        self.ex = ex; self.G = G; self.strand = strand
        self.ropes = {s: ex.rope(f'Rope{s}', radius) for s in 'LR'}
        self.knobs = {s: ex.ball(f'Knob{s}', 0.024) for s in 'LR'}
        self.ring = ex.ball('Ring', 0.016, ex.steel)
    def update(self, P, flip=False):
        """After both hands are posed: draw the rope from where the hands are, towards the pulley point P; returns the
        ring. flip: the rope enters at the thumb side and the knob sits under the little finger (pulling down)."""
        ex = self.ex; Cs = {s: ex.hands[s].handle(self.G[s]) for s in 'LR'}
        mid = (Cs['L'][0] + Cs['R'][0]) / 2; half = (Cs['L'][0] - Cs['R'][0]).length / 2
        Q = mid + (Vector(P) - mid).normalized() * math.sqrt(max(self.strand ** 2 - half ** 2, 0.01))
        self.ring.location = Q
        for s in 'LR':
            C, A = Cs[s]; g = self.G[s]
            lo, hi = C + A * (g['bottom'] - 0.004), C + A * (g['top'] + 0.004)
            if flip: lo, hi, A = hi, lo, -A
            ex.set_rope(self.ropes[s], Q, lo, hi)
            self.knobs[s].location = hi + A * 0.018
        return Q

def bone_point(ex, bone, rest_point):
    """Where a point fixed to a bone (given in the rest pose) is now."""
    return ex.rig.pose.bones[bone].matrix @ ex.rig.data.bones[bone].matrix_local.inverted() @ Vector(rest_point)

def apart(ex, a=('finger', 'wrist', 'metacarpal'), b=('head', 'neck')):
    """The gap between two parts of the body (by bone-name prefix), metres."""
    from scipy.spatial import cKDTree
    P = ex.skin(); A = np.array([d.startswith(a) for d in ex._dom]); B = np.array([d.startswith(b) or d[:4] in ('ocul', 'orbi', 'jaw', 'tong', 'leva', 'risor', 'eye.', 'temp', 'spec') for d in ex._dom])
    return float(cKDTree(P[B]).query(P[A])[0].min())

def attach(parent, o):
    """Parent o keeping where it is now."""
    bpy.context.view_layer.update(); o.parent = parent; o.matrix_parent_inverse = parent.matrix_world.inverted(); return o
