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

SIMILARITY_MEASURES=(cosine) # (cosine manhattan euclid hamming jaccard sorensendice bhattacharyya)
SIMILARITY_THRESHOLDS=(0.6 0.65 0.7 0.75 0.80 0.85 0.90 0.95 0.99) # (0.99 0.98 0.97 0.96 0.95 0.94 0.93 0.92 0.91 0.90)

# SYSTEMS=(K T S4 K4 B D S5)
# SYSTEMS=(K K4 T S4)
SYSTEMS=(K4 S5)

finalsize=1050
expandfrom=1000

logfolder="logs/transformation_base"
mkdir -p ${logfolder}

for system in "${SYSTEMS[@]}"; do
    for measure in "${SIMILARITY_MEASURES[@]}"; do
        for threshold in "${SIMILARITY_THRESHOLDS[@]}"; do
            echo "Base for similarity measure=$measure and threshold sigma=$threshold; system is $system."

            # the 2>&1 below forwards the file descriptor for stderr, to stdout/this log
            logfile="${logfolder}/expand_tf_system_${system}_smeasure_${measure}_sthreshold_${threshold}.log"

            julia --project=. src/make_transformation_base.jl \
                --worlds 30 \
                --modaldepth 10 \
                --height 20 \
                --size "${finalsize}" \
                --simmeasure "${measure}" \
                --simthreshold "${threshold}" \
                --maxiters 1000 \
                --system "${system}" \
                --tryexpandfrom "${expandfrom}" \
                --rng 1604 >"$logfile" 2>&1 &
        done
    done
done
