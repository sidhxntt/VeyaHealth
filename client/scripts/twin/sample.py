# The digital-twin preview: Veya's own figure (male or female) as a cloud of points.
# Stands the figure with its arms a little away from the body, takes points spread evenly over the skin
# (by triangle area) with their normals, and writes them with the rig's landmarks (bone heads and tails).
#   python3 sample.py male|female [points]
import bpy, sys, math, json
import numpy as np
from mathutils import Matrix, Vector
g = sys.argv[1]; N = int(sys.argv[2]) if len(sys.argv) > 2 else 30000
bpy.ops.wm.open_mainfile(filepath='/home/claude/work/' + ('figure.blend' if g == 'male' else 'figure_female.blend'))
body = bpy.data.objects['Body']; rig = bpy.data.objects['Rig']
ARM_DOWN = float(sys.argv[3]) if len(sys.argv) > 3 else 28.0
def turn_world(name, axis, deg):
    """Turns a pose bone about a world axis through its head."""
    pb = rig.pose.bones[name]
    M = rig.matrix_world @ pb.matrix
    head = M.translation.copy()
    R = Matrix.Translation(head) @ Matrix.Rotation(math.radians(deg), 4, axis) @ Matrix.Translation(-head)
    pb.matrix = rig.matrix_world.inverted() @ R @ M
    bpy.context.view_layer.update()
# arms down towards the sides (about the front-back axis, y)
turn_world('upperarm01.L', Vector((0, 1, 0)), ARM_DOWN)
turn_world('upperarm01.R', Vector((0, 1, 0)), -ARM_DOWN)
# the figure's rest pose has the elbows bent forward: straighten each forearm to within a few degrees of its upper arm
def head(n): return (rig.matrix_world @ rig.pose.bones[n].matrix).translation.copy()
for sd in ('L', 'R'):
    u = (head('lowerarm01.' + sd) - head('upperarm01.' + sd)).normalized()
    f = (head('wrist.' + sd) - head('lowerarm01.' + sd)).normalized()
    ang = math.degrees(f.angle(u)); axis = f.cross(u).normalized()
    if ang > 8: turn_world('lowerarm01.' + sd, axis, ang - 8)
dg = bpy.context.evaluated_depsgraph_get(); ob = body.evaluated_get(dg); me = ob.to_mesh()
me.calc_loop_triangles()
V = np.array([ob.matrix_world @ v.co for v in me.vertices]); T = np.array([t.vertices[:] for t in me.loop_triangles])
a, b, c = V[T[:, 0]], V[T[:, 1]], V[T[:, 2]]
nrm = np.cross(b - a, c - a); area = np.linalg.norm(nrm, axis=1) / 2; nrm /= (2 * area[:, None] + 1e-12)
rng = np.random.default_rng(7)
pick = rng.choice(len(T), N, p=area / area.sum()); u = rng.random(N); v = rng.random(N)
flip = u + v > 1; u[flip] = 1 - u[flip]; v[flip] = 1 - v[flip]
P = a[pick] + (b[pick] - a[pick]) * u[:, None] + (c[pick] - a[pick]) * v[:, None]
L = {}
for pb in rig.pose.bones:
    M = rig.matrix_world @ pb.matrix
    L[pb.name] = [list(M.translation), list(rig.matrix_world @ pb.tail)]
np.savez(f'/home/claude/work/twin/body_{g}.npz', P=P.astype('float32'), Nrm=nrm[pick].astype('float32'))
json.dump(L, open(f'/home/claude/work/twin/landmarks_{g}.json', 'w'))
print('points', P.shape, 'x', P[:, 0].min(), P[:, 0].max(), 'y', P[:, 1].min(), P[:, 1].max(), 'z', P[:, 2].min(), P[:, 2].max())
print([n for n in L if not any(k in n for k in ('finger', 'toe', 'metacarpal'))])
