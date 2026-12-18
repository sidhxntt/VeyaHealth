# Recompute each check's verdict from its own numbers: hard parts <= 2 mm, pads <= 10 mm, hands' miss <= 1 mm.
import glob, re
for p in glob.glob('/home/claude/work/check_*-*_*male.txt'):
    L = open(p).read().splitlines(); hard = soft = miss = 0.0
    for l in L:
        m = re.match(r'(HARD|soft)\s+\S+\s+([\d.]+) mm', l)
        if m: hard, soft = (max(hard, float(m[2])), soft) if m[1] == 'HARD' else (hard, max(soft, float(m[2])))
        m = re.match(r'hands: miss ([\d.]+) mm', l)
        if m: miss = float(m[1])
    v = 'VERDICT ' + ('ok' if hard <= 2.0 and soft <= 10.0 and miss <= 1.0 else 'LOOK')
    L = [l for l in L if not l.startswith('VERDICT')] + [v]; open(p, 'w').write('\n'.join(L) + '\n')
