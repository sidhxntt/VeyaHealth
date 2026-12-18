#!/bin/bash
# The gym set again at twice the size (900 x 1200, RES=2), into gym_hd/. Same queue rules as gymq.sh: each line of
# gym_hd_queue.txt is "<script> <male|female>", done ones go to gym_hd_done.txt, and a render that was cut off
# picks up at the frame it stopped on (--resume). The denoiser runs in its fast mode (DQ, DPRE): at this size its
# result matched the slow one and it saves about a third of each frame's time.
cd /home/claude/work
export OUTSUB=gym_hd RES=2 DQ=FAST DPRE=FAST
mkdir -p gym_hd logs; touch gym_hd_queue.txt gym_hd_done.txt
while true; do
  job=$(grep -vxF -f gym_hd_done.txt gym_hd_queue.txt | head -1)
  if [ -z "$job" ]; then sleep 15; continue; fi
  set -- $job
  flag=""; [ "$2" = "female" ] && flag="--female"
  echo "$(date +%T) start $job" >> gym_hd_queue.log
  if python3 ex/$1.py --resume $flag > logs/gymhd_$1_$2.log 2>&1; then echo "$job" >> gym_hd_done.txt; echo "$(date +%T) done $job" >> gym_hd_queue.log
  else echo "$(date +%T) FAILED $job" >> gym_hd_queue.log; echo "$job" >> gym_hd_failed.txt
    if [ $(grep -cxF "$job" gym_hd_failed.txt) -ge 4 ]; then echo "$job" >> gym_hd_done.txt; echo "$job" >> gym_hd_dead.txt; fi; sleep 20; fi
done
