# Shared by the scripts in src/pipeline_v2 (see driver/run_pipeline_v2.sh).
#
# The second pipeline works on random modal 3-CNF formulae only, and on models
# shaped for them:
#   - formulae: `cnf_formula` draws a modal 3-CNF formula (src/utilities/
#     modal_cnf.jl) with modal depth d in --depths, propositional probability
#     in --pprops and L = round(ratio * N) clauses, ratio in --ratios;
#   - models: `tree_model` draws a shallow, wide tree (depth in --treedepths,
#     at most --maxworlds <= 64 worlds, children valuations mostly distinct),
#     closed for the system (see `close_for_system!`: K, K4, T, S4, D, D4, S5); the
#     2^N one-world models (`oneworld_models`) are added to every pool.
# Models are `BitsetModel`s and every model check goes through the bitset
# checker (src/utilities/bitset_check.jl). Isolation, similarities and the
# statistics are those of the first pipeline.

using ArgParse
using Dates
using Printf
using Random
using Serialization
using Statistics

include(joinpath(@__DIR__, "..", "figures", "pool_vs_random_table.jl"))
include(joinpath(@__DIR__, "..", "utilities", "modal_cnf.jl"))
include(joinpath(@__DIR__, "..", "utilities", "bitset_check.jl"))

const V2_LETTERS = ["p", "q", "r", "s", "t", "u", "v", "w", "x", "y", "z"]

v2_alphabet(N::Int) = SoleLogics.Atom.(V2_LETTERS[1:N])

timestamp() = Dates.format(now(), "yyyy-mm-dd HH:MM:SS")

# Formulae

"""
    cnf_formula(rng, AP, ratios, depths, pprops; k=3)

A random modal k-CNF formula over `AP` whose number of clauses per letter, modal
depth and propositional probability are drawn uniformly from `ratios`, `depths`
and `pprops`.
"""
function cnf_formula(rng, AP, ratios, depths, pprops; k::Int=3)
    L = max(1, round(Int, rand(rng, ratios) * length(AP)))
    return randmodalcnf(rng, AP, L, k, rand(rng, depths), rand(rng, pprops))
end

# Models

bit(i) = UInt64(1) << (i - 1)

"""
Close the successor masks of a bitset model for `system`:
  - K: nothing;
  - T: reflexive (a loop at every world);
  - K4: transitive;
  - S4: reflexive and transitive;
  - D: serial (a world without successors gets a self-loop);
  - D4: transitive, then serial;
  - S5: an equivalence relation (reflexive, symmetric, transitive), so every
    connected part of the model becomes one cluster where all worlds see all.
"""
function close_for_system!(succ::Vector{UInt64}, system::Symbol)
    system in (:K, :K4, :T, :S4, :D, :D4, :S5) ||
        throw(ArgumentError("unknown system $(system)"))
    n = length(succ)
    if system == :S5
        # symmetric: whoever is seen sees back
        for u in 1:n, v in 1:n
            (succ[u] & bit(v)) != 0 && (succ[v] |= bit(u))
        end
    end
    if system in (:T, :S4, :S5)
        for w in 1:n
            succ[w] |= bit(w)
        end
    end
    if system in (:K4, :S4, :D4, :S5)
        # Warshall on bitmasks: whoever reaches k also reaches k's successors
        for k in 1:n, i in 1:n
            (succ[i] & bit(k)) != 0 && (succ[i] |= succ[k])
        end
    end
    if system in (:D, :D4)
        for w in 1:n
            succ[w] == 0 && (succ[w] |= bit(w))
        end
    end
    return succ
end

