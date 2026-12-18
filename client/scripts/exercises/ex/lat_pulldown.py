# Lat pulldown (reference: Lat-Pulldown-Mistakes): seated, thighs locked under the roller pad, a wide overhand grip.
# At the top the arms are long and the shoulders rise for a stretch; pull the shoulders down first, then drive the
# elbows down under the bar until it reaches the top of the chest, with a slight lean back; return under control.
import sys, math; sys.path.insert(0, '/home/claude/work'); sys.path.insert(0, '/home/claude/work/ex')
from exlib import *
from seated import *

ex = Exercise('lat-pulldown', ['lats', 'teres_major', 'biceps', 'rear-delts'])
N, T = rep(22, 6, 28, 8, order='up-first')
H = ex.height / 1.91
SEAT, RB, RG = 0.50 * H, 0.014, 0.017               # seat height, bar radius, rubber grip radius
G = ex.grip_for(RG)
HX = 0.335 * H                                     # hands this far from the middle: forearms upright at the bottom

def body(t):
    """Seat, lean, shoulders. t: 0 arms long (top), 1 bar at the chest."""
    sit_on(ex, H, SEAT, seat_y=(-0.22, 0.2), hip_y=0.02, lean=-(5 + 9 * t), feet_fwd=0.36)
    up = 1 - smooth(min(1, t * 2.2))               # the shoulders come down in the first part of the pull
    for side, sx in (('L', 1), ('R', -1)):
        d = rk.axis(ex.rig, f'clavicle.{side}')
        rk.aim(ex.rig, f'clavicle.{side}', d + Vector((0, 0, 0.42 * up - 0.06 * t)))
    ex.head_look((1, 0, 0), 6 + 6 * t)

# ---- fit the machine to the seated figure ----
body(0)
knee = (ex.joint('lowerleg01.L') + ex.joint('lowerleg01.R')) / 2
PAD_Y, PAD_R = knee.y + 0.13 * H, 0.05
thigh_top = ex.extent((0, 0, 1), lambda x, y, z: (abs(y - PAD_Y) < 0.025) & (abs(x) < 0.3) & (z > SEAT))
PAD_Z = thigh_top + PAD_R - 0.005
sh = (ex.joint('upperarm01.L') + ex.joint('upperarm01.R')) / 2
REACH = (ex.L['uarmL'] + ex.L['farmL']) * 0.975
shL = ex.joint('upperarm01.L')
PUL_Y = sh.y - 0.10 * H
TOP_BAR = Vector((0, PUL_Y, shL.z + math.sqrt(max(REACH ** 2 - (HX - shL.x) ** 2 - (PUL_Y - shL.y) ** 2, 0.01)) + 0.035))
body(1)
shb = (ex.joint('upperarm01.L') + ex.joint('upperarm01.R')) / 2
zt = shb.z - 0.015 * H
chest = ex.extent((0, 1, 0), lambda x, y, z: (abs(x) < 0.06) & (abs(z - zt) < 0.02), sign=-1)
LOW_BAR = Vector((0, chest - RB - 0.006, zt))
TOPZ = TOP_BAR.z + 0.5
# the bar passes in front of the face: bow its path forward until it clears the face by 3 cm all the way down
BOW = 0.0
for k in range(1, 16):
    tt = k / 16; body(tt); Cb = TOP_BAR.lerp(LOW_BAR, tt)
    P = ex.skin(); m = (abs(P[:, 0]) < 0.11) & (abs(P[:, 2] - Cb.z) < 0.035)
    if m.any(): BOW = max(BOW, (Cb.y - (float(P[m][:, 1].min()) - RB - 0.03)) / math.sin(math.pi * tt))
