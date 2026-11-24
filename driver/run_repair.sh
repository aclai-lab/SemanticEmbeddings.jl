#!/usr/bin/env bash
# Repair probe on the grid's 3-CNF pairs (src/studies/repair_probe.jl): for every
# logic, local search from the base's closest models ("base") and, as a control,
# from fresh random models ("random"). One job at a time, THREADS threads each.
# Needs the grid run's B bases and data/ground_truth_grid; no Spartacus call.
#
# THREADS=64 SAMPLE=1000 bash driver/run_repair.sh experiments/2026-11-17_21-06-00_grid results/repair
set -u
RUN=${1:?usage: run_repair.sh <run> <outdir>}
OUT=${2:?usage: run_repair.sh <run> <outdir>}
THREADS=${THREADS:-32}
SAMPLE=${SAMPLE:-1000}
SYSTEMS=${SYSTEMS:-"K K4 T S4 D D4"}
MODES=${MODES:-"base random"}
RATIOS=${RATIOS:-"2 4 8 12 16"}
BUDGETS=${BUDGETS:-"0.001 0.01 0.1 1.0"}
mkdir -p "$OUT/logs"
for s in $SYSTEMS; do
    for m in $MODES; do
        if [[ -f "$OUT/${s}_${m}_summary.csv" ]]; then echo "$s $m: done before, skipped"; continue; fi
        echo "[$(date '+%F %T')] repair $s from $m models"
        julia --project=. -t "$THREADS" src/studies/repair_probe.jl --run "$RUN" --system "$s" --startmode "$m" \
            --ratios $RATIOS --sample "$SAMPLE" --budgets $BUDGETS --out "$OUT/${s}_${m}" \
            > "$OUT/logs/${s}_${m}.log" 2>&1 || echo "FAILED $s $m (see $OUT/logs/${s}_${m}.log)"
    done
done
echo "[$(date '+%F %T')] all done"
