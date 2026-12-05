# Romanian deadlift: dumbbells in front of the thighs, knees soft; push the hips back and hinge forward with a flat
# back, the weights sliding down close to the legs to about mid-shin; drive the hips forward to stand.
import sys, math; sys.path.insert(0, '/home/claude/work')
from exlib import *

ex = Exercise('romanian-deadlift', ['hamstrings', 'glutes', 'lower-back'])
N, T = rep(28, 6, 24, 10)
H = ex.height / 1.91
dbs = {s: ex.dumbbell(f'DB{s}') for s in 'LR'}

def pose(f):
    t = T(f)
    ex.reset()
    lean = 72 * t
    ex.move_root(delta=(0, 0.16 * H * t, -0.035 * H * t), rot=((1, 0, 0), lean))
    ex.head_look((1, 0, 0), -lean * 0.45)
    for side, sx in (('L', 1), ('R', -1)):
        r = ex.rest[f'foot.{side}']
        ex.leg(side, Vector((r.x, r.y, r.z)), (0, -1, 0), foot='flat')
        # arms hang straight down, close to the legs
        d = Vector((-sx * 0.04, -0.03 - 0.06 * t, -1)).normalized()
        ex.arm_dirs(side, d, d)
        ex.hand(side, thumb_dir=(-sx, 0, 0), palm_dir=(0, 1, 0), curl=(62, 78, 45), thumb=(20, 35, 30))
        ex.in_hand(dbs[side], side, axis_dir=(1, 0, 0))

ex.run(pose, N, camera=dict(az=80, el=8, lens=50))
