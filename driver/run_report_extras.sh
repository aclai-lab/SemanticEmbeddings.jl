#!/usr/bin/env bash
# Extra material for the grid report, computed from a finished grid run:
#   1. the race against Spartacus with Spartacus's own clock, timeouts left out
#      (src/pipeline_v2/race_internal.jl -> <run>/<cat>/tables/race_int_*);
#   2. the similarity examples and perturbation experiment
#      (src/studies/similarity_probe.jl -> <out>).
# Needs the run's bases and data/ground_truth_grid (no new Spartacus call).
# One job at a time, with THREADS threads each (default 16). CATEGORIES picks the
# categories of the race, SIM_CATEGORIES those of the similarity section (default the same).
#
# THREADS=16 bash driver/run_report_extras.sh experiments/2026-11-17_21-06-00_grid experiments/2026-11-17_21-06-00_grid/report_extras
set -u
RUN=${1:?usage: run_report_extras.sh <run> <out>}
OUT=${2:?usage: run_report_extras.sh <run> <out>}
THREADS=${THREADS:-16}
SYSTEMS=${SYSTEMS:-"K K4 T S4 D D4"}
CATEGORIES=${CATEGORIES:-"A B"}
# the similarity section is written whole, so it may need more categories than the race
SIM_CATEGORIES=${SIM_CATEGORIES:-$CATEGORIES}
mkdir -p "$OUT/logs"

for cat in $CATEGORIES; do
    for s in $SYSTEMS; do
        log="$OUT/logs/race_int_${cat}_${s}.log"
        if grep -q "saved.*race_int_${s}_.*ratio_16.0\|saved.*race_int_${s}_H25_D20" "$log" 2>/dev/null; then
            echo "race_int $cat $s: done before, skipped"; continue
        fi
        echo "[$(date '+%F %T')] race_int $cat $s"
        julia --project=. -t "$THREADS" src/pipeline_v2/race_internal.jl --system "$s" \
            --bases "$RUN/$cat/bases/base_${s}_sigma_0.7.jls" "$RUN/$cat/bases/base_${s}_sigma_0.8.jls" \
                    "$RUN/$cat/bases/base_${s}_sigma_0.9.jls" \
            --outdir "$RUN/$cat/tables" > "$log" 2>&1 || echo "FAILED race_int $cat $s (see $log)"
    done
done

echo "[$(date '+%F %T')] similarity"
julia --project=. -t "$THREADS" src/studies/similarity_probe.jl --run "$RUN" --categories $SIM_CATEGORIES \
    --systems $SYSTEMS --out "$OUT" > "$OUT/logs/similarity.log" 2>&1 || echo "FAILED similarity (see $OUT/logs/similarity.log)"
echo "[$(date '+%F %T')] all done"
