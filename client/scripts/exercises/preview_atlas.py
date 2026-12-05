# Fast check of the muscle atlas: splat the baked texels in orthographic views (front, side, back, three-quarter),
# coloured by muscle, tendons white, grooves dark. Writes atlas_preview.png.
import numpy as np, sys, json
from PIL import Image
W = '/home/claude/work/'
res = int(sys.argv[1]) if len(sys.argv) > 1 else 1024
r = np.load(W + f'raster_{res}.npz'); m = np.load(W + f'muscles_{res}.npz')
mask = r['mask']; pos = r['pos'][mask]; nrm = r['nrm'][mask]
mid = m['mid'][mask]; ten = m['tendon'][mask]; cav = m['cavity'][mask]; hgt = m['height'][mask]
rng = np.random.default_rng(3); pal = rng.uniform(0.25, 0.95, (256, 3)); pal[255] = (0.8, 0.8, 0.8)
col = pal[mid]
col = col * (1 - 0.75 * cav[:, None]) * (1 - ten[:, None]) + ten[:, None] * np.array([1, 1, 0.97])
views = []
S = 900
for yaw in (0, 90, 180, 35):
    a = np.radians(yaw)
    # camera looks along +Y rotated by yaw (front view looks at -Y face)
    right = np.array([np.cos(a), np.sin(a), 0]); fwd = np.array([-np.sin(a), np.cos(a), 0])
    X = pos @ right; Z = pos[:, 2]; D = pos @ fwd
    light = np.array([0.4, -0.7, 0.6]); light = light / np.linalg.norm(light)
    L = 0.35 + 0.65 * np.clip(nrm @ (light @ np.array([right, fwd, [0, 0, 1]]).T @ np.array([right, fwd, [0, 0, 1]])), 0, 1)
    L = 0.35 + 0.65 * np.clip(-(nrm @ fwd) * 0.6 + nrm[:, 2] * 0.4 + (nrm @ right) * 0.3, 0, 1)
    c = (col * L[:, None]).clip(0, 1)
    img = np.zeros((S, S // 2, 3)); zb = np.full((S, S // 2), 9.0)
    px = ((X + 0.5) / 1.0 * (S // 2)).astype(int); py = ((1.95 - Z) / 1.95 * S).astype(int)
    ok = (px >= 0) & (px < S // 2) & (py >= 0) & (py < S)
    o = np.argsort(-D[ok])
    px, py, Dk, ck = px[ok][o], py[ok][o], D[ok][o], c[ok][o]
    img[py, px] = ck          # later (nearer) points overwrite
    views.append(img)
out = np.concatenate(views, 1)
Image.fromarray((out * 255).astype(np.uint8)).save(W + 'atlas_preview.png')
print('ok')
