# Rasterizes the figure's UV layout: for every texel covered by the body, its rest-pose 3D position and normal.
# Saved as raster_<res>.npz (pos, nrm as H x W x 3; mask H x W). The muscle baker evaluates its fields there.
import numpy as np, sys, os
FIG = os.environ.get('FIG', '')

def raster(res):
    d = np.load(f'/home/claude/work/rest{FIG}.npz')
    P, N, T, TUV = d['P'], d['N'], d['T'], d['TUV']
    pos = np.zeros((res, res, 3), np.float32); nrm = np.zeros((res, res, 3), np.float32)
    mask = np.zeros((res, res), bool)
    for tri, uv in zip(T, TUV):
        q = uv * res - 0.5                      # texel centres at integer coords
        x0, y0 = np.floor(q.min(0)).astype(int); x1, y1 = np.ceil(q.max(0)).astype(int)
        x0, y0 = max(x0, 0), max(y0, 0); x1, y1 = min(x1, res - 1), min(y1, res - 1)
        if x1 < x0 or y1 < y0: continue
        xs, ys = np.meshgrid(np.arange(x0, x1 + 1), np.arange(y0, y1 + 1))
        a, b, c = q
        den = (b[1] - c[1]) * (a[0] - c[0]) + (c[0] - b[0]) * (a[1] - c[1])
        if abs(den) < 1e-12: continue
        l0 = ((b[1] - c[1]) * (xs - c[0]) + (c[0] - b[0]) * (ys - c[1])) / den
        l1 = ((c[1] - a[1]) * (xs - c[0]) + (a[0] - c[0]) * (ys - c[1])) / den
        l2 = 1 - l0 - l1
        inside = (l0 >= -0.02) & (l1 >= -0.02) & (l2 >= -0.02)
        if not inside.any(): continue
        L = np.stack([l0, l1, l2], -1)[inside]
        px, py = xs[inside], ys[inside]
        pos[py, px] = L @ P[tri]
        n = L @ N[tri]; nrm[py, px] = n / np.linalg.norm(n, axis=1, keepdims=True)
        mask[py, px] = True
    return pos, nrm, mask

if __name__ == '__main__':
    res = int(sys.argv[1]) if len(sys.argv) > 1 else 1024
    pos, nrm, mask = raster(res)
    np.savez_compressed(f'/home/claude/work/raster_{res}{FIG}.npz', pos=pos, nrm=nrm, mask=mask)
    from PIL import Image
    z = pos[..., 2]; img = np.zeros((res, res, 3), np.uint8)
    img[mask] = (np.stack([(pos[mask, 0] + 0.5), (pos[mask, 1] + 0.5), z[mask] / 1.95], -1).clip(0, 1) * 255)
    Image.fromarray(img[::-1]).save(f'/home/claude/work/uvlayout_{res}.png')
    print('covered', mask.mean())
