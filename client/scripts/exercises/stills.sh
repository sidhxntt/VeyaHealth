#!/bin/bash
# stills.sh <script> <t list> [--female]  ->  /home/claude/work/check_<script>.png (stills side by side, on black)
cd /home/claude/work
s=$1; ts=$2; flag=$3
python3 ex/$s.py --still=$ts $flag > logs/still_$s.log 2>&1 || { grep -A12 Traceback logs/still_$s.log | head -30; exit 1; }
slug=$(grep -o "Exercise('[^']*'" ex/$s.py | head -1 | cut -d"'" -f2)
g=male; [ "$flag" = "--female" ] && g=female
python3 - "$slug" "$g" "$s" "$ts" <<'PY'
import sys
from PIL import Image
slug, g, s, ts = sys.argv[1:5]; n = len(ts.split(','))
ims = []
for i in range(n):
    im = Image.open(f'/home/claude/work/still_{slug}_{g}_{i}.png').convert('RGBA'); bg = Image.new('RGBA', im.size, (0, 0, 0, 255)); bg.alpha_composite(im); ims.append(bg.convert('RGB'))
out = Image.new('RGB', (sum(i.width for i in ims), ims[0].height))
x = 0
for im in ims: out.paste(im, (x, 0)); x += im.width
out.save(f'/home/claude/work/check_{s}_{g}.png')
PY
