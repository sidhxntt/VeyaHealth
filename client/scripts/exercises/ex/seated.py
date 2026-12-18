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


def sit_on(ex, H, seat_top, seat_y=(-0.2, 0.22), seat_w=0.42, hip_y=0.0, lean=0.0, feet=None, feet_fwd=0.5,
           knee_out=0.15, press=0.006):
    """Sit with the skin actually resting on the seat (pressed in a few mm): legs posed, the figure lowered until
    the buttocks and thighs touch, legs posed again. feet: {side: (ankle point, knee dir, foot)} or None for the floor."""
    ex.reset()
    hip = ex.hip_centre(); target = Vector((0, hip_y, seat_top + 0.09 * H))
    ex.move_root(delta=target - hip)
    if lean: ex.move_root(rot=((1, 0, 0), lean), pivot=target)
    def legs():
        for side, sx in (('L', 1), ('R', -1)):
            if feet:
                ank, kd, ft = feet[side]; ex.leg(side, ank, kd, foot=ft)
            else:
                h = ex.joint(f'upperleg01.{side}')
                ex.leg(side, Vector((h.x + sx * 0.03 * H, h.y - feet_fwd * H, ex.ankle_h)), (sx * knee_out, -1, 0.3), foot='flat')
    on_seat = lambda x, y, z: (abs(x) < seat_w / 2) & (y > seat_y[0]) & (y < seat_y[1])
    for _ in range(8):                       # the legs move the thighs, the thighs set the height: until it stops moving
        legs()
        if abs(ex.settle((0, 0, 1), (0, 0, seat_top), region=on_seat, press=press)) < 0.0003: break
    legs()
