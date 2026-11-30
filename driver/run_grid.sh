#!/usr/bin/env bash
# The experiment grid agreed on 2026-11-17 (recap: plans/2026-11-16_cnf_phase_transition.md
# and the "Representation base experiment grid" artifact): two categories of
# formulae over seven logics, cosine separation, mixed models.
#
#   A  random formulae: connectives ¬ ∧ ∨ → ◊ □, leaves the letters, ⊤, ⊥;
#      classes H:D (exact height in H-band+1..H, modal depth <= D); one pool
#      mixing the classes, tests per class;
#   B  random modal 3-CNF: N letters, modal depth in B_DEPTHS, p in PPROPS per
#      formula; one pool mixing the levels B_RATIOS, tests per level;
#   C  the formulae of A on hard models: the pool's models are Spartacus
#      witnesses of satisfiable 3-CNF (src/pipeline_v2/witnesses_v2.jl);
#   D  the formulae of B on the same witness models as C.
#
# Per category and logic: pool and bases (src/pipeline_v2/bases_v2.jl), then
# errors against Spartacus with the random baseline and the race against
# Spartacus (src/pipeline_v2/errors_v2.jl). Per category: the usual tables and
# figures per class (src/pipeline/assemble.jl), the giant error tables
# (src/pipeline_v2/giant_table.jl), and the race tables and figures
# (src/pipeline_v2/race_report.jl). Everything goes to
# experiments/<timestamp>_<label>/{A,B,C,D}/{bases,tables,article}, with
# parameters.txt, ARTIFACTS.txt, timings.txt and logs/.
#
#   bash driver/run_grid.sh [smoke|full] [label]
#   RESUME=experiments/<folder> bash driver/run_grid.sh full     resume a run (finished steps are skipped)
# Any variable below can be overridden from the environment, e.g. CATEGORIES=A SYSTEMS="K S5".
set -euo pipefail
cd "$(dirname "$0")/.."

PRESET="${1:-smoke}"
LABEL="${2:-grid_$PRESET}"

case "$PRESET" in
full)
    : "${POOL:=30000}"
    : "${NFORMULAE:=10000}"
    : "${RANDREPS:=5}"
    : "${SIZES:=16 256 512}"
    : "${SIGMAS:=0.7 0.8 0.9}"
    : "${A_CLASSES:=10:5 20:10 25:20}"
    : "${B_RATIOS:=2 4 8 12 16}"
    : "${TABLE_SIZE:=512}"
    ;;
smoke)
    : "${POOL:=600}"
    : "${NFORMULAE:=200}"
    : "${RANDREPS:=2}"
    : "${SIZES:=16 64}"
    : "${SIGMAS:=0.8}"
    : "${A_CLASSES:=10:5 20:10 25:20}"
    : "${B_RATIOS:=4 16}"
    : "${TABLE_SIZE:=64}"
    ;;
*)
    echo "unknown preset '$PRESET' (use smoke or full)" >&2
    exit 1
    ;;
esac

: "${CATEGORIES:=A B}"
: "${SYSTEMS:=K K4 T S4 D D4 S5}"
: "${LETTERS:=5}"
: "${ONEWORLD:=32}"             # one-world models first in a base: min(ONEWORLD, n/2)
: "${SIMMEASURE:=cosine}"
: "${FIG3_SIGMA:=0.8}"          # sigma of Fig. 3 and of the race figures
: "${MODELGEN:=mixed}"          # half random graphs, half cluster trees
: "${GRAPHWORLDS:=15}"          # random graphs: worlds uniform in 1..GRAPHWORLDS
: "${TREEDEPTHS:=1 2 3 4}"      # cluster trees: depth
: "${MAXBRANCH:=6}"             # cluster trees: children per node 0..MAXBRANCH
: "${MAXWORLDS:=64}"
: "${CLUSTERQ:=0.3}"            # cluster trees: probability that a node is a cluster
: "${A_BAND:=3}"                # A: exact height in H-A_BAND+1..H
: "${B_DEPTHS:=1 2 3}"          # B: modal depth
: "${PPROPS:=0 0.5}"            # B: probability that a literal above the bottom is a letter
: "${TIMEOUT:=60}"
: "${POOL_RNG:=1604}"
: "${ERRORS_RNG:=3029}"
: "${GTCACHEDIR:=data/ground_truth_grid}"
: "${JULIA:=julia}"
: "${THREADS:=auto}"            # julia threads of the pool, base and error steps (e.g. 24 to spare the server)
: "${WITNESSDIR:=data/witnesses}"   # C: stores of Spartacus witnesses, one per logic
: "${C_WITNESS_COUNT:=36000}"   # C: witnesses per logic (the pool needs POOL - 2^LETTERS distinct ones)
: "${C_WITNESS_RATIOS:=2 4 8}"  # C: levels L/N of the 3-CNF whose witnesses form the pool
: "${C_SPTIMEOUT:=5}"           # C: Spartacus timeout (s) when asking for a witness

