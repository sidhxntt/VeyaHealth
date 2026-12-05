# Muscle definitions for musclemap.py (left side; mirrored). Lines run origin -> insertion, so the fibre lines
# follow them. tendon=(origin fraction, insertion fraction) is aponeurosis/tendon (flat, white). group names are
# what exercises highlight (e.g. 'biceps').
def define(M, female=False):
    if female:
        # toned, not bulky: less relief everywhere, and the chest kept smooth over the bust
        M0 = M
        def M(name, lines, bulk=1.0, soft=1.0, **kw):
            if name.startswith('pec_'): soft = min(soft, 0.25); bulk *= 0.4
            # her neck is shorter: keep the neck points on the neck, off the skull
            lines = [[('neck', min(c[1], 0.9), c[2]) if c[0] == 'neck' else c for c in l] for l in lines]
            M0(name, lines, bulk=bulk * 0.8, soft=min(soft, 0.85), **kw)
    T = lambda z, d: ('torso', z, d)
    A = lambda t, d: ('arm', t, d)
    F = lambda t, d: ('fore', t, d)
    G = lambda t, d: ('thigh', t, d)
    S = lambda t, d: ('shin', t, d)
    Nk = lambda t, d: ('neck', t, d)

    # ---- chest ----
    clav_low = [T(1.535, 5), T(1.50, 32), A(0.11, -28)]
    M('pec_clavicular', [[T(1.565, 40), T(1.555, 52), A(0.02, -22)], clav_low], tendon=(0, 0.1), bulk=1.0, group='chest')
    M('pec_sternal', [clav_low, [T(1.43, 5), T(1.43, 38), A(0.15, -36)],
                      [T(1.32, 6), T(1.33, 32), T(1.37, 58), A(0.19, -48)]], tendon=(0, 0.1), bulk=1.15, group='chest')
    # ---- abdomen ----
    zs = [1.335, 1.255, 1.175, 1.085, 0.985]
    for i in range(4):
        z0, z1 = zs[i], zs[i + 1]
        lat0, lat1 = 44 - i * 2.5, 44 - (i + 1) * 2.5 - (6 if i == 3 else 0)
        M(f'rectus_{i}', [[T(z0, 1.2), T(z1, 1.2)], [T(z0, lat0), T(z1, lat1)]], bulk=1.0 if i < 3 else 0.8,
          fibre=0.8, group='abs', soft=0.75)
    M('ext_oblique', [[T(1.335, 45), T(1.20, 41), T(1.06, 30)],
                      [T(1.31, 70), T(1.18, 62), T(1.03, 50)],
                      [T(1.27, 98), T(1.15, 92), T(1.07, 80)]], tendon=(0, 0.12), bulk=0.9, group='obliques', soft=0.6)
    for k in range(3):
        z0 = 1.30 + k * 0.038
        M(f'serratus_{k}', [[T(z0, 60), T(z0 + 0.045, 90)], [T(z0 + 0.03, 58), T(z0 + 0.07, 88)]],
          bulk=0.7, fibre=0.8, group='serratus', soft=0.6)
    # ---- neck ----
    M('sternocleidomastoid', [[T(1.548, 6), Nk(0.5, 42), Nk(1.3, 100)], [T(1.555, 24), Nk(0.5, 68), Nk(1.3, 122)]],
      tendon=(0.1, 0.05), bulk=0.9, group='neck')
    # ---- back ----
    M('trapezius', [[Nk(1.25, 152), Nk(0.5, 122), A(-0.17, 92)],
                    [Nk(0.3, 179), T(1.60, 150), A(-0.16, 140)],
                    [T(1.50, 179), T(1.515, 152), T(1.52, 132)],
                    [T(1.25, 179), T(1.38, 162), T(1.46, 148)]], tendon=(0.12, 0.05), bulk=1.0, group='traps')
    M('infraspinatus', [[T(1.455, 150), T(1.47, 128), A(-0.04, 165)], [T(1.36, 152), T(1.39, 128), A(0.02, 178)]],
      tendon=(0, 0.15), bulk=0.9, group='rear-shoulder')
    M('teres_major', [[T(1.37, 132), T(1.41, 108)], [T(1.33, 137), T(1.385, 103)]], bulk=0.9, group='lats')
    M('latissimus', [[T(1.38, 179), T(1.40, 142), T(1.43, 104)],
                     [T(1.15, 179), T(1.26, 140), T(1.38, 104), T(1.425, 97)],
                     [T(1.04, 155), T(1.15, 118), T(1.32, 96), T(1.42, 93)]], tendon=(0.3, 0.05), bulk=1.0, group='lats')
    M('erector', [[T(1.30, 173), T(1.00, 173)], [T(1.30, 148), T(1.00, 150)]], tendon=(0, 0.45), bulk=0.9,
      group='lower-back')
    # ---- shoulder ----
    da = [A(-0.15, 38), A(0.2, 50), A(0.47, 86)]
    dl = [A(-0.15, 132), A(0.2, 120), A(0.47, 100)]
    M('delt_front', [[A(-0.12, -30), A(0.2, -14), A(0.45, 72)], da], tendon=(0, 0.1), bulk=1.25, group='front-delts')
    M('delt_side', [da, dl], tendon=(0, 0.1), bulk=1.25, group='side-delts')
    M('delt_rear', [dl, [A(-0.06, 196), A(0.2, 176), A(0.47, 114)]], tendon=(0, 0.1), bulk=1.15, group='rear-delts', soft=0.7)
    # ---- upper arm ----
    bmid = [A(0.22, -8), A(0.8, 2), A(1.0, 0)]
    M('biceps_long', [bmid, [A(0.22, 40), A(0.8, 30), A(1.0, 10)]], tendon=(0.05, 0.16), bulk=1.4, group='biceps')
    M('biceps_short', [[A(0.22, -52), A(0.8, -32), A(1.0, -8)], bmid], tendon=(0.05, 0.16), bulk=1.4, group='biceps')
    M('brachialis', [[A(0.5, 46), A(0.97, 32)], [A(0.5, 86), A(0.97, 76)]], bulk=0.9, group='brachialis', soft=0.5)
    M('brachialis_med', [[A(0.55, -56), A(0.97, -40)], [A(0.55, -86), A(0.97, -74)]], bulk=0.7, group='brachialis')
    tl = [A(0.2, 170), A(0.72, 165)]
    M('triceps_lateral', [[A(0.35, 92), A(0.72, 120)], tl], tendon=(0, 0.05), bulk=1.0, group='triceps', soft=0.35)
    M('triceps_long', [tl, [A(0.15, 235), A(0.72, 220)]], tendon=(0.05, 0.05), bulk=1.0, group='triceps', soft=0.35)
    M('triceps_medial', [[A(0.55, 236), A(0.95, 226)], [A(0.55, 268), A(0.95, 262)]], bulk=0.8, group='triceps', soft=0.35)
    M('triceps_tendon', [[A(0.72, 120), A(1.0, 150)], [A(0.72, 165), A(1.0, 175)], [A(0.72, 220), A(1.0, 200)]],
      kind='tendon', group='triceps', soft=0.3)
    # ---- forearm (rest pose is pronated: palm towards -90, thumb side towards 0) ----
    M('brachioradialis', [[A(0.72, 50), F(0.3, -10), F(0.95, -25)], [A(0.72, 86), F(0.3, 40), F(0.95, 5)]],
      tendon=(0, 0.4), bulk=1.1, group='forearms')
    M('ext_carpi_radialis', [[F(0.02, 40), F(0.9, 12)], [F(0.02, 80), F(0.9, 60)]], tendon=(0, 0.45), bulk=0.9,
      group='forearms')
    M('ext_digitorum', [[F(0.02, 80), F(0.9, 60)], [F(0.02, 125), F(0.9, 105)]], tendon=(0, 0.45), bulk=0.9,
      group='forearms')
    M('ext_carpi_ulnaris', [[F(0.02, 125), F(0.9, 105)], [F(0.02, 165), F(0.9, 160)]], tendon=(0, 0.4), bulk=0.8,
      group='forearms')
    M('flexor_radial', [[F(0.0, -40), F(0.9, -58)], [F(0.0, -92), F(0.9, -96)]], tendon=(0, 0.45), bulk=1.0,
      group='forearms')
    M('flexor_ulnar', [[F(0.0, -92), F(0.9, -96)], [F(0.0, -160), F(0.9, -142)]], tendon=(0, 0.4), bulk=1.0,
      group='forearms')
    # ---- hips ----
    M('glute_max', [[T(1.10, 142), T(1.065, 116), G(0.12, 100)],
                    [T(1.00, 176), G(0.05, 150), G(0.2, 110)],
                    [G(-0.04, 196), G(0.12, 166), G(0.27, 116)]], tendon=(0.05, 0.16), bulk=1.2, group='glutes')
    M('glute_med', [[T(1.115, 132), G(0.0, 104)], [T(1.105, 96), G(-0.02, 86)]], bulk=0.9, group='glutes')
    M('tfl', [[T(1.045, 70), G(0.25, 80)], [T(1.06, 88), G(0.25, 96)]], tendon=(0.05, 0.1), bulk=0.8, group='hips')
    M('it_band', [[G(0.22, 80), G(1.0, 82)], [G(0.22, 110), G(1.0, 100)]], kind='tendon', group='hips')
    # ---- thigh ----
    M('rectus_femoris', [[G(-0.03, -16), G(0.95, -5)], [G(-0.03, 26), G(0.95, 14)]], tendon=(0.06, 0.12), bulk=1.2,
      group='quads')
    M('vastus_lateralis', [[G(0.05, 26), G(0.95, 22)], [G(0.05, 84), G(0.95, 82)]], tendon=(0, 0.12), bulk=1.25,
      group='quads')
    M('vastus_medialis', [[G(0.45, -38), G(0.97, -14)], [G(0.45, -76), G(0.97, -52)]], tendon=(0, 0.1), bulk=1.35,
      group='quads')
    M('sartorius', [[T(1.03, 54), G(0.35, -22), G(0.7, -76), G(1.05, -112)],
                    [T(1.02, 63), G(0.35, -7), G(0.7, -61), G(1.05, -96)]], tendon=(0.04, 0.08), bulk=0.6,
      group='quads')
    M('adductors', [[G(-0.02, -30), G(0.45, -45), G(0.75, -80)], [G(-0.04, -112), G(0.76, -116)]], bulk=1.0, group='adductors')
    M('gracilis', [[G(-0.04, -112), G(0.95, -125)], [G(-0.04, -158), G(0.95, -150)]], tendon=(0, 0.15), bulk=0.7,
      group='adductors')
    M('biceps_femoris', [[G(0.22, 126), G(0.95, 110)], [G(0.22, 176), G(0.95, 152)]], tendon=(0.04, 0.15),
      bulk=1.15, group='hamstrings')
    M('semitendinosus', [[G(0.22, 176), G(0.95, 205)], [G(0.2, 228), G(0.95, 234)]], tendon=(0.04, 0.15),
      bulk=1.15, group='hamstrings')
    M('patellar_tendon', [[G(1.0, -24), S(0.12, -10)], [G(1.0, 24), S(0.12, 10)]], kind='tendon', group='quads')
    # ---- lower leg ----
    M('gastroc_medial', [[S(0.05, 180), S(0.55, 180)], [S(0.05, 240), S(0.5, 228)]], tendon=(0, 0.22), bulk=1.4,
      group='calves')
    M('gastroc_lateral', [[S(0.05, 115), S(0.45, 126)], [S(0.05, 180), S(0.55, 180)]], tendon=(0, 0.22), bulk=1.3,
      group='calves')
    M('soleus', [[S(0.3, 100), S(0.76, 145)], [S(0.35, 262), S(0.76, 216)]], tendon=(0, 0.25), bulk=0.9,
      group='calves')
    M('achilles', [[S(0.55, 152), S(1.0, 170)], [S(0.55, 208), S(1.0, 190)]], kind='tendon', group='calves')
    M('tibialis_anterior', [[S(0.08, 10), S(0.7, -10), S(1.0, -38)], [S(0.08, 55), S(0.7, 34), S(1.0, -8)]],
      tendon=(0, 0.35), bulk=1.0, group='shins')
    M('ext_digitorum_longus', [[S(0.1, 55), S(0.9, 26)], [S(0.1, 72), S(0.9, 70)]], tendon=(0, 0.4), bulk=0.8,
      group='shins')
    M('peroneus', [[S(0.08, 72), S(0.75, 110)], [S(0.08, 112), S(0.75, 136)]], tendon=(0, 0.35), bulk=0.9,
      group='calves')
