# Cable rope hammer curl (reference: ROPE-HAMMER-CURL): a rope on a low pulley, a step back from the column, palms
# facing each other, thumbs up, the rope's knobs resting on top of the fists. Elbows stay at the sides; curl until
# the hands are in front of the chest, lower until the arms are nearly straight.
import sys, math; sys.path.insert(0, '/home/claude/work'); sys.path.insert(0, '/home/claude/work/ex')
from exlib import *
from column import Column

ex = Exercise('rope-hammer-curl', ['brachialis', 'brachioradialis', 'biceps'])
N, T = rep(22, 8, 30, 8, order='up-first')
H = ex.height / 1.91
RR = 0.013                                           # the rope's radius
G = ex.grip_for(RR, tilt=0.0)
col = Column(ex, y=-0.72 * H, pulley_z=0.22)
ropes = {s: ex.rope(f'Rope{s}', RR) for s in 'LR'}
knobs = {s: ex.ball(f'Knob{s}', 0.024) for s in 'LR'}
ring = ex.ball('Ring', 0.016, ex.steel)
STRAND = 0.29 * H                                    # rope from the ring to the fist

def pose(f):
    t = T(f)
    ex.reset()
    ex.move_root(rot=((1, 0, 0), 2 - 3 * t))          # the slightest lean, standing tall
    for side, sx in (('L', 1), ('R', -1)):
        r = ex.rest[f'foot.{side}']
        ex.leg(side, Vector((r.x + sx * 0.02, r.y, r.z)), (sx * 0.1, -1, 0), foot='flat')
    ex.head_look((1, 0, 0), -4)
    Cs = {}
    for side, sx in (('L', 1), ('R', -1)):
        S = ex.joint(f'upperarm01.{side}')
        # the elbow stays by the side, a touch in front of the body
        up = Vector((sx * 0.07, -0.16 - 0.02 * t, -1)).normalized()
        E = S + up * ex.L['uarm' + side]
        ang = math.radians(lerp(24, 128, t))          # the elbow's bend
        fd = (up * math.cos(ang) + Vector((-sx * 0.42 * (1 - t) - sx * 0.12 * t, -1, 0.0)).normalized() * math.sin(ang)).normalized()
        thumb = (Vector((0, 0, 1)) - fd * fd.z); thumb = (thumb.normalized() if thumb.length > 0.05 else Vector((0, -1, 0)))
        if thumb.dot(Vector((0, -1, 0.3))) < 0 and ang < 0.5: thumb = -thumb
        # at the bottom the wrist tips towards the little finger, so the rope leaves the fist heading down
        A = (Quaternion(Vector((1, 0, 0)), math.radians(-32 * (1 - t) ** 1.5)) @ thumb).normalized()
        reach = ex.L['farm' + side] + 0.70 * float(G[side]['c'][1])     # elbow to the rope: the forearm plus the hand's own reach to its grip
        C = E + fd * reach
        ex.hold(side, G, C, A, (sx * 0.15, 1, -0.2), palm=(-sx, 0, 0))
        Cs[side] = ex.hands[side].handle(G[side])      # the rope goes where the hand actually is
    mid = (Cs['L'][0] + Cs['R'][0]) / 2
    half = (Cs['L'][0] - Cs['R'][0]).length / 2
    Q = mid + (col.P - mid).normalized() * math.sqrt(max(STRAND ** 2 - half ** 2, 0.01))
    ring.location = Q
    for side in 'LR':
        C, A = Cs[side]; g = G[side]
        enter = C + A * (g['bottom'] - 0.004); top = C + A * (g['top'] + 0.004)
        ex.set_rope(ropes[side], Q, enter, top)
        knobs[side].location = top + A * 0.018
    col.update(Q)

handL = lambda: ex.hands['L'].handle(G['L'])[0]
both = lambda: (ex.hands['L'].handle(G['L'])[0] + ex.hands['R'].handle(G['R'])[0]) / 2
ex.run(pose, N, camera=dict(az=62, el=8, lens=48),
       shots=[('low_side', 0.0, handL, (0.42, -0.05, 0.08)), ('low_front', 0.0, both, (0.26, -0.30, 0.12)),
              ('top_side', 0.42, handL, (0.42, -0.10, 0.02)), ('top_front', 0.42, both, (0.24, -0.30, 0.16)),
              ('top_in', 0.42, handL, (-0.30, -0.28, 0.12)), ('feet', 0.0, lambda: Vector((0.1, -0.05, 0.03)), (0.5, -0.45, 0.25))])
