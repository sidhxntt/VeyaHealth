import json, math, sys, glob, os
boxes = json.load(open('bboxes.json'))
for f in sorted(glob.glob('/mnt/user-data/outputs/Lottie/*.json')):
    n = os.path.basename(f)[:-5]
    d = json.load(open(f))
    if d.get('nm', '').endswith('_cropped'):
        continue
    x, y, w, h = boxes[n]
    m = 2
    x0, y0 = max(0, math.floor(x - m)), max(0, math.floor(y - m))
    x1, y1 = min(d['w'], math.ceil(x + w + m)), min(d['h'], math.ceil(y + h + m))
    W, H = x1 - x0, y1 - y0
    comp = {'id': 'root', 'nm': 'root', 'layers': d['layers']}
    layer = {'ddd': 0, 'ind': 1, 'ty': 0, 'nm': 'root', 'refId': 'root', 'sr': 1,
             'ks': {'o': {'a': 0, 'k': 100}, 'r': {'a': 0, 'k': 0}, 'p': {'a': 0, 'k': [-x0, -y0, 0]}, 'a': {'a': 0, 'k': [0, 0, 0]}, 's': {'a': 0, 'k': [100, 100, 100]}},
             'ao': 0, 'w': d['w'], 'h': d['h'], 'ip': 0, 'op': d['op'], 'st': 0, 'bm': 0}
    d['assets'].append(comp)
    d['layers'] = [layer]
    d['w'], d['h'] = W, H
    d['nm'] = n + '_cropped'
    open(f, 'w').write(json.dumps(d, separators=(',', ':')))
    print(n, W, H, round(W / H, 3))
