"""Veya Health fitness challenge art: five 3D icons in the challenge cards' style (soft glossy clay, bevelled,
blue / yellow / orange / white), rendered with Cycles as transparent layers for Lottie.

python3.11 scene.py <name> <outdir> [samples] [size]
Each named group in the scene is rendered on its own (the others held out), so the layers composite
back exactly and can move separately in the Lottie.
"""
import math, sys, os
import bpy, bmesh
from mathutils import Vector, Euler

NAME, OUT = sys.argv[1], sys.argv[2]
SAMPLES = int(sys.argv[3]) if len(sys.argv) > 3 else 96
SIZE = int(sys.argv[4]) if len(sys.argv) > 4 else 720

BLUE = (0x3B, 0x8F, 0xE6)
DEEP = (0x1F, 0x5F, 0xB8)
YELLOW = (0xF8, 0xC3, 0x3A)
ORANGE = (0xEE, 0x86, 0x35)
WHITE = (0xF6, 0xF4, 0xF0)
GREY = (0xC9, 0xCF, 0xD8)
STEEL = (0xD9, 0xDE, 0xE6)
RED = (0xEF, 0x4B, 0x45)
GREEN = (0x2F, 0xC2, 0x76)
NAVY = (0x24, 0x34, 0x5C)
FRY = (0xF7, 0xC9, 0x4E)


def lin(c):
    def ch(v):
        v /= 255
        return v / 12.92 if v <= 0.04045 else ((v + 0.055) / 1.055) ** 2.4
    return (ch(c[0]), ch(c[1]), ch(c[2]), 1)


_mats = {}


def mat(c, rough=0.38, metal=0.0, grain=0.0, coat=0.25):
    key = (c, rough, metal, grain)
    if key in _mats:
        return _mats[key]
    m = bpy.data.materials.new(f"m{len(_mats)}")
    m.use_nodes = True
    nt = m.node_tree
    b = nt.nodes["Principled BSDF"]
    b.inputs["Base Color"].default_value = lin(c)
    b.inputs["Roughness"].default_value = rough
    b.inputs["Metallic"].default_value = metal
    b.inputs["Coat Weight"].default_value = coat
    b.inputs["Coat Roughness"].default_value = 0.25
    b.inputs["Subsurface Weight"].default_value = 0.04
    if grain:
        n = nt.nodes.new("ShaderNodeTexNoise")
        n.inputs["Scale"].default_value = 90
        n.inputs["Detail"].default_value = 4
        bump = nt.nodes.new("ShaderNodeBump")
        bump.inputs["Strength"].default_value = grain
        bump.inputs["Distance"].default_value = 0.035
        nt.links.new(n.outputs["Fac"], bump.inputs["Height"])
        nt.links.new(bump.outputs["Normal"], b.inputs["Normal"])
    _mats[key] = m
    return m


def smooth(o, bevel=0.06, seg=6, sub=0):
    if bevel:
        bv = o.modifiers.new("bev", "BEVEL")
        bv.width = bevel
        bv.segments = seg
        bv.limit_method = "ANGLE"
        bv.harden_normals = False
    if sub:
        s = o.modifiers.new("sub", "SUBSURF")
        s.levels = sub
        s.render_levels = sub
    for p in o.data.polygons:
        p.use_smooth = True
    return o


def put(o, group, m, loc=(0, 0, 0), rot=(0, 0, 0)):
    o.location = loc
    o.rotation_euler = Euler([math.radians(a) for a in rot])
    o.data.materials.append(m)
    o["group"] = group
    return o


def box(group, m, size, loc=(0, 0, 0), rot=(0, 0, 0), bevel=0.08, seg=8):
    bpy.ops.mesh.primitive_cube_add(size=1)
    o = bpy.context.object
    o.scale = size
    bpy.ops.object.transform_apply(scale=True)
    smooth(o, bevel, seg)
    return put(o, group, m, loc, rot)


def cyl(group, m, r, depth, loc=(0, 0, 0), rot=(0, 0, 0), bevel=0.05, seg=6, verts=96):
    bpy.ops.mesh.primitive_cylinder_add(vertices=verts, radius=r, depth=depth)
    o = bpy.context.object
    smooth(o, bevel, seg)
    return put(o, group, m, loc, rot)


def sphere(group, m, r, loc=(0, 0, 0), scale=(1, 1, 1)):
    bpy.ops.mesh.primitive_uv_sphere_add(segments=64, ring_count=32, radius=r)
    o = bpy.context.object
    o.scale = scale
    smooth(o, 0)
    return put(o, group, m, loc)


def torus(group, m, R, r, loc=(0, 0, 0), rot=(0, 0, 0), scale=(1, 1, 1)):
    bpy.ops.mesh.primitive_torus_add(major_radius=R, minor_radius=r, major_segments=96, minor_segments=32)
    o = bpy.context.object
    o.scale = scale
    smooth(o, 0)
    return put(o, group, m, loc, rot)


def prism(group, m, pts, depth, loc=(0, 0, 0), rot=(0, 0, 0), bevel=0.05, seg=6):
    """An extruded outline (points in x/z, facing the camera), bevelled."""
    me = bpy.data.meshes.new("p")
    bm = bmesh.new()
    vs = [bm.verts.new((x, -depth / 2, z)) for x, z in pts]
    f = bm.faces.new(vs)
    r = bmesh.ops.extrude_face_region(bm, geom=[f])
    for v in [e for e in r["geom"] if isinstance(e, bmesh.types.BMVert)]:
        v.co.y += depth
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    bm.to_mesh(me)
    o = bpy.data.objects.new("p", me)
    bpy.context.collection.objects.link(o)
    bpy.context.view_layer.objects.active = o
    smooth(o, bevel, seg)
    return put(o, group, m, loc, rot)


def star(group, m, R, depth, loc, rot=(0, 0, 0)):
    pts = []
    for i in range(10):
        a = math.pi / 2 + i * math.pi / 5
        rr = R if i % 2 == 0 else R * 0.48
        pts.append((rr * math.cos(a), rr * math.sin(a)))
    return prism(group, m, pts, depth, loc, rot, bevel=R * 0.16, seg=5)


def ban(group, R=0.62, loc=(0, 0, 0), rot=(0, 0, 0), thick=0.12):
    """The no sign: a red ring with its slash."""
    red = mat(RED, 0.3)
    torus(group, red, R, thick, loc, (90 + rot[0], rot[1], rot[2]), scale=(1, 1, 0.8))
    L = 2 * R
    s = box(group, red, (L, thick * 1.6, thick * 1.9), loc, (rot[0], rot[1] - 45, rot[2]), bevel=thick * 0.75, seg=8)
    return s


# ---------------------------------------------------------------------------- scenes