if [[ -n "${RESUME:-}" ]]; then
    EXP="$RESUME"
    [[ -d "$EXP" ]] || { echo "RESUME folder $EXP does not exist" >&2; exit 1; }
else
    EXP="experiments/$(date +%Y-%m-%d_%H-%M-%S)_${LABEL}"
fi
mkdir -p "$EXP/logs"
for c in $CATEGORIES; do mkdir -p "$EXP/$c"/{bases,tables,article}; done

log() { echo "[$(date '+%Y-%m-%d %H:%M:%S')] $*" | tee -a "$EXP/logs/pipeline.log"; }

# run_step <name> <done-marker file> <command...>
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

[[ -x src/utilities/spartacus/spartacus ]] || {
    echo "Spartacus is missing: run 'bash src/utilities/installspartacus.sh src/utilities/' (see README)" >&2
    exit 1
}
contains "$SIGMAS" "$FIG3_SIGMA" || { echo "FIG3_SIGMA $FIG3_SIGMA is not in SIGMAS='$SIGMAS'" >&2; exit 1; }
contains "$SIZES" "$TABLE_SIZE" || { echo "TABLE_SIZE $TABLE_SIZE is not in SIZES='$SIZES'" >&2; exit 1; }
((MAXWORLDS <= 64)) || { echo "MAXWORLDS must be at most 64 (bitset models)" >&2; exit 1; }
for c in $CATEGORIES; do
    [[ "$c" == A || "$c" == B || "$c" == C || "$c" == D ]] || { echo "unknown category '$c' (use A, B, C and/or D)" >&2; exit 1; }
done

# test class labels, as errors_v2.jl names its files
classes_of() {
    if [[ "$1" == A || "$1" == C ]]; then
        for hd in $A_CLASSES; do echo "H${hd%%:*}_D${hd##*:}"; done
    else
        for r in $B_RATIOS; do printf 'ratio_%.1f\n' "$r"; done
    fi
}

if [[ ! -e "$EXP/parameters.txt" ]]; then
    {
        echo "Experiment: $EXP"
        echo "Started:    $(date '+%Y-%m-%d %H:%M:%S %Z')"
        echo "Command:    bash driver/run_grid.sh $*"
        echo "Preset:     $PRESET"
        echo "Host:       $(uname -n), $(nproc) cores"
        echo "Julia:      $($JULIA --version)"
        echo
        echo "== Shared"
        echo "categories                   $CATEGORIES"
        echo "logics                       $SYSTEMS"
        echo "letters                      $LETTERS (one-world models: $((1 << LETTERS)), at most min($ONEWORLD, n/2) first in a base)"
        echo "similarity for separation    $SIMMEASURE"
        echo "sigmas                       $SIGMAS"
        echo "pool                         $POOL formulae x $POOL models per logic and category (seed $POOL_RNG)"
        echo "models                       $MODELGEN: half random graphs (worlds 1..$GRAPHWORLDS, edges uniform in n-1..n(n-1), reachable)"
        echo "                             and half cluster trees (depth {$TREEDEPTHS}, children 0..$MAXBRANCH, cluster probability $CLUSTERQ),"
        echo "                             at most $MAXWORLDS worlds, closed for the logic, plus the one-world models"
        echo "base sizes                   $SIZES (Tab. 1 at n = $TABLE_SIZE)"
        echo "test pairs per class         $NFORMULAE (satisfiability, equivalence, entailment; seed $ERRORS_RNG)"
        echo "random baseline              $RANDREPS sets per size from the pool's generator"
        echo "ground truth                 Spartacus, timeout ${TIMEOUT}s, cached in $GTCACHEDIR"
        echo "race                         base or random set scanned side by side with Spartacus; Spartacus net time = wall - start-up"
        echo
        echo "== A, random formulae"
        echo "classes H:D                  $A_CLASSES (exact height in H-$((A_BAND - 1))..H, modal depth <= D)"
        echo
        echo "== C, hard models on random formulae"
        echo "formulae                     as A"
        echo "models                       witnesses Spartacus builds for satisfiable random 3-CNF (L/N $C_WITNESS_RATIOS,"
        echo "                             modal depth $B_DEPTHS, pprop $PPROPS; timeout ${C_SPTIMEOUT}s), at most 64 worlds after"
        echo "                             bisimulation reduction, $C_WITNESS_COUNT per logic in $WITNESSDIR; the pool draws distinct ones"
        echo
        echo "== B, random modal 3-CNF"
        echo "levels L/N                   $B_RATIOS (N = $LETTERS letters, 3 literals per clause)"
        echo "modal depth                  $B_DEPTHS"
        echo "pprop                        $PPROPS"
        echo
        echo "== D, hard models on random modal 3-CNF"
        echo "formulae                     as B"
        echo "models                       as C (the same witness stores)"
        echo
    } >"$EXP/parameters.txt"
