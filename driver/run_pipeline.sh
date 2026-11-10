#!/usr/bin/env bash
# Complete pipeline: representation bases -> error tables (vs the random
# baseline) -> Fig. 3 and 5 -> hybrid timings (Fig. 4) -> similarity boxplot
# (Fig. 6). Everything lands in experiments/<timestamp>_<label>/, together with
# parameters.txt (the full parameterization), timings.txt and ARTIFACTS.txt
# (which file goes where in the article).
#
# Usage, from the root of the project:
#   bash driver/run_pipeline.sh [smoke|full] [label]
#
#   smoke  minutes; tiny pools and few formulae, to check that everything runs
#   full   the article setting (hours; the pool of each system is model
#          checked once and checkpointed in data/pool_cache, the Spartacus
#          answers in data/ground_truth, so later runs reuse them)
#
# Every parameter below can be overridden from the environment, e.g.
#   SYSTEMS="K T" SIGMAS="0.6 0.8" bash driver/run_pipeline.sh full k_and_t
# To resume an interrupted run in the same folder (finished steps are skipped):
#   RESUME=experiments/<timestamp>_<label> bash driver/run_pipeline.sh full

set -euo pipefail
cd "$(dirname "$0")/.."

PRESET="${1:-full}"
LABEL="${2:-$PRESET}"
JULIA="${JULIA:-julia}"

case "$PRESET" in
full)
    : "${SYSTEMS:=K K4 T S4}"
    : "${SIGMAS:=0.6 0.7 0.8 0.9 0.95 0.99}"
    : "${POOL:=10000}"
    : "${SIZES:=8 16 32 64 128 256 512 1024}"
    : "${NFORMULAE:=10000}"
    : "${RANDREPS:=5}"
    : "${HYBRID_PANELS:=S4:32:SAT K4:64:EQUIV K:16:ENTAIL}"
    : "${HYBRID_SIGMAS:=0.6 0.99}"
    : "${HYBRID_NFORMULAE:=10000}"
    : "${PERT_NFORMULAE:=1000}"
    : "${PERT_SIZE:=1024}"
    ;;
smoke)
    : "${SYSTEMS:=K T}"
    : "${SIGMAS:=0.8 0.95}"
    : "${POOL:=400}"
    : "${SIZES:=8 32 64}"
    : "${NFORMULAE:=200}"
    : "${RANDREPS:=2}"
    : "${HYBRID_PANELS:=K:16:SAT,ENTAIL}"
    : "${HYBRID_SIGMAS:=0.8 0.95}"
    : "${HYBRID_NFORMULAE:=3}"
    : "${PERT_NFORMULAE:=40}"
    : "${PERT_SIZE:=32}"
    : "${PERT_SIGMA:=0.8}"
    : "${FIG3_SIGMA:=0.8}"
    ;;
*)
    echo "unknown preset '$PRESET' (use smoke or full)" >&2
    exit 1
    ;;
esac

# shared by both presets
: "${WORLDS:=15}"            # max worlds of every model (pool and random)
: "${MODALDEPTH:=10}"        # max modal depth of pool formulae
: "${HEIGHT:=20}"            # max height of pool and test formulae
: "${HOLDOUT:=500}"          # fresh items for the coverage statistics of a base
: "${POOL_RNG:=1604}"        # seed of the pool (and of its checkpoint)
: "${SIMMEASURE:=cosine}"
: "${DEADENDS:=0 32}"        # dead-end variants of every base (0 = pure pool)
: "${MAXMODALHEIGHT:=10}"    # max modal depth of the test formulae
: "${TIMEOUT:=60}"           # Spartacus timeout (seconds) per call
: "${ERRORS_RNG:=3029}"      # seed of test formulae and random bases
: "${FIG3_SIGMA:=0.6}"
: "${HYBRID_DEADENDS:=0 32}"
: "${HYBRID_JOBS:=4}"        # hybrid runs in parallel (each single threaded)
: "${HYBRID_RNG:=676}"
: "${PERT_SYSTEM:=K}"
: "${PERT_SIGMA:=0.6}"
: "${PERT_DEADENDS:=0}"
: "${PERT_RNG:=382}"