"""
    tree_model(rng, N, system; depths, maxworlds=64, maxbranch=16)

A random tree of depth drawn from `depths`, rooted at world 1, with at most
`maxworlds` worlds: a node at depth < D gets b children, b uniform in
0..maxbranch (at least 1 at the root) and within the node's share of the world
budget, which is split evenly among the children. The children of a node get
pairwise distinct valuations while there are enough (2^N), uniform ones
afterwards; the root valuation is uniform. The relation is then closed for the
system.
"""
function tree_model(rng, N::Int, system::Symbol; depths=1:2, maxworlds::Int=64,
                    maxbranch::Int=16)
    1 <= maxworlds <= 64 || throw(ArgumentError("maxworlds must be in 1..64"))
    nval = 1 << N
    vals = Int[rand(rng, 0:(nval - 1))]
    succ = UInt64[0]
    D = rand(rng, depths)

    function grow(node, depthleft, budget, isroot)
        (depthleft == 0 || budget == 0) && return
        b = rand(rng, (isroot ? 1 : 0):min(maxbranch, budget))
        b == 0 && return
        childvals = b <= nval ? randperm(rng, nval)[1:b] .- 1 : rand(rng, 0:(nval - 1), b)
        share = (budget - b) ÷ b
        for v in childvals
            push!(vals, v)
            push!(succ, 0)
            c = length(vals)
            succ[node] |= bit(c)
            grow(c, depthleft - 1, share, false)
        end
    end

    grow(1, D, maxworlds - 1, true)
    close_for_system!(succ, system)

    atoms = zeros(UInt64, N)
    for (w, v) in enumerate(vals), a in 1:N
        ((v >> (a - 1)) & 1) == 1 && (atoms[a] |= bit(w))
    end
    return BitsetModel(length(vals), succ, atoms)
end

"""
The 2^N one-world models of `system`, one per valuation: a dead end in K and
K4, a single reflexive world in T, S4, D, D4 and S5 (seriality forces the loop
in D and D4).
"""
function oneworld_models(N::Int, system::Symbol)
    return [begin
                succ = close_for_system!(UInt64[0], system)
                atoms = UInt64[((v >> (a - 1)) & 1) == 1 ? UInt64(1) : UInt64(0) for a in 1:N]
                BitsetModel(1, succ, atoms)
            end for v in 0:((1 << N) - 1)]
end

isoneworld(m::BitsetModel) = (m.succ[1] & ~UInt64(1)) == 0 && m.n == 1

"Root valuation of a bitset model, as a vector of booleans."
rootvaluation(m::BitsetModel) = [(a & UInt64(1)) != 0 for a in m.atoms]

# Model checking

"""
    check_matrix(F, M) -> Matrix{Bool}

Truth of every formula of `F` (rows) at the root of every model of `M`
(columns), with the bitset checker, in parallel over the formulae.
"""
function check_matrix(F::AbstractVector, M::Vector{BitsetModel}, AP; verbose::Bool=false)
    A = Matrix{Bool}(undef, length(F), length(M))
    done = Threads.Atomic{Int}(0)
    step = max(1, length(F) ÷ 20)
    Threads.@threads :dynamic for i in eachindex(F)
        f = BitsetFormula(F[i], AP)
        stack = Vector{UInt64}(undef, f.depth)
        for j in eachindex(M)
            A[i, j] = bitset_check(f, M[j], stack)
        end
        if verbose
            c = Threads.atomic_add!(done, 1) + 1
            c % step == 0 && (println("  checked $(c)/$(length(F)) formulae"); flush(stdout))
        end
    end
    return A
end

# Selecting the n models of a base

"""
    v2_selection(A, rows, cols, M, simmeasure, nmax, K)

How a base contributes models at every size: `oneworld`, up to `K` one-world
models of the pool, one per root valuation, ordered farthest-first w.r.t. the
Hamming distance; `ordered`, the base's other models, farthest-first w.r.t.
the similarity measure of the base (on the base's formulae).
"""
function v2_selection(A, rows, cols, M, simmeasure::Symbol, nmax::Int, K::Int)
    order = farthest_first_order(column_similarities(A[rows, cols], simmeasure),
                                 min(length(cols), nmax + K))
    ordered = filter(j -> !isoneworld(M[j]), cols[order])

    first_of = Dict{Vector{Bool},Int}()
    for (j, m) in enumerate(M)
        isoneworld(m) && get!(first_of, rootvaluation(m), j)
    end
    valuations = sort(collect(keys(first_of)))
    oneworld = Int[]
    if K > 0 && !isempty(valuations)
        hamming(a, b) = count(a .!= b)
        chosen = [1]
        while length(chosen) < min(K, length(valuations))
            rest = setdiff(eachindex(valuations), chosen)
            push!(chosen, argmax(i -> minimum(hamming(valuations[i], valuations[j]) for j in chosen), rest))
        end
        oneworld = [first_of[valuations[i]] for i in chosen]
    end
    return (; oneworld, ordered)
end

"Pool indices of the `n` models at size `n`, or `nothing` if the base is too small."
function v2_models_at(selection, n::Int)
    q = min(length(selection.oneworld), n ÷ 2)
    n - q > length(selection.ordered) && return nothing
    return vcat(selection.oneworld[1:q], selection.ordered[1:(n - q)])
end
