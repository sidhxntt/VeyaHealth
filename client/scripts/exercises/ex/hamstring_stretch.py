# Hamstring stretch: one heel forward on the floor, toes up and that knee straight; soften the back knee and hinge
# forward from the hips with a long, flat back until the back of the front thigh stretches; hands rest on the thigh.
import sys, math; sys.path.insert(0, '/home/claude/work')
from exlib import *

ex = Exercise('hamstring-stretch', ['hamstrings:L', 'gastroc_medial:L', 'gastroc_lateral:L'])
H = ex.height / 1.91
N, T = rep(26, 16, 24, 8)

def pose(f):
    t = T(f)
    ex.reset()
    lean = 42 * t
    ex.move_root(delta=(0, 0.12 * H * t + 0.06 * H, -0.06 * H * t - 0.03 * H), rot=((1, 0, 0), lean))
    ex.head_look((1, 0, 0), -lean * 0.6)
    rl, rr = ex.rest['foot.L'], ex.rest['foot.R']
    # front (left) leg straight, heel down, toes up
    ex.leg('L', Vector((rl.x, rl.y - 0.36 * H, rl.z - 0.02)), (0, -1, 0.05), foot=(Vector((0, -1, 0)), 42))
    # back (right) leg: knee soft, foot flat
    ex.leg('R', Vector((rr.x, rr.y + 0.06 * H, rr.z)), (0, -1, 0), foot='flat')
    # hands on the front thigh, above the knee
    for side, sx in (('L', 1), ('R', -1)):
        hip = ex.joint('upperleg01.L'); knee = ex.joint('lowerleg01.L')
        p = hip.lerp(knee, 0.72) + Vector((sx * 0.06 * H - 0.02, -0.07 * H, 0.04 * H))
        ex.arm(side, p, (sx * 0.8, 0.3, 0.2))
        ex.hand(side, thumb_dir=(-sx, -0.3, 0), palm_dir=(0, 0.2, -1), curl=(18, 24, 12))

ex.run(pose, N, camera=dict(az=128, el=10, lens=50))
