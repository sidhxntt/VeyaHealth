# Bodyweight squat: feet a little wider than the hips, toes slightly out; sit the hips back and down until the
# thighs are about level, chest up, arms reaching forward for balance; stand back up.
import sys, math; sys.path.insert(0, '/home/claude/work')
from exlib import *

ex = Exercise('bodyweight-squat', ['quads', 'glutes', 'adductors'])
N, T = rep(28, 6, 22, 10)
H = ex.height / 1.91          # scale for the female figure
TOE = math.radians(14)

def pose(f):
    t = T(f)
    ex.reset()
    drop, back, lean = 0.40 * H * t, 0.13 * H * t, 38 * t
    ex.move_root(delta=(0, back, -drop), rot=((1, 0, 0), lean * 0.45))
    ex.bend_spine((1, 0, 0), lean * 0.55)
    ex.head_look((1, 0, 0), -lean * 0.75)
    for side, sx in (('L', 1), ('R', -1)):
        r = ex.rest[f'foot.{side}']
        ankle = Vector((r.x + sx * 0.035 * H, r.y, r.z))
        ex.leg(side, ankle, (sx * 0.38, -1, 0), foot=((sx * math.sin(TOE), -math.cos(TOE), 0), 0))
        # arms: from hanging to reaching forward at shoulder height
        down = Vector((sx * 0.16, 0.03, -1)).normalized(); fwd = Vector((sx * 0.08, -1, 0.06)).normalized()
        d = down.lerp(fwd, smooth(t * 1.1)).normalized()
        for b in ('upperarm01', 'upperarm02', 'lowerarm01', 'lowerarm02'):
            rk.aim(ex.rig, f'{b}.{side}', d)
        ex.hand(side, thumb_dir=Vector((0, 0, 1)).lerp(Vector((-sx, 0, 0.2)), 0) if t > 0.5 else (0, -1, 0),
                palm_dir=(-sx, 0, 0) if t <= 0.5 else (0, 0, -1), curl=(12, 18, 10))

ex.run(pose, N, camera=dict(az=52, el=7, lens=50))
