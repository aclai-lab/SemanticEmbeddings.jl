#!/usr/bin/env bash
# Category D on an existing grid run: the 3-CNF formulae of category B on the
# witness models of category C (Spartacus witnesses of satisfiable 3-CNF).
# Everything the report shows for the other categories, in order:
#   1. pool, bases, errors and race (driver/run_grid.sh, CATEGORIES=D, resuming
#      the run: the witness stores and B's ground truth are reused, so Spartacus
#      is not called again);
#   2. the race with Spartacus's own clock, and the similarity section for
#      A, B, C and D (driver/run_report_extras.sh);
#   3. MWalkSAT from D's base against random witness sets, on the same formulae
#      as src/studies/start_compare.jl's other sets (--witbase).
# Finished steps are skipped when the script is run again.
#
# THREADS=48 nohup bash driver/run_category_d.sh experiments/2026-11-17_21-06-00_grid > category_d.out 2>&1 &
set -euo pipefail
cd "$(dirname "$0")/.."
RUN=${1:?usage: run_category_d.sh <grid run>}
THREADS=${THREADS:-48}
SYSTEMS=${SYSTEMS:-"K K4 T S4 D D4"}
EXTRAS=${EXTRAS:-$RUN/report_extras_d}
STARTS=${STARTS:-results/start_compare_d}
SIGMA=${SIGMA:-0.8}

echo "[$(date '+%F %T')] 1. grid, category D"
RESUME="$RUN" CATEGORIES=D SYSTEMS="$SYSTEMS" THREADS="$THREADS" bash driver/run_grid.sh full

echo "[$(date '+%F %T')] 2. race on Spartacus's clock (D) and similarity (A B C D)"
CATEGORIES=D SIM_CATEGORIES="A B C D" SYSTEMS="$SYSTEMS" THREADS="$THREADS" \
    bash driver/run_report_extras.sh "$RUN" "$EXTRAS"

echo "[$(date '+%F %T')] 3. MWalkSAT starts: D's base against random witness sets"
mkdir -p "$STARTS"
for s in $SYSTEMS; do
    if [[ -e "$STARTS/${s}_compare.csv" ]]; then
        echo "start_compare $s: done before, skipped"; continue
    fi
    echo "[$(date '+%F %T')] start_compare $s"
    julia --project=. -t "$THREADS" src/studies/start_compare.jl --run "$RUN" --system "$s" \
        --sets witbase witrand --witbase "$RUN/D/bases/base_${s}_sigma_${SIGMA}.jls" --sigma "$SIGMA" \
        --out "$STARTS/$s" > "$STARTS/$s.log" 2>&1 || echo "FAILED start_compare $s (see $STARTS/$s.log)"
done
echo "[$(date '+%F %T')] all done"
