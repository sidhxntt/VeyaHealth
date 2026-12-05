# Shared: on hands and knees (bird dog, cat-cow, thoracic rotation).
import math
from exlib import *

def quadruped(ex, H, floor=0.012, ylift=0.3):
    ex.reset()
    th = ex.L['thighL']; arm = ex.L['uarmL'] + ex.L['farmL']
    hip_z = floor + 0.05 * H + th
    sh_z = floor + 0.035 * H + arm * 0.98
    hip0 = ex.hip_centre(); sh0 = (ex.rest['upperarm01.L'] + ex.rest['upperarm01.R']) / 2
    D = (sh0 - hip0).length
    a = math.degrees(math.asin((sh_z - hip_z) / D))
    ex.move_root(rot=((1, 0, 0), 90 - a), pivot=hip0)
    ex.move_root(delta=Vector((0, ylift * H, hip_z)) - ex.hip_centre())
    return hip_z, sh_z

def kneel_legs(ex, H, floor=0.012):
    for side, sx in (('L', 1), ('R', -1)):
        hip = ex.joint(f'upperleg01.{side}')
        knee = Vector((hip.x, hip.y + 0.02, floor + 0.05 * H))
        ank = knee + Vector((0, ex.L['shin' + side] * 0.97, 0.03))
        ex.leg(side, ank, (0, -1, -1), foot=Vector((0, 1, -0.25)))

def plant_hand(ex, side, sx, H, sh_ref=None, floor=0.012, under=None):
    sh = ex.joint(f'upperarm01.{side}')
    p = under if under is not None else Vector((sh.x + sx * 0.02, sh.y - 0.02, floor + 0.035 * H))
    ex.arm(side, p, (0, 1, 0.2))
    ex.hand_flat(side, (0, -1, 0), (-sx, 0, 0))
    return p
