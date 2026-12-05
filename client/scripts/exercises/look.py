# The house look: matte cream clay, soft studio light, a shadow on an invisible floor, transparent film.
import bpy, math
from mathutils import Vector

CREAM = (0.93, 0.89, 0.83, 1)
ACCENT = (0.93, 0.36, 0.20, 1)   # the working muscle

def clay(name='Clay', color=CREAM, rough=0.62):
    m = bpy.data.materials.new(name); m.use_nodes = True
    b = m.node_tree.nodes['Principled BSDF']
    b.inputs['Base Color'].default_value = color
    b.inputs['Roughness'].default_value = rough
    b.inputs['Specular IOR Level'].default_value = 0.35
    return m

def body_material(highlight_attr='work'):
    m = bpy.data.materials.new('Body'); m.use_nodes = True
    nt = m.node_tree; b = nt.nodes['Principled BSDF']
    b.inputs['Roughness'].default_value = 0.58
    b.inputs['Specular IOR Level'].default_value = 0.35
    b.inputs['Subsurface Weight'].default_value = 0.08
    b.inputs['Subsurface Radius'].default_value = (0.05, 0.03, 0.02)
    a = nt.nodes.new('ShaderNodeAttribute'); a.attribute_name = highlight_attr
    mix = nt.nodes.new('ShaderNodeMix'); mix.data_type = 'RGBA'
    mix.inputs['A'].default_value = CREAM; mix.inputs['B'].default_value = ACCENT
    nt.links.new(a.outputs['Fac'], mix.inputs['Factor'])
    nt.links.new(mix.outputs['Result'], b.inputs['Base Color'])
    return m

PALETTES = {
    # body, tendon, working muscle
    'cool': ((0.58, 0.58, 0.70, 1), (0.84, 0.83, 0.95, 1), (0.80, 0.08, 0.06, 1)),
    'cream': ((0.74, 0.68, 0.60, 1), (0.98, 0.95, 0.90, 1), (0.90, 0.28, 0.12, 1)),
}

