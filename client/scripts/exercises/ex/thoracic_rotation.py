# Thoracic rotation: on hands and knees, one hand behind the head; rotate the chest open, elbow towards the ceiling,
# eyes following, then turn back down, elbow towards the other wrist. Shown on the left side.
import sys, math; sys.path.insert(0, '/home/claude/work'); sys.path.insert(0, '/home/claude/work/ex')
from exlib import *
from quad import *

ex = Exercise('thoracic-rotation', ['obliques', 'traps', 'rear-shoulder'])
H = ex.height / 1.91
ex.mat(centre=(0, 0, 0), size=(0.7, 1.9))
N, K = keys((0, dict(r=0.0)), (8, dict(r=-0.35)), (30, dict(r=1.0)), (38, dict(r=1.0)), (60, dict(r=-0.35)), (66, dict(r=-0.35)), (74, dict(r=0.0)))
hand_R = [None]

def pose(f):
    r = K(f)['r']
    quadruped(ex, H)
    kneel_legs(ex, H)
    # turn the upper spine about the body's long axis; + opens the chest to his left (up)
    axis = (ex.joint('neck01') - ex.joint('spine05')).normalized()
    ex.bend_spine(axis, 50 * r, bones=('spine04', 'spine03', 'spine02', 'spine01'), weights=(0.4, 0.8, 1, 1))
    ex.head_look(axis, 22 * r)
    # right hand stays planted
    if hand_R[0] is None:
        sh = ex.joint('upperarm01.R'); hand_R[0] = Vector((sh.x - 0.02, sh.y - 0.02, 0.012 + 0.035 * H))
    plant_hand(ex, 'R', -1, H, under=hand_R[0])
    # left hand behind the head, elbow out to the side of the chest
    head = ex.joint('head'); neck = ex.joint('neck03')
    up = (ex.joint('neck01') - ex.joint('spine03')).normalized()
    side = (ex.joint('upperarm01.L') - ex.joint('upperarm01.R')).normalized()
    back = up.cross(side).normalized() * -1
    w = head + side * 0.05 * H + back * 0.06 * H - up * 0.02
    ex.arm('L', w, side + back * 0.2)
    ex.hand('L', thumb_dir=-up, palm_dir=-back, curl=(20, 28, 14))

ex.run(pose, N, camera=dict(az=-35, el=20, lens=50))
