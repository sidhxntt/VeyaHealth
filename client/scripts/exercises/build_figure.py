# Builds the clay figure: MakeHuman's CC0 base mesh shaped to an athletic young man, skinned to its default
# skeleton, saved as figure.blend. Coordinates: MakeHuman OBJ is Y-up in decimetres; Blender gets Z-up metres.
import bpy, json, sys
from mathutils import Vector
MH = '/home/claude/mhrepo/makehuman/data/targets/'
SRC = '/home/claude/mh/'

def read_obj(path):
    vs, vts, groups, guv, cur = [], [], {}, {}, None
    for line in open(path):
        if line.startswith('v '):
            _, x, y, z = line.split()[:4]; vs.append([float(x), float(y), float(z)])
        elif line.startswith('vt '):
            _, u, v = line.split()[:3]; vts.append((float(u), float(v)))
        elif line.startswith('g '):
            cur = line.split()[1]; groups.setdefault(cur, []); guv.setdefault(cur, [])
        elif line.startswith('f '):
            toks = line.split()[1:]
            groups[cur].append([int(t.split('/')[0]) - 1 for t in toks])
            guv[cur].append([int(t.split('/')[1]) - 1 for t in toks])
    return vs, vts, groups, guv

def apply_target(vs, path, w):
    for line in open(path):
        if not line.strip() or line.startswith('#'): continue
        p = line.split(); i = int(p[0])
        vs[i][0] += w * float(p[1]); vs[i][1] += w * float(p[2]); vs[i][2] += w * float(p[3])

vs, vts, groups, guv = read_obj(SRC + 'base.obj')
FEMALE = '--female' in sys.argv
FIG = '_female' if FEMALE else ''
if FEMALE:
    # An athletic young woman: toned rather than bulky.
    for race in ('african', 'asian', 'caucasian'):
        apply_target(vs, MH + f'macrodetails/{race}-female-young.target', 1 / 3)
    apply_target(vs, MH + 'macrodetails/universal-female-young-maxmuscle-averageweight.target', 0.55)
    apply_target(vs, MH + 'macrodetails/universal-female-young-averagemuscle-averageweight.target', 0.45)
    apply_target(vs, MH + 'macrodetails/proportions/female-young-maxmuscle-averageweight-idealproportions.target', 0.55)
    apply_target(vs, MH + 'macrodetails/proportions/female-young-averagemuscle-averageweight-idealproportions.target', 0.45)
    apply_target(vs, MH + 'macrodetails/height/female-young-maxmuscle-averageweight-maxheight.target', 0.12)
    # a modest, athletic bust (the base already has an average one)
    for mus, mw in (('maxmuscle', 0.55), ('averagemuscle', 0.45)):
        apply_target(vs, MH + f'breast/female-young-{mus}-averageweight-maxcup-averagefirmness.target', 0.3 * mw)
        apply_target(vs, MH + f'breast/female-young-{mus}-averageweight-averagecup-maxfirmness.target', 0.5 * mw)
    for t, w in [('torso/torso-muscle-dorsi-incr', 0.3), ('torso/torso-vshape-incr', 0.15)]:
        apply_target(vs, MH + t + '.target', w)
    for side in ('l', 'r'):
        for t, w in [('upperarm-muscle-incr', 0.35), ('upperarm-shoulder-muscle-incr', 0.3), ('lowerarm-muscle-incr', 0.25),
                     ('upperleg-muscle-incr', 0.4), ('lowerleg-muscle-incr', 0.3)]:
            apply_target(vs, MH + f'armslegs/{side}-{t}.target', w)
else:
    for race in ('african', 'asian', 'caucasian'):
        apply_target(vs, MH + f'macrodetails/{race}-male-young.target', 1 / 3)
    apply_target(vs, MH + 'macrodetails/universal-male-young-maxmuscle-averageweight.target', 0.85)
    apply_target(vs, MH + 'macrodetails/universal-male-young-averagemuscle-averageweight.target', 0.15)
    apply_target(vs, MH + 'macrodetails/proportions/male-young-maxmuscle-averageweight-idealproportions.target', 1.0)
    apply_target(vs, MH + 'macrodetails/height/male-young-maxmuscle-averageweight-maxheight.target', 0.25)
    # An athlete's build: broader back and chest, a V taper, fuller shoulders, arms and legs.
    for t, w in [('torso/torso-muscle-dorsi-incr', 0.7), ('torso/torso-muscle-pectoral-incr', 0.6),
                 ('torso/torso-vshape-incr', 0.55), ('torso/torso-scale-horiz-incr', 0.15)]:
        apply_target(vs, MH + t + '.target', w)
    for side in ('l', 'r'):
        for t, w in [('upperarm-muscle-incr', 0.85), ('upperarm-shoulder-muscle-incr', 0.75), ('lowerarm-muscle-incr', 0.6),
                     ('upperleg-muscle-incr', 0.6), ('lowerleg-muscle-incr', 0.5), ('upperarm-scale-horiz-incr', 0.2)]:
            apply_target(vs, MH + f'armslegs/{side}-{t}.target', w)

