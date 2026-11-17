# Shared by the probes on the phase transition (src/studies/hard_band_anatomy.jl,
# strategy_portfolio.jl, local_witness_search.jl): replaying the formulae of a
# pipeline-v2 Spartacus sweep, reading its per-formula CSV, loading the base
# and the pool the sweep used, splitting a 3-CNF formula into clauses and
# scoring a model by the number of clauses it satisfies, and turning a model
# printed by Spartacus into a `BitsetModel`.

include(joinpath(@__DIR__, "..", "pipeline_v2", "common_v2.jl"))

"The constraint levels of the v2 Spartacus sweep, in the order they were drawn."
const SWEEP_RATIOS = [2.0, 4.0, 8.0, 12.0, 16.0, 24.0, 32.0, 48.0, 64.0]

"""
    replay_sweep_formulae(AP, pool_settings; ratios=SWEEP_RATIOS, samples=200, rng=1312)

The formulae of a `spartacus_v2.jl` run, regenerated from its seed in the
same order: a dictionary ratio => vector of `samples` formulae.
"""
function replay_sweep_formulae(AP, ps; ratios=SWEEP_RATIOS, samples::Int=200, rng::Int=1312)
    r = Xoshiro(rng)
    F = Dict{Float64,Vector{Any}}()
    for ratio in ratios
        F[ratio] = [cnf_formula(r, AP, [ratio], ps["depths"], ps["pprops"]) for _ in 1:samples]
    end
    return F
end

"""
    sweep_settings(run, system)

The settings of the `spartacus_v2.jl` run of `system` in the experiment
folder `run`: its constraint levels, samples per level, seed, base size,
one-world count and sigma.
"""
function sweep_settings(run::AbstractString, system::Symbol)
    d = deserialize(joinpath(run, "spartacus", "$(system).jls"))
    s = d["settings"]
    return (; ratios=Float64.(s["ratios"]), samples=Int(s["samples"]), rng=Int(s["rng"]),
            size=Int(s["size"]), oneworld=Int(s["oneworld"]), sigma=Float64(d["base_sigma"]))
end

"""
    read_sweep_csv(path)

The per-formula rows of a `spartacus_v2.jl` run as a dictionary
(ratio, i) => (; answer, spartacus, branches, base_witness, pool_witness, base_scan),
with `answer` `true`, `false` or `nothing` (timeout).
"""
function read_sweep_csv(path::AbstractString)
    lines = readlines(path)
    header = split(lines[1], ',')
    col(name) = findfirst(==(name), header)
    rows = Dict{Tuple{Float64,Int},Any}()
    for l in lines[2:end]
        isempty(l) && continue
        x = split(l, ',')
        answer = x[col("answer")] == "true" ? true : x[col("answer")] == "false" ? false : nothing
        rows[(parse(Float64, x[col("ratio")]), parse(Int, x[col("i")]))] =
            (; answer, spartacus=parse(Float64, x[col("spartacus_s")]),
             branches=parse(Int, x[col("branches")]),
             base_witness=x[col("base_witness")] == "true",
             pool_witness=x[col("pool_witness")] == "true",
             base_scan=parse(Float64, x[col("base_scan_s")]))
    end
    return rows
end

"""
    load_base_and_pool(run, system, sigma, size, oneworld)

The base `B` (its `size` models, as in the error tables), the whole pool `M`,
the alphabet and the pool settings of a pipeline-v2 run.
"""
function load_base_and_pool(run::AbstractString, system::Symbol, sigma::Float64, size::Int, oneworld::Int)
    base = deserialize(joinpath(run, "bases", "base_$(system)_sigma_$(sigma).jls"))
    base["system"] == system || error("base for $(base["system"]), expected $(system)")
    pool = deserialize(base["pool"])
    ps = pool["settings"]
    AP = v2_alphabet(ps["letters"])
    M = pool["M"]
    sel = v2_selection(pool["A"], base["rows"], base["cols"], M, base["simmeasure"], size, oneworld)
    idx = v2_models_at(sel, size)
    isnothing(idx) && error("the base has fewer than $(size) models")
    return (; B=M[idx], M, AP, ps, base)
end

# Clauses

"The clauses of a CNF formula (the conjuncts of its top-level conjunction)."
function cnf_clauses(φ)
    out = Any[]
    function walk(ψ)
        if ψ isa SyntaxBranch && token(ψ) == CONJUNCTION
            foreach(walk, children(ψ))
        else
            push!(out, ψ)
        end
    end
    walk(φ)
    return out
end

"The literals of a clause (the disjuncts of its possibly nested disjunction)."
function disjuncts(C)
    out = Any[]
    function walk(ψ)
        if ψ isa SyntaxBranch && token(ψ) == DISJUNCTION
            foreach(walk, children(ψ))
        else
            push!(out, ψ)
        end
    end
    walk(C)
    return out
end

