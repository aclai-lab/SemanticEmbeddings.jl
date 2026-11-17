#!/usr/bin/env bash
# Pipeline v2: 3-CNF formulae and tree models end to end.
#   1. pool and representation bases, one pool per system (src/pipeline_v2/bases_v2.jl)
#   2. errors against Spartacus and the random baseline, at every test
#      constraint level (src/pipeline_v2/errors_v2.jl)
#   3. the base against Spartacus across constraint levels (src/pipeline_v2/spartacus_v2.jl)
#   4. tables and figures: Tab. 1/3 and Fig. 3/5 for each test level
#      (src/pipeline/assemble.jl), and the summary figure of step 3
#      (src/pipeline_v2/plot_v2.jl)
# Everything lands in experiments/<timestamp>_<label>/ with parameters.txt,
# timings.txt and ARTIFACTS.txt.
#
# Usage, from the root of the project:
#   bash driver/run_pipeline_v2.sh [smoke|full] [label]
# Every parameter below can be overridden from the environment. To resume an
# interrupted run in the same folder (finished steps are skipped):
#   RESUME=experiments/<timestamp>_<label> bash driver/run_pipeline_v2.sh full

set -euo pipefail
cd "$(dirname "$0")/.."

PRESET="${1:-full}"
LABEL="${2:-v2_$PRESET}"
JULIA="${JULIA:-julia}"

case "$PRESET" in
full)
    : "${SYSTEMS:=K K4 T S4}"
    : "${SIGMAS:=0.6 0.7 0.8 0.9 0.95 0.99}"
    : "${POOL:=30000}"
    : "${SIZES:=8 16 32 64 128 256 512 1024}"
    : "${NFORMULAE:=10000}"
    : "${RANDREPS:=5}"
    : "${SPARTACUS_SAMPLES:=200}"
    ;;
smoke)
    : "${SYSTEMS:=K T}"
    : "${SIGMAS:=0.8 0.95}"
    : "${POOL:=600}"
    : "${SIZES:=8 32 64}"
    : "${NFORMULAE:=60}"
    : "${RANDREPS:=2}"
    : "${SPARTACUS_SAMPLES:=10}"
    : "${SPARTACUS_SIZE:=64}"
    : "${TABLE_SIZE:=64}"
    : "${FIG3_SIGMA:=0.8}"
    : "${SPARTACUS_SIGMA:=0.8}"
    : "${TEST_RATIOS:=4 8}"
    : "${SPARTACUS_RATIOS:=4 16 32}"
    : "${TIMEOUT:=10}"
    ;;
*)
    echo "unknown preset '$PRESET' (use smoke or full)" >&2
    exit 1
    ;;
esac

# shared by both presets
: "${LETTERS:=4}"                     # propositional letters N
: "${POOL_RATIOS:=2 4 8 12 16}"       # clauses per letter of the pool formulae
: "${DEPTHS:=1 2}"                    # modal depths of all formulae
: "${PPROPS:=0 0.5}"                  # propositional probabilities of all formulae
: "${TREEDEPTHS_KT:=2}"               # tree depths in K and T (= the max modal depth of the formulae)
: "${TREEDEPTHS_K4S4:=2 3}"           # tree depths in K4, S4, D4 and S5 (transitivity: one deeper too)
: "${MAXWORLDS:=64}"
: "${MAXBRANCH:=6}"
: "${SIMMEASURE:=pmcosine}"
: "${POOL_RNG:=1604}"
: "${ONEWORLD:=16}"                   # one-world models put first (2^LETTERS = all of them)
: "${TEST_RATIOS:=4 8 12 16}"         # constraint levels of the error tables
: "${TABLE_SIZE:=512}"                # base size of Tab. 1
: "${FIG3_SIGMA:=0.6}"
: "${TIMEOUT:=60}"
: "${ERRORS_RNG:=3029}"
: "${SPARTACUS_RATIOS:=2 4 8 12 16 24 32 48 64}"
: "${SPARTACUS_SIGMA:=0.8}"           # base compared with Spartacus
: "${SPARTACUS_SIZE:=512}"
: "${SPARTACUS_RNG:=1312}"

treedepths_of() { case "$1" in K4 | S4 | D4 | S5) echo "$TREEDEPTHS_K4S4" ;; *) echo "$TREEDEPTHS_KT" ;; esac; }

# Experiment folder

if [[ -n "${RESUME:-}" ]]; then
    EXP="$RESUME"
    [[ -d "$EXP" ]] || { echo "RESUME folder $EXP does not exist" >&2; exit 1; }
else
    EXP="experiments/$(date +%Y-%m-%d_%H-%M-%S)_${LABEL}"
fi
mkdir -p "$EXP"/{bases,tables,spartacus,article,logs}

log() { echo "[$(date '+%Y-%m-%d %H:%M:%S')] $*" | tee -a "$EXP/logs/pipeline.log"; }

