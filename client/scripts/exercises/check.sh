#!/bin/bash
# check.sh <script> [--female]  ->  check_<slug>_<gender>.png (stills, close-ups of every contact, audit) and .txt
cd /home/claude/work; mkdir -p logs
g=male; [ "$2" = "--female" ] && g=female
python3 ex/$1.py --check $2 $3 > logs/check_$1_$g.log 2>&1 || { grep -B2 -A14 Traceback logs/check_$1_$g.log | tail -30; exit 1; }
grep '^CHECK' logs/check_$1_$g.log