def scene_meal():
    """Log Every Meal: a plate with a meal on it, fork and knife either side, and a tick."""
    white, grey = mat(WHITE, 0.3), mat(GREY, 0.4)
    g = "plate"
    cyl(g, white, 1.0, 0.16, rot=(90, 0, 0), bevel=0.07)
    cyl(g, mat((0xEC, 0xEA, 0xE6), 0.35), 0.72, 0.06, loc=(0, -0.09, 0), rot=(90, 0, 0), bevel=0.03)
    # The meal: three pieces (rice, a curry, greens) as soft domes.
    sphere(g, mat((0xF3, 0xE3, 0xB8), 0.6, grain=0.35, coat=0), 0.4, (-0.2, -0.16, 0.14), (1, 0.45, 0.85))
    sphere(g, mat(ORANGE, 0.35), 0.34, (0.26, -0.16, 0.16), (1, 0.45, 0.85))
    sphere(g, mat(GREEN, 0.45), 0.27, (0.02, -0.2, -0.3), (1.25, 0.45, 0.7))
    g = "cutlery"
    steel = mat(STEEL, 0.22, metal=0.6)
    # Fork, left.
    box(g, mat(YELLOW), (0.16, 0.12, 0.95), (-1.32, 0, -0.38), bevel=0.06)
    box(g, steel, (0.3, 0.08, 0.34), (-1.32, 0, 0.27), bevel=0.04)
    for dx in (-0.1, 0, 0.1):
        box(g, steel, (0.06, 0.07, 0.48), (-1.32 + dx, 0, 0.62), bevel=0.028, seg=6)
    # Knife, right.
    box(g, mat(YELLOW), (0.16, 0.12, 0.95), (1.32, 0, -0.38), bevel=0.06)
    prism(g, steel, [(-0.11, -0.02), (0.11, -0.02), (0.11, 0.86), (0.02, 1.02), (-0.11, 0.9)], 0.07, (1.32, 0, 0.08), bevel=0.03)
    g = "tick"
    cyl(g, mat(GREEN, 0.3), 0.34, 0.16, (0.82, -0.35, -0.72), (90, 0, 0), bevel=0.06)
    w = mat(WHITE, 0.3)
    box(g, w, (0.2, 0.08, 0.07), (0.73, -0.46, -0.75), (0, 45, 0), bevel=0.032)
    box(g, w, (0.36, 0.08, 0.07), (0.9, -0.46, -0.69), (0, -50, 0), bevel=0.032)
    return {"plate": 0, "cutlery": 0, "tick": 1}


def scene_sugar():
    """No Added Sugar: two grainy sugar cubes and a spoon of sugar, with the no sign."""
    sugar = mat((0xEE, 0xEA, 0xE2), 0.7, grain=1.0, coat=0)
    g = "sugar"
    box(g, sugar, (0.95, 0.95, 0.95), (-0.5, 0.15, -0.45), (6, 0, 14), bevel=0.12)
    box(g, sugar, (0.85, 0.85, 0.85), (0.48, -0.05, -0.52), (-4, 0, -20), bevel=0.11)
    box(g, sugar, (0.8, 0.8, 0.8), (-0.05, 0.05, 0.42), (12, 8, 36), bevel=0.1)
    # A few loose grains.
    for x, z, r in [(1.0, -0.98, 0.07), (0.82, -1.0, 0.05), (-1.05, -0.98, 0.06), (0.15, -1.0, 0.05)]:
        box(g, sugar, (r * 1.6, r * 1.6, r * 1.6), (x, -0.3, z), (20, 30, 10), bevel=r * 0.3, seg=3)
    g = "ban"
    ban(g, 0.42, (0.92, -0.75, 0.62), thick=0.075)
    return {"sugar": 0, "ban": 1}


def scene_fried():
    """No Fried Food: a carton of fries, with the no sign."""
    g = "fries"
    carton = mat(RED, 0.33)
    # The carton: wider at the top, a scoop cut along its rim.
    pts = [(-0.55, -0.85), (0.55, -0.85), (0.72, 0.28), (0.4, 0.18), (0.0, 0.14), (-0.4, 0.18), (-0.72, 0.28)]
    prism(g, carton, pts, 0.5, (0, 0, -0.2), bevel=0.07)
    cyl(g, mat(YELLOW, 0.35), 0.16, 0.06, (0, -0.27, -0.42), (90, 0, 0), bevel=0.02)
    fry = mat(FRY, 0.5)
    for x, h, a, y in [(-0.5, 0.55, 16, 0.08), (-0.32, 0.8, 7, -0.06), (-0.12, 0.66, -3, 0.1), (0.07, 0.92, 4, -0.02),
                       (0.26, 0.7, -9, 0.1), (0.45, 0.6, -17, -0.04), (-0.22, 0.46, 22, 0.16), (0.36, 0.5, -24, 0.16)]:
        box(g, fry, (0.2, 0.2, 1.1), (x, y, 0.0 + h * 0.5), (0, a, 0), bevel=0.06)
    g = "ban"
    ban(g, 0.42, (0.95, -0.75, 0.75), thick=0.075)
    return {"fries": 0, "ban": 1}


def scene_night():
    """Kitchen Closed After 9: an alarm clock at nine, a crescent moon and two stars."""
    g = "clock"
    blue, white, navy = mat(BLUE, 0.32), mat(WHITE, 0.35), mat(NAVY, 0.4)
    cyl(g, blue, 0.92, 0.42, rot=(90, 0, 0), bevel=0.12)
    cyl(g, white, 0.74, 0.1, (0, -0.2, 0), (90, 0, 0), bevel=0.04)
    for i in range(12):
        a = math.radians(i * 30)
        big = i % 3 == 0
        r = 0.6
        box(g, navy if big else mat(GREY, 0.4), (0.06, 0.05, 0.14 if big else 0.08), (r * math.sin(a), -0.27, r * math.cos(a)), (0, -i * 30, 0), bevel=0.025, seg=4)
    # Nine o'clock: the hour hand to the 9, the minute hand to the 12.
    box(g, navy, (0.4, 0.05, 0.1), (-0.18, -0.3, 0), bevel=0.045)
    box(g, navy, (0.08, 0.05, 0.54), (0, -0.32, 0.25), bevel=0.035)
    sphere(g, mat(ORANGE, 0.3), 0.07, (0, -0.35, 0), (1, 0.6, 1))
    # Bells and legs.
    for s in (-1, 1):
        sphere(g, mat(YELLOW, 0.3), 0.3, (s * 0.56, 0.05, 0.78), (1, 0.9, 0.62)).rotation_euler = Euler((0, math.radians(s * 34), 0))
        box(g, blue, (0.12, 0.14, 0.32), (s * 0.5, 0, -0.95), (0, s * -28, 0), bevel=0.05)
    box(g, blue, (0.1, 0.12, 0.2), (0, 0, 1.0), bevel=0.04)
    g = "moon"
    me = bpy.data.meshes.new("moon")
    bpy.ops.mesh.primitive_uv_sphere_add(segments=64, ring_count=32, radius=0.62, location=(1.12, 0.45, 0.82))
    moon = bpy.context.object
    moon.scale = (1, 0.55, 1)
    bpy.ops.mesh.primitive_uv_sphere_add(segments=64, ring_count=32, radius=0.56, location=(1.42, 0.45, 1.02))
    cut = bpy.context.object
    cut.scale = (1, 0.9, 1)
    b = moon.modifiers.new("cut", "BOOLEAN")
    b.object = cut
    b.operation = "DIFFERENCE"
    bpy.context.view_layer.objects.active = moon
    bpy.ops.object.modifier_apply(modifier="cut")
    bpy.data.objects.remove(cut)
    smooth(moon, 0.04, 4)
    put(moon, g, mat(YELLOW, 0.32), moon.location)
    g = "stars"
    star(g, mat(YELLOW, 0.3), 0.2, 0.1, (-1.12, -0.1, 0.98), (0, 12, 0))
    star(g, mat(YELLOW, 0.3), 0.13, 0.08, (1.4, -0.1, -0.28), (0, -10, 0))
    return {"moon": 0, "clock": 0, "stars": 1}


