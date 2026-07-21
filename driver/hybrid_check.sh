#!/bin/bash

TRANSFORMATION_BASE_FILES=(transformation_base_uniform_until_15)
SYSTEMS=(K)
PROBLEMS=(ENTAIL)
SIZES=(8) # 16 32 64 128 256 512 1024)
SIMILARITY_MEASURES=(cosine)
SIMILARITY_THRESHOLDS=(0.6) # 0.7 0.8 0.9 0.95 0.99)

logfolder="logs/hybrid_check"
mkdir -p "${logfolder}"

for file in "${TRANSFORMATION_BASE_FILES[@]}"; do
    for problem in "${PROBLEMS[@]}"; do
        for system in "${SYSTEMS[@]}"; do
            for measure in "${SIMILARITY_MEASURES[@]}"; do
                for threshold in "${SIMILARITY_THRESHOLDS[@]}"; do
                    for size in "${SIZES[@]}"; do
                        echo "Running system=$system measure=$measure threshold=$threshold size=$size"

                        logfile="${logfolder}/hc_size_${size}_threshold_${threshold}_maxheight_20_nformulae_10000_problem_${problem}_file_$(file).log"

                        julia --project=. src/hybrid_check.jl \
                            --filesize 1050 \
                            --size "${size}" \
                            --simthreshold "${threshold}" \
                            --simmeasure "${measure}" \
                            --maxheight 20 \
                            --system "${system}" \
                            --nformulae 10000 \
                            --problem "${problem}" \
                            --rng 676 \
                            --tfbasefolder "${file}" \
                            >"$logfile" 2>&1 &
                    done
                done
            done
        done
    done
done
