"""Packs the rendered layers (final/<name>_<group>.png) into Lottie files: each layer an embedded WebP,
moved by baked keyframes (a float for the main object, a pop or a ring for the accent), looping in 4 s.

python3 build.py final out
"""
import base64, io, json, math, os, sys
from PIL import Image

SRC, OUT = sys.argv[1], sys.argv[2]
os.makedirs(OUT, exist_ok=True)
FR, N, STEP = 60, 240, 3
K = 0.25  # comp units per rendered pixel
TAU = 2 * math.pi


def wave(t, period=N, phase=0.0):
    return math.sin(TAU * (t / period + phase))


def bump(t, at, width):
    """0 → 1 → 0 around frame `at`, smooth."""
    x = (t - at) / width
    return math.exp(-x * x * 4) if abs(x) < 1.5 else 0.0


def float_(amp=3.0, rot=1.2, phase=0.0):
    return lambda t: (0.0, amp * wave(t, phase=phase), rot * wave(t, phase=phase + 0.25), 100.0, 100.0, 100.0)


def pop(at=150, size=16, phase=0.0, amp=3.0):
    def f(t):
        b = bump(t, at, 14)
        wob = 7 * bump(t, at + 8, 10) * math.sin((t - at) / 3.0)
        s = 100 + size * b
        return (0.0, amp * wave(t, phase=phase), wob, s, s, 100.0)
    return f


def ring(at=140, amp=3.0):
    def f(t):
        shake = 0.0
        if at <= t <= at + 60:
            shake = 5.5 * math.sin((t - at) * 1.6) * (1 - (t - at) / 60)
        return (0.0, amp * wave(t), shake, 100.0, 100.0, 100.0)
    return f


def sway(amp=4.5, phase=0.1):
    return lambda t: (0.0, 2.5 * wave(t, phase=phase), amp * wave(t, phase=phase), 100.0, 100.0, 100.0)


def twinkle():
    def f(t):
        s = 100 - 20 * (0.5 + 0.5 * wave(t, N / 2))
        return (0.0, 0.0, 10 * wave(t, N / 2), s, s, 72 + 28 * (0.5 + 0.5 * wave(t, N / 2, 0.25)))
    return f


def rise(i):
    def f(t):
        b = bump(t, 30 + i * 22, 12)
        return (0.0, 0.0, 0.0, 100.0 - 3 * b, 100.0 + 9 * b, 100.0)
    return f


def nudge():
    def f(t):
        b = bump(t, 125, 26)
        return (5 * b, -5 * b + 2 * wave(t), 0.0, 100.0 + 6 * b, 100.0 + 6 * b, 100.0)
    return f


# name: [(group, anchor ('c' centre or 'b' bottom), motion)] back to front.
ART = {
    "meal": [("plate", "c", float_()), ("cutlery", "c", float_(2.0, 0.6, 0.1)), ("tick", "c", pop(150, 18))],
    "sugar": [("sugar", "c", float_(3.0, 1.0)), ("ban", "c", pop(140, 14, 0.05))],
    "fried": [("fries", "c", float_(3.0, 1.0)), ("ban", "c", pop(140, 14, 0.05))],
    "night": [("moon", "c", sway()), ("clock", "b", ring()), ("stars", "c", twinkle())],
    "ladder": [("step0", "b", rise(0)), ("step1", "b", rise(1)), ("step2", "b", rise(2)), ("step3", "b", rise(3)), ("arrow", "c", nudge())],
}
TITLE = {"meal": "LogEveryMeal", "sugar": "NoAddedSugar", "fried": "NoFriedFood", "night": "KitchenClosed", "ladder": "PushUpLadder"}


def beat(at=(40, 160), amp=9.0):
    def f(t):
        b = sum(bump(t, a, 7) + 0.6 * bump(t, a + 20, 7) for a in at)
        s = 100 + amp * b
        return (0.0, 2.0 * wave(t), 0.0, s, s, 100.0)
    return f