def scene_ladder():
    """Push-Up Ladder: four steps, each taller than the last, and an arrow up."""
    cols = [mat(BLUE, 0.32), mat(BLUE, 0.32), mat(BLUE, 0.32), mat(BLUE, 0.32)]
    groups = {}
    for i in range(4):
        h = 0.5 + i * 0.42
        g = f"step{i}"
        box(g, cols[i], (0.5, 0.6, h), (-0.85 + i * 0.57, 0, -1.0 + h / 2), bevel=0.1)
        box(g, mat(WHITE, 0.3), (0.3, 0.06, 0.1), (-0.85 + i * 0.57, -0.31, -1.0 + h - 0.2), bevel=0.03)
        groups[g] = 0
    g = "arrow"
    org = mat(ORANGE, 0.3)
    pts = [(-0.14, -0.5), (0.14, -0.5), (0.14, 0.1), (0.36, 0.1), (0.0, 0.52), (-0.36, 0.1), (-0.14, 0.1)]
    prism(g, org, pts, 0.24, (-0.55, -0.1, 0.62), (0, 38, 0), bevel=0.06)
    groups[g] = 1
    return groups




# ---------------------------------------------------------------------------- more shapes


def cone(group, m, r1, r2, depth, loc=(0, 0, 0), rot=(0, 0, 0), bevel=0.04, seg=5):
    bpy.ops.mesh.primitive_cone_add(vertices=96, radius1=r1, radius2=r2, depth=depth)
    o = bpy.context.object
    smooth(o, bevel, seg)
    return put(o, group, m, loc, rot)


def tube(group, m, pts, r, poly=False):
    """A rope through points (x, y, z), its ends capped."""
    cu = bpy.data.curves.new("t", "CURVE")
    cu.dimensions = "3D"
    cu.bevel_depth = r
    cu.bevel_resolution = 10
    cu.use_fill_caps = True
    if poly:
        sp = cu.splines.new("POLY")
        sp.points.add(len(pts) - 1)
        for p_, c in zip(sp.points, pts):
            p_.co = (c[0], c[1], c[2], 1)
    else:
        sp = cu.splines.new("BEZIER")
        sp.bezier_points.add(len(pts) - 1)
        for b, c in zip(sp.bezier_points, pts):
            b.co = c
            b.handle_left_type = b.handle_right_type = "AUTO"
    o = bpy.data.objects.new("t", cu)
    bpy.context.collection.objects.link(o)
    o.data.materials.append(m)
    o["group"] = group
    return o


def cut(o, cutter):
    b = o.modifiers.new("cut", "BOOLEAN")
    b.object = cutter
    b.operation = "DIFFERENCE"
    bpy.context.view_layer.objects.active = o
    for mod in list(o.modifiers):
        if mod.name != "cut":
            continue
        bpy.ops.object.modifier_apply(modifier="cut")
    bpy.data.objects.remove(cutter)
    return o


def heart_pts(k=1.0):
    out = []
    for i in range(72):
        t = i / 72 * math.tau
        x = 16 * math.sin(t) ** 3
        z = 13 * math.cos(t) - 5 * math.cos(2 * t) - 2 * math.cos(3 * t) - math.cos(4 * t)
        out.append((x / 17 * k, z / 17 * k))
    return out


def drop_pts(w=0.55, h=1.0, sharp=1.6):
    """A flame or a drop: round at the bottom, a point at the top."""
    out = []
    for i in range(64):
        t = i / 64 * math.tau
        out.append((w * math.sin(t) * abs(math.sin(t / 2)) ** sharp, h * math.cos(t)))
    out.reverse()
    return out


def lens_pts(w=0.32, h=0.75):
    """A leaf: pointed at both ends."""
    out = []
    n = 24
    for i in range(n + 1):
        z = -h + 2 * h * i / n
        out.append((w * (1 - (z / h) ** 2), z))
    for i in range(1, n):
        z = h - 2 * h * i / n
        out.append((-w * (1 - (z / h) ** 2), z))
    return out


def arrow_pts(k=1.0):
    return [(x * k, z * k) for x, z in [(-0.14, -0.5), (0.14, -0.5), (0.14, 0.1), (0.36, 0.1), (0.0, 0.52), (-0.36, 0.1), (-0.14, 0.1)]]


def badge(group, c, loc, r=0.34):
    """A round badge facing you; its symbol goes 0.1 in front of `loc`."""
    cyl(group, mat(c, 0.3), r, 0.16, loc, (90, 0, 0), bevel=0.06)
    return (loc[0], loc[1] - 0.1, loc[2])


def leaf(group, loc, k=1.0, rot=(0, 0, -30)):
    g = mat(GREEN, 0.35)
    prism(group, g, lens_pts(0.32 * k, 0.7 * k), 0.14 * k, loc, (0, rot[2], 0), bevel=0.05 * k)
    box(group, mat((0x22, 0x9A, 0x5C), 0.4), (0.03 * k, 0.04 * k, 1.1 * k), (loc[0], loc[1] - 0.08 * k, loc[2]), (0, rot[2], 0), bevel=0.012, seg=3)


def crescent(group, m, R, loc, depth=0.55):
    bpy.ops.mesh.primitive_uv_sphere_add(segments=64, ring_count=32, radius=R, location=loc)
    moon = bpy.context.object
    moon.scale = (1, depth, 1)
    bpy.ops.mesh.primitive_uv_sphere_add(segments=64, ring_count=32, radius=R * 0.9, location=(loc[0] + R * 0.48, loc[1], loc[2] + R * 0.32))
    c = bpy.context.object
    c.scale = (1, 0.9 / depth * depth * 1.8, 1)
    cut(moon, c)
    smooth(moon, 0.04, 4)
    return put(moon, group, m, loc)


def clock_face(group, loc, r, body, hands=((0, 0.5), (90, 0.35))):
    """A round clock: its body, a white face, twelve ticks and hands (angle from 12, length share)."""
    cyl(group, mat(body, 0.32), r, r * 0.42, loc, (90, 0, 0), bevel=r * 0.12)
    fy = loc[1] - r * 0.22
    cyl(group, mat(WHITE, 0.35), r * 0.8, r * 0.1, (loc[0], fy, loc[2]), (90, 0, 0), bevel=r * 0.04)
    for i in range(12):
        a = math.radians(i * 30)
        big = i % 3 == 0
        box(group, mat(NAVY if big else GREY, 0.4), (r * 0.06, r * 0.05, r * (0.15 if big else 0.08)),
            (loc[0] + r * 0.65 * math.sin(a), fy - r * 0.07, loc[2] + r * 0.65 * math.cos(a)), (0, -i * 30, 0), bevel=r * 0.025, seg=3)
    for ang, ln in hands:
        a = math.radians(ang)
        L = r * 0.62 * ln / 0.5
        box(group, mat(NAVY if ln < 0.45 else ORANGE, 0.35), (r * 0.08, r * 0.05, L),
            (loc[0] + math.sin(a) * L / 2, fy - r * 0.1, loc[2] + math.cos(a) * L / 2), (0, -ang, 0), bevel=r * 0.035, seg=4)
    sphere(group, mat(NAVY, 0.3), r * 0.07, (loc[0], fy - r * 0.13, loc[2]), (1, 0.6, 1))
    return fy


