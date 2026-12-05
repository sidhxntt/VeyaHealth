# Arm circles and leg swings: arms out to the sides, make small then bigger circles; then, holding steady, swing one
# straight leg forward and back, relaxed, in a comfortable range.
import sys, math; sys.path.insert(0, '/home/claude/work')
from exlib import *

ex = Exercise('arm-circles-and-leg-swings', ['side-delts', 'front-delts'])
H = ex.height / 1.91
NA, NL, NB = 54, 52, 8       # circles, swings, blend between
N = NA + NB + NL + NB

def arms_out(side, sx, a, r):
    base = Vector((sx, 0, 0.02))
    d = (base + Vector((0, r * math.cos(a), r * math.sin(a)))).normalized()
    ex.arm_dirs(side, d, d)
    ex.hand(side, thumb_dir=(0, -1, 0.2), palm_dir=(0, 0, -1), curl=(10, 14, 8))

def arms_down(side, sx):
    d = Vector((sx * 0.14, 0.03, -1)).normalized()
    ex.arm_dirs(side, d, Vector((sx * 0.1, -0.1, -1)).normalized())
    ex.hand(side, thumb_dir=(0, -1, 0), palm_dir=(-sx, 0, 0), curl=(14, 22, 12))

def pose(f):
    ex.reset()
    for side in 'LR':
        r = ex.rest[f'foot.{side}']
    if f < NA:
        a = 2 * math.pi * 3 * f / NA                      # three circles, growing
        rad = 0.12 + 0.18 * f / NA
        for side, sx in (('L', 1), ('R', -1)):
            r = ex.rest[f'foot.{side}']
            ex.leg(side, Vector((r.x, r.y, r.z)), (0, -1, 0), foot='flat')
            arms_out(side, sx, -a * sx, rad)
        return
    g = f - NA
    up = min(1, g / NB) if g < NB else (1 if g < NB + NL else 1 - (g - NB - NL) / NB)
    swing = math.sin(2 * math.pi * 2 * (g - NB) / NL) if NB <= g < NB + NL else 0.0
    # weight on the left leg; the right leg swings
    ex.move_root(delta=(0.02 * up, 0, 0))
    rl, rr = ex.rest['foot.L'], ex.rest['foot.R']
    ex.leg('L', Vector((rl.x, rl.y, rl.z)), (0, -1, 0), foot='flat')
    hip = ex.joint('upperleg01.R'); Lg = ex.L['thighR'] + ex.L['shinR']
    ang = math.radians(38 * swing) if swing >= 0 else math.radians(24 * swing)
    d = Vector((0, -math.sin(ang), -math.cos(ang)))
    ank = hip + d * Lg * 0.985 + Vector((0, 0, 0.03 * up))
    ex.leg('R', ank, (0, -1, 0.1), foot=(Vector((0, -1, 0)), -10 * up))
    # arms out to the side for balance
    for side, sx in (('L', 1), ('R', -1)):
        out = Vector((sx * 0.14, 0.03, -1)).normalized().lerp(Vector((sx, 0, -0.35)).normalized(), up).normalized()
        ex.arm_dirs(side, out, out)
        ex.hand(side, thumb_dir=(0, -1, 0), palm_dir=(0, 0, -1), curl=(10, 14, 8))

ex.run(pose, N, camera=dict(az=48, el=8, lens=50))
