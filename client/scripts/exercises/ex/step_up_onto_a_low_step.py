# Step-up onto a low step: one foot flat on the step, push through that heel to stand up tall on the step, bring the
# other foot up; step down with the same leg first. Shown leading with the left leg.
import sys, math; sys.path.insert(0, '/home/claude/work')
from exlib import *

ex = Exercise('step-up-onto-a-low-step', ['quads', 'glutes'])
H = ex.height / 1.91
SH = 0.2
STEP_Y = -0.36 * H
ex.step(loc=(0, STEP_Y, 0), height=SH, size=(0.8, 0.42))
rl, rr = ex.rest['foot.L'], ex.rest['foot.R']
ah = rl.z
onL = Vector((rl.x, STEP_Y + 0.02, SH + ah)); onR = Vector((rr.x, STEP_Y + 0.02, SH + ah))
floorL = Vector((rl.x, rl.y, ah)); floorR = Vector((rr.x, rr.y, ah))
def mid(a, b, lift): return (a + b) / 2 + Vector((0, 0, lift))
F = lambda: dict()
N, K = keys(
    (0,  dict(L=floorL, R=floorR, root=Vector((0, 0, 0)), lean=0.0)),
    (10, dict(L=mid(floorL, onL, 0.22 * H), R=floorR, root=Vector((0, -0.02, -0.01)), lean=4.0)),
    (18, dict(L=onL, R=floorR, root=Vector((0, -0.06, -0.03)), lean=10.0)),
    (34, dict(L=onL, R=mid(floorR, onR, 0.16 * H), root=Vector((0, STEP_Y + 0.0, SH * 0.92)), lean=6.0)),
    (42, dict(L=onL, R=onR, root=Vector((0, STEP_Y, SH)), lean=0.0)),
    (50, dict(L=onL, R=onR, root=Vector((0, STEP_Y, SH)), lean=0.0)),
    (62, dict(L=onL, R=mid(floorR, onR, 0.1 * H), root=Vector((0, -0.12, 0.05)), lean=8.0)),
    (70, dict(L=onL, R=floorR, root=Vector((0, -0.06, -0.03)), lean=6.0)),
    (80, dict(L=mid(floorL, onL, 0.12 * H), R=floorR, root=Vector((0, -0.01, -0.01)), lean=2.0)),
    (88, dict(L=floorL, R=floorR, root=Vector((0, 0, 0)), lean=0.0)),
    (96, dict(L=floorL, R=floorR, root=Vector((0, 0, 0)), lean=0.0)))

def pose(f):
    k = K(f)
    ex.reset()
    ex.move_root(delta=k['root'], rot=((1, 0, 0), k['lean']))
    ex.bend_spine((1, 0, 0), k['lean'] * 0.4)
    for side, sx in (('L', 1), ('R', -1)):
        a = k[side]
        on_floor = abs(a.z - ah) < 0.01 or abs(a.z - (SH + ah)) < 0.01
        ex.leg(side, a, (sx * 0.12, -1, 0), foot='flat' if on_floor else (Vector((0, -1, 0)), -15))
        swing = 0.12 * math.sin(2 * math.pi * f / N) * (1 if side == 'L' else -1)
        d = Vector((sx * 0.12, swing, -1)).normalized()
        ex.arm_dirs(side, d, Vector((sx * 0.1, swing - 0.14, -1)).normalized())
        ex.hand(side, thumb_dir=(0, -1, 0), palm_dir=(-sx, 0, 0), curl=(14, 22, 12))

ex.run(pose, N, camera=dict(az=62, el=8, lens=50))
