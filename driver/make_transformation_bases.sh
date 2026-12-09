#!/usr/bin/bash

# this is the driver for the very first experiment of the study;
# we want to fix all the values related to the generation of the transformation
# base, and vary the similarity threshold sigma.
#
# please, see the pseudocode in the article

SIMILARITY_MEASURES=(cosine) # (cosine manhattan euclid hamming jaccard sorensendice bhattacharyya)
SIMILARITY_THRESHOLDS=(0.6 0.7 0.8 0.9 0.92 0.94 0.95 0.96 0.98 0.99)

SYSTEMS=(K K4 T S4)

logfolder="logs/transformation_base"
mkdir -p ${logfolder}

for system in "${SYSTEMS[@]}"; do
    for measure in "${SIMILARITY_MEASURES[@]}"; do
        for threshold in "${SIMILARITY_THRESHOLDS[@]}"; do
            echo "Base for similarity measure=$measure and threshold sigma=$threshold; system is $system."

            # the 2>&1 below forwards the file descriptor for stderr, to stdout/this log
            logfile="${logfolder}/transformation_base_system_${system}_smeasure_${measure}_sthreshold_${threshold}.log"

            julia --project=. src/make_transformation_base.jl \
                --worlds 15 \
                --modaldepth 10 \
                --height 20 \
                --size 1100 \
                --simmeasure "${measure}" \
                --simthreshold "${threshold}" \
                --maxiters 1000 \
                --system "${system}" \
                --rng 1604 >"$logfile" 2>&1 &
        done
    done
done
