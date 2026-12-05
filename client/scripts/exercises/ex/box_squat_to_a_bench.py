# Box squat to a bench: a bench just behind, feet a little wider than the hips; sit the hips back and down until
# they lightly touch the bench, pause without relaxing, then stand up.
import sys, math; sys.path.insert(0, '/home/claude/work')
from exlib import *

ex = Exercise('box-squat-to-a-bench', ['quads', 'glutes', 'adductors'])
N, T = rep(26, 10, 22, 10)
H = ex.height / 1.91
TOE = math.radians(14)
ex.bench(loc=(0, 0.33 * H + 0.1, 0), length=1.1, height=0.45, yaw=90)

def pose(f):
    t = T(f)
    ex.reset()
    hip_rest_z = ex.hip_centre().z
    target_z = 0.45 + 0.1                          # hip joints just above the pad: glutes touching
    drop = (hip_rest_z - target_z) * t
    back = 0.2 * H * t; lean = 34 * t
    ex.move_root(delta=(0, back, -drop), rot=((1, 0, 0), lean * 0.45))
    ex.bend_spine((1, 0, 0), lean * 0.55)
    ex.head_look((1, 0, 0), -lean * 0.7)
    for side, sx in (('L', 1), ('R', -1)):
        r = ex.rest[f'foot.{side}']
        ex.leg(side, Vector((r.x + sx * 0.04 * H, r.y - 0.04, r.z)), (sx * 0.38, -1, 0),
               foot=((sx * math.sin(TOE), -math.cos(TOE), 0), 0))
        down = Vector((sx * 0.16, 0.03, -1)).normalized(); fwd = Vector((sx * 0.08, -1, 0.06)).normalized()
        d = down.lerp(fwd, smooth(t * 1.1)).normalized()
        ex.arm_dirs(side, d, d)
        ex.hand(side, thumb_dir=(0, -1, 0) if t < 0.5 else (-sx, 0, 0), palm_dir=(-sx, 0, 0) if t < 0.5 else (0, 0, -1), curl=(12, 18, 10))

ex.run(pose, N, camera=dict(az=62, el=8, lens=50))