def muscle_material(maps='/home/claude/work/muscles_4096', work_png=None, palette='cool', bump=1.0):
    """The écorché clay: relief from the baked height map (bellies, grooves, fibres), white tendons,
    darkened grooves, and the working muscle tinted from a UV mask."""
    import json
    hs = json.load(open(maps + '.json'))['hscale']
    body_c, tendon_c, work_c = PALETTES[palette]
    m = bpy.data.materials.new('Muscle'); m.use_nodes = True
    nt = m.node_tree; b = nt.nodes['Principled BSDF']; L = nt.links.new
    def tex(path, closest=False):
        n = nt.nodes.new('ShaderNodeTexImage'); n.image = bpy.data.images.load(path)
        n.image.colorspace_settings.name = 'Non-Color'; n.interpolation = 'Closest' if closest else 'Cubic'
        uv = nt.nodes.new('ShaderNodeUVMap'); uv.uv_map = 'UV'; L(uv.outputs['UV'], n.inputs['Vector'])
        return n
    h = tex(maps + '_height.png'); ten = tex(maps + '_tendon.png'); cav = tex(maps + '_cavity.png')
    # colour: clay -> tendon white, darkened in the grooves, then the working muscle on top
    c1 = nt.nodes.new('ShaderNodeMix'); c1.data_type = 'RGBA'
    c1.inputs['A'].default_value = body_c; c1.inputs['B'].default_value = tendon_c
    tf = nt.nodes.new('ShaderNodeMath'); tf.operation = 'MULTIPLY'; tf.inputs[1].default_value = 0.7
    L(ten.outputs['Color'], tf.inputs[0]); L(tf.outputs[0], c1.inputs['Factor'])
    if palette == 'cool':
        # a gentle purple gradient head to feet, on the rest shape (so it doesn't slide as he moves)
        tc = nt.nodes.new('ShaderNodeTexCoord'); sep = nt.nodes.new('ShaderNodeSeparateXYZ')
        L(tc.outputs['Generated'], sep.inputs['Vector'])
        ramp = nt.nodes.new('ShaderNodeValToRGB'); r = ramp.color_ramp; r.interpolation = 'EASE'
        r.elements[0].position = 0.0; r.elements[0].color = (0.55, 0.50, 0.76, 1)
        r.elements[1].position = 1.0; r.elements[1].color = (0.70, 0.70, 0.86, 1)
        mid = r.elements.new(0.55); mid.color = (0.62, 0.60, 0.81, 1)
        L(sep.outputs['Z'], ramp.inputs['Fac']); L(ramp.outputs['Color'], c1.inputs['A'])
    cur = c1.outputs['Result']
    if work_png:
        wk = tex(work_png)
        c2 = nt.nodes.new('ShaderNodeMix'); c2.data_type = 'RGBA'; c2.inputs['B'].default_value = work_c
        L(cur, c2.inputs['A']); L(wk.outputs['Color'], c2.inputs['Factor']); cur = c2.outputs['Result']
    dark = nt.nodes.new('ShaderNodeMath'); dark.operation = 'MULTIPLY_ADD'
    L(cav.outputs['Color'], dark.inputs[0]); dark.inputs[1].default_value = -0.24; dark.inputs[2].default_value = 1.0
    c3 = nt.nodes.new('ShaderNodeMix'); c3.data_type = 'RGBA'; c3.blend_type = 'MULTIPLY'
    c3.inputs['Factor'].default_value = 1.0; L(cur, c3.inputs['A'])
    comb = nt.nodes.new('ShaderNodeCombineColor')
    for k in ('Red', 'Green', 'Blue'): L(dark.outputs[0], comb.inputs[k])
    L(comb.outputs['Color'], c3.inputs['B'])
    # the outline melts into the dark: colour falls off where the surface turns away from the camera
    lw = nt.nodes.new('ShaderNodeLayerWeight'); lw.inputs['Blend'].default_value = 0.35
    pw = nt.nodes.new('ShaderNodeMath'); pw.operation = 'POWER'; pw.inputs[1].default_value = 1.6
    L(lw.outputs['Facing'], pw.inputs[0])
    mf = nt.nodes.new('ShaderNodeMath'); mf.operation = 'MULTIPLY'; mf.inputs[1].default_value = 0.7
    L(pw.outputs[0], mf.inputs[0])
    c4 = nt.nodes.new('ShaderNodeMix'); c4.data_type = 'RGBA'; c4.inputs['B'].default_value = (0.17, 0.12, 0.30, 1)
    L(c3.outputs['Result'], c4.inputs['A']); L(mf.outputs[0], c4.inputs['Factor'])
    L(c4.outputs['Result'], b.inputs['Base Color'])
    # tendons a touch glossier
    rr = nt.nodes.new('ShaderNodeMapRange'); rr.inputs['To Min'].default_value = 0.52; rr.inputs['To Max'].default_value = 0.34
    L(ten.outputs['Color'], rr.inputs['Value']); L(rr.outputs['Result'], b.inputs['Roughness'])
    b.inputs['Specular IOR Level'].default_value = 0.4
    b.inputs['Subsurface Weight'].default_value = 0.2
    b.inputs['Subsurface Radius'].default_value = (0.09, 0.07, 0.08)
    mic = tex(maps + '_micro.png')
    bp = nt.nodes.new('ShaderNodeBump'); bp.inputs['Strength'].default_value = 1.0
    bp.inputs['Distance'].default_value = 0.0007 * bump
    sub = nt.nodes.new('ShaderNodeMath'); sub.operation = 'SUBTRACT'; sub.inputs[1].default_value = 0.5
    L(mic.outputs['Color'], sub.inputs[0]); L(sub.outputs[0], bp.inputs['Height'])
    L(bp.outputs['Normal'], b.inputs['Normal'])
    return m

def sculpt(body, maps, levels=2):
    """The big forms as real geometry: subdivide, displace by the baked height in rest pose, then the rig."""
    import json
    hs = json.load(open(maps + '.json'))['hscale']
    for m in list(body.modifiers):
        if m.type == 'SUBSURF': body.modifiers.remove(m)
    rig_mod = next(m for m in body.modifiers if m.type == 'ARMATURE')
    sub = body.modifiers.new('Sub', 'SUBSURF'); sub.levels = levels; sub.render_levels = levels
    img = bpy.data.images.load(maps + '_height.png'); img.colorspace_settings.name = 'Non-Color'
    t = bpy.data.textures.new('Height', 'IMAGE'); t.image = img; t.extension = 'EXTEND'
    t.use_interpolation = True
    dp = body.modifiers.new('Sculpt', 'DISPLACE'); dp.texture = t; dp.texture_coords = 'UV'; dp.uv_layer = 'UV'
    dp.direction = 'NORMAL'; dp.mid_level = 0.5; dp.strength = 2 * hs * 1.1
    # order: Sub -> Sculpt -> Rig
    for i, name in enumerate(('Sub', 'Sculpt', rig_mod.name)):
        while body.modifiers.find(name) != i:
            bpy.context.view_layer.objects.active = body
            bpy.ops.object.modifier_move_up(modifier=name) if body.modifiers.find(name) > i else bpy.ops.object.modifier_move_down(modifier=name)
    return body