"""
    ClauseSet(φ, AP)

The clauses of `φ` compiled for the bitset checker, with a scratch stack.
`nsat(cs, m)` counts the clauses true at the root of `m`; `unsat_clauses`
lists the indices of the false ones.
"""
struct ClauseSet
    clauses::Vector{BitsetFormula}
    stack::Vector{UInt64}
end
function ClauseSet(φ, AP)
    cl = [BitsetFormula(c, AP) for c in cnf_clauses(φ)]
    ClauseSet(cl, Vector{UInt64}(undef, maximum(c.depth for c in cl)))
end
Base.copy(cs::ClauseSet) = ClauseSet(cs.clauses, copy(cs.stack))
Base.length(cs::ClauseSet) = length(cs.clauses)

function nsat(cs::ClauseSet, m::BitsetModel)
    k = 0
    for c in cs.clauses
        k += bitset_check(c, m, cs.stack)
    end
    return k
end

unsat_clauses(cs::ClauseSet, m::BitsetModel) =
    [i for (i, c) in enumerate(cs.clauses) if !bitset_check(c, m, cs.stack)]

# Spartacus models

"""
    spartacus_bitset_model(nodes, AP, system) -> (; model, raw_worlds, worlds, depth, branching)

The part of a model printed by Spartacus (see `spartacus_stats`) reachable
from node 0, reduced to its bisimulation quotient (worlds with the same
valuation and the same successor classes merged, which preserves the truth of
every formula), closed for `system`, as a `BitsetModel` rooted at world 1, or
`model = nothing` when the quotient has more than 64 worlds. `raw_worlds`
counts the reachable nodes before the reduction, `worlds` after; `depth` is
the longest shortest path from the root and `branching` the largest number
of successors of a world, both in the quotient before closure.
"""
function spartacus_bitset_model(nodes, AP, system::Symbol)
    byid = Dict(n.id => n for n in nodes)
    haskey(byid, 0) || error("Spartacus model without node 0")
    if system == :S5
        # S5 is decided with the universal modality: every printed world is in
        # the model and, the relation being universal, the root sees them all
        byid[0] = (; id=0, props=byid[0].props, succ=unique(vcat(byid[0].succ, [n.id for n in nodes])))
    end
    order = Int[0]
    seen = Set([0])
    k = 1
    while k <= length(order)
        u = order[k]; k += 1
        for v in byid[u].succ
            v in seen && continue
            push!(seen, v); push!(order, v)
        end
    end
    raw_worlds = length(order)
    index = Dict(u => i for (i, u) in enumerate(order))
    letters = syntaxstring.(AP)
    val = [sum((1 << (a - 1)) for (a, p) in enumerate(letters) if p in byid[u].props; init=0) for u in order]
    rawsucc = [unique(index[v] for v in byid[u].succ) for u in order]

    # partition refinement: class by valuation, then by the set of successor classes
    cls = [v + 1 for v in val]
    while true
        sig = [(cls[w], sort(unique(cls[v] for v in rawsucc[w]))) for w in 1:raw_worlds]
        ids = Dict{Any,Int}()
        new = [get!(ids, sig[w], length(ids) + 1) for w in 1:raw_worlds]
        length(ids) == length(unique(cls)) && (cls = new; break)
        cls = new
    end
    # the root's class first
    rootc = cls[1]
    remap = Dict(rootc => 1)
    for c in cls
        get!(remap, c, length(remap) + 1)
    end
    worlds = length(remap)
    qsucc = [Set{Int}() for _ in 1:worlds]
    qval = zeros(Int, worlds)
    for w in 1:raw_worlds
        c = remap[cls[w]]
        qval[c] = val[w]
        for v in rawsucc[w]
            push!(qsucc[c], remap[cls[v]])
        end
    end
    dist = fill(-1, worlds); dist[1] = 0
    queue = [1]; k = 1
    while k <= length(queue)
        u = queue[k]; k += 1
        for v in qsucc[u]
            dist[v] >= 0 && continue
            dist[v] = dist[u] + 1; push!(queue, v)
        end
    end
    depth = maximum(dist)
    branching = maximum(length(x) for x in qsucc)
    worlds > 64 && return (; model=nothing, raw_worlds, worlds, depth, branching)

    succ = zeros(UInt64, worlds)
    for u in 1:worlds, v in qsucc[u]
        succ[u] |= bit(v)
    end
    close_for_system!(succ, system)
    atoms = zeros(UInt64, length(AP))
    for u in 1:worlds, a in eachindex(AP)
        ((qval[u] >> (a - 1)) & 1) == 1 && (atoms[a] |= bit(u))
    end
    return (; model=BitsetModel(worlds, succ, atoms), raw_worlds, worlds, depth, branching)
end

"The envelope of the pool's tree generator: maximal depth per system."
envelope_depth(system::Symbol) = system in (:K4, :S4, :D4, :S5) ? 3 : 2

fmt_time(t) = t < 1e-3 ? @sprintf("%.0f us", 1e6 * t) : t < 1 ? @sprintf("%.1f ms", 1e3 * t) : @sprintf("%.2f s", t)
