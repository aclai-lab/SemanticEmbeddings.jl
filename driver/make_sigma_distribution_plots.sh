#!/usr/bin/bash

# this is the driver for generating all the plots related to sigma curves

SIMILARITY_MEASURES=(cosine manhattan euclid hamming jaccard sorensendice)
SYSTEMS=(K T K4 S4) # (K T S4 S5)

sigmamin=0.60
sigmamax=1.00
sigmastep=0.05

logfolder="logs/transformation_base"
mkdir -p ${logfolder}

for system in "${SYSTEMS[@]}"; do
    for measure in "${SIMILARITY_MEASURES[@]}"; do
        echo "Generating plots for system=$system"
        echo "measure=$measure, sigma min=$sigmamin"
        echo "sigma max=$sigmamax, sigmastep=$sigmastep"

        # the 2>&1 below forwards the file descriptor for stderr, to stdout/this log
        logfile="${logfolder}/transformation_base_plots_system_${system}_smeasure_${measure}_sthreshold_${sigmamin}_${sigmamax}_${sigmastep}.log"

        julia --project=. src/plot_transformation_base_iterations.jl \
            --sim_min "${sigmamin}" \
            --sim_max "${sigmamax}" \
            --sim_step "${sigmastep}" \
            --sim_measure "${measure}" \
            --size 1000 \
            --system "${system}" >"$logfile" 2>&1 &
    done
done