# run_step <name> <done-marker file> <command...>: skip if the marker exists,
# otherwise run with output in logs/<name>.log and record the elapsed time
run_step() {
    local name="$1" marker="$2"
    shift 2
    if [[ -n "$marker" && -e "$marker" ]]; then
        log "skip  $name (already done)"
        return 0
    fi
    log "start $name"
    local t0=$SECONDS
    if "$@" >"$EXP/logs/$name.log" 2>&1; then
        local dt=$((SECONDS - t0))
        log "done  $name (${dt}s)"
        printf '%-60s %8ss\n' "$name" "$dt" >>"$EXP/timings.txt"
    else
        log "FAILED $name: see $EXP/logs/$name.log"
        tail -n 20 "$EXP/logs/$name.log" >&2
        return 1
    fi
}

contains() { [[ " $1 " == *" $2 "* ]]; }

# Checks before spending hours

[[ -x src/utilities/spartacus/spartacus ]] || {
    echo "Spartacus is missing: run 'bash src/utilities/installspartacus.sh src/utilities/' (see README)" >&2
    exit 1
}
for sig in $FIG3_SIGMA $SPARTACUS_SIGMA; do
    contains "$SIGMAS" "$sig" || { echo "sigma $sig (Fig. 3 / Spartacus comparison) is not in SIGMAS='$SIGMAS'" >&2; exit 1; }
done
contains "$SIZES" "$TABLE_SIZE" || { echo "TABLE_SIZE $TABLE_SIZE is not in SIZES='$SIZES'" >&2; exit 1; }
((MAXWORLDS <= 64)) || { echo "MAXWORLDS must be at most 64 (bitset models)" >&2; exit 1; }

# Parameterization recap (the commit is recorded again at every resume)

if [[ ! -e "$EXP/parameters.txt" ]]; then
    {
        echo "Experiment: $EXP"
        echo "Started:    $(date '+%Y-%m-%d %H:%M:%S %Z')"
        echo "Command:    bash driver/run_pipeline_v2.sh $*"
        echo "Preset:     $PRESET"
        echo "Host:       $(uname -n), $(nproc) cores"
        echo "Julia:      $($JULIA --version)"
        echo
        echo "== Pool and bases (src/pipeline_v2/bases_v2.jl)"
        echo "systems                      $SYSTEMS"
        echo "sigmas (threshold)           $SIGMAS"
        echo "similarity measure           $SIMMEASURE"
        echo "pool size (formulae, models) $POOL x $POOL"
        echo "letters N                    $LETTERS"
        echo "pool formulae                random modal 3-CNF, L/N in {$POOL_RATIOS}, modal depth in {$DEPTHS}, pprop in {$PPROPS}"
        echo "pool models                  2^N one-world models + trees: depth {$TREEDEPTHS_KT} (K, T, D) / {$TREEDEPTHS_K4S4} (K4, S4, D4, S5), <= $MAXWORLDS worlds, branching <= $MAXBRANCH, closed for the system"
        echo "model checking               bitset checker (src/utilities/bitset_check.jl)"
        echo "isolation                    formulae first, until a round removes nothing"
        echo "pool seed                    $POOL_RNG"
        echo
        echo "== Error tables (src/pipeline_v2/errors_v2.jl)"
        echo "test constraint levels L/N   $TEST_RATIOS (same depth and pprop mixture as the pool)"
        echo "sizes n                      $SIZES (Tab. 1 at n = $TABLE_SIZE)"
        echo "models taken from a base     $ONEWORLD one-world models first (min($ONEWORLD, n/2)), then farthest-first ($SIMMEASURE)"
        echo "formula pairs per level      $NFORMULAE"
        echo "ground truth                 Spartacus, timeout ${TIMEOUT}s per call (timed out pairs not counted)"
        echo "random baseline              $RANDREPS sets of tree models from the pool's generator"
        echo "statistics                   exact McNemar test on paired errors, against each random base"
        echo "seed                         $ERRORS_RNG"
        echo "Fig. 3 sigma                 $FIG3_SIGMA"
        echo
        echo "== Against Spartacus (src/pipeline_v2/spartacus_v2.jl)"
        echo "constraint levels L/N        $SPARTACUS_RATIOS"
        echo "formulae per level           $SPARTACUS_SAMPLES"
        echo "base                         sigma $SPARTACUS_SIGMA, n = $SPARTACUS_SIZE"
        echo "timing                       Spartacus internal time (timeouts count ${TIMEOUT}s) vs bitset scan; sequential and racing hybrids"
        echo "seed                         $SPARTACUS_RNG"
        echo
    } >"$EXP/parameters.txt"
fi
{
    echo "Run at $(date '+%Y-%m-%d %H:%M:%S %Z'): git commit $(git rev-parse HEAD 2>/dev/null || echo n/a), $(git status --short 2>/dev/null | wc -l) modified/untracked paths"
} >>"$EXP/parameters.txt"
log "experiment folder: $EXP (preset $PRESET)"

# 1. Pool and bases, one run per system

base_of() { echo "$EXP/bases/base_$1_sigma_$2.jls"; }
last_sigma="${SIGMAS##* }"

