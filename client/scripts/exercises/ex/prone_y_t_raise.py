# Prone Y-T raise: lying face down, forehead just off the floor; thumbs up, lift the straight arms into a Y and
# lower, then out to the sides into a T and lower, squeezing the shoulder blades.
import sys, math; sys.path.insert(0, '/home/claude/work')
from exlib import *

ex = Exercise('prone-y-t-raise', ['rear-delts', 'traps', 'rear-shoulder'])
H = ex.height / 1.91
ex.mat(centre=(0, 0, 0), size=(0.8, 2.0))
N, K = keys((0, dict(y=0.0, tt=0.0, lift=0.0)), (16, dict(y=1.0, tt=0.0, lift=1.0)), (24, dict(y=1.0, tt=0.0, lift=1.0)),
            (38, dict(y=1.0, tt=0.0, lift=0.0)), (46, dict(y=0.0, tt=1.0, lift=0.0)), (60, dict(y=0.0, tt=1.0, lift=1.0)),
            (68, dict(y=0.0, tt=1.0, lift=1.0)), (82, dict(y=0.0, tt=1.0, lift=0.0)), (92, dict(y=0.0, tt=0.0, lift=0.0)))
Z0 = [None]

def pose(f):
    k = K(f)
    ex.reset()
    ex.move_root(rot=((1, 0, 0), 90), delta=(0, 0.35 * H, 0))          # face down, head towards -Y
    if Z0[0] is None:
        Z0[0] = ex.lowest(region=lambda p: abs(p.x) < 0.2) - 0.012
    ex.move_root(delta=(0, 0, -Z0[0]))
    ex.bend_spine((1, 0, 0), -6 * k['lift'], bones=('spine02', 'spine01'))
    ex.head_look((1, 0, 0), -4 - 4 * k['lift'])
    for side, sx in (('L', 1), ('R', -1)):
        ex.set_foot(side, Vector((0, 1, -0.55)))
        ydir = Vector((sx * 0.62, -0.78, 0)); tdir = Vector((sx, 0.05, 0))
        base = ydir.lerp(tdir, k['tt']).normalized()
        d = (base + Vector((0, 0, lerp(-0.01, 0.32, k['lift'])))).normalized()
        ex.arm_dirs(side, d, d)
        ex.hand(side, thumb_dir=(0, 0, 1), palm_dir=(0, 0, -1), curl=(30, 40, 25), thumb=(0, 0, 0))

ex.run(pose, N, camera=dict(az=28, el=20, lens=50))
