#!/bin/bash
# One check at a time (memory): lines of chk_queue.txt not yet in chk_done.txt are run through both.sh in order.
cd /home/claude/work; touch chk_queue.txt chk_done.txt
while true; do
  job=$(grep -vxF -f chk_done.txt chk_queue.txt | head -1)
  if [ -z "$job" ]; then sleep 5; continue; fi
  ./both.sh $job; echo "$job" >> chk_done.txt
done
