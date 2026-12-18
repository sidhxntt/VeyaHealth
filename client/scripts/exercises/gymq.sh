#!/bin/bash
# The gym set's render queue. Each line of gym_queue.txt is "<script> <male|female>"; lines not yet in gym_done.txt
# are rendered oldest first into /home/claude/work/gym/ (app/ = WebP loops, preview/ = MP4). A render that was cut
# off picks up at the frame it stopped on (--resume), so restarting this script loses nothing.
cd /home/claude/work
export OUTSUB=gym
mkdir -p gym logs; touch gym_queue.txt gym_done.txt
while true; do
  job=$(grep -vxF -f gym_done.txt gym_queue.txt | head -1)
  if [ -z "$job" ]; then sleep 15; continue; fi
  set -- $job
  flag=""; [ "$2" = "female" ] && flag="--female"
  echo "$(date +%T) start $job" >> gym_queue.log
  if python3 ex/$1.py --resume $flag > logs/gym_$1_$2.log 2>&1; then echo "$job" >> gym_done.txt; echo "$(date +%T) done $job" >> gym_queue.log
  else echo "$(date +%T) FAILED $job" >> gym_queue.log; echo "$job" >> gym_failed.txt
    if [ $(grep -cxF "$job" gym_failed.txt) -ge 4 ]; then echo "$job" >> gym_done.txt; echo "$job" >> gym_dead.txt; fi; sleep 20; fi
done
