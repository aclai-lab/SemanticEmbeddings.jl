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

# Experiment grid (driver/run_grid.sh): more model generators and the random
# formulae of category A. Settings saved by older pools lack the new keys, so
# every reader below falls back to the pipeline-v2 behaviour (`get(ps, ...)`).

"""
    graph_model(rng, N, system; maxworlds=15)

The random graphs of the first pipeline (`randmodel` in src/utilities/
models.jl), built directly as a bitset model: n worlds, n uniform in
1..maxworlds; e uniform in n-1..n(n-1) distinct edges without self-loops,
drawn uniformly; every world the root cannot reach gets an edge from a random
world it can reach; then the closure for the system. Each letter is true at
each world with probability 1/2.
"""
function graph_model(rng, N::Int, system::Symbol; maxworlds::Int=15)
    1 <= maxworlds <= 64 || throw(ArgumentError("maxworlds must be in 1..64"))
    n = rand(rng, 1:maxworlds)
    succ = zeros(UInt64, n)
    if n > 1
        e = rand(rng, (n - 1):(n * (n - 1)))
        # the n(n-1) possible non-loop edges, numbered 0..n(n-1)-1
        for k in randperm(rng, n * (n - 1))[1:e] .- 1
            u = k ÷ (n - 1) + 1
            v = k % (n - 1) + 1
            v >= u && (v += 1)
            succ[u] |= bit(v)
        end
        # reachability from the root (world 1)
        reached = bit(1)
        frontier = bit(1)
        while frontier != 0
            next = UInt64(0)
            for w in 1:n
                (frontier & bit(w)) != 0 && (next |= succ[w])
            end
            frontier = next & ~reached
            reached |= next
        end
        for w in 1:n
            (reached & bit(w)) != 0 && continue
            from = rand(rng, [x for x in 1:n if (reached & bit(x)) != 0])
            succ[from] |= bit(w)
            reached |= bit(w)
        end
    end
    close_for_system!(succ, system)
    atoms = zeros(UInt64, N)
    for w in 1:n, a in 1:N
        rand(rng, Bool) && (atoms[a] |= bit(w))
    end
    return BitsetModel(n, succ, atoms)
end

"""
    cluster_tree_model(rng, N, system; depths=1:4, maxbranch=6, q=0.3, twin=0.5, maxworlds=64)

A random tree whose nodes may be clusters, then closed for the system. The
tree has depth drawn from `depths`; a node above that depth gets b children,
b uniform in 0..maxbranch (at least 1 at the root), with pairwise distinct
valuations while there are enough (2^N); the root valuation is uniform. Then
each node becomes a cluster with probability `q`: it sees itself and, with
probability `twin`, gets a twin world (uniform valuation) that it sees, that
sees it and itself, and that sees the node's children. Clusters are what
finite K4/S4 models need beyond trees (e.g. □◊p ∧ □◊¬p in S4). The tree
leaves room for twins within `maxworlds`.
"""
function cluster_tree_model(rng, N::Int, system::Symbol; depths=1:4, maxbranch::Int=6, q::Float64=0.3,
                            twin::Float64=0.5, maxworlds::Int=64)
    nval = 1 << N
    vals = Int[rand(rng, 0:(nval - 1))]
    kids = [Int[]]
    D = rand(rng, depths)
    treebudget = max(1, (2 * maxworlds) ÷ 3) - 1   # keep about a third for twins

    function grow(node, left, budget, isroot)
        (left == 0 || budget == 0) && return
        b = rand(rng, (isroot ? 1 : 0):min(maxbranch, budget))
        b == 0 && return
        childvals = b <= nval ? randperm(rng, nval)[1:b] .- 1 : rand(rng, 0:(nval - 1), b)
        share = (budget - b) ÷ b
        for v in childvals
            push!(vals, v)
            push!(kids, Int[])
            c = length(vals)
            push!(kids[node], c)
            grow(c, left - 1, share, false)
        end
    end
    grow(1, D, treebudget, true)

    succ = zeros(UInt64, 64)
    ntree = length(vals)
    for u in 1:ntree, c in kids[u]
        succ[u] |= bit(c)
    end
    for u in 1:ntree
        rand(rng) < q || continue
        succ[u] |= bit(u)
        if rand(rng) < twin && length(vals) < maxworlds
            push!(vals, rand(rng, 0:(nval - 1)))
            t = length(vals)
            succ[u] |= bit(t)
            succ[t] |= bit(u) | bit(t)
            for c in kids[u]
                succ[t] |= bit(c)
            end
        end
    end
    n = length(vals)
    succ = succ[1:n]
    close_for_system!(succ, system)
    atoms = zeros(UInt64, N)
    for (w, v) in enumerate(vals), a in 1:N
        ((v >> (a - 1)) & 1) == 1 && (atoms[a] |= bit(w))
    end
    return BitsetModel(n, succ, atoms)
end

"""
    pool_model(rng, N, system, ps)

One model from the generator of the pool settings `ps`: `modelgen` = `trees`
(pipeline v2: `tree_model` with `treedepths`, `maxworlds`, `maxbranch`) or
`mixed` (half `graph_model` with `graphworlds` worlds at most, half
`cluster_tree_model` with `treedepths`, `maxbranch`, `clusterq`).
"""
# The models of each witness store (src/pipeline_v2/witnesses_v2.jl), read once per file.
const WITNESS_STORES = Dict{String,Vector{BitsetModel}}()
function witness_store(path::AbstractString, system::Symbol)
    get!(WITNESS_STORES, path) do
        d = deserialize(path)
        d["system"] == system || error("$(path) holds witnesses for $(d["system"]), not $(system)")
        d["models"]
    end
