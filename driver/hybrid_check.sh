#!/bin/bash

TRANSFORMATION_BASE_FILES=(transformation_base)
PROBLEMS=(SAT EQUIV ENTAIL)
SIMILARITY_MEASURES=(cosine)
SIMILARITY_THRESHOLDS=(0.6 0.99)

logfolder="logs/hybrid_check"
mkdir -p "${logfolder}"

for problem in "${PROBLEMS[@]}"; do
    # README:
    # if you want to make the experiments even more granular, you can reduce 
    # the elements in the SIZES collection and, then, copy-paste the following
    # nested loops, with the care of separating each part with 
    # for pid in "${pids[@]}"; do
    #     wait "$pid"
    # done
    SIZES=(8 16 32 64 128)
    SYSTEMS=(K)

    pids=()

    for size in "${SIZES[@]}"; do
        for file in "${TRANSFORMATION_BASE_FILES[@]}"; do
            for system in "${SYSTEMS[@]}"; do
                for measure in "${SIMILARITY_MEASURES[@]}"; do
                    for threshold in "${SIMILARITY_THRESHOLDS[@]}"; do
                        echo "Running problem=$problem system=$system measure=$measure threshold=$threshold size=$size"

                        logfile="${logfolder}/hc_system_${system}_size_${size}_threshold_${threshold}_maxheight_20_nformulae_10000_problem_${problem}_file_${file}.log"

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

    SIZES=(8 16 32 64 128)
    SYSTEMS=(K4)

    pids=()

    for size in "${SIZES[@]}"; do
        for file in "${TRANSFORMATION_BASE_FILES[@]}"; do
            for system in "${SYSTEMS[@]}"; do
                for measure in "${SIMILARITY_MEASURES[@]}"; do
                    for threshold in "${SIMILARITY_THRESHOLDS[@]}"; do
                        echo "Running problem=$problem system=$system measure=$measure threshold=$threshold size=$size"

                        logfile="${logfolder}/hc_system_${system}_size_${size}_threshold_${threshold}_maxheight_20_nformulae_10000_problem_${problem}_file_${file}.log"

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

    SIZES=(8 16 32 64 128)
    SYSTEMS=(T)

    pids=()

    for size in "${SIZES[@]}"; do
        for file in "${TRANSFORMATION_BASE_FILES[@]}"; do
            for system in "${SYSTEMS[@]}"; do
                for measure in "${SIMILARITY_MEASURES[@]}"; do
                    for threshold in "${SIMILARITY_THRESHOLDS[@]}"; do
                        echo "Running problem=$problem system=$system measure=$measure threshold=$threshold size=$size"

                        logfile="${logfolder}/hc_system_${system}_size_${size}_threshold_${threshold}_maxheight_20_nformulae_10000_problem_${problem}_file_${file}.log"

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


    SIZES=(8 16 32 64 128)
    SYSTEMS=(S4)

    pids=()

    for size in "${SIZES[@]}"; do
        for file in "${TRANSFORMATION_BASE_FILES[@]}"; do
            for system in "${SYSTEMS[@]}"; do
                for measure in "${SIMILARITY_MEASURES[@]}"; do
                    for threshold in "${SIMILARITY_THRESHOLDS[@]}"; do
                        echo "Running problem=$problem system=$system measure=$measure threshold=$threshold size=$size"

                        logfile="${logfolder}/hc_system_${system}_size_${size}_threshold_${threshold}_maxheight_20_nformulae_10000_problem_${problem}_file_${file}.log"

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
done