# Experiment folder

if [[ -n "${RESUME:-}" ]]; then
    EXP="$RESUME"
    [[ -d "$EXP" ]] || { echo "RESUME folder $EXP does not exist" >&2; exit 1; }
else
    EXP="experiments/$(date +%Y-%m-%d_%H-%M-%S)_${LABEL}"
fi
mkdir -p "$EXP"/{bases,tables,hybrid,similarities,article,logs}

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
for panel in $HYBRID_PANELS; do
    IFS=: read -r s _ _ <<<"$panel"
    contains "$SYSTEMS" "$s" || { echo "hybrid panel $panel: system $s not in SYSTEMS" >&2; exit 1; }
done
for sig in $HYBRID_SIGMAS $PERT_SIGMA $FIG3_SIGMA; do
    contains "$SIGMAS" "$sig" || { echo "sigma $sig (hybrid/Fig. 3/Fig. 6) is not in SIGMAS='$SIGMAS'" >&2; exit 1; }
done
contains "$SYSTEMS" "$PERT_SYSTEM" || { echo "PERT_SYSTEM $PERT_SYSTEM not in SYSTEMS" >&2; exit 1; }

# Parameterization recap

if [[ ! -e "$EXP/parameters.txt" ]]; then
    {
        echo "Experiment: $EXP"
        echo "Started:    $(date '+%Y-%m-%d %H:%M:%S %Z')"
        echo "Command:    bash driver/run_pipeline.sh $*"
        echo "Preset:     $PRESET"
        echo "Host:       $(uname -n), $(nproc) cores"
        echo "Julia:      $($JULIA --version)"
        echo "Git commit: $(git rev-parse HEAD 2>/dev/null || echo n/a)"
        echo "Git status: $(git status --short 2>/dev/null | wc -l) modified/untracked paths"
        echo
        echo "== Representation bases (src/make_pool_transformation_base.jl)"
        echo "systems                      $SYSTEMS"
        echo "sigmas (threshold)           $SIGMAS"
        echo "similarity measure           $SIMMEASURE"
        echo "pool size (formulae, models) $POOL x $POOL"
        echo "max worlds per model         $WORLDS"
        echo "pool formulae                exact height sampled in 1:$HEIGHT, max modal depth $MODALDEPTH"
        echo "isolation                    formulae first, until a round removes nothing"
        echo "pool seed                    $POOL_RNG"
        echo "held-out items (coverage)    $HOLDOUT"
        echo
        echo "== Error tables (src/pipeline/errors.jl)"
        echo "sizes n                      $SIZES"
        echo "models taken from a base     farthest-first; with K dead-end (one-world) models, min(K, n/2) of them first"
        echo "dead-end variants K          $DEADENDS"
        echo "formula pairs                $NFORMULAE (exact height sampled in 1:$HEIGHT, max modal depth $MAXMODALHEIGHT)"
        echo "ground truth                 Spartacus, timeout ${TIMEOUT}s per call (timed out pairs not counted)"
        echo "random baseline              $RANDREPS random bases per size, same generator and max worlds as the pool"
        echo "statistics                   exact McNemar test on paired errors, against each random base"
        echo "seed                         $ERRORS_RNG"
        echo "Fig. 3 sigma                 $FIG3_SIGMA"
        echo
        echo "== Hybrid timings, Fig. 4 (src/pipeline/hybrid.jl)"
        echo "panels (system:size:problems) $HYBRID_PANELS"
        echo "sigmas                       $HYBRID_SIGMAS"
        echo "dead-end variants            $HYBRID_DEADENDS"
        echo "formula pairs per height     $HYBRID_NFORMULAE (alternating formulae, exact heights 1..$HEIGHT)"
        echo "Spartacus timeout            ${TIMEOUT}s"
        echo "parallel runs                $HYBRID_JOBS (single threaded each)"
        echo "seed                         $HYBRID_RNG"
        echo
        echo "== Similarity boxplot, Fig. 6 (src/perturbations.jl)"
        echo "base                         $PERT_SYSTEM, sigma $PERT_SIGMA, n = $PERT_SIZE, dead-ends $PERT_DEADENDS"
        echo "formulae                     $PERT_NFORMULAE (exact height in 10..20)"
        echo "seed                         $PERT_RNG"
    } >"$EXP/parameters.txt"