end

function pool_model(rng, N::Int, system::Symbol, ps)
    gen = Symbol(get(ps, "modelgen", "trees"))
    if gen == :witnesses
        # category C: a model drawn uniformly from the store of Spartacus witnesses
        store = witness_store(ps["witnessfile"], system)
        return store[rand(rng, eachindex(store))]
    end
    if gen == :trees
        return tree_model(rng, N, system; depths=ps["treedepths"], maxworlds=ps["maxworlds"],
                          maxbranch=ps["maxbranch"])
    elseif gen == :mixed
        return rand(rng, Bool) ? graph_model(rng, N, system; maxworlds=get(ps, "graphworlds", 15)) :
               cluster_tree_model(rng, N, system; depths=ps["treedepths"], maxbranch=ps["maxbranch"],
                                  q=get(ps, "clusterq", 0.3), maxworlds=ps["maxworlds"])
    end
    throw(ArgumentError("modelgen must be trees, mixed or witnesses, got $(gen)"))
end

const RANDOM_CONNECTIVES = Vector{Connective}([∧, ∨, →, ¬, ◊, □])

"""
    random_formula(rng, AP, H, D; band=3)

A random formula of category A: exact height uniform in H-band+1..H, modal
depth at most D, connectives ¬ ∧ ∨ → ◊ □, leaves drawn uniformly among the
letters, ⊤ and ⊥.
"""
function random_formula(rng, AP, H::Int, D::Int; band::Int=3)
    leaves = vcat(AP, [⊤, ⊥])
    h = rand(rng, max(1, H - band + 1):H)
    return randformula(rng, h, AP, RANDOM_CONNECTIVES; maxmodaldepth=D, mode=:exactheight,
                       basecase=r -> rand(r, leaves))
end

"The (H, D) classes of category A from strings \"H:D\"."
parse_classes(v) = [Tuple(parse.(Int, split(c, ':'))) for c in v]

"File label of a test class: `ratio_8.0` (3-CNF) or `H20_D10` (random)."
class_label(c::Real) = "ratio_$(Float64(c))"
class_label(c::Tuple) = "H$(c[1])_D$(c[2])"

"""
    pool_formulae(rng, AP, ps, n)

The n pool formulae of the settings `ps`: `family` = `cnf` (pipeline v2,
`cnf_formula` over `ratios`, `depths`, `pprops`) or `random` (an equal share
of `random_formula` per class of `classes`, in class order).
"""
function pool_formulae(rng, AP, ps, n::Int)
    fam = Symbol(get(ps, "family", "cnf"))
    if fam == :cnf
        return [cnf_formula(rng, AP, ps["ratios"], ps["depths"], ps["pprops"]) for _ in 1:n]
    elseif fam == :random
        cls = parse_classes(ps["classes"])
        out = Any[]
        for (k, (H, D)) in enumerate(cls)
            m = n ÷ length(cls) + (k <= n % length(cls) ? 1 : 0)
            append!(out, [random_formula(rng, AP, H, D; band=ps["band"]) for _ in 1:m])
        end
        return out
    end
    throw(ArgumentError("family must be cnf or random, got $(fam)"))
end

"One test formula of class `c` (a ratio for 3-CNF, an (H, D) pair for random formulae)."
test_formula(rng, AP, ps, c::Real) = cnf_formula(rng, AP, [Float64(c)], ps["depths"], ps["pprops"])
test_formula(rng, AP, ps, c::Tuple) = random_formula(rng, AP, c[1], c[2]; band=ps["band"])

"""
    check_matrix_timed(F, M, AP) -> (A, seconds_per_model)

`check_matrix`, also returning, for every formula, the mean time of one
bitset check (seconds): the time spent on its row divided by the number of
models. Used to price the scan of a base in the race against Spartacus.
"""
function check_matrix_timed(F::AbstractVector, M::Vector{BitsetModel}, AP)
    A = Matrix{Bool}(undef, length(F), length(M))
    t = zeros(length(F))
    Threads.@threads :dynamic for i in eachindex(F)
        f = BitsetFormula(F[i], AP)
        stack = Vector{UInt64}(undef, f.depth)
        t0 = time_ns()
        for j in eachindex(M)
            A[i, j] = bitset_check(f, M[j], stack)
        end
        t[i] = (time_ns() - t0) / 1e9 / max(1, length(M))
    end
    return A, t
end

"""
    spartacus_startup(AP, system; timeout=60, calls=4*nthreads())

Median wall-clock time of a Spartacus call on the trivial formula made of the
first letter, measured with all threads busy (the same load as the ground
truth): the cost of starting the program, subtracted from every call to
estimate Spartacus's net solving time.
"""
function spartacus_startup(AP, system::Symbol; timeout::Int=60, calls::Int=4 * nthreads())
    w = Vector{Float64}(undef, calls)
    Threads.@threads :greedy for k in 1:calls
        w[k] = spartacus_stats(AP[1]; system, timeout).wall
    end
    return median(w)
end

"""
    first_certificate(T1, T2, i, cols, question) -> position or 0

Position, among the columns `cols` (in base order), of the first model that
certifies the answer for pair i: a model of φ1 (satisfiability), a model where
φ1 and φ2 differ (not equivalent), a model of φ1 ∧ ¬φ2 (not entailed). 0 when
no model of the set certifies anything.
"""
function first_certificate(T1, T2, i::Int, cols, question::Int)
    @inbounds for (k, j) in enumerate(cols)
        a, b = T1[i, j], T2[i, j]
        hit = question == 1 ? a : question == 2 ? (a != b) : (a & !b)
        hit && return k
    end
    return 0
end
