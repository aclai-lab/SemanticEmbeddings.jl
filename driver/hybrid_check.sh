#!/bin/bash

TRANSFORMATION_BASE_FILES=(transformation_base_uniform_until_15)
SYSTEMS=(K)
PROBLEMS=(SAT EQUIV ENTAIL)
SIZES=(8 16 32 64 128 256 512 1024)
SIMILARITY_MEASURES=(cosine)
SIMILARITY_THRESHOLDS=(0.6 0.7 0.8 0.9 0.95 0.99)

logfolder="logs/hybrid_check"
mkdir -p "${logfolder}"

for problem in "${PROBLEMS[@]}"; do
    SIZES=(8 16 32 64)

    pids=()

    for size in "${SIZES[@]}"; do
        for file in "${TRANSFORMATION_BASE_FILES[@]}"; do
            for system in "${SYSTEMS[@]}"; do
                for measure in "${SIMILARITY_MEASURES[@]}"; do
                    for threshold in "${SIMILARITY_THRESHOLDS[@]}"; do
                        echo "Running problem=$problem system=$system measure=$measure threshold=$threshold size=$size"

                        logfile="${logfolder}/hc_size_${size}_threshold_${threshold}_maxheight_20_nformulae_10000_problem_${problem}_file_${file}.log"

                        julia --project=. src/hybrid_check.jl \
                            --filesize 1100 \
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

                        pids+=($!)
                    done
                done
            done
        done
    done

    # wait here, because the server's resources are limited
    for pid in "${pids[@]}"; do
        wait "$pid"
    done

    SIZES=(128 256)

    pids=()

    for size in "${SIZES[@]}"; do
        for file in "${TRANSFORMATION_BASE_FILES[@]}"; do
            for system in "${SYSTEMS[@]}"; do
                for measure in "${SIMILARITY_MEASURES[@]}"; do
                    for threshold in "${SIMILARITY_THRESHOLDS[@]}"; do
                        echo "Running problem=$problem system=$system measure=$measure threshold=$threshold size=$size"

                        logfile="${logfolder}/hc_size_${size}_threshold_${threshold}_maxheight_20_nformulae_10000_problem_${problem}_file_${file}.log"

                        julia --project=. src/hybrid_check.jl \
                            --filesize 1100 \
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

                        pids+=($!)
                    done
                done
            done
        done
    done

    # wait here, because the server's resources are limited
    for pid in "${pids[@]}"; do
        wait "$pid"
    done

    SIZES=(512 1024)

    pids=()

    for size in "${SIZES[@]}"; do
        for file in "${TRANSFORMATION_BASE_FILES[@]}"; do
            for system in "${SYSTEMS[@]}"; do
                for measure in "${SIMILARITY_MEASURES[@]}"; do
                    for threshold in "${SIMILARITY_THRESHOLDS[@]}"; do
                        echo "Running problem=$problem system=$system measure=$measure threshold=$threshold size=$size"

                        logfile="${logfolder}/hc_size_${size}_threshold_${threshold}_maxheight_20_nformulae_10000_problem_${problem}_file_${file}.log"

                        julia --project=. src/hybrid_check.jl \
                            --filesize 1100 \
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

    for pid in "${pids[@]}"; do
        wait "$pid"
    done
done
