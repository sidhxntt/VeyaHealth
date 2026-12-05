# Shared: sitting on a seat (machines). Hip joints just above the seat top, thighs forward, feet on the floor.
import math
from exlib import *

def sit(ex, H, seat_top, hip_y=0.0, lean=0.0, feet_fwd=0.5, feet=True, knee_out=0.15):
    ex.reset()
    th = ex.L['thighL']
    hip = ex.hip_centre()
    target = Vector((0, hip_y, seat_top + 0.085 * H))
    ex.move_root(delta=target - hip)
    if lean: ex.move_root(rot=((1, 0, 0), lean), pivot=target)
    if feet:
        for side, sx in (('L', 1), ('R', -1)):
            h = ex.joint(f'upperleg01.{side}')
            ank = Vector((h.x + sx * 0.03 * H, h.y - feet_fwd * H, ex.ankle_h))
            ex.leg(side, ank, (sx * knee_out, -1, 0.3), foot='flat')
