# Hip flexor stretch: half-kneeling, back knee on the floor under the hip, front foot flat with the knee over the
# ankle; tuck the pelvis and ease the hips forward until the front of the back hip stretches; arm on that side
# reaching up. Shown with the right knee down.
import sys, math; sys.path.insert(0, '/home/claude/work')
from exlib import *

ex = Exercise('hip-flexor-stretch', ['rectus_femoris:R', 'tfl:R', 'sartorius:R'])
H = ex.height / 1.91
FLOOR = 0.012
ex.mat(centre=(0, 0.05, 0), size=(0.7, 1.9))
N, T = rep(26, 16, 24, 8)

def pose(f):
    t = T(f)
    ex.reset()
    th = ex.L['thighR']
    knee_R = Vector((-0.1 * H, 0.22 * H, FLOOR + 0.05 * H))
    beta = math.radians(lerp(6, 24, t))                    # back thigh tilts forward as the hips go forward
    hip_R_target = knee_R + Vector((0, -th * math.sin(beta), th * math.cos(beta)))
    hipR = ex.joint('upperleg01.R')
    ex.move_root(delta=hip_R_target - hipR + Vector((0, 0, 0)), rot=((1, 0, 0), -3 * t))
    ex.bend_spine((1, 0, 0), -5 * t)
    ex.head_look((1, 0, 0), 4 * t)
    # back leg: knee down, shin flat behind, top of the foot on the floor
    ankR = knee_R + Vector((0, ex.L['shinR'] * 0.97, 0.02))
    ex.leg('R', ankR, (0, -1, -0.4), foot=Vector((0, 1, -0.2)))
    # front leg: foot flat ahead, shin roughly vertical
    hipL = ex.joint('upperleg01.L')
    ankL = Vector((0.12 * H, hipL.y - 0.42 * H, FLOOR + ex.ankle_h))
    ex.leg('L', ankL, (0.1, -1, 0.2), foot='flat')
    # right arm reaching up, left hand on the front knee
    u = Vector((-0.1, 0.02, 1)).normalized()
    ex.arm_dirs('R', Vector((-0.2, 0, -1)).normalized().lerp(u, smooth(t * 1.3)).normalized(),
                Vector((-0.1, -0.1, -1)).normalized().lerp(u, smooth(t * 1.3)).normalized())
    ex.hand('R', thumb_dir=(0, -1, 0), palm_dir=(1, 0, 0), curl=(10, 14, 8))
    kneeL = ex.joint('lowerleg01.L')
    ex.arm('L', kneeL + Vector((0.01, -0.02, 0.06)), (0.6, 0.4, 0))
    ex.hand('L', thumb_dir=(-1, 0, 0), palm_dir=(0, 0, -1), curl=(30, 40, 25))

ex.run(pose, N, camera=dict(az=78, el=8, lens=50))