print('bar bow %.0f mm' % (BOW * 1000))
ex.box('Seat', (0, -0.01, SEAT - 0.04), (0.40, 0.42, 0.08), ex.pad, bevel=0.3)
ex.box('SeatPost', (0, -0.01, (SEAT - 0.08) / 2), (0.08, 0.08, SEAT - 0.08))
ex.rod('KneeRoller', (-0.27, PAD_Y, PAD_Z), (0.27, PAD_Y, PAD_Z), PAD_R, ex.pad, verts=40)
ex.rod('KneeAxle', (-0.3, PAD_Y, PAD_Z), (0.3, PAD_Y, PAD_Z), 0.015)
body(0)
toes = ex.extent((0, 1, 0), lambda x, y, z: z < 0.14, sign=-1)
COL_Y = min(knee.y - 0.42 * H, toes - 0.31)       # the column's front foot stays clear of the toes
for x in (-0.3, 0.3): ex.box(f'PadArm{x}', (x, (PAD_Y + COL_Y) / 2, PAD_Z), (0.04, abs(PAD_Y - COL_Y), 0.04))
ex.box('Base', (0, (COL_Y + 0.15) / 2, 0.03), (0.07, abs(COL_Y) + 0.55, 0.06))
ex.box('BaseBack', (0, 0.2, 0.03), (0.6, 0.07, 0.06))
stack, plates = ex.weight_stack((0, COL_Y, 0), height=TOPZ + 0.06)
PUL = Vector((0, PUL_Y, TOPZ))
ex.box('Boom', (0, (COL_Y + PUL_Y) / 2, TOPZ + 0.03), (0.09, abs(COL_Y - PUL_Y) + 0.14, 0.07))
ex.pulley('PulleyTop', PUL + Vector((0, 0.055, -0.03)), axis=(1, 0, 0), r=0.055)
ex.pulley('PulleyCol', (0, COL_Y, TOPZ - 0.03), axis=(1, 0, 0), r=0.055)
# the bar: straight, ends angled down, rubber grips where the hands go, a link to the cable in the middle
bar = bpy.data.objects.new('BarRoot', None); ex.scene.collection.objects.link(bar)
def part(o): o.parent = bar; o.matrix_parent_inverse = Matrix(); return o
part(ex.rod('Bar', (-HX - 0.09, 0, 0), (HX + 0.09, 0, 0), RB))
for sx in (1, -1):
    part(ex.rod(f'BarEnd{sx}', (sx * (HX + 0.085), 0, 0), (sx * (HX + 0.2), 0, -0.05), RB))
    part(ex.rod(f'BarGrip{sx}', (sx * (HX - 0.075), 0, 0), (sx * (HX + 0.075), 0, 0), RG, ex.dark, verts=32))
part(ex.rod('BarLink', (0, 0, 0), (0, 0, 0.07), 0.008))
cab = ex.cable()

def pose(f):
    t = T(f)
    body(t)
    C = TOP_BAR.lerp(LOW_BAR, t) - Vector((0, BOW * math.sin(math.pi * t), 0))
    bar.location = C
    for side, sx in (('L', 1), ('R', -1)):
        # elbows out to the sides and a little forward at the top, driving down and slightly back at the bottom
        ex.hold(side, G, C + Vector((sx * HX, 0, 0)), (-sx, 0, 0), (sx * 1.0, 0.25 + 0.45 * t, -0.9), wrist=4)
    lift = (TOP_BAR.z - C.z)
    ex.set_cable(cab, [C + Vector((0, 0, 0.07)), PUL + Vector((0, 0, -0.03)), PUL + Vector((0, 0.055, 0.025)),
                       Vector((0, COL_Y, TOPZ + 0.025)), Vector((0, COL_Y - 0.055, TOPZ - 0.03)),
                       Vector((0, COL_Y - 0.055, 0.1 + 12 * 0.034 + lift))])
    for i, pl in enumerate(plates[-5:]): pl.location.z = lift

handL = lambda: ex.hands['L'].handle(G['L'])[0]
ex.run(pose, N, camera=dict(az=150, el=8, lens=46),
       shots=[('grip_top_back', 0.0, handL, (0.12, 0.40, 0.10)), ('grip_top_front', 0.0, handL, (0.10, -0.40, 0.05)),
              ('grip_low_back', 0.45, handL, (0.14, 0.38, 0.14)), ('grip_low_front', 0.45, handL, (0.12, -0.38, -0.12)),
              ('thighs', 0.45, lambda: Vector((0.1, PAD_Y, PAD_Z)), (0.55, -0.25, 0.12)),
              ('seat', 0.45, lambda: Vector((0.1, 0.0, SEAT)), (0.6, 0.35, 0.05))])