# ---------------------------------------------------------------------------- My Health challenges


def scene_smoke():
    """Quit Smoking: a cigarette with its ember, and the no sign."""
    g = "cig"
    rot = (0, 32, 0)
    # Built along a line rising to the right.
    a = math.radians(20)
    def along(t):
        return (t * math.cos(a) - 0.2, 0, t * math.sin(a) - 0.25)
    cyl(g, mat(WHITE, 0.5), 0.2, 1.8, along(0.25), (0, 90 - 20, 0), bevel=0.04)
    cyl(g, mat(ORANGE, 0.45, grain=0.3), 0.205, 0.62, along(-0.95), (0, 90 - 20, 0), bevel=0.04)
    cyl(g, mat((0x8A, 0x8C, 0x93), 0.8, grain=0.6, coat=0), 0.198, 0.16, along(1.2), (0, 90 - 20, 0), bevel=0.05)
    em = mat((0xFF, 0x6A, 0x1F), 0.4)
    em.node_tree.nodes["Principled BSDF"].inputs["Emission Color"].default_value = lin((0xFF, 0x5A, 0x10))
    em.node_tree.nodes["Principled BSDF"].inputs["Emission Strength"].default_value = 3.0
    sphere(g, em, 0.17, along(1.3), (0.5, 1, 1)).rotation_euler = Euler((0, math.radians(90 - 20), 0))
    g = "smoke"
    for i, (x, z, r) in enumerate([(1.12, 0.48, 0.13), (1.3, 0.78, 0.17), (1.18, 1.14, 0.21)]):
        sphere(g, mat((0xE4, 0xE8, 0xF0), 0.7, coat=0), r, (x, 0.1, z))
    g = "ban"
    ban(g, 0.42, (-0.85, -0.75, 0.6), thick=0.075)
    return {"cig": 0, "smoke": 1, "ban": 1}


def scene_alcohol():
    """Quit Alcohol: a mug of beer with its foam, and the no sign."""
    g = "mug"
    amber = mat((0xF2, 0xA6, 0x2E), 0.25)
    cyl(g, amber, 0.62, 1.4, (0, 0, -0.15), bevel=0.08)
    for x in (-0.36, -0.12, 0.12, 0.36):
        box(g, mat((0xF8, 0xC8, 0x6A), 0.25), (0.06, 0.05, 1.05), (x, -0.6, -0.18), bevel=0.025, seg=4)
    torus(g, mat((0xF5, 0xB8, 0x4A), 0.25), 0.36, 0.11, (0.66, 0, -0.12), (90, 0, 0), scale=(0.8, 1, 1))
    foam = mat(WHITE, 0.55, coat=0)
    for x, z, r in [(-0.42, 0.62, 0.3), (-0.08, 0.7, 0.36), (0.3, 0.64, 0.32), (0.5, 0.52, 0.22), (-0.6, 0.5, 0.2), (0.1, 0.48, 0.3)]:
        sphere(g, foam, r, (x, -0.05, z))
    sphere(g, foam, 0.18, (-0.5, -0.5, 0.36), (1, 1, 1.4))
    g = "ban"
    ban(g, 0.42, (0.95, -0.75, 0.75), thick=0.075)
    return {"mug": 0, "ban": 1}


def scene_detox():
    """Digital Detox: a phone, its screen off with the power sign, and a leaf."""
    g = "phone"
    box(g, mat(NAVY, 0.3), (0.95, 0.16, 1.8), bevel=0.14)
    box(g, mat((0x2C, 0x4C, 0x8C), 0.15), (0.82, 0.02, 1.62), (0, -0.085, 0), bevel=0.08)
    box(g, mat(NAVY, 0.3), (0.26, 0.03, 0.06), (0, -0.1, 0.72), bevel=0.02, seg=3)
    w = mat(WHITE, 0.3)
    ring = torus(g, w, 0.2, 0.045, (0, -0.12, 0.0), (90, 0, 0))
    bpy.ops.mesh.primitive_cube_add(size=0.2, location=(0, -0.12, 0.2))
    cut(ring, bpy.context.object)
    box(g, w, (0.07, 0.05, 0.28), (0, -0.12, 0.14), bevel=0.03, seg=4)
    g = "leaf"
    leaf(g, (0.62, -0.4, -0.62), 0.75, (0, 0, -40))
    return {"phone": 0, "leaf": 1}


def foot(group, m, loc, rot, k=1.0):
    sphere(group, m, 0.42 * k, (loc[0], loc[1], loc[2]), (0.72, 0.3, 1.18)).rotation_euler = Euler((0, math.radians(rot), 0))
    a = math.radians(rot)
    for i, (dx, dz, r) in enumerate([(-0.2, 0.68, 0.13), (-0.02, 0.74, 0.1), (0.13, 0.7, 0.09), (0.25, 0.62, 0.08), (0.33, 0.52, 0.07)]):
        x = dx * math.cos(a) + dz * math.sin(a)
        z = -dx * math.sin(a) + dz * math.cos(a)
        sphere(group, m, r * k, (loc[0] + x * k, loc[1], loc[2] + z * k), (1, 0.6, 1))


def scene_move():
    """Move Every Day: two footprints, stepping."""
    foot("left", mat(BLUE, 0.32), (-0.62, 0, -0.55), 8, 1.35)
    foot("right", mat(ORANGE, 0.32), (0.6, 0, 0.45), -6, 1.35)
    return {"left": 0, "right": 0}


def scene_own():
    """Your Own Challenge: a target with a dart in the middle."""
    g = "target"
    for i, (r, c) in enumerate([(1.0, WHITE), (0.78, BLUE), (0.56, WHITE), (0.34, BLUE), (0.13, ORANGE)]):
        cyl(g, mat(c, 0.32), r, 0.2, (0, -0.06 * i, 0), (90, 0, 0), bevel=0.05)
    box(g, mat(YELLOW, 0.35), (0.12, 0.1, 0.9), (-0.38, 0.35, -0.85), (0, -22, 0), bevel=0.04)
    box(g, mat(YELLOW, 0.35), (0.12, 0.1, 0.9), (0.38, 0.35, -0.85), (0, 22, 0), bevel=0.04)
    g = "dart"
    a = math.radians(-28)
    def at(t):
        return (0.0 + t * 0.62, -0.35 - t * 0.78, 0.0 + t * 0.38)
    steel = mat(STEEL, 0.2, metal=0.6)
    cone(g, steel, 0.06, 0.0, 0.3, at(-0.08), (0, 0, 0), bevel=0)
    tube(g, mat(YELLOW, 0.3), [at(0.0), at(0.9)], 0.06, poly=True)
    tube(g, mat(ORANGE, 0.3), [at(0.9), at(1.25)], 0.08, poly=True)
    for dz in (-1, 1):
        prism(g, mat(ORANGE, 0.3), [(0, 0), (0.0, 0.32), (0.22 * dz, 0.42)], 0.03, (0, 0, 0), bevel=0.012)
    # The fins sit at the dart's end.
    fins = [o for o in bpy.data.objects if o.get("group") == "dart" and o.type == "MESH" and len(o.data.vertices) == 6]
    end = at(1.05)
    for f in fins:
        f.location = end
        f.rotation_euler = Euler((math.radians(60), math.radians(-28), math.radians(50)))
    return {"target": 0, "dart": 1}


