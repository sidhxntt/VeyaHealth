#!/bin/bash
# Encodes a 900 x 1200 loop again from its frames: ./reencode_hd.sh <slug> <male|female>
cd /home/claude/work
OUTSUB=gym_hd RES=2 python3 -c "import exlib; exlib.encode('$1', '$2')" 2>&1 | grep -v "^$" | tail -2
