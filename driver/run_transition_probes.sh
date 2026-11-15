#!/usr/bin/env bash
# The four probes on the phase transition, for every system, against the
# Spartacus sweep of a pipeline-v2 run (default: experiments/2026-11-11_22-15-31_v2):
#   P1 src/studies/hard_band_anatomy.jl      witnesses, timeouts, cross-coverage, near-witnesses
#   P2 src/studies/strategy_portfolio.jl     Spartacus configurations, virtual best, race with the base
#   P3 src/studies/local_witness_search.jl   local search for witnesses against Spartacus's times
#   P4 src/studies/complete_depth1_base.jl   the exhaustive depth-1 base against Spartacus
# Results go to results/transition/<label>/; a log per probe and system is kept there.
#
#   bash driver/run_transition_probes.sh [label] [probes]     e.g. bash driver/run_transition_probes.sh probes "P1 P2 P3 P4"
# Environment: RUN (experiment folder), SYSTEMS ("K K4 T S4"), JULIA, THREADS (auto).
set -euo pipefail
cd "$(dirname "$0")/.."

LABEL="${1:-probes}"
PROBES="${2:-P1 P2 P3 P4}"
: "${RUN:=experiments/2026-11-11_22-15-31_v2}"
: "${SYSTEMS:=K K4 T S4}"
: "${JULIA:=julia}"
: "${THREADS:=auto}"
OUT="results/transition/$LABEL"
mkdir -p "$OUT"

{
    echo "Transition probes: $PROBES"
    echo "Started: $(date '+%Y-%m-%d %H:%M:%S %Z')"
    echo "Run:     $RUN"
    echo "Systems: $SYSTEMS"
    echo "Host:    $(hostname), $(nproc) cores"
    echo "Commit:  $(git rev-parse HEAD 2>/dev/null || echo unknown)"
} >> "$OUT/parameters.txt"

run_probe() {   # name script system extra-args...
    local name="$1" script="$2" s="$3"; shift 3
    echo "[$(date '+%H:%M:%S')] $name $s"
    "$JULIA" --project=. -t "$THREADS" "$script" --system "$s" --out "$OUT/${s}_$name" "$@" \
        2>&1 | tee "$OUT/${s}_$name.log"
}

for s in $SYSTEMS; do
    for p in $PROBES; do
        case "$p" in
            P1) run_probe anatomy    src/studies/hard_band_anatomy.jl    "$s" --run "$RUN" ;;
            P2) run_probe portfolio  src/studies/strategy_portfolio.jl   "$s" --run "$RUN" ;;
            P3) run_probe localsearch src/studies/local_witness_search.jl "$s" --run "$RUN" ;;
            P4) run_probe depth1     src/studies/complete_depth1_base.jl "$s" ;;
            *) echo "unknown probe $p"; exit 1 ;;
        esac
    done
done
echo "Finished: $(date '+%Y-%m-%d %H:%M:%S %Z')" >> "$OUT/parameters.txt"
echo "[$(date '+%H:%M:%S')] all probes done: $OUT"