fi
echo "Run at $(date '+%Y-%m-%d %H:%M:%S %Z'): git commit $(git rev-parse HEAD 2>/dev/null || echo unknown), $(git status --porcelain 2>/dev/null | wc -l) modified/untracked paths" >>"$EXP/parameters.txt"
log "experiment folder: $EXP (preset $PRESET)"

base_of() { echo "$EXP/$1/bases/base_$2_sigma_$3.jls"; }
last_sigma="${SIGMAS##* }"

for c in $CATEGORIES; do
    if [[ "$c" == A || "$c" == C ]]; then
        family=(--family random --classes $A_CLASSES --band "$A_BAND")
        tests=(--testclasses $A_CLASSES)
        xlabel="Height / modal depth"
    else
        family=(--family cnf --ratios $B_RATIOS --depths $B_DEPTHS --pprops $PPROPS)
        tests=(--testratios $B_RATIOS)
        xlabel="Clauses per letter, L/N"
    fi
    last_class="$(classes_of "$c" | tail -n 1)"

    # 0. categories C and D: the stores of Spartacus witnesses that replace the model generator
    if [[ "$c" == C || "$c" == D ]]; then
        mkdir -p "$WITNESSDIR"
        for s in $SYSTEMS; do
            # shellcheck disable=SC2086
            run_step "witnesses_${s}" "$WITNESSDIR/witnesses_${s}.done" bash -c \
                "'$JULIA' --project=. -t '$THREADS' src/pipeline_v2/witnesses_v2.jl --system '$s' --letters '$LETTERS' \
                 --count '$C_WITNESS_COUNT' --ratios $C_WITNESS_RATIOS --depths $B_DEPTHS --pprops $PPROPS \
                 --sptimeout '$C_SPTIMEOUT' --out '$WITNESSDIR/witnesses_${s}.jls' && touch '$WITNESSDIR/witnesses_${s}.done'"
        done
    fi

    # 1. pool and bases
    for s in $SYSTEMS; do
        if [[ "$c" == C || "$c" == D ]]; then
            mg=(--modelgen witnesses --witnessfile "$WITNESSDIR/witnesses_${s}.jls")
        else
            mg=(--modelgen "$MODELGEN")
        fi
        # shellcheck disable=SC2086
        run_step "bases_${c}_${s}" "$(base_of "$c" "$s" "$last_sigma")" \
            "$JULIA" --project=. -t "$THREADS" src/pipeline_v2/bases_v2.jl \
            --system "$s" --pool "$POOL" --letters "$LETTERS" "${family[@]}" \
            "${mg[@]}" \
            --graphworlds "$GRAPHWORLDS" --clusterq "$CLUSTERQ" \
            --treedepths $TREEDEPTHS --maxworlds "$MAXWORLDS" --maxbranch "$MAXBRANCH" \
            --sigmas $SIGMAS --simmeasure "$SIMMEASURE" --rng "$POOL_RNG" --outdir "$EXP/$c/bases"
    done

    # 2. errors and race against Spartacus
    for s in $SYSTEMS; do
        bases=()
        for sig in $SIGMAS; do bases+=("$(base_of "$c" "$s" "$sig")"); done
        # shellcheck disable=SC2086
        run_step "errors_${c}_${s}" "$EXP/$c/tables/race_${s}_${last_class}.jls" \
            "$JULIA" --project=. -t "$THREADS" src/pipeline_v2/errors_v2.jl \
            --system "$s" --bases "${bases[@]}" "${tests[@]}" --sizes $SIZES \
            --oneworld "$ONEWORLD" --randreps "$RANDREPS" --nformulae "$NFORMULAE" \
            --timeout "$TIMEOUT" --gtcachedir "$GTCACHEDIR" --rng "$ERRORS_RNG" --outdir "$EXP/$c/tables"
    done

    # 3. tables and figures
    for cl in $(classes_of "$c"); do
        files=()
        for s in $SYSTEMS; do files+=("$EXP/$c/tables/errors_${s}_${cl}.jls"); done
        run_step "assemble_${c}_${cl}" "" \
            "$JULIA" --project=. src/pipeline/assemble.jl --errors "${files[@]}" \
            --fig3sigma "$FIG3_SIGMA" --tab1size "$TABLE_SIZE" --outdir "$EXP/$c/article/$cl"
    done
    efiles=()
    rfiles=()
    for s in $SYSTEMS; do
        for cl in $(classes_of "$c"); do
            efiles+=("$EXP/$c/tables/errors_${s}_${cl}.jls")
            rfiles+=("$EXP/$c/tables/race_${s}_${cl}.jls")
        done
    done
    run_step "giant_${c}" "" \
        "$JULIA" --project=. src/pipeline_v2/giant_table.jl --errors "${efiles[@]}" \
        --caption "Category $c." --out "$EXP/$c/article/giant_errors"
    run_step "race_${c}" "" \
        "$JULIA" --project=. src/pipeline_v2/race_report.jl --race "${rfiles[@]}" --sigma "$FIG3_SIGMA" \
        --caption "Category $c." --xlabel "$xlabel" --out "$EXP/$c/article/race"