fi
log "experiment folder: $EXP (preset $PRESET)"

# 1. Representation bases: one per system and sigma

emb_of() { # emb_of <system> <sigma>: the pool_emb file of that base
    compgen -G "$EXP/bases/$1_sigma_$2/pool_emb_*.jls" | head -n 1
}

for s in $SYSTEMS; do
    for sig in $SIGMAS; do
        dir="$EXP/bases/${s}_sigma_${sig}"
        run_step "base_${s}_sigma_${sig}" "$(emb_of "$s" "$sig" || true)" \
            "$JULIA" --project=. -t auto src/make_pool_transformation_base.jl \
            --system "$s" --pool "$POOL" --worlds "$WORLDS" --modaldepth "$MODALDEPTH" \
            --height "$HEIGHT" --simmeasure "$SIMMEASURE" --simthreshold "$sig" \
            --formulaefirst --poolcache --size 0 --holdout "$HOLDOUT" \
            --rng "$POOL_RNG" --outdir "$dir"
    done
done

# 2. Errors against Spartacus and the random baseline, one run per system

for s in $SYSTEMS; do
    bases=()
    for sig in $SIGMAS; do bases+=("$(emb_of "$s" "$sig")"); done
    # shellcheck disable=SC2086
    run_step "errors_${s}" "$EXP/tables/errors_${s}.jls" \
        "$JULIA" --project=. -t auto src/pipeline/errors.jl \
        --system "$s" --bases "${bases[@]}" --sigmas $SIGMAS --sizes $SIZES \
        --deadends $DEADENDS --randreps "$RANDREPS" --nformulae "$NFORMULAE" \
        --maxheight "$HEIGHT" --maxmodalheight "$MAXMODALHEIGHT" --timeout "$TIMEOUT" \
        --rng "$ERRORS_RNG" --out "$EXP/tables/errors_${s}.jls"
done

# 3. Hybrid timings (Fig. 4), several single-threaded runs in parallel

