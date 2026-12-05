# Posing by direction, in armature space: aim a bone along a world direction, twist it about its own axis,
# rotate a bone about any axis through its head. Each call keys nothing; the caller keys after a full pose.
import bpy, math
from mathutils import Vector, Matrix, Quaternion

def upd():
    bpy.context.view_layer.update()

def rest_pose(rig):
    for pb in rig.pose.bones:
        pb.rotation_mode = 'QUATERNION'
        pb.rotation_quaternion = Quaternion(); pb.location = Vector(); pb.scale = Vector((1, 1, 1))
    upd()

def axis(rig, name):
    pb = rig.pose.bones[name]
    return (pb.tail - pb.head).normalized()

def head(rig, name):
    return rig.pose.bones[name].head.copy()

def tail(rig, name):
    return rig.pose.bones[name].tail.copy()

def rotate_about(rig, name, ax, ang, pivot=None):
    pb = rig.pose.bones[name]
    p = pivot if pivot is not None else pb.head
    R = Matrix.Translation(p) @ Quaternion(Vector(ax).normalized(), ang).to_matrix().to_4x4() @ Matrix.Translation(-p)
    pb.matrix = R @ pb.matrix
    upd()

def aim(rig, name, d):
    cur = axis(rig, name)
    d = Vector(d).normalized()
    q = cur.rotation_difference(d)
    ax, ang = q.to_axis_angle()
    if abs(ang) > 1e-6:
        rotate_about(rig, name, ax, ang)

def twist_to(rig, name, measure_from, measure_to, want):
    """Twist bone `name` about its own axis so the vector measure_from->measure_to (two bone heads further
    down the chain), seen across the bone's axis, points along `want`."""
    a = axis(rig, name)
    v = head(rig, measure_to) - head(rig, measure_from)
    v = (v - a * v.dot(a)).normalized()
    w = Vector(want); w = (w - a * w.dot(a)).normalized()
    ang = math.atan2(a.dot(v.cross(w)), v.dot(w))
    rotate_about(rig, name, a, ang)

def curl_finger(rig, side, n, angles, lateral, palm):
    for seg, ang in zip((1, 2, 3), angles):
        name = f'finger{n}-{seg}.{side}'
        f = axis(rig, name)
        s = 1 if Vector(lateral).cross(f).dot(Vector(palm)) > 0 else -1
        rotate_about(rig, name, lateral, s * math.radians(ang))

def key_all(rig, frame):
    for pb in rig.pose.bones:
        pb.keyframe_insert('rotation_quaternion', frame=frame)
        pb.keyframe_insert('location', frame=frame)


def twist_split(rig, bones, measure_from, measure_to, want):
    """Like twist_to, but the twist is shared along a chain (e.g. both forearm bones), so the skin doesn't pinch."""
    a = axis(rig, bones[-1])
    v = head(rig, measure_to) - head(rig, measure_from)
    v = (v - a * v.dot(a)).normalized()
    w = Vector(want); w = (w - a * w.dot(a)).normalized()
    ang = math.atan2(a.dot(v.cross(w)), v.dot(w))
    for b in bones:
        rotate_about(rig, b, axis(rig, b), ang / len(bones))
