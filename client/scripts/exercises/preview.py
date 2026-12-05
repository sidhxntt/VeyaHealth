# Front and back previews of a figure in the house look: relaxed standing, arms a little out, palms to the thighs,
# on black, no highlight. python3 preview.py [--female]  ->  preview_<male|female>_<front|back>.png
import bpy, sys, math
sys.path.insert(0, '/home/claude/work')
import look, rigkit as rk
from mathutils import Vector

FEMALE = '--female' in sys.argv
FIG = '_female' if FEMALE else ''
NAME = 'female' if FEMALE else 'male'
bpy.ops.wm.open_mainfile(filepath=f'/home/claude/work/figure{FIG}.blend')
scene = bpy.context.scene
rig = bpy.data.objects['Rig']; body = bpy.data.objects['Body']
MAPS = f'/home/claude/work/muscles_4096{FIG}'
look.sculpt(body, MAPS)
body.data.materials.clear(); body.data.materials.append(look.muscle_material(MAPS, None, 'cool', bump=1.8))

def pose():
    rk.rest_pose(rig)
    for side, sx in (('L', 1), ('R', -1)):
        rk.aim(rig, f'upperarm01.{side}', (sx * 0.2, 0.03, -1))
        rk.aim(rig, f'upperarm02.{side}', (sx * 0.2, 0.03, -1))
        fore = Vector((sx * 0.14, -0.1, -1)).normalized()
        rk.aim(rig, f'lowerarm01.{side}', fore); rk.aim(rig, f'lowerarm02.{side}', fore)
        # neutral grip: thumb forward, palm to the thigh
        rk.twist_to(rig, f'lowerarm02.{side}', f'finger5-1.{side}', f'finger2-1.{side}', (0, -1, 0))
        rk.aim(rig, f'wrist.{side}', fore + Vector((-sx * 0.05, 0, 0)))
        lateral = (rk.head(rig, f'finger2-1.{side}') - rk.head(rig, f'finger5-1.{side}')).normalized()
        palm = Vector((-sx, 0, 0))
        for n in (2, 3, 4, 5):
            rk.curl_finger(rig, side, n, (14, 22, 12), lateral, palm)
        rk.curl_finger(rig, side, 1, (5, 12, 10), lateral, palm)

pose()
bpy.context.view_layer.update()
zs = [ (body.matrix_world @ v.co).z for v in body.data.vertices ]
h = max(zs)
target = (0, 0, h * 0.5)
cam = look.stage(target=target, cam_from=(0, -4.2 * h, h * 0.52), lens=85, res=(600, 900), samples=32, dark=True)
cam.data.sensor_fit = 'VERTICAL'; cam.data.sensor_height = 24
for view, rot in (('front', 0), ('back', math.pi)):
    rig.rotation_euler = (0, 0, rot)
    bpy.context.view_layer.update()
    scene.render.filepath = f'/home/claude/work/preview_{NAME}_{view}.png'
    bpy.ops.render.render(write_still=True)
    print('saved', view, flush=True)