hybrid_one() { # hybrid_one <system> <size> <problems> <sigma> <deadends>
    local s="$1" n="$2" problems="$3" sig="$4" k="$5"
    local tag="${s}_n_${n}_sigma_${sig}_deadends_${k}"
    run_step "select_hybrid_${tag}" "$EXP/hybrid/models_${tag}.jls" \
        "$JULIA" --project=. src/pipeline/select_models.jl --base "$(emb_of "$s" "$sig")" \
        --size "$n" --deadends "$k" --out "$EXP/hybrid/models_${tag}.jls" || return 1
    # shellcheck disable=SC2086
    run_step "hybrid_${tag}" "$EXP/hybrid/hybrid_${tag}.jls" \
        "$JULIA" --project=. -t 1 src/pipeline/hybrid.jl --system "$s" \
        --models "$EXP/hybrid/models_${tag}.jls" --problems ${problems//,/ } \
        --nformulae "$HYBRID_NFORMULAE" --maxheight "$HEIGHT" --timeout "$TIMEOUT" \
        --rng "$HYBRID_RNG" --out "$EXP/hybrid/hybrid_${tag}.jls"
}

failed_hybrid=0
running=0
for panel in $HYBRID_PANELS; do
    IFS=: read -r s n problems <<<"$panel"
    for sig in $HYBRID_SIGMAS; do
        for k in $HYBRID_DEADENDS; do
            hybrid_one "$s" "$n" "$problems" "$sig" "$k" &
            running=$((running + 1))
            if ((running >= HYBRID_JOBS)); then
                wait -n || failed_hybrid=1
                running=$((running - 1))
            fi
        done
    done
done
while ((running > 0)); do
    wait -n || failed_hybrid=1
    running=$((running - 1))
done
((failed_hybrid == 0)) || log "WARNING: some hybrid runs failed; Fig. 4 will miss them"

# 4. Similarity boxplot (Fig. 6)

PERT_MODELS="$EXP/similarities/models_${PERT_SYSTEM}_n_${PERT_SIZE}_sigma_${PERT_SIGMA}_deadends_${PERT_DEADENDS}.jls"
if run_step "select_fig6" "$PERT_MODELS" \
    "$JULIA" --project=. src/pipeline/select_models.jl --base "$(emb_of "$PERT_SYSTEM" "$PERT_SIGMA")" \
    --size "$PERT_SIZE" --deadends "$PERT_DEADENDS" --out "$PERT_MODELS"; then
    run_step "fig6_similarities" "$EXP/article/similarity_boxplot.tex" \
        "$JULIA" --project=. -t auto src/perturbations.jl --basefile "$PERT_MODELS" \
        --outdir "$EXP/article" --nformulae "$PERT_NFORMULAE" --rng "$PERT_RNG" \
        --simmeasure "$SIMMEASURE" ||
        log "WARNING: Fig. 6 failed"
else
    log "WARNING: no Fig. 6 (the $PERT_SYSTEM sigma $PERT_SIGMA base has fewer than $PERT_SIZE models?)"
fi

# 5. Tables and figures

errors_files=()
for s in $SYSTEMS; do errors_files+=("$EXP/tables/errors_${s}.jls"); done
mapfile -t hybrid_files < <(compgen -G "$EXP/hybrid/hybrid_*.jls" || true)
run_step "assemble" "" \
    "$JULIA" --project=. src/pipeline/assemble.jl --errors "${errors_files[@]}" \
    --hybrid "${hybrid_files[@]}" --fig3sigma "$FIG3_SIGMA" --outdir "$EXP/article"

# 6. What goes where

{
    echo "Article material in $EXP/article"
    echo
    echo "Tab. 1  (largest size)     tab1_errors_n_*_deadends_<K>.tex"
    echo "Tab. 3  (appendix)         tab3_errors_all_sizes_deadends_<K>.tex"
    echo "Fig. 3                     fig3_errors_sigma_${FIG3_SIGMA}_deadends_<K>.{tex,pdf,png}"
    echo "Fig. 5  (appendix)         fig5_errors_deadends_<K>.{tex,pdf,png}"
    echo "Fig. 4                     fig4_<system>_<problem>_n_<n>_deadends_<K>.tex"
    echo "Fig. 6  (appendix)         similarity_boxplot.{tex,png}"
    echo "All numbers, random spread and McNemar p-values: errors_long.csv"
    echo "<K> = 0: pure pool bases; <K> = 32: with the dead-end models"
    echo
    echo "Files:"
    (cd "$EXP/article" && ls -1)
    echo
    echo "Base dimensions (formulae x models kept from the pool):"
    for d in "$EXP"/bases/*/; do
        f=$(compgen -G "$d/pool_emb_*.jls" | head -n 1) || continue
        echo "  $(basename "$d"): $(basename "$f" | sed -E 's/.*_n_([0-9]+x[0-9]+)_.*/\1/')"
    done
} >"$EXP/ARTIFACTS.txt"

echo "Finished: $(date '+%Y-%m-%d %H:%M:%S %Z')" >>"$EXP/parameters.txt"
log "finished; see $EXP/ARTIFACTS.txt"
