# Hip thrust: upper back against the edge of a bench, feet flat and hip-width, a dumbbell held across the hips; drive
# through the heels and lift the hips until the body is level from knees to shoulders, chin tucked; lower slowly.
import sys, math; sys.path.insert(0, '/home/claude/work')
from exlib import *

ex = Exercise('hip-thrust', ['glutes', 'hamstrings'])
N, T = rep(20, 8, 26, 8, order='up-first')
H = ex.height / 1.91
BENCH_H = 0.42
ex.bench(loc=(0, 0.62 * H, 0), length=1.1, height=BENCH_H, yaw=90)
db = ex.dumbbell('DB', handle=0.2, bell_r=0.07, bell_w=0.07)
EDGE = Vector((0, 0.62 * H - 0.15, BENCH_H))

def pose(f):
    t = T(f)
    ex.reset()
    # torso angle: from about 30 degrees up (bottom) to level (top); head towards the bench (+Y)
    ang = lerp(32, 2, t)
    ex.move_root(rot=((1, 0, 0), -90 + ang))
    sh = (ex.joint('upperarm01.L') + ex.joint('upperarm01.R')) / 2
    # the shoulder blades rest on the bench edge: shoulders a little behind and above it
    back = Vector((0, math.sin(math.radians(ang)), -math.cos(math.radians(ang))))
    ex.move_root(delta=EDGE + Vector((0, 0.02, 0.09 * H)) - sh)
    ex.head_look((1, 0, 0), -ang * 0.8 + 18 * t)
    for side, sx in (('L', 1), ('R', -1)):
        hip = ex.joint(f'upperleg01.{side}')
        ank = Vector((sx * 0.12 * H, EDGE.y - 0.84 * H, ex.ankle_h))
        ex.leg(side, ank, (sx * 0.1, -0.3, 1), foot='flat')
    hc = ex.hip_centre()
    fwd = (ex.joint('spine01') - ex.joint('spine05')).normalized()
    up = fwd.cross(Vector((1, 0, 0))).normalized()
    if up.z < 0: up = -up
    db.location = hc + up * 0.14 * H + fwd * 0.02
    db.rotation_quaternion = Vector((0, 0, 1)).rotation_difference(Vector((1, 0, 0)))
    for side, sx in (('L', 1), ('R', -1)):
        ex.arm(side, db.location + Vector((sx * 0.08, 0.0, 0.035)), (sx, 0.3, 0.4))
        ex.hand(side, thumb_dir=(-sx, 0, 0), palm_dir=(0, 0, -1), curl=(55, 70, 40), thumb=(20, 30, 25))

ex.run(pose, N, camera=dict(az=72, el=10, lens=50))