done

{
    echo "Material in $EXP/<category>/article (category A: random formulae, B: random modal 3-CNF)"
    echo
    echo "Per test class, in <class>/ (H<h>_D<d> for A, ratio_<r> for B):"
    echo "  Tab. 1 (n = $TABLE_SIZE)   tab1_errors_n_${TABLE_SIZE}_deadends_${ONEWORLD}.tex"
    echo "  Tab. 3 (all sizes)  tab3_errors_all_sizes_deadends_${ONEWORLD}.tex"
    echo "  Fig. 3 (sigma $FIG3_SIGMA)  fig3_errors_sigma_${FIG3_SIGMA}_deadends_${ONEWORLD}.{tex,pdf,png}"
    echo "  Fig. 5 (all sigmas) fig5_errors_deadends_${ONEWORLD}.{tex,pdf,png}"
    echo "  every number        errors_long.csv"
    echo "Per category:"
    echo "  giant error tables  giant_errors_{satisfiability,equivalence,entailment}.tex, giant_errors.csv"
    echo "  race tables         race_giant_{satisfiability,equivalence,entailment}.tex, race.csv"
    echo "  race per class      race_<class>.{tex,pdf,png}"
    echo "  race summary        race_summary_{satisfiability,equivalence,entailment}.{tex,pdf,png}"
    echo
    for c in $CATEGORIES; do
        echo "Category $c, base dimensions (formulae x models kept from the pool):"
        for s in $SYSTEMS; do
            dims=$(grep -h "base [0-9]* formulae x [0-9]* models" "$EXP/logs/bases_${c}_${s}.log" 2>/dev/null |
                sed -E 's/.*base ([0-9]+) formulae x ([0-9]+) models.*/\1x\2/' | tr '\n' ' ')
            echo "  $s (sigmas $SIGMAS): ${dims:-see logs/bases_${c}_${s}.log}"
        done
        echo "Files:"
        (cd "$EXP/$c/article" && find . -type f | sort | sed 's/^/  /')
        echo
    done
} >"$EXP/ARTIFACTS.txt"

echo "Finished: $(date '+%Y-%m-%d %H:%M:%S %Z')" >>"$EXP/parameters.txt"
log "finished; see $EXP/ARTIFACTS.txt"