def flicker():
    def f(t):
        sx = 100 + 2.5 * math.sin(t / 5.0) + 1.5 * math.sin(t / 2.3)
        sy = 100 + 5 * math.sin(t / 4.0 + 1) + 2 * math.sin(t / 1.9)
        return (0.0, 0.0, 2.5 * math.sin(t / 7.0), sx, sy, 100.0)
    return f


def puff(period=120):
    def f(t):
        ph = (t % period) / period
        o = 100 * min(1, ph / 0.15) * (1 - max(0, (ph - 0.6) / 0.4))
        s = 90 + 25 * ph
        return (2 * math.sin(ph * 6), -12 * ph, 0.0, s, s, o)
    return f


def lift(at):
    def f(t):
        b = bump(t, at, 22)
        return (0.0, -7 * b, -3 * b, 100 + 4 * b, 100 + 4 * b, 100.0)
    return f


def thunk(at=110):
    def f(t):
        back = bump(t, at - 14, 10)
        wob = 6 * bump(t, at + 10, 12) * math.sin((t - at) / 2.2)
        return (7 * back, -7 * back, wob, 100.0, 100.0, 100.0)
    return f


def lifting():
    return lambda t: (0.0, -4 * (0.5 + 0.5 * wave(t, N, 0.75)), 1.5 * wave(t), 100.0, 100.0, 100.0)


def swing():
    return lambda t: (0.0, 0.0, 5 * wave(t, N / 2), 100.0, 100.0, 100.0)


MORE = {
    "smoke": [("cig", "c", float_(2.5, 1.0)), ("smoke", "b", puff()), ("ban", "c", pop(150, 14))],
    "alcohol": [("mug", "c", float_(3.0, 1.2)), ("ban", "c", pop(150, 14))],
    "detox": [("phone", "c", float_(3.0, 1.0)), ("leaf", "b", sway(6, 0.3))],
    "move": [("left", "c", lift(50)), ("right", "c", lift(170))],
    "own": [("target", "c", float_(2.0, 0.6)), ("dart", "c", thunk())],
    "sleep": [("moon", "c", sway(4, 0.0)), ("zzz", "c", twinkle())],
    "fatigue": [("battery", "c", float_(2.5, 0.8)), ("bolt", "c", pop(130, 20))],
    "heart": [("heart", "c", beat()), ("ecg", "c", float_(1.5, 0.0, 0.1))],
    "meds": [("pill", "c", float_(3.0, 2.0)), ("clock", "c", ring(150, 2.0))],
    "symptoms": [("note", "c", float_(2.5, 0.8)), ("thermo", "b", sway(5, 0.2))],
    "labs": [("flask", "c", float_(2.0, 0.6)), ("bubbles", "b", puff(80))],
    "mind": [("lotus", "c", float_(3.5, 1.0)), ("sparkle", "c", twinkle())],
    "women": [("venus", "c", float_(3.0, 1.5)), ("drop", "c", pop(150, 16))],
    "men": [("mars", "c", float_(3.0, 1.5)), ("heart", "c", beat((150,), 14))],
    "fatloss": [("flame", "b", flicker()), ("arrow", "c", pop(150, 16))],
    "gain": [("scale", "c", float_(2.5, 0.8)), ("arrow", "c", nudge())],
    "recomp": [("bell", "b", float_(2.5, 1.2)), ("arrows", "c", pop(140, 12))],
    "bulk": [("dumbbell", "c", lifting()), ("leaf", "c", pop(160, 16))],
    "endurance": [("watch", "c", ring(140, 2.5)), ("arrow", "c", nudge())],
    "cardio": [("rope", "b", swing()), ("heart", "c", beat((60, 180), 12))],
}
MORE_TITLE = {
    "smoke": "QuitSmoking", "alcohol": "QuitAlcohol", "detox": "DigitalDetox", "move": "MoveEveryDay", "own": "YourOwnChallenge",
    "sleep": "AreaSleep", "fatigue": "AreaFatigue", "heart": "AreaRestingHeart", "meds": "AreaMedicationTiming", "symptoms": "AreaSymptoms",
    "labs": "AreaLabs", "mind": "AreaMind", "women": "AreaWomensHealth", "men": "AreaMensHealth", "fatloss": "AreaFatLoss",
    "gain": "AreaWeightGain", "recomp": "AreaBodyRecomposition", "bulk": "AreaLeanBulking", "endurance": "AreaEndurance", "cardio": "AreaCardio",
}
ART.update(MORE)
TITLE.update(MORE_TITLE)
ONLY = set(sys.argv[3:])


