#!/bin/bash

# Spartacus's answers depend only on the logic and the formula pairs, which are
# the same for every size (same --rng): compute them once, before the sizes run
# in parallel (each job then reads them from data/tables/spartacus_cache)
julia --project=. -t16 src/figures/sat_equiv_ent_table.jl --size 1100 --subsize 8 --spartacusonly --simthresholds 0.60 0.7 0.8 0.9 0.92 0.94 0.95 0.96 0.98 0.99 --simmeasures cosine cosine cosine cosine cosine cosine cosine cosine cosine cosine --maxmodalheight 10 --maxheight 20 --systems K K4 T S4 --nformulae 10000  --rng 44378

# the i-th computation repeats the (i-1)-th experiment but it is ok
julia --project=. -t4 src/figures/sat_equiv_ent_table.jl --size 1100 --subsize 8 --simthresholds 0.60 0.7 0.8 0.9 0.92 0.94 0.95 0.96 0.98 0.99 --simmeasures cosine cosine cosine cosine cosine cosine cosine cosine cosine cosine --maxmodalheight 10 --maxheight 20 --systems K K4 T S4 --nformulae 10000  --rng 44378 &

julia --project=. -t4 src/figures/sat_equiv_ent_table.jl --size 1100 --subsize 16 --simthresholds 0.60 0.7 0.8 0.9 0.92 0.94 0.95 0.96 0.98 0.99 --simmeasures cosine cosine cosine cosine cosine cosine cosine cosine cosine cosine --maxmodalheight 10 --maxheight 20 --systems K K4 T S4 --nformulae 10000  --rng 44378 &

julia --project=. -t4 src/figures/sat_equiv_ent_table.jl --size 1100 --subsize 32 --simthresholds 0.60 0.7 0.8 0.9 0.92 0.94 0.95 0.96 0.98 0.99 --simmeasures cosine cosine cosine cosine cosine cosine cosine cosine cosine cosine --maxmodalheight 10 --maxheight 20 --systems K K4 T S4 --nformulae 10000  --rng 44378 &

julia --project=. -t4 src/figures/sat_equiv_ent_table.jl --size 1100 --subsize 64 --simthresholds 0.60 0.7 0.8 0.9 0.92 0.94 0.95 0.96 0.98 0.99 --simmeasures cosine cosine cosine cosine cosine cosine cosine cosine cosine cosine --maxmodalheight 10 --maxheight 20 --systems K K4 T S4 --nformulae 10000  --rng 44378 &

julia --project=. -t4 src/figures/sat_equiv_ent_table.jl --size 1100 --subsize 128 --simthresholds 0.60 0.7 0.8 0.9 0.92 0.94 0.95 0.96 0.98 0.99 --simmeasures cosine cosine cosine cosine cosine cosine cosine cosine cosine cosine --maxmodalheight 10 --maxheight 20 --systems K K4 T S4 --nformulae 10000  --rng 44378 &

julia --project=. -t4 src/figures/sat_equiv_ent_table.jl --size 1100 --subsize 192 --simthresholds 0.60 0.7 0.8 0.9 0.92 0.94 0.95 0.96 0.98 0.99 --simmeasures cosine cosine cosine cosine cosine cosine cosine cosine cosine cosine --maxmodalheight 10 --maxheight 20 --systems K K4 T S4 --nformulae 10000  --rng 44378 &

julia --project=. -t4 src/figures/sat_equiv_ent_table.jl --size 1100 --subsize 256 --simthresholds 0.60 0.7 0.8 0.9 0.92 0.94 0.95 0.96 0.98 0.99 --simmeasures cosine cosine cosine cosine cosine cosine cosine cosine cosine cosine --maxmodalheight 10 --maxheight 20 --systems K K4 T S4 --nformulae 10000  --rng 44378 &

julia --project=. -t4 src/figures/sat_equiv_ent_table.jl --size 1100 --subsize 320 --simthresholds 0.60 0.7 0.8 0.9 0.92 0.94 0.95 0.96 0.98 0.99 --simmeasures cosine cosine cosine cosine cosine cosine cosine cosine cosine cosine --maxmodalheight 10 --maxheight 20 --systems K K4 T S4 --nformulae 10000  --rng 44378 &