def work_mask(maps, groups, out_png, blur=3.0):
    """A UV mask of the named muscle groups (e.g. ['biceps']), cut from the baked id map, softly edged."""
    import json, numpy as np
    from PIL import Image, ImageFilter
    meta = json.load(open(maps + '.json'))['muscles']
    # entries: a group ('quads'), a muscle ('rectus_femoris'), either with ':L' or ':R' for one side only
    ids = []
    for g in groups:
        name, _, side = g.partition(':')
        ids += [m['id'] for m in meta if name in (m['group'], m['name']) and (not side or m['side'] == side)]
    mid = np.array(Image.open(maps + '_id.png'))
    from scipy import ndimage
    a = np.isin(mid, ids)
    a = ndimage.binary_fill_holes(ndimage.binary_closing(a, iterations=14))          # one shape, no gaps between heads
    a = ndimage.binary_opening(a, iterations=3)                                        # no speckles at the edge
    lab, n = ndimage.label(a); sizes = ndimage.sum(a, lab, range(1, n + 1))
    a = np.isin(lab, [i + 1 for i, z in enumerate(sizes) if z > 0.05 * sizes.max()])   # and no stray islands
    Image.fromarray((a * 255).astype(np.uint8)).filter(ImageFilter.GaussianBlur(blur)).save(out_png)
    return out_png

def metal(name='Metal', color=(0.16, 0.15, 0.15, 1), rough=0.38):
    m = bpy.data.materials.new(name); m.use_nodes = True
    b = m.node_tree.nodes['Principled BSDF']
    b.inputs['Base Color'].default_value = color
    b.inputs['Roughness'].default_value = rough
    b.inputs['Metallic'].default_value = 0.6
    return m

def stage(target=(0, 0, 1.0), cam_from=(3.2, -4.6, 1.6), lens=50, res=(720, 960), samples=40, dark=False):
    s = bpy.context.scene
    s.render.engine = 'CYCLES'; s.cycles.device = 'CPU'
    s.cycles.samples = samples; s.cycles.use_denoising = True
    s.render.film_transparent = True
    s.render.resolution_x, s.render.resolution_y = res
    s.view_settings.view_transform = 'AgX'
    s.view_settings.look = 'AgX - Medium High Contrast'
    if dark:
        s.view_settings.exposure = -0.3
        s.cycles.filter_width = 2.0   # a softer pixel filter: edges against the black blend, not cut
    w = bpy.data.worlds.new('World'); s.world = w; w.use_nodes = True
    w.node_tree.nodes['Background'].inputs['Color'].default_value = (0.36, 0.33, 0.31, 1)
    w.node_tree.nodes['Background'].inputs['Strength'].default_value = 0.25
    # Floor that only catches shadows.
    bpy.ops.mesh.primitive_plane_add(size=20, location=(0, 0, 0))
    floor = bpy.context.object; floor.name = 'Floor'; floor.is_shadow_catcher = True
    # Key, fill and rim.
    def area(name, loc, energy, size, color=(1, 0.97, 0.93)):
        bpy.ops.object.light_add(type='AREA', location=loc)
        L = bpy.context.object; L.name = name; L.data.energy = energy; L.data.size = size; L.data.color = color
        d = Vector(target) - Vector(loc); L.rotation_euler = d.to_track_quat('-Z', 'Y').to_euler()
    if dark:
        # On black: a soft key, little fill, and two strong rims from behind to cut the figure out of the dark.
        w.node_tree.nodes['Background'].inputs['Color'].default_value = (0.20, 0.21, 0.26, 1)
        w.node_tree.nodes['Background'].inputs['Strength'].default_value = 0.12
        area('Key', (-1.4, -3.0, 3.6), 220, 2.6, (1.0, 0.98, 0.96))
        area('Fill', (3.4, -1.2, 1.3), 18, 3.0, (0.80, 0.84, 1.0))
        area('RimL', (-2.6, 2.4, 2.4), 150, 3.2, (0.80, 0.84, 1.0))
        area('RimR', (3.0, 2.2, 2.4), 170, 3.2, (0.84, 0.86, 1.0))
        area('Top', (0.4, 0.2, 4.4), 45, 1.2)
    else:
        area('Key', (2.6, -2.8, 3.6), 120, 2.4)
        area('Fill', (-3.2, -2.2, 1.8), 25, 3.0, (0.92, 0.95, 1.0))
        area('Rim', (-1.2, 3.0, 3.0), 140, 1.6)
    cam_data = bpy.data.cameras.new('Cam'); cam_data.lens = lens
    cam = bpy.data.objects.new('Cam', cam_data); s.collection.objects.link(cam)
    cam.location = cam_from
    cam.rotation_euler = (Vector(target) - Vector(cam_from)).to_track_quat('-Z', 'Y').to_euler()
    s.camera = cam
    return cam