for s in $SYSTEMS; do
    # shellcheck disable=SC2046,SC2086
    run_step "bases_${s}" "$(base_of "$s" "$last_sigma")" \
        "$JULIA" --project=. -t auto src/pipeline_v2/bases_v2.jl \
        --system "$s" --pool "$POOL" --letters "$LETTERS" --ratios $POOL_RATIOS \
        --depths $DEPTHS --pprops $PPROPS --treedepths $(treedepths_of "$s") \
        --maxworlds "$MAXWORLDS" --maxbranch "$MAXBRANCH" --sigmas $SIGMAS \
        --simmeasure "$SIMMEASURE" --rng "$POOL_RNG" --outdir "$EXP/bases"
done

# 2. Errors, one run per system (all test levels)

last_ratio="${TEST_RATIOS##* }"
for s in $SYSTEMS; do
    bases=()
    for sig in $SIGMAS; do bases+=("$(base_of "$s" "$sig")"); done
    # shellcheck disable=SC2086
    run_step "errors_${s}" "$EXP/tables/errors_${s}_ratio_$(printf '%.1f' "$last_ratio").jls" \
        "$JULIA" --project=. -t auto src/pipeline_v2/errors_v2.jl \
        --system "$s" --bases "${bases[@]}" --testratios $TEST_RATIOS --sizes $SIZES \
        --oneworld "$ONEWORLD" --randreps "$RANDREPS" --nformulae "$NFORMULAE" \
        --timeout "$TIMEOUT" --rng "$ERRORS_RNG" --outdir "$EXP/tables"
done

# 3. Against Spartacus, one run per system

for s in $SYSTEMS; do
    # shellcheck disable=SC2086
    run_step "spartacus_${s}" "$EXP/spartacus/${s}.jls" \
        "$JULIA" --project=. -t auto src/pipeline_v2/spartacus_v2.jl \
        --system "$s" --base "$(base_of "$s" "$SPARTACUS_SIGMA")" --size "$SPARTACUS_SIZE" \
        --oneworld "$ONEWORLD" --ratios $SPARTACUS_RATIOS --samples "$SPARTACUS_SAMPLES" \
        --timeout "$TIMEOUT" --rng "$SPARTACUS_RNG" --out "$EXP/spartacus/${s}"
done

# 4. Tables and figures

for r in $TEST_RATIOS; do
    rr=$(printf '%.1f' "$r")
    files=()
    for s in $SYSTEMS; do files+=("$EXP/tables/errors_${s}_ratio_${rr}.jls"); done
    run_step "assemble_ratio_${rr}" "" \
        "$JULIA" --project=. src/pipeline/assemble.jl --errors "${files[@]}" \
        --fig3sigma "$FIG3_SIGMA" --tab1size "$TABLE_SIZE" --outdir "$EXP/article/ratio_${rr}"
done
sfiles=()
for s in $SYSTEMS; do sfiles+=("$EXP/spartacus/${s}.jls"); done
run_step "plot_spartacus" "" \
    "$JULIA" --project=. src/pipeline_v2/plot_v2.jl --inputs "${sfiles[@]}" \
    --out "$EXP/article/spartacus_summary"

# 5. What goes where

{
    echo "Article material in $EXP/article"
    echo
    echo "For every test level L/N = r, in ratio_<r>/:"
    echo "  Tab. 1  (n = $TABLE_SIZE)        tab1_errors_n_${TABLE_SIZE}_deadends_${ONEWORLD}.tex"
    echo "  Tab. 3  (all sizes)       tab3_errors_all_sizes_deadends_${ONEWORLD}.tex"
    echo "  Fig. 3  (sigma $FIG3_SIGMA)       fig3_errors_sigma_${FIG3_SIGMA}_deadends_${ONEWORLD}.{tex,pdf,png}"
    echo "  Fig. 5  (all sigmas)      fig5_errors_deadends_${ONEWORLD}.{tex,pdf,png}"
    echo "  all numbers, random spread and McNemar p-values: errors_long.csv"
    echo "Against Spartacus           spartacus_summary.{tex,pdf,png}; numbers in ../spartacus/<S>_summary.csv"
    echo "(deadends_${ONEWORLD} = with the $ONEWORLD one-world models)"
    echo
    echo "Files:"
    (cd "$EXP/article" && find . -type f | sort)
    echo
    echo "Base dimensions (formulae x models kept from the pool):"
    for s in $SYSTEMS; do
        for sig in $SIGMAS; do
            f="$(base_of "$s" "$sig")"
            [[ -e "$f" ]] || continue
            dims=$(grep -h "^\[.*\] base [0-9]* formulae x [0-9]* models" "$EXP/logs/bases_${s}.log" 2>/dev/null |
                sed -n "$(($(echo "$SIGMAS" | tr ' ' '\n' | grep -nx "$sig" | cut -d: -f1)))p" |
                sed -E 's/.*base ([0-9]+) formulae x ([0-9]+) models.*/\1x\2/')
            echo "  ${s}_sigma_${sig}: ${dims:-see logs/bases_${s}.log}"
        done
    done
} >"$EXP/ARTIFACTS.txt"

echo "Finished: $(date '+%Y-%m-%d %H:%M:%S %Z')" >>"$EXP/parameters.txt"
log "finished; see $EXP/ARTIFACTS.txt"
