#!/bin/bash
# both.sh <script>: check on both figures, results in logs/both_<script>.txt
cd /home/claude/work
{ ./check.sh $1; ./check.sh $1 --female --lite; } > logs/both_$1.txt 2>&1
