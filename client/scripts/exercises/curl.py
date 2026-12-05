# Biceps Curl (Cable): standing at a low pulley, a straight bar in an underhand grip, elbows pinned, the bar curls
# from the thighs to the shoulders and lowers slower. One loop: 1.0s up, 0.2s squeeze, 1.3s down, 0.3s at the bottom.
import bpy, sys, math, bmesh
sys.path.insert(0, '/home/claude/work')
import look, rigkit as rk
from mathutils import Vector, Matrix

FPS = 24
UP, TOP, DOWN, BOTTOM = 24, 5, 31, 7
N = UP + TOP + DOWN + BOTTOM           # 67 frames, ~2.8s
STILL = '--still' in sys.argv

bpy.ops.wm.open_mainfile(filepath='/home/claude/work/figure.blend')
scene = bpy.context.scene
rig = bpy.data.objects['Rig']; body = bpy.data.objects['Body']

def smooth(x):   # ease in and out
    x = min(1, max(0, x)); return x * x * (3 - 2 * x)

def elbow_angle(f):
    lo, hi = 12, 138
    if f < UP: return lo + (hi - lo) * smooth(f / UP)
    f -= UP
    if f < TOP: return hi
    f -= TOP
    if f < DOWN: return hi - (hi - lo) * smooth(f / DOWN)
    return lo

# --- the working muscle (biceps), cut from the muscle atlas ---
MAPS = '/home/claude/work/muscles_' + next((a.split('=')[1] for a in sys.argv if a.startswith('--res=')), '4096')
PALETTE = next((a.split('=')[1] for a in sys.argv if a.startswith('--palette=')), 'cool')
work = look.work_mask(MAPS, ['biceps'], '/home/claude/work/work_biceps.png')
look.sculpt(body, MAPS)
body.data.materials.clear(); body.data.materials.append(look.muscle_material(MAPS, work, PALETTE, bump=float(next((a.split('=')[1] for a in sys.argv if a.startswith('--bump=')), '1'))))

# --- the machine: a single cable column in front of him ---
TOWER_Y = -0.78
metal = look.metal('Metal', (0.17, 0.17, 0.19, 1), 0.32); dark = look.metal('Dark', (0.07, 0.07, 0.08, 1), 0.42); steel = look.metal('Steel', (0.62, 0.62, 0.64, 1), 0.22)
def box(name, loc, dims, mat):
    bpy.ops.mesh.primitive_cube_add(size=1, location=loc); o = bpy.context.object; o.name = name
    o.scale = dims; bpy.ops.object.transform_apply(scale=True)
    bev = o.modifiers.new('B', 'BEVEL'); bev.width = min(dims) * 0.18; bev.segments = 2
    o.data.materials.append(mat); return o
def rod(name, a, b, r, mat):
    a, b = Vector(a), Vector(b); d = b - a
    bpy.ops.mesh.primitive_cylinder_add(radius=r, depth=d.length, location=(a + b) / 2, vertices=20)
    o = bpy.context.object; o.name = name
    o.rotation_euler = d.to_track_quat('Z', 'Y').to_euler(); o.data.materials.append(mat)
    bpy.ops.object.shade_smooth(); return o
H = 2.15
for x in (-0.22, 0.22):
    box(f'Post{x}', (x, TOWER_Y - 0.12, H / 2), (0.07, 0.07, H), metal)
box('Top', (0, TOWER_Y - 0.12, H - 0.04), (0.56, 0.12, 0.08), metal)
box('BaseFront', (0, TOWER_Y + 0.12, 0.03), (0.9, 0.08, 0.06), metal)
box('BaseSide1', (-0.4, TOWER_Y - 0.1, 0.03), (0.08, 0.62, 0.06), metal)
box('BaseSide2', (0.4, TOWER_Y - 0.1, 0.03), (0.08, 0.62, 0.06), metal)
for x in (-0.09, 0.09):
    rod(f'Guide{x}', (x, TOWER_Y - 0.12, 0.08), (x, TOWER_Y - 0.12, H - 0.1), 0.011, steel)
plates = []
for i in range(12):
    plates.append(box(f'Plate{i}', (0, TOWER_Y - 0.12, 0.1 + i * 0.034), (0.3, 0.16, 0.03), dark))
selector = rod('Selector', (0, TOWER_Y - 0.12, 0.1), (0, TOWER_Y - 0.12, 0.62), 0.008, steel)
top_plate = box('TopPlate', (0, TOWER_Y - 0.12, 0.52), (0.32, 0.17, 0.02), metal)
# Pulleys: one at the top, one low at the front.
def pulley(name, loc, r=0.05):
    bpy.ops.mesh.primitive_cylinder_add(radius=r, depth=0.03, location=loc, vertices=32)
    o = bpy.context.object; o.name = name; o.rotation_euler = (0, math.radians(90), 0)
    o.data.materials.append(steel); bpy.ops.object.shade_smooth(); return o
LOW = Vector((0, TOWER_Y + 0.06, 0.24)); TOPP = Vector((0, TOWER_Y + 0.02, H - 0.1))
pulley('PulleyLow', LOW); pulley('PulleyTop', TOPP)
box('PulleyLowMount', (0, TOWER_Y + 0.0, 0.24), (0.06, 0.1, 0.08), metal)

