#!/usr/bin/env bash
# The race against Spartacus (Fig. 4) for every logic, problem, sigma and size.
# Spartacus runs once per (logic, problem, height): the first sigma and size of
# each pair fill experimental/race/cache, the others reuse it.
# Any variable below can be overridden from the environment, e.g.
#   THREADS=24 SYSTEMS="K S4" nohup bash experimental/race/run_race.sh > race.out 2>&1 &
#
set -u
cd "$(dirname "$0")/../.."

THREADS=${THREADS:-24}
SYSTEMS=${SYSTEMS:-"K K4 T S4"}
PROBLEMS=${PROBLEMS:-"SAT EQUIV ENTAIL"}
SIGMAS=${SIGMAS:-"0.6 0.99"}
SIZES=${SIZES:-"8 16 32 64 128"}
MAXHEIGHT=${MAXHEIGHT:-20}
NFORMULAE=${NFORMULAE:-10000}
TIMEOUT=${TIMEOUT:-60}
# numbers of conjuncts m (e.g. "1 2 3 4 6 8 10 12 16"): when set, the points are
# conjunctions of m alternating formulae of height CONJHEIGHT instead of heights
CONJUNCTS=${CONJUNCTS:-}
CONJHEIGHT=${CONJHEIGHT:-10}

if [[ -n "$CONJUNCTS" ]]; then
    family=(--conjuncts $CONJUNCTS --conjheight "$CONJHEIGHT")
    suffix="_conj_h_${CONJHEIGHT}"
    last="${CONJUNCTS##* }"
else
    family=(--maxheight "$MAXHEIGHT")
    suffix=""
    last="$MAXHEIGHT"
fi

LOGS=experimental/race/logs
mkdir -p "$LOGS"
for s in $SYSTEMS; do
    for p in $PROBLEMS; do
        for sigma in $SIGMAS; do
            for n in $SIZES; do
                name="${s}_sigma_${sigma}_size_${n}_${p}${suffix}"
                if [[ -e "experimental/race/results/${name}.csv" ]] && grep -q "^${last}," "experimental/race/results/${name}.csv"; then
                    echo "$name: done before, skipped"; continue
                fi
                echo "[$(date '+%F %T')] $name"
                julia --project=. -t "$THREADS" experimental/race/race.jl --system "$s" --simthreshold "$sigma" \
                    --size "$n" --problem "$p" "${family[@]}" --nformulae "$NFORMULAE" --timeout "$TIMEOUT" \
                    > "$LOGS/${name}.log" 2>&1 || echo "FAILED $name (see $LOGS/${name}.log)"
            done
        done
    done
done
echo "[$(date '+%F %T')] all done"
