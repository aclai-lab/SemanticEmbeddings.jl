#!/usr/bin/env bash
# Repair probe on the grid's 3-CNF pairs (src/studies/repair_probe.jl): for every
# logic, local search from the base's closest models ("base") and, as a control,
# from fresh random models ("random"), with two search strategies:
#   mgsat     Model GSAT: blind edits anywhere in the model, keep the best;
#   mwalksat  Model WalkSAT: pick a violated clause, repair one of its literals.
# One job at a time, THREADS threads each. Needs the grid run's B bases and
# data/ground_truth_grid; no Spartacus call. Outputs <outdir>/<S>_<mode> (mgsat)
# and <outdir>/<S>_mwalksat_<mode>; a relaunch skips what is done. Levels the grid
# did not run (e.g. L/N 20, 24, 28) first ask Spartacus for the satisfiability of
# every phi1 (cached in data/ground_truth_grid/gts_*).
#
# THREADS=64 SAMPLE=1000 bash driver/run_repair.sh experiments/2026-11-17_21-06-00_grid results/repair
set -u
RUN=${1:?usage: run_repair.sh <run> <outdir>}
OUT=${2:?usage: run_repair.sh <run> <outdir>}
THREADS=${THREADS:-32}
SAMPLE=${SAMPLE:-1000}
NFORMULAE=${NFORMULAE:-10000}   # test pairs per level (the grid used 10000; new levels can use fewer)
SYSTEMS=${SYSTEMS:-"K K4 T S4 D D4"}
MODES=${MODES:-"base random"}
STRATEGIES=${STRATEGIES:-"mgsat mwalksat"}
RATIOS=${RATIOS:-"2 4 8 12 16"}
BUDGETS=${BUDGETS:-"0.001 0.01 0.1 1.0"}
mkdir -p "$OUT/logs"
for st in $STRATEGIES; do
    for s in $SYSTEMS; do
        for m in $MODES; do
            name=$([[ $st == mgsat ]] && echo "${s}_${m}" || echo "${s}_${st}_${m}")
            if [[ -f "$OUT/${name}_summary.csv" ]]; then echo "$name: done before, skipped"; continue; fi
            echo "[$(date '+%F %T')] repair $s, $st, from $m models"
            julia --project=. -t "$THREADS" src/studies/repair_probe.jl --run "$RUN" --system "$s" --strategy "$st" \
                --startmode "$m" --ratios $RATIOS --nformulae "$NFORMULAE" --sample "$SAMPLE" --budgets $BUDGETS --out "$OUT/$name" \
                > "$OUT/logs/${name}.log" 2>&1 || echo "FAILED $name (see $OUT/logs/${name}.log)"
        done
    done
done
echo "[$(date '+%F %T')] all done"