# --- the bar ---
bpy.ops.mesh.primitive_cylinder_add(radius=0.014, depth=0.56, vertices=24)
bar = bpy.context.object; bar.name = 'Bar'; bar.rotation_mode = 'QUATERNION'; bar.data.materials.append(steel); bpy.ops.object.shade_smooth()
for z in (-0.2, 0.2):
    # Knurled grips along the bar's own axis (its local Z).
    bpy.ops.mesh.primitive_cylinder_add(radius=0.018, depth=0.12, vertices=24)
    g = bpy.context.object; g.data.materials.append(dark); bpy.ops.object.shade_smooth()
    g.parent = bar; g.matrix_parent_inverse = Matrix(); g.location = (0, 0, z)
# the cable: a curve re-shaped each frame
cd = bpy.data.curves.new('Cable', 'CURVE'); cd.dimensions = '3D'; cd.bevel_depth = 0.0065; cd.bevel_resolution = 3
sp = cd.splines.new('POLY'); sp.points.add(3)
cable = bpy.data.objects.new('Cable', cd); scene.collection.objects.link(cable); cd.materials.append(steel)

# --- posing ---
def grip(side):
    """Where the bar sits in this hand: under the middle of the fingers' roots, a little into the palm."""
    a = rk.head(rig, f'finger2-1.{side}'); b = rk.head(rig, f'finger5-1.{side}')
    return (a + b) / 2

def pose(f):
    rk.rest_pose(rig)
    th = math.radians(elbow_angle(f))
    palm = Vector((0, -math.cos(th), math.sin(th)))
    # A slight brace: chest up, a touch of lean back at the top.
    lean = math.radians(3) * smooth((elbow_angle(f) - 60) / 70)
    rk.rotate_about(rig, 'spine05', (1, 0, 0), -lean)
    for side, sx in (('L', 1), ('R', -1)):
        rk.aim(rig, f'clavicle.{side}', rk.axis(rig, f'clavicle.{side}') * Vector((1, 1, 0.2)))
        rk.aim(rig, f'upperarm01.{side}', (sx * 0.06, -0.06, -1))
        rk.aim(rig, f'upperarm02.{side}', (sx * 0.06, -0.06, -1))
        fore = Vector((sx * 0.03, -math.sin(th), -math.cos(th)))
        rk.aim(rig, f'lowerarm01.{side}', fore); rk.aim(rig, f'lowerarm02.{side}', fore)
        # Underhand: the thumb side turned out.
        rk.twist_to(rig, f'lowerarm02.{side}', f'finger5-1.{side}', f'finger2-1.{side}', (sx, 0, 0))
        rk.aim(rig, f'wrist.{side}', fore - palm * 0.12)
        lateral = (rk.head(rig, f'finger2-1.{side}') - rk.head(rig, f'finger5-1.{side}')).normalized()
        for n in (2, 3, 4, 5):
            rk.curl_finger(rig, side, n, (62, 78, 45), lateral, palm)
        rk.curl_finger(rig, side, 1, (10, 30, 30), lateral, palm)
    # The bar, across both hands.
    gl, gr = grip('L'), grip('R')
    c = (gl + gr) / 2 + palm * 0.028
    bar.location = c
    bar.rotation_quaternion = Vector((0, 0, 1)).rotation_difference((gl - gr).normalized())
    # The cable from the bar to the low pulley, up the column, over the top, down to the stack.
    lift = max(0.0, (c - LOW).length - 0.62) * 0.5   # a 2:1 pulley, as most columns
    stack_top = Vector((0, TOWER_Y - 0.12, 0.53 + lift))
    pts = [c, LOW + Vector((0, 0.04, 0)), TOPP + Vector((0, 0.04, 0.0)), stack_top]
    for i, p in enumerate(pts): sp.points[i].co = (p.x, p.y, p.z, 1)
    for i, pl in enumerate(plates[-4:]):
        pl.location.z = 0.1 + (8 + i) * 0.034 + lift
    top_plate.location.z = 0.52 + lift
    selector.location.z = 0.36 + lift
    return lift

if '--close' in sys.argv:
    look.stage(target=(0, 0, 1.3), cam_from=(1.2, -1.6, 1.4), lens=50, res=(540, 720), samples=24, dark=True)
else:
    look.stage(target=(0.05, -0.45, 1.1), cam_from=(3.2, -2.1, 1.5), lens=44, res=(540, 720), samples=20, dark=True)
scene.render.fps = FPS
if STILL:
    for f, name in (((0, 'close'),) if '--close' in sys.argv else ((0, 'bottom'), (UP, 'top'))):
        pose(f)
        scene.render.filepath = f'/home/claude/work/curl_{name}_{PALETTE}.png'
        bpy.ops.render.render(write_still=True)
else:
    scene.frame_start, scene.frame_end = 0, N - 1
    for f in range(N):
        scene.frame_set(f)
        pose(f)
        scene.render.filepath = f'/home/claude/work/curl/f_{f:03d}.png'
        bpy.ops.render.render(write_still=True)
        print('frame', f, flush=True)
