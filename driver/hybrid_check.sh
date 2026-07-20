#!/bin/bash

logfolder="logs/hybrid_check"

julia --project=. src/hybrid_check.jl --filesize 1050 --size 8 --simthreshold 0.99 --simmeasure cosine --maxheight 20 --system K --nformulae 10000 --problem ENTAIL --rng 676 > "$logfolder/hc_size_8_threshold_99_maxheight_20_nformulae_10000_problem_ENTAIL.txt" 2>&1 &

julia --project=. src/hybrid_check.jl --filesize 1050 --size 64 --simthreshold 0.90 --simmeasure cosine --maxheight 20 --system K --nformulae 10000 --problem ENTAIL --rng 676 > "$logfolder/hc_size_64_threshold_90_maxheight_20_nformulae_10000_problem_ENTAIL.txt" 2>&1 &

julia --project=. src/hybrid_check.jl --filesize 1050 --size 256 --simthreshold 0.60 --simmeasure cosine --maxheight 20 --system K --nformulae 10000 --problem ENTAIL --rng 676 > "$logfolder/hc_size_256_threshold_60_maxheight_20_nformulae_10000_problem_ENTAIL.txt" 2>&1 &

