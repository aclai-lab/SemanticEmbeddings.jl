#!/usr/bin/env bash
# The race against Spartacus of Fig. 4, run from the root of the project:
#   bash driver/race.sh
# Its three panels: S4 satisfiability, T equivalence and K4 entailment, each with the
# first 32 models of the 0.9-separated base, heights 1..30, 10^4 pairs per height
# (see src/race/race.jl). Results in results/race, one log per panel in logs/race.
# THREADS (default 16) sets the threads of Spartacus's calls and of the scans.
#
set -u
cd "$(dirname "$0")/.."
THREADS=${THREADS:-16}

mkdir -p logs/race
for config in S4:SAT T:EQUIV K4:ENTAIL; do
    system="${config%%:*}"
    problem="${config##*:}"
    echo "[$(date '+%F %T')] $system $problem"
    julia --project=. -t "$THREADS" src/race/race.jl --system "$system" --problem "$problem" \
        > "logs/race/${system}_${problem}.log" 2>&1 || echo "FAILED $system $problem (see logs/race/${system}_${problem}.log)"
done
echo "[$(date '+%F %T')] all done"