def kf(vals):
    """Baked keyframes, linear between samples (dense enough to read as smooth)."""
    out = []
    for t, v in vals:
        out.append({"t": t, "s": v, "i": {"x": [1], "y": [1]}, "o": {"x": [0], "y": [0]}})
    return out


for name, layers in ART.items():
    if ONLY and name not in ONLY:
        continue
    ims = {g: Image.open(os.path.join(SRC, f"{name}_{g}.png")).convert("RGBA") for g, _, _ in layers}
    # Each layer's own box, and the union, with room for the motion.
    boxes = {g: im.getchannel("A").point(lambda a: 255 if a > 6 else 0).getbbox() for g, im in ims.items()}
    ux0 = min(b[0] for b in boxes.values()); uy0 = min(b[1] for b in boxes.values())
    ux1 = max(b[2] for b in boxes.values()); uy1 = max(b[3] for b in boxes.values())
    pad = 40
    ux0 -= pad; uy0 -= pad; ux1 += pad; uy1 += pad
    W, H = round((ux1 - ux0) * K), round((uy1 - uy0) * K)
    assets, lay = [], []
    for idx, (g, anchor, motion) in enumerate(layers):
        b = boxes[g]
        crop = ims[g].crop(b)
        buf = io.BytesIO()
        crop.save(buf, "WEBP", quality=82, alpha_quality=80, method=6)
        aid = f"img_{idx}"
        assets.append({"id": aid, "w": crop.width, "h": crop.height, "u": "", "p": "data:image/webp;base64," + base64.b64encode(buf.getvalue()).decode(), "e": 1})
        ax = crop.width / 2
        ay = crop.height / 2 if anchor == "c" else crop.height * 0.97
        px = (b[0] - ux0 + ax) * K
        py = (b[1] - uy0 + ay) * K
        P, R, S, O = [], [], [], []
        for t in list(range(0, N, STEP)) + [N]:
            dx, dy, r, sx, sy, o = motion(t % N if t < N else 0)
            P.append((t, [round(px + dx, 2), round(py + dy, 2), 0]))
            R.append((t, [round(r, 2)]))
            S.append((t, [round(sx * K, 3), round(sy * K, 3), 100]))
            O.append((t, [round(o, 1)]))
        lay.append({
            "ddd": 0, "ind": len(layers) - idx, "ty": 2, "nm": g, "refId": aid, "sr": 1,
            "ks": {"o": {"a": 1, "k": kf(O)}, "r": {"a": 1, "k": kf(R)}, "p": {"a": 1, "k": kf(P)},
                   "a": {"a": 0, "k": [round(ax, 2), round(ay, 2), 0]}, "s": {"a": 1, "k": kf(S)}},
            "ao": 0, "ip": 0, "op": N, "st": 0, "bm": 0,
        })
    lay.reverse()  # Lottie draws the first layer on top.
    d = {"v": "5.7.4", "fr": FR, "ip": 0, "op": N, "w": W, "h": H, "nm": TITLE[name], "ddd": 0, "assets": assets, "layers": lay, "markers": []}
    s = json.dumps(d, separators=(",", ":"))
    path = os.path.join(OUT, TITLE[name] + ".json")
    open(path, "w").write(s)
    print(TITLE[name], W, "x", H, len(s) // 1024, "KB")
