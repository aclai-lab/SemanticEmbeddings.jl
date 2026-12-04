#!/bin/bash

# the i-th computation repeats the (i-1)-th experiment but it is ok
julia --project=. -t4 src/figures/sat_equiv_ent_table.jl --size 1100 --subsize 8 --simthresholds 0.60 0.7 0.8 0.9 0.92 0.94 0.95 0.96 0.98 0.99 --simmeasures cosine cosine cosine cosine cosine cosine cosine cosine cosine cosine --maxmodalheight 10 --maxheight 20 --systems K K4 T S4 --nformulae 10000  --rng 44378 &

julia --project=. -t4 src/figures/sat_equiv_ent_table.jl --size 1100 --subsize 16 --simthresholds 0.60 0.7 0.8 0.9 0.92 0.94 0.95 0.96 0.98 0.99 --simmeasures cosine cosine cosine cosine cosine cosine cosine cosine cosine cosine --maxmodalheight 10 --maxheight 20 --systems K K4 T S4 --nformulae 10000  --rng 239 &

julia --project=. -t4 src/figures/sat_equiv_ent_table.jl --size 1100 --subsize 32 --simthresholds 0.60 0.7 0.8 0.9 0.92 0.94 0.95 0.96 0.98 0.99 --simmeasures cosine cosine cosine cosine cosine cosine cosine cosine cosine cosine --maxmodalheight 10 --maxheight 20 --systems K K4 T S4 --nformulae 10000  --rng 43 &

julia --project=. -t4 src/figures/sat_equiv_ent_table.jl --size 1100 --subsize 64 --simthresholds 0.60 0.7 0.8 0.9 0.92 0.94 0.95 0.96 0.98 0.99 --simmeasures cosine cosine cosine cosine cosine cosine cosine cosine cosine cosine --maxmodalheight 10 --maxheight 20 --systems K K4 T S4 --nformulae 10000  --rng 4242 &

julia --project=. -t4 src/figures/sat_equiv_ent_table.jl --size 1100 --subsize 128 --simthresholds 0.60 0.7 0.8 0.9 0.92 0.94 0.95 0.96 0.98 0.99 --simmeasures cosine cosine cosine cosine cosine cosine cosine cosine cosine cosine --maxmodalheight 10 --maxheight 20 --systems K K4 T S4 --nformulae 10000  --rng 4233 &

julia --project=. -t4 src/figures/sat_equiv_ent_table.jl --size 1100 --subsize 192 --simthresholds 0.60 0.7 0.8 0.9 0.92 0.94 0.95 0.96 0.98 0.99 --simmeasures cosine cosine cosine cosine cosine cosine cosine cosine cosine cosine --maxmodalheight 10 --maxheight 20 --systems K K4 T S4 --nformulae 10000  --rng 1111 &

julia --project=. -t4 src/figures/sat_equiv_ent_table.jl --size 1100 --subsize 256 --simthresholds 0.60 0.7 0.8 0.9 0.92 0.94 0.95 0.96 0.98 0.99 --simmeasures cosine cosine cosine cosine cosine cosine cosine cosine cosine cosine --maxmodalheight 10 --maxheight 20 --systems K K4 T S4 --nformulae 10000  --rng 2222 &

julia --project=. -t4 src/figures/sat_equiv_ent_table.jl --size 1100 --subsize 320 --simthresholds 0.60 0.7 0.8 0.9 0.92 0.94 0.95 0.96 0.98 0.99 --simmeasures cosine cosine cosine cosine cosine cosine cosine cosine cosine cosine --maxmodalheight 10 --maxheight 20 --systems K K4 T S4 --nformulae 10000  --rng 33 &

julia --project=. -t4 src/figures/sat_equiv_ent_table.jl --size 1100 --subsize 320 --simthresholds 0.60 0.7 0.8 0.9 0.92 0.94 0.95 0.96 0.98 0.99 --simmeasures cosine cosine cosine cosine cosine cosine cosine cosine cosine cosine --maxmodalheight 10 --maxheight 20 --systems K K4 T S4 --nformulae 10000  --rng 4444 &

