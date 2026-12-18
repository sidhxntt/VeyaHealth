#!/bin/bash
# Queue for rendering every checked exercise whose two verdicts are ok (once).
cd /home/claude/work
for n in $(cat chk_done.txt); do
  s=${n//_/-}
  if grep -q "VERDICT ok" check_${s}_male.txt 2>/dev/null && grep -q "VERDICT ok" check_${s}_female.txt 2>/dev/null; then
    grep -qxF "$n male" gym_queue.txt || { printf "$n male\n$n female\n" >> gym_queue.txt; echo "queued $n"; }
  fi
done
