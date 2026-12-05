#!/bin/bash
# Renders every line of queue.txt ("<script> <male|female>") not yet in done.txt, oldest first; polls for new lines.
cd /home/claude/work
touch queue.txt done.txt
while true; do
  job=$(grep -vxF -f done.txt queue.txt | head -1)
  if [ -z "$job" ]; then sleep 15; continue; fi
  set -- $job
  flag=""; [ "$2" = "female" ] && flag="--female"
  echo "$(date +%T) start $job" >> queue.log
  if python3 ex/$1.py $flag > logs/$1_$2.log 2>&1; then echo "$job" >> done.txt; echo "$(date +%T) done $job" >> queue.log
  else echo "$job" >> done.txt; echo "$(date +%T) FAILED $job" >> queue.log; fi
done