julia --project=. -t4 src/figures/sat_equiv_ent_table.jl --size 1100 --subsize 384 --simthresholds 0.60 0.7 0.8 0.9 0.92 0.94 0.95 0.96 0.98 0.99 --simmeasures cosine cosine cosine cosine cosine cosine cosine cosine cosine cosine --maxmodalheight 10 --maxheight 20 --systems K K4 T S4 --nformulae 10000 --rng 5555 &

julia --project=. -t4 src/figures/sat_equiv_ent_table.jl --size 1100 --subsize 448 --simthresholds 0.60 0.7 0.8 0.9 0.92 0.94 0.95 0.96 0.98 0.99 --simmeasures cosine cosine cosine cosine cosine cosine cosine cosine cosine cosine --maxmodalheight 10 --maxheight 20 --systems K K4 T S4 --nformulae 10000  --rng 5656 &

julia --project=. -t4 src/figures/sat_equiv_ent_table.jl --size 1100 --subsize 512 --simthresholds 0.60 0.7 0.8 0.9 0.92 0.94 0.95 0.96 0.98 0.99 --simmeasures cosine cosine cosine cosine cosine cosine cosine cosine cosine cosine --maxmodalheight 10 --maxheight 20 --systems K K4 T S4 --nformulae 10000  --rng 6655 &

julia --project=. -t4 src/figures/sat_equiv_ent_table.jl --size 1100 --subsize 576 --simthresholds 0.60 0.7 0.8 0.9 0.92 0.94 0.95 0.96 0.98 0.99 --simmeasures cosine cosine cosine cosine cosine cosine cosine cosine cosine cosine --maxmodalheight 10 --maxheight 20 --systems K K4 T S4 --nformulae 10000  --rng 6666 &

julia --project=. -t4 src/figures/sat_equiv_ent_table.jl --size 1100 --subsize 640 --simthresholds 0.60 0.7 0.8 0.9 0.92 0.94 0.95 0.96 0.98 0.99 --simmeasures cosine cosine cosine cosine cosine cosine cosine cosine cosine cosine --maxmodalheight 10 --maxheight 20 --systems K K4 T S4 --nformulae 10000  --rng 7777777 &

julia --project=. -t4 src/figures/sat_equiv_ent_table.jl --size 1100 --subsize 704 --simthresholds 0.60 0.7 0.8 0.9 0.92 0.94 0.95 0.96 0.98 0.99 --simmeasures cosine cosine cosine cosine cosine cosine cosine cosine cosine cosine --maxmodalheight 10 --maxheight 20 --systems K K4 T S4 --nformulae 10000  --rng 83 &

julia --project=. -t4 src/figures/sat_equiv_ent_table.jl --size 1100 --subsize 832 --simthresholds 0.60 0.7 0.8 0.9 0.92 0.94 0.95 0.96 0.98 0.99 --simmeasures cosine cosine cosine cosine cosine cosine cosine cosine cosine cosine --maxmodalheight 10 --maxheight 20 --systems K K4 T S4 --nformulae 10000  --rng 19 &

julia --project=. -t4 src/figures/sat_equiv_ent_table.jl --size 1100 --subsize 896 --simthresholds 0.60 0.7 0.8 0.9 0.92 0.94 0.95 0.96 0.98 0.99 --simmeasures cosine cosine cosine cosine cosine cosine cosine cosine cosine cosine --maxmodalheight 10 --maxheight 20 --systems K K4 T S4 --nformulae 10000  --rng 91 &

julia --project=. -t4 src/figures/sat_equiv_ent_table.jl --size 1100 --subsize 960 --simthresholds 0.60 0.7 0.8 0.9 0.92 0.94 0.95 0.96 0.98 0.99 --simmeasures cosine cosine cosine cosine cosine cosine cosine cosine cosine cosine --maxmodalheight 10 --maxheight 20 --systems K K4 T S4 --nformulae 10000  --rng 2213 &

julia --project=. -t4 src/figures/sat_equiv_ent_table.jl --size 1100 --subsize 1024 --simthresholds 0.60 0.7 0.8 0.9 0.92 0.94 0.95 0.96 0.98 0.99 --simmeasures cosine cosine cosine cosine cosine cosine cosine cosine cosine cosine --maxmodalheight 10 --maxheight 20 --systems K K4 T S4 --nformulae 10000  --rng 3029 &