# ---------------------------------------------------------------------------- Goals and Checks areas


def scene_sleep():
    g = "moon"
    crescent(g, mat(YELLOW, 0.32), 0.95, (-0.15, 0, -0.1))
    g = "zzz"
    zp = [(-0.3, 0.3), (0.3, 0.3), (0.3, 0.17), (-0.1, -0.17), (0.3, -0.17), (0.3, -0.3), (-0.3, -0.3), (-0.3, -0.17), (0.1, 0.17), (-0.3, 0.17)]
    for (x, z, k) in [(0.85, 0.15, 0.7), (1.15, 0.65, 0.55), (1.38, 1.05, 0.42)]:
        prism(g, mat(WHITE, 0.3), [(px * k, pz * k) for px, pz in zp], 0.14 * k, (x, -0.2, z), (0, 0, 0), bevel=0.035 * k, seg=4)
    return {"moon": 0, "zzz": 1}


def scene_fatigue():
    g = "battery"
    box(g, mat(WHITE, 0.3), (1.0, 0.6, 1.7), bevel=0.18)
    box(g, mat(GREY, 0.35), (0.42, 0.4, 0.2), (0, 0, 0.92), bevel=0.07)
    box(g, mat((0xE2, 0xE6, 0xEC), 0.4), (0.72, 0.05, 1.38), (0, -0.29, 0), bevel=0.06)
    box(g, mat(ORANGE, 0.3), (0.6, 0.1, 0.3), (0, -0.31, -0.48), bevel=0.06)
    g = "bolt"
    pts = [(-0.05, 0.62), (0.38, 0.62), (0.12, 0.12), (0.4, 0.12), (-0.2, -0.7), (-0.02, -0.08), (-0.3, -0.08)]
    prism(g, mat(YELLOW, 0.28), pts, 0.22, (0.78, -0.45, 0.2), (0, -8, 0), bevel=0.06)
    return {"battery": 0, "bolt": 1}


def scene_heart():
    g = "heart"
    prism(g, mat(RED, 0.3), heart_pts(1.05), 0.55, (0, 0.05, 0.05), bevel=0.2, seg=10)
    g = "ecg"
    pts = [(-1.45, -0.45, -0.05), (-0.55, -0.45, -0.05), (-0.38, -0.45, 0.35), (-0.18, -0.45, -0.55), (0.05, -0.45, 0.62), (0.25, -0.45, -0.2), (0.38, -0.45, -0.05), (1.45, -0.45, -0.05)]
    tube(g, mat(WHITE, 0.3), pts, 0.065, poly=True)
    return {"heart": 0, "ecg": 1}


def scene_meds():
    g = "pill"
    a = 40
    ax, az = math.sin(math.radians(a)), math.cos(math.radians(a))
    cyl(g, mat(ORANGE, 0.28), 0.38, 0.95, (0.42 * ax, 0, 0.42 * az), (0, a, 0), bevel=0.36, seg=14)
    cyl(g, mat(WHITE, 0.3), 0.38, 0.95, (-0.42 * ax, 0, -0.42 * az), (0, a, 0), bevel=0.36, seg=14)
    g = "clock"
    clock_face(g, (0.75, -0.6, -0.62), 0.42, BLUE, hands=((0, 0.5), (240, 0.35)))
    return {"pill": 0, "clock": 1}


def scene_symptoms():
    g = "note"
    box(g, mat(WHITE, 0.32), (1.25, 0.14, 1.6), (-0.2, 0.2, 0), bevel=0.1)
    box(g, mat(BLUE, 0.3), (1.25, 0.16, 0.32), (-0.2, 0.18, 0.68), bevel=0.08)
    for i, w in enumerate([0.8, 0.62, 0.75, 0.5]):
        box(g, mat(GREY, 0.4), (w, 0.04, 0.07), (-0.2 - (0.8 - w) / 2, 0.11, 0.3 - i * 0.28), bevel=0.03, seg=3)
    for x in (-0.55, 0.15):
        torus(g, mat(STEEL, 0.25, metal=0.6), 0.1, 0.03, (x, 0.1, 0.86), (0, 90, 0))
    g = "thermo"
    a = 24
    th = math.radians(a)
    cyl(g, mat(WHITE, 0.25), 0.13, 1.5, (0.75, -0.35, 0.0), (0, a, 0), bevel=0.12, seg=10)
    cyl(g, mat(RED, 0.3), 0.05, 0.9, (0.75 + 0.15 * math.sin(th) * -1, -0.48, -0.25 + 0.0), (0, a, 0), bevel=0.04)
    sphere(g, mat(RED, 0.3), 0.21, (0.75 - 0.75 * math.sin(th), -0.35, -0.75 * math.cos(th)))
    return {"note": 0, "thermo": 1}


def scene_labs():
    g = "flask"
    cone(g, mat(BLUE, 0.22), 0.82, 0.5, 0.75, (0, 0, -0.62), bevel=0.08)
    cone(g, mat((0xE8, 0xF1, 0xFB), 0.15), 0.5, 0.24, 0.6, (0, 0, 0.05), bevel=0.04)
    cyl(g, mat((0xE8, 0xF1, 0xFB), 0.15), 0.24, 0.5, (0, 0, 0.55), bevel=0.03)
    torus(g, mat(WHITE, 0.2), 0.25, 0.06, (0, 0, 0.82))
    for x, z, r in [(-0.3, -0.55, 0.08), (0.15, -0.7, 0.06), (0.32, -0.45, 0.05)]:
        sphere(g, mat((0x9F, 0xCB, 0xF7), 0.2), r, (x, -0.72, z))
    g = "bubbles"
    for x, z, r in [(-0.05, 1.12, 0.12), (0.22, 1.38, 0.09), (-0.16, 1.58, 0.07)]:
        sphere(g, mat((0x9F, 0xCB, 0xF7), 0.15), r, (x, -0.1, z))
    return {"flask": 0, "bubbles": 1}


def scene_mind():
    g = "lotus"
    pink, lilac = mat((0xF2, 0x8F, 0xB8), 0.32), mat((0xB6, 0x9C, 0xF0), 0.32)
    cyl(g, mat(GREEN, 0.35), 1.0, 0.1, (0, 0.1, -0.78), (0, 0, 0), bevel=0.05)
    for ang in [-70, -42, 42, 70]:
        a = math.radians(ang)
        sphere(g, lilac, 0.42, (0.75 * math.sin(a), 0.2, -0.55 + 0.75 * math.cos(a) * 0.6), (0.5, 0.3, 1.25)).rotation_euler = Euler((0, a, 0))
    for ang in [-24, 0, 24]:
        a = math.radians(ang)
        sphere(g, pink, 0.46, (0.6 * math.sin(a), -0.05 - (0.12 if ang == 0 else 0), -0.4 + 0.6 * math.cos(a)), (0.52, 0.3, 1.25)).rotation_euler = Euler((0, a, 0))
    sphere(g, mat(YELLOW, 0.3), 0.18, (0, -0.35, -0.55), (1, 0.6, 0.8))
    g = "sparkle"
    star(g, mat(YELLOW, 0.3), 0.18, 0.08, (-1.0, -0.2, 0.75))
    star(g, mat(YELLOW, 0.3), 0.12, 0.07, (1.05, -0.2, 0.45))
    return {"lotus": 0, "sparkle": 1}