julia --project=. -t4 src/figures/sat_equiv_ent_table.jl --size 1100 --subsize 384 --simthresholds 0.60 0.7 0.8 0.9 0.92 0.94 0.95 0.96 0.98 0.99 --simmeasures cosine cosine cosine cosine cosine cosine cosine cosine cosine cosine --maxmodalheight 10 --maxheight 20 --systems K K4 T S4 --nformulae 10000 --rng 44378 &

julia --project=. -t4 src/figures/sat_equiv_ent_table.jl --size 1100 --subsize 448 --simthresholds 0.60 0.7 0.8 0.9 0.92 0.94 0.95 0.96 0.98 0.99 --simmeasures cosine cosine cosine cosine cosine cosine cosine cosine cosine cosine --maxmodalheight 10 --maxheight 20 --systems K K4 T S4 --nformulae 10000  --rng 44378 &

julia --project=. -t4 src/figures/sat_equiv_ent_table.jl --size 1100 --subsize 512 --simthresholds 0.60 0.7 0.8 0.9 0.92 0.94 0.95 0.96 0.98 0.99 --simmeasures cosine cosine cosine cosine cosine cosine cosine cosine cosine cosine --maxmodalheight 10 --maxheight 20 --systems K K4 T S4 --nformulae 10000  --rng 44378 &

julia --project=. -t4 src/figures/sat_equiv_ent_table.jl --size 1100 --subsize 576 --simthresholds 0.60 0.7 0.8 0.9 0.92 0.94 0.95 0.96 0.98 0.99 --simmeasures cosine cosine cosine cosine cosine cosine cosine cosine cosine cosine --maxmodalheight 10 --maxheight 20 --systems K K4 T S4 --nformulae 10000  --rng 44378 &

julia --project=. -t4 src/figures/sat_equiv_ent_table.jl --size 1100 --subsize 640 --simthresholds 0.60 0.7 0.8 0.9 0.92 0.94 0.95 0.96 0.98 0.99 --simmeasures cosine cosine cosine cosine cosine cosine cosine cosine cosine cosine --maxmodalheight 10 --maxheight 20 --systems K K4 T S4 --nformulae 10000  --rng 44378 &

julia --project=. -t4 src/figures/sat_equiv_ent_table.jl --size 1100 --subsize 704 --simthresholds 0.60 0.7 0.8 0.9 0.92 0.94 0.95 0.96 0.98 0.99 --simmeasures cosine cosine cosine cosine cosine cosine cosine cosine cosine cosine --maxmodalheight 10 --maxheight 20 --systems K K4 T S4 --nformulae 10000  --rng 44378 &

julia --project=. -t4 src/figures/sat_equiv_ent_table.jl --size 1100 --subsize 832 --simthresholds 0.60 0.7 0.8 0.9 0.92 0.94 0.95 0.96 0.98 0.99 --simmeasures cosine cosine cosine cosine cosine cosine cosine cosine cosine cosine --maxmodalheight 10 --maxheight 20 --systems K K4 T S4 --nformulae 10000  --rng 44378 &

julia --project=. -t4 src/figures/sat_equiv_ent_table.jl --size 1100 --subsize 896 --simthresholds 0.60 0.7 0.8 0.9 0.92 0.94 0.95 0.96 0.98 0.99 --simmeasures cosine cosine cosine cosine cosine cosine cosine cosine cosine cosine --maxmodalheight 10 --maxheight 20 --systems K K4 T S4 --nformulae 10000  --rng 44378 &

julia --project=. -t4 src/figures/sat_equiv_ent_table.jl --size 1100 --subsize 960 --simthresholds 0.60 0.7 0.8 0.9 0.92 0.94 0.95 0.96 0.98 0.99 --simmeasures cosine cosine cosine cosine cosine cosine cosine cosine cosine cosine --maxmodalheight 10 --maxheight 20 --systems K K4 T S4 --nformulae 10000  --rng 44378 &

julia --project=. -t4 src/figures/sat_equiv_ent_table.jl --size 1100 --subsize 1024 --simthresholds 0.60 0.7 0.8 0.9 0.92 0.94 0.95 0.96 0.98 0.99 --simmeasures cosine cosine cosine cosine cosine cosine cosine cosine cosine cosine --maxmodalheight 10 --maxheight 20 --systems K K4 T S4 --nformulae 10000  --rng 44378 &
