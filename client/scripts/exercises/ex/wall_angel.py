# Wall angel: back, head and hips against a wall, arms in a goalpost shape with the backs of the arms on the wall;
# slide the arms up overhead and back down, keeping contact.
import sys, math; sys.path.insert(0, '/home/claude/work')
from exlib import *

ex = Exercise('wall-angel', ['traps', 'rear-delts', 'rear-shoulder'])
H = ex.height / 1.91
N, T = rep(28, 6, 26, 8, order='up-first')
WALL_Y = 0.12 * H
ex.wall(y=WALL_Y, width=1.7, height=2.25 * H + 0.2)

def pose(f):
    t = T(f)
    ex.reset()
    ex.move_root(delta=(0, 0.0, -0.01))
    for side, sx in (('L', 1), ('R', -1)):
        r = ex.rest[f'foot.{side}']
        ex.leg(side, Vector((r.x, r.y - 0.12 * H, r.z)), (0, -1, 0), foot='flat')
        # goalpost -> overhead, arms against the wall
        up0 = Vector((sx, 0.06, 0.05)).normalized(); up1 = Vector((sx * 0.42, 0.06, 1)).normalized()
        fo0 = Vector((sx * 0.05, 0.08, 1)).normalized(); fo1 = Vector((sx * 0.2, 0.06, 1)).normalized()
        ex.arm_dirs(side, up0.lerp(up1, t).normalized(), fo0.lerp(fo1, t).normalized())
        ex.hand(side, thumb_dir=(-sx, 0, 0), palm_dir=(0, -1, 0), curl=(8, 12, 6))

ex.run(pose, N, camera=dict(az=28, el=6, lens=50))
