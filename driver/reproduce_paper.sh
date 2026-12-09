#!/usr/bin/env bash
# Every table and figure of the paper, from the transformation bases 
# saved in data/transformation_base, into results/paper. 
#
# Run from the root of the project:
#   bash driver/reproduce_paper.sh
# THREADS (default 16) sets the threads of the race and of the box plot.
#
set -eu
cd "$(dirname "$0")/.."
THREADS=${THREADS:-16}

echo "[$(date '+%F %T')] Step 1/4: error tables (data/tables)"
bash driver/make_sat_equiv_ent_tables.sh

echo "[$(date '+%F %T')] Step 2/4: Table 1, Fig. 3 and their appendix versions"
julia --project=. src/figures/errors.jl

echo "[$(date '+%F %T')] Step 3/4 Fig. 4: the race against Spartacus"
THREADS="$THREADS" bash driver/race.sh
julia --project=. src/figures/race_figure.jl

echo "[$(date '+%F %T')] Step 4/4 the similarity box plot"
julia --project=. -t "$THREADS" src/perturbations.jl

echo "[$(date '+%F %T')] done:"
ls results/paper
