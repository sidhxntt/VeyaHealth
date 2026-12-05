# Goblet squat: hold one dumbbell upright against the chest, elbows down; squat down between the knees, chest tall,
# then stand.
import sys, math; sys.path.insert(0, '/home/claude/work')
from exlib import *

ex = Exercise('goblet-squat', ['quads', 'glutes', 'adductors'])
N, T = rep(28, 6, 22, 10)
H = ex.height / 1.91
TOE = math.radians(16)
db = ex.dumbbell(handle=0.14, bell_r=0.07, bell_w=0.07)

def pose(f):
    t = T(f)
    ex.reset()
    drop, back, lean = 0.42 * H * t, 0.1 * H * t, 26 * t
    ex.move_root(delta=(0, back, -drop), rot=((1, 0, 0), lean * 0.45))
    ex.bend_spine((1, 0, 0), lean * 0.4)
    ex.head_look((1, 0, 0), -lean * 0.8)
    for side, sx in (('L', 1), ('R', -1)):
        r = ex.rest[f'foot.{side}']
        ex.leg(side, Vector((r.x + sx * 0.06 * H, r.y, r.z)), (sx * 0.45, -1, 0), foot=((sx * math.sin(TOE), -math.cos(TOE), 0), 0))
    # the dumbbell stands upright in front of the chest; both hands cup the top bell
    chest = ex.joint('spine01'); up = (ex.joint('neck01') - chest).normalized()
    fwd = Vector((0, -1, 0)); fwd = (fwd - up * fwd.dot(up)).normalized()
    c = chest + fwd * 0.34 * H + up * 0.03 * H
    db.location = c; db.rotation_quaternion = Vector((0, 0, 1)).rotation_difference(up)
    top = c + up * 0.1
    for side, sx in (('L', 1), ('R', -1)):
        w = top + Vector((sx * 0.06, 0.015, -0.12))
        ex.arm(side, w, (sx * 0.3, 0.3, -1))
        ex.hand(side, thumb_dir=(0, -1, 0.4), palm_dir=(-sx, 0, 0.6), curl=(35, 45, 25), wrist_dir=(Vector((-sx * 0.5, -0.4, 1))))

ex.run(pose, N, camera=dict(az=50, el=7, lens=50))
