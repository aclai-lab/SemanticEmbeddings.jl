#!/usr/bin/bash

# this is the driver for the very first experiment of the study;
# we want to fix all the values related to the generation of the transformation
# base, and vary the similarity threshold sigma.
#
# please, see the pseudocode in the article
#
# this is quite a rude driver, not checking for "pressures" such as memory
# and number of spawned jobs; however, it is really simple;
# please do not execute this without understanding the (simple) logic

SIMILARITIES=(0.99 0.98 0.97 0.96 0.95 0.94 0.93 0.92 0.91 0.90)

logfolder="logs/transformation_base"
mkdir -p ${logfolder}

for sigma in "${SIMILARITIES[@]}"; do
    echo "Transformation base for similarity threshold sigma=$sigma"

    # the 2>&1 below forwards the file descriptor for stderr, to stdout/this log 
    logfile="${logfolder}/transformation_base_s_${sigma}.log"

    julia --project=. src/make_transformation_base.jl \
        --worlds 30 \
        --modaldepth 10 \
        --height 20 \
        --size 1000 \
        --similarity "${sigma}" \
        --maxiters 1000 \
        --logic K \
        --rng 1604 > "$logfile" 2>&1 &
done