def scene_women():
    g = "venus"
    rose = mat((0xE5, 0x5C, 0x8A), 0.3)
    torus(g, rose, 0.55, 0.15, (0, 0, 0.35), (90, 0, 0))
    box(g, rose, (0.28, 0.28, 0.95), (0, 0, -0.62), bevel=0.11)
    box(g, rose, (0.8, 0.28, 0.26), (0, 0, -0.62), bevel=0.11)
    g = "drop"
    c = badge(g, WHITE, (0.75, -0.5, -0.55), 0.32)
    prism(g, mat(RED, 0.3), drop_pts(0.13, 0.19, 1.2), 0.07, (c[0], c[1], c[2] - 0.02), bevel=0.03)
    return {"venus": 0, "drop": 1}


def scene_men():
    g = "mars"
    blue = mat(BLUE, 0.3)
    torus(g, blue, 0.55, 0.15, (-0.2, 0, -0.25), (90, 0, 0))
    a = math.radians(45)
    box(g, blue, (0.28, 0.28, 0.85), (0.3, 0, 0.25), (0, 45, 0), bevel=0.11)
    prism(g, blue, [(-0.36, -0.18), (0.0, 0.32), (0.36, -0.18)], 0.28, (0.62, 0, 0.57), (0, 45, 0), bevel=0.09)
    g = "heart"
    c = badge(g, WHITE, (0.8, -0.5, -0.75), 0.32)
    prism(g, mat(RED, 0.3), heart_pts(0.2), 0.08, c, bevel=0.03)
    return {"mars": 0, "heart": 1}


def scene_fatloss():
    g = "flame"
    prism(g, mat(ORANGE, 0.3), drop_pts(0.72, 1.05, 1.4), 0.5, (0, 0.1, 0), bevel=0.16, seg=8)
    prism(g, mat(YELLOW, 0.3), drop_pts(0.4, 0.6, 1.4), 0.3, (0, -0.2, -0.35), bevel=0.1, seg=8)
    g = "arrow"
    c = badge(g, GREEN, (0.82, -0.55, -0.7), 0.34)
    prism(g, mat(WHITE, 0.3), arrow_pts(0.45), 0.08, c, (0, 180, 0), bevel=0.03)
    return {"flame": 0, "arrow": 1}


def scene_gain():
    g = "scale"
    box(g, mat(WHITE, 0.3), (1.75, 0.24, 1.75), bevel=0.22)
    box(g, mat(NAVY, 0.3), (0.72, 0.05, 0.32), (0, -0.13, 0.5), bevel=0.08)
    box(g, mat(ORANGE, 0.3), (0.04, 0.04, 0.22), (0.06, -0.16, 0.5), (0, 25, 0), bevel=0.015, seg=3)
    for x in (-0.4, 0.4):
        box(g, mat((0xE3, 0xE7, 0xED), 0.4), (0.55, 0.05, 0.8), (x, -0.13, -0.25), bevel=0.1)
    g = "arrow"
    c = badge(g, ORANGE, (0.85, -0.7, 0.6), 0.34)
    prism(g, mat(WHITE, 0.3), arrow_pts(0.45), 0.08, c, bevel=0.03)
    return {"scale": 0, "arrow": 1}


def scene_recomp():
    g = "bell"
    k = mat(NAVY, 0.3)
    sphere(g, k, 0.82, (0, 0, -0.25), (1, 0.95, 0.92))
    torus(g, k, 0.5, 0.14, (0, 0, 0.62), (90, 0, 0), scale=(1, 0.85, 1))
    cyl(g, k, 0.5, 0.12, (0, 0, -1.0), bevel=0.04)
    box(g, mat(YELLOW, 0.3), (0.52, 0.06, 0.26), (0, -0.78, -0.2), bevel=0.06)
    g = "arrows"
    prism(g, mat(ORANGE, 0.3), arrow_pts(0.8), 0.18, (1.0, -0.3, 0.35), bevel=0.05)
    prism(g, mat(BLUE, 0.3), arrow_pts(0.8), 0.18, (1.38, -0.3, -0.25), (0, 180, 0), bevel=0.05)
    return {"bell": 0, "arrows": 1}


def scene_bulk():
    g = "dumbbell"
    steel = mat(STEEL, 0.22, metal=0.6)
    a = -14
    cyl(g, steel, 0.11, 2.6, (0, 0, 0), (0, 90 + a, 0), bevel=0.03)
    t = math.radians(a)
    for side in (-1, 1):
        for d, r, w in [(0.62, 0.62, 0.22), (0.86, 0.5, 0.18)]:
            x, z = side * d * math.cos(t), -side * d * math.sin(t)
            cyl(g, mat(BLUE, 0.3), r, w, (x, 0, z), (0, 90 + a, 0), bevel=0.06)
        x, z = side * 1.12 * math.cos(t), -side * 1.12 * math.sin(t)
        cyl(g, steel, 0.17, 0.12, (x, 0, z), (0, 90 + a, 0), bevel=0.03)
    g = "leaf"
    c = badge(g, GREEN, (1.2, -0.75, 0.95), 0.34)
    prism(g, mat(WHITE, 0.3), lens_pts(0.11, 0.21), 0.07, c, (0, -35, 0), bevel=0.025)
    return {"dumbbell": 0, "leaf": 1}


def scene_endurance():
    g = "watch"
    clock_face(g, (0, 0, -0.1), 0.95, ORANGE, hands=((0, 0.5), (65, 0.58)))
    cyl(g, mat(ORANGE, 0.3), 0.14, 0.3, (0, 0, 1.0), bevel=0.04)
    box(g, mat(NAVY, 0.35), (0.42, 0.24, 0.16), (0, 0, 1.18), bevel=0.06)
    box(g, mat(NAVY, 0.35), (0.2, 0.2, 0.14), (0.72, 0, 0.72), (0, -45, 0), bevel=0.05)
    g = "arrow"
    prism(g, mat(BLUE, 0.3), arrow_pts(1.0), 0.24, (1.05, -0.3, 0.75), (0, 35, 0), bevel=0.06)
    return {"watch": 0, "arrow": 1}


def scene_cardio():
    g = "rope"
    tube(g, mat(ORANGE, 0.35), [(-0.78, 0, -0.35), (-1.05, 0.05, 0.5), (-0.35, 0.1, 1.05), (0.45, 0.1, 1.02), (1.05, 0.05, 0.45), (0.8, 0, -0.35)], 0.07)
    for x, ang in ((-0.72, 12), (0.74, -12)):
        cyl(g, mat(YELLOW, 0.3), 0.15, 0.75, (x, 0, -0.75), (0, ang, 0), bevel=0.07)
        cyl(g, mat(NAVY, 0.35), 0.11, 0.1, (x + math.sin(math.radians(ang)) * 0.42, 0, -0.75 + 0.42), (0, ang, 0), bevel=0.03)
    g = "heart"
    c = badge(g, WHITE, (0.0, -0.4, -0.15), 0.36)
    prism(g, mat(RED, 0.3), heart_pts(0.24), 0.09, c, bevel=0.035)
    return {"rope": 0, "heart": 1}