conv = lambda v: Vector((v[0] * 0.1, -v[2] * 0.1, v[1] * 0.1))
co = [conv(v) for v in vs]
# Feet on the floor: lift so the lowest body vertex sits at z = 0.
body_idx = {i for f in groups['body'] for i in f}
floor_z = min(co[i].z for i in body_idx)
co = [c - Vector((0, 0, floor_z)) for c in co]

skel = json.load(open(SRC + 'default.mhskel'))
joint = {name: sum((co[i] for i in idx), Vector()) / len(idx) for name, idx in skel['joints'].items()}

bpy.ops.wm.read_factory_settings(use_empty=True)
mesh = bpy.data.meshes.new('Body')
mesh.from_pydata([tuple(c) for c in co], [], groups['body'])
mesh.update()
# UVs from the OBJ, per face corner (the muscle maps are baked in this layout).
uvl = mesh.uv_layers.new(name='UV')
for poly, fuv in zip(mesh.polygons, guv['body']):
    for li, ti in zip(poly.loop_indices, fuv): uvl.data[li].uv = vts[ti]
body = bpy.data.objects.new('Body', mesh)
bpy.context.scene.collection.objects.link(body)

arm_data = bpy.data.armatures.new('Rig')
rig = bpy.data.objects.new('Rig', arm_data)
bpy.context.scene.collection.objects.link(rig)
bpy.context.view_layer.objects.active = rig
bpy.ops.object.mode_set(mode='EDIT')
eb = arm_data.edit_bones
for name, b in skel['bones'].items():
    e = eb.new(name)
    e.head = joint[b['head']]; e.tail = joint[b['tail']]
    if (e.tail - e.head).length < 1e-4: e.tail = e.head + Vector((0, 0, 0.01))
for name, b in skel['bones'].items():
    if b['parent']: eb[name].parent = eb[b['parent']]
bpy.ops.object.mode_set(mode='OBJECT')

weights = json.load(open(SRC + 'default_weights.mhw'))['weights']
for bone, pairs in weights.items():
    vg = body.vertex_groups.new(name=bone)
    for i, w in pairs: vg.add([i], w, 'REPLACE')
body.parent = rig
mod = body.modifiers.new('Rig', 'ARMATURE'); mod.object = rig

# Drop the helper-only vertices (no body faces use them).
import bmesh
bm = bmesh.new(); bm.from_mesh(mesh)
loose = [v for v in bm.verts if not v.link_faces]
bmesh.ops.delete(bm, geom=loose, context='VERTS')
bm.to_mesh(mesh); bm.free()
for p in mesh.polygons: p.use_smooth = True
sub = body.modifiers.new('Smooth', 'SUBSURF'); sub.levels = 1; sub.render_levels = 1
body.modifiers.move(1, 0) if False else None
bpy.ops.wm.save_as_mainfile(filepath=f'/home/claude/work/figure{FIG}.blend')
# Rest data for the muscle baker: positions, normals, triangles with UVs, joints, bone weights by group.
import numpy as np
mesh.calc_loop_triangles()
P = np.array([v.co[:] for v in mesh.vertices]); N = np.array([v.normal[:] for v in mesh.vertices])
T = np.array([t.vertices[:] for t in mesh.loop_triangles]); TL = np.array([t.loops[:] for t in mesh.loop_triangles])
UV = np.array([d.uv[:] for d in mesh.uv_layers['UV'].data])
J = {b.name: (np.array(b.head_local[:]), np.array(b.tail_local[:])) for b in arm_data.bones}
np.savez(f'/home/claude/work/rest{FIG}.npz', P=P, N=N, T=T, TUV=UV[TL], **{'J_' + k: np.stack(v) for k, v in J.items()})
zs = [co[i].z for i in body_idx]
print('ok verts', len(mesh.vertices), 'faces', len(mesh.polygons), 'height', max(zs) - min(zs), 'bones', len(arm_data.bones))
