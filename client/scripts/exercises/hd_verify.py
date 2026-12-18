# Each 900 x 1200 loop against the one it replaces: size, the same number of frames, every frame 41 or 42 ms.
import sys, glob, os
from PIL import Image
bad = 0
for f in sorted(glob.glob('gym_hd/app/*.webp')):
    new = Image.open(f); old = Image.open('gym/app/' + os.path.basename(f))
    durs = set()
    for i in range(new.n_frames):
        new.seek(i); new.load(); durs.add(new.info.get("duration"))
    ok = new.size == (900, 1200) and new.n_frames == old.n_frames and durs <= {41, 42}
    bad += not ok
    print(('ok  ' if ok else 'BAD ') + os.path.basename(f), new.size, new.n_frames, old.n_frames, sorted(durs), os.path.getsize(f) // 1024, 'KB')
print('bad:', bad)
