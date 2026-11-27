import base64, io, json, sys
from PIL import Image
src, out, scale = sys.argv[1], sys.argv[2], float(sys.argv[3])
crop = tuple(int(v) for v in sys.argv[4].split(','))
im = Image.open(src)
assets, layers = [], []
n = im.n_frames
bbox = None
for i in range(n):
    im.seek(i); f = im.convert('RGBA'); b = f.getbbox()
    bbox = b if bbox is None else (min(bbox[0], b[0]), min(bbox[1], b[1]), max(bbox[2], b[2]), max(bbox[3], b[3]))
W, H = crop[2] - crop[0], crop[3] - crop[1]
for i in range(n):
    im.seek(i)
    f = im.convert('RGBA').crop(crop)
    cw, ch = f.size
    f = f.resize((round(cw * scale), round(ch * scale)), Image.LANCZOS)
    buf = io.BytesIO(); f.save(buf, 'WEBP', quality=74, alpha_quality=45, method=6)
    assets.append({'id': f'f{i}', 'w': f.size[0], 'h': f.size[1], 'u': '', 'p': 'data:image/webp;base64,' + base64.b64encode(buf.getvalue()).decode(), 'e': 1})
    s = 100 / scale
    layers.append({'ddd': 0, 'ind': i + 1, 'ty': 2, 'nm': f'frame{i}', 'refId': f'f{i}', 'sr': 1,
                   'ks': {'o': {'a': 0, 'k': 100}, 'r': {'a': 0, 'k': 0}, 'p': {'a': 0, 'k': [0, 0, 0]}, 'a': {'a': 0, 'k': [0, 0, 0]}, 's': {'a': 0, 'k': [s, s, 100]}},
                   'ao': 0, 'ip': i, 'op': i + 1, 'st': 0, 'bm': 0})
d = {'v': '5.7.4', 'fr': 30, 'ip': 0, 'op': n, 'w': W, 'h': H, 'nm': out, 'ddd': 0, 'assets': assets, 'layers': layers, 'markers': []}
s = json.dumps(d, separators=(',', ':')); open(out, 'w').write(s)
print(out, len(s) // 1024, 'KB', 'content bbox', bbox)
