#!/bin/bash

# use this to generate a set of tables in parallel

# all systems with 100 formulae, runned one after the other
julia --project=. -t16 src/sat_equiv_ent_table.jl \
    --size 1000 \
    --subsize 100 \
    --simthresholds 0.60 0.65 0.70 \
    --simmeasures cosine cosine cosine \
    --systems K K K \
    --nformulae 100 \
    --rng 1604 &&

julia --project=. -t16 src/sat_equiv_ent_table.jl \
    --size 1000 \
    --subsize 100 \
    --simthresholds 0.60 0.65 0.70 \
    --simmeasures cosine cosine cosine \
    --systems T T T \
    --nformulae 100 \
    --rng 1604 &&

julia --project=. -t16 src/sat_equiv_ent_table.jl \
    --size 1000 \
    --subsize 100 \
    --simthresholds 0.60 0.65 0.70 \
    --simmeasures cosine cosine cosine \
    --systems S4 S4 S4 \
    --nformulae 100 \
    --rng 1604 &&

julia --project=. -t16 src/sat_equiv_ent_table.jl \
    --size 1000 \
    --subsize 100 \
    --simthresholds 0.60 0.65 0.70 \
    --simmeasures cosine cosine cosine \
    --systems S5 S5 S5 \
    --nformulae 100 \
    --rng 1604 &&

# all systems with 200 formulae
julia --project=. -t16 src/sat_equiv_ent_table.jl \
    --size 1000 \
    --subsize 100 \
    --simthresholds 0.60 0.65 0.70 \
    --simmeasures cosine cosine cosine \
    --systems K K K \
    --nformulae 200 \
    --rng 1604 &&

julia --project=. -t16 src/sat_equiv_ent_table.jl \
    --size 1000 \
    --subsize 100 \
    --simthresholds 0.60 0.65 0.70 \
    --simmeasures cosine cosine cosine \
    --systems T T T \
    --nformulae 200 \
    --rng 1604 &&

julia --project=. -t16 src/sat_equiv_ent_table.jl \
    --size 1000 \
    --subsize 100 \
    --simthresholds 0.60 0.65 0.70 \
    --simmeasures cosine cosine cosine \
    --systems S4 S4 S4 \
    --nformulae 200 \
    --rng 1604 &&

julia --project=. -t16 src/sat_equiv_ent_table.jl \
    --size 1000 \
    --subsize 100 \
    --simthresholds 0.60 0.65 0.70 \
    --simmeasures cosine cosine cosine \
    --systems S5 S5 S5 \
    --nformulae 200 \
    --rng 1604 &&

# all systems with 500 formulae
julia --project=. -t16 src/sat_equiv_ent_table.jl \
    --size 1000 \
    --subsize 100 \
    --simthresholds 0.60 0.65 0.70 \
    --simmeasures cosine cosine cosine \
    --systems K K K \
    --nformulae 500 \
    --rng 1604 &&

julia --project=. -t16 src/sat_equiv_ent_table.jl \
    --size 1000 \
    --subsize 100 \
    --simthresholds 0.60 0.65 0.70 \
    --simmeasures cosine cosine cosine \
    --systems T T T \
    --nformulae 500 \
    --rng 1604 &&

julia --project=. -t16 src/sat_equiv_ent_table.jl \
    --size 1000 \
    --subsize 100 \
    --simthresholds 0.60 0.65 0.70 \
    --simmeasures cosine cosine cosine \
    --systems S4 S4 S4 \
    --nformulae 500 \
    --rng 1604 &&

julia --project=. -t16 src/sat_equiv_ent_table.jl \
    --size 1000 \
    --subsize 100 \
    --simthresholds 0.60 0.65 0.70 \
    --simmeasures cosine cosine cosine \
    --systems S5 S5 S5 \
    --nformulae 500 \
    --rng 1604 