SCENES_MORE = {
    "smoke": scene_smoke, "alcohol": scene_alcohol, "detox": scene_detox, "move": scene_move, "own": scene_own,
    "sleep": scene_sleep, "fatigue": scene_fatigue, "heart": scene_heart, "meds": scene_meds, "symptoms": scene_symptoms,
    "labs": scene_labs, "mind": scene_mind, "women": scene_women, "men": scene_men,
    "fatloss": scene_fatloss, "gain": scene_gain, "recomp": scene_recomp, "bulk": scene_bulk, "endurance": scene_endurance, "cardio": scene_cardio,
}



# ---------------------------------------------------------------------------- Diet plans: plates, seen from above


def roti(group, loc, r=0.42, rot=0):
    o = cyl(group, mat((0xEC, 0xC4, 0x86), 0.75, grain=0.5, coat=0), r, 0.05, loc, (0, 0, 0), bevel=0.025)
    o.rotation_euler = Euler((math.radians(6), math.radians(4), math.radians(rot)))
    for dx, dy, rr in [(0.12, 0.05, 0.06), (-0.15, -0.1, 0.05), (0.02, -0.2, 0.045), (-0.05, 0.18, 0.04)]:
        sphere(group, mat((0x9C, 0x62, 0x2A), 0.8, coat=0), rr * r / 0.42, (loc[0] + dx * r / 0.42, loc[1] + dy * r / 0.42, loc[2] + 0.02), (1, 1, 0.25))
    return o


def katori(group, loc, r, fill, grain=0.0, steel=None):
    steel = steel or mat((0xC9, 0xCE, 0xD6), 0.22, metal=0.85)
    cyl(group, steel, r, 0.28, (loc[0], loc[1], loc[2] + 0.14), bevel=0.05)
    cyl(group, mat(fill, 0.45, grain=grain, coat=0.1), r * 0.84, 0.04, (loc[0], loc[1], loc[2] + 0.27), bevel=0.02)


def diet_thali():
    g = "plate"
    steel = mat((0xC9, 0xCE, 0xD6), 0.22, metal=0.85)
    cyl(g, steel, 1.45, 0.1, (0, 0, 0), bevel=0.05)
    cyl(g, mat((0xB9, 0xBF, 0xC8), 0.25, metal=0.85), 1.26, 0.03, (0, 0, 0.06), bevel=0.01)
    katori(g, (-0.72, 0.62, 0.06), 0.36, (0xF0, 0xB8, 0x2E), steel=steel)        # dal
    katori(g, (0.0, 0.86, 0.06), 0.36, (0x7E, 0xA8, 0x3A), grain=0.4, steel=steel)  # sabzi
    katori(g, (0.72, 0.62, 0.06), 0.36, (0xF7, 0xF4, 0xEC), steel=steel)        # curd
    sphere(g, mat((0xF6, 0xF2, 0xE6), 0.7, grain=1.2, coat=0), 0.5, (-0.35, -0.3, 0.1), (1.05, 0.9, 0.5))  # rice
    roti(g, (0.5, -0.3, 0.1), 0.5, 10)
    roti(g, (0.58, -0.4, 0.15), 0.48, -25)
    for x, y in [(-0.95, -0.15), (-0.88, -0.55)]:
        cyl(g, mat((0x9B, 0xC9, 0x6A), 0.4), 0.13, 0.05, (x, y, 0.1), (20, 10, 0), bevel=0.015)
    sphere(g, mat(RED, 0.3), 0.1, (-0.7, -0.78, 0.13))
    return {"plate": 0}


def diet_protein():
    g = "plate"
    cyl(g, mat(NAVY, 0.3), 1.42, 0.12, (0, 0, 0), bevel=0.06)
    cyl(g, mat((0x2E, 0x40, 0x6C), 0.32), 1.15, 0.03, (0, 0, 0.07), bevel=0.012)
    paneer = mat((0xF4, 0xE6, 0xC4), 0.55, grain=0.4, coat=0)
    for x, y, a in [(-0.55, 0.35, 10), (-0.2, 0.45, -15), (-0.38, 0.05, 30), (-0.7, -0.02, -5), (-0.05, 0.12, 5)]:
        box(g, paneer, (0.3, 0.3, 0.26), (x, y, 0.23), (0, 0, a), bevel=0.05)
        box(g, mat((0xC9, 0x7A, 0x2E), 0.5), (0.31, 0.05, 0.27), (x, y - 0.0, 0.23), (0, 0, a + 45), bevel=0.02, seg=3)
    for x, y in [(0.45, 0.42), (0.75, 0.15)]:
        sphere(g, mat(WHITE, 0.35), 0.26, (x, y, 0.16), (1.25, 1, 0.45))
        sphere(g, mat((0xF8, 0xB8, 0x24), 0.35), 0.13, (x, y, 0.25), (1.1, 1, 0.35))
    for x, y in [(0.25, -0.45), (0.5, -0.55), (0.38, -0.25), (0.65, -0.35)]:
        sphere(g, mat((0x3E, 0x9A, 0x4C), 0.5, grain=0.6, coat=0), 0.17, (x, y, 0.25), (1, 1, 0.8))
        cyl(g, mat((0x8C, 0xC4, 0x6A), 0.45), 0.05, 0.25, (x, y, 0.12), bevel=0.015)
    for i in range(9):
        a = i * 2.4
        sphere(g, mat((0xE0, 0xB8, 0x78), 0.5), 0.08, (-0.45 + 0.22 * math.cos(a) * (i % 3) / 2, -0.55 + 0.2 * math.sin(a) * (i % 3) / 2, 0.14))
    return {"plate": 0}


def diet_lean():
    g = "plate"
    bowl = mat(WHITE, 0.3)
    bpy.ops.mesh.primitive_uv_sphere_add(segments=96, ring_count=48, radius=1.35, location=(0, 0, 0.75))
    b = bpy.context.object
    b.scale = (1, 1, 0.62)
    bpy.ops.object.transform_apply(scale=True)
    bpy.ops.mesh.primitive_cube_add(size=3, location=(0, 0, 0.75 + 1.5))
    cut(b, bpy.context.object)
    sol = b.modifiers.new("solid", "SOLIDIFY")
    sol.thickness = 0.08
    smooth(b, 0.0)
    put(b, g, bowl, b.location)
    leaf = mat(GREEN, 0.45, coat=0.1)
    leaf2 = mat((0x8C, 0xC8, 0x5A), 0.45)
    import random
    rnd = random.Random(4)
    for i in range(26):
        a = rnd.random() * math.tau
        r = rnd.random() ** 0.7 * 0.95
        o = sphere(g, leaf if i % 2 else leaf2, 0.34, (r * math.cos(a), r * math.sin(a), 0.86 + (1 - r) * 0.22 + rnd.random() * 0.06), (1, 0.62, 0.14))
        o.rotation_euler = Euler((rnd.uniform(-0.5, 0.5), rnd.uniform(-0.5, 0.5), a))
    for x, y in [(0.35, -0.3), (-0.45, 0.35), (0.6, 0.35)]:
        sphere(g, mat(RED, 0.25), 0.16, (x, y, 1.08))
    for x, y in [(-0.35, -0.45), (-0.05, -0.62)]:
        cyl(g, mat((0xC8, 0xE6, 0xA8), 0.4), 0.19, 0.06, (x, y, 1.05), (15, 0, 0), bevel=0.015)
    tikka = mat((0xD9, 0x7A, 0x36), 0.5, grain=0.4, coat=0)
    for x, y, a in [(0.05, 0.15, 10), (0.3, 0.05, 40), (-0.18, -0.05, -20)]:
        box(g, tikka, (0.28, 0.28, 0.24), (x, y, 1.12), (8, 5, a), bevel=0.06)
    lemon = mat(YELLOW, 0.35)
    prism(g, lemon, [(0, 0)] + [(0.3 * math.cos(t), 0.3 * math.sin(t)) for t in [i / 12 * math.pi for i in range(13)]], 0.16, (0.72, -0.4, 1.05), (0, 70, 30), bevel=0.04)
    return {"plate": 0}


def diet_fuel():
    g = "plate"
    bowl = mat(ORANGE, 0.3)
    bpy.ops.mesh.primitive_uv_sphere_add(segments=96, ring_count=48, radius=1.2, location=(-0.15, 0.1, 0.7))
    b = bpy.context.object
    b.scale = (1, 1, 0.66)
    bpy.ops.object.transform_apply(scale=True)
    bpy.ops.mesh.primitive_cube_add(size=3, location=(-0.15, 0.1, 0.7 + 1.5))
    cut(b, bpy.context.object)
    sol = b.modifiers.new("solid", "SOLIDIFY")
    sol.thickness = 0.08
    smooth(b, 0.0)
    put(b, g, bowl, b.location)
    cyl(g, mat((0xE8, 0xD2, 0xA6), 0.8, grain=1.4, coat=0), 1.1, 0.1, (-0.15, 0.1, 0.68), bevel=0.05)
    for x, y in [(-0.45, 0.2), (-0.2, 0.42), (0.1, 0.3), (-0.05, 0.02)]:
        cyl(g, mat((0xF6, 0xE7, 0xA6), 0.45), 0.19, 0.07, (x, y, 0.77), (6, 4, 0), bevel=0.03)
        sphere(g, mat((0xE9, 0xD6, 0x8E), 0.5), 0.05, (x, y, 0.81), (1, 1, 0.4))
    for x, y in [(-0.55, -0.2), (-0.4, -0.35), (-0.25, -0.22), (0.25, -0.2), (0.38, -0.05)]:
        sphere(g, mat((0x4B, 0x3C, 0x9E), 0.25), 0.11, (x, y, 0.8))
    tube(g, mat((0xF2, 0xA0, 0x2E), 0.15), [(-0.7, 0.0, 0.78), (-0.3, -0.05, 0.8), (0.1, 0.1, 0.8), (0.4, 0.25, 0.78)], 0.035)
    ban_ = tube(g, mat(YELLOW, 0.35), [(0.45, -1.05, 0.2), (0.95, -0.85, 0.22), (1.28, -0.4, 0.22), (1.32, 0.1, 0.2)], 0.22)
    ban_.data.bevel_mode = "ROUND"
    # Taper the banana to its ends.
    sp = ban_.data.splines[0]
    for i, bp in enumerate(sp.bezier_points):
        bp.radius = [0.35, 1.0, 1.0, 0.45][i]
    cyl(g, mat((0x6A, 0x50, 0x2E), 0.5), 0.045, 0.16, (1.33, 0.2, 0.2), (85, 0, 0), bevel=0.015)
    return {"plate": 0}


SCENES_DIET = {"thali": diet_thali, "protein": diet_protein, "lean": diet_lean, "fuel": diet_fuel}

SCENES = {"meal": scene_meal, "sugar": scene_sugar, "fried": scene_fried, "night": scene_night, "ladder": scene_ladder, **SCENES_MORE, **SCENES_DIET}

# ---------------------------------------------------------------------------- stage

bpy.ops.wm.read_factory_settings(use_empty=True)
sc = bpy.context.scene
sc.render.engine = "CYCLES"
sc.cycles.device = "CPU"
sc.cycles.samples = SAMPLES
sc.cycles.use_denoising = True
sc.render.film_transparent = True
sc.render.resolution_x = SIZE
sc.render.resolution_y = SIZE
sc.render.image_settings.file_format = "PNG"
sc.render.image_settings.color_mode = "RGBA"
sc.view_settings.view_transform = "Standard"
sc.view_settings.look = "None"

world = bpy.data.worlds.new("w")
sc.world = world
world.use_nodes = True
world.node_tree.nodes["Background"].inputs["Color"].default_value = (0.82, 0.86, 0.95, 1)
world.node_tree.nodes["Background"].inputs["Strength"].default_value = 0.75

root = bpy.data.objects.new("root", None)
bpy.context.collection.objects.link(root)
layers = SCENES[NAME]()
# Turn the whole model a little, as the challenge art is: a three-quarter view from slightly above.
for o in list(bpy.data.objects):
    if "group" in o:
        o.parent = root
root.rotation_euler = Euler((math.radians(52), 0, 0)) if NAME in SCENES_DIET else Euler((math.radians(12), 0, math.radians(-22)))


def light(name, loc, energy, size, color=(1, 1, 1)):
    d = bpy.data.lights.new(name, "AREA")
    d.energy = energy
    d.size = size
    d.color = color
    o = bpy.data.objects.new(name, d)
    bpy.context.collection.objects.link(o)
    o.location = loc
    o.rotation_euler = (Vector((0, 0, 0)) - Vector(loc)).to_track_quat("-Z", "Y").to_euler()


light("key", (-4, -5, 6), 900, 4)
light("fill", (5, -4, 1), 260, 5, (0.9, 0.94, 1))
light("rim", (2, 5, 4), 420, 3)

cam_d = bpy.data.cameras.new("cam")
cam_d.lens = 85
cam = bpy.data.objects.new("cam", cam_d)
bpy.context.collection.objects.link(cam)
cam.location = (0, -15, 0.6)
cam.rotation_euler = (Vector((0, 0, 0.05)) - cam.location).to_track_quat("-Z", "Y").to_euler()
sc.camera = cam
cam_d.sensor_width = 36
# Frame: everything fits with a margin.
cam_d.lens = 105

os.makedirs(OUT, exist_ok=True)
objs = [o for o in bpy.data.objects if "group" in o]
groups = sorted(set(o["group"] for o in objs))
# The whole picture first (for checking), then each group with the rest held out.
if not os.environ.get("SKIPALL"):
    sc.render.filepath = os.path.join(OUT, f"{NAME}_all.png")
    bpy.ops.render.render(write_still=True)
for g in ([] if os.environ.get("ONLYALL") else groups):
    for o in objs:
        o.is_holdout = o["group"] != g
    sc.render.filepath = os.path.join(OUT, f"{NAME}_{g}.png")
    bpy.ops.render.render(write_still=True)
print("LAYERS", NAME, layers)
