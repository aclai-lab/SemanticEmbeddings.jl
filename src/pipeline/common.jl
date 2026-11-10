# Shared by the scripts in src/pipeline (see driver/run_pipeline.sh).
#
# This brings in, without running them:
#   - src/make_pool_transformation_base.jl (pool generation, similarities,
#     isolation, pool checkpoint helpers, model checking in parallel);
#   - src/figures/pool_vs_random_table.jl (Spartacus ground truth with its
#     checkpoint, per-pair errors, exact McNemar test, random bases).

using ArgParse
using Dates
using Printf
using Serialization

include(joinpath(@__DIR__, "..", "figures", "pool_vs_random_table.jl"))

const PIPE_AP = SoleLogics.Atom.(["p", "q", "r", "s", "t"])
const PIPE_CONNECTIVES = Vector{Connective}([∧, ∨, →, ¬, ◊, □])
const PIPE_ROOT = SoleLogics.World(1)

pipe_aotpicker(rng) =
    StatsBase.sample(rng, vcat(PIPE_AP, [⊤, ⊥]), StatsBase.uweights(length(PIPE_AP) + 2))

"""
Random formula of exact height sampled uniformly in 1:maxheight; this is the
generator of every test formula in the pipeline.
"""
pipe_formula(rng, maxheight, maxmodaldepth) = randformula(
    rng,
    rand(rng, 1:maxheight),
    PIPE_AP,
    PIPE_CONNECTIVES;
    maxmodaldepth=maxmodaldepth,
    mode=:exactheight,
    basecase=pipe_aotpicker,
)

sibling_path(embpath, prefix) = joinpath(
    dirname(embpath), replace(basename(embpath), "pool_emb_" => prefix)
)

"""
Load a pool base written by make_pool_transformation_base.jl: its statistics,
its matrix, the indices of its formulae (`rows`) and models (`cols`) in the
model checked pool, and the pool models themselves (from the checkpoint).
"""
function load_pool_base(embpath::String; pool_models=nothing)
    occursin("pool_emb_", basename(embpath)) ||
        error("$(embpath) is not a pool_emb_*.jls file")
    stats = deserialize(sibling_path(embpath, "pool_stats_"))
    haskey(stats, "cols") || error(
        "$(embpath) was built before the pipeline existed (no pool indices); rebuild it",
    )
    ps = stats["settings"]

    if isnothing(pool_models)
        P = ps["poolformulae"] == -1 ? ps["pool"] : ps["poolformulae"]
        M = ps["poolmodels"] == -1 ? ps["pool"] : ps["poolmodels"]
        key = pool_key(ps, P, M, PIPE_AP)
        pool_models = deserialize(pool_cache_path(ps["poolcachedir"], key))["E"]
    end

    return (;
        settings=ps,
        stats=stats,
        A=deserialize(sibling_path(embpath, "pool_matrix_")),
        rows=stats["rows"],
        cols=stats["cols"],
        E=pool_models,
    )
end

"""
Pool indices of up to `K` one-world models (root seeing no world but itself,
see `isoneworld`: a dead end in K and K4, a reflexive world in T and S4), one
per distinct root valuation, ordered farthest-first w.r.t. the Hamming distance.
"""
function deadend_pool_indices(E, K::Int)
    K <= 0 && return Int[]
    rootvaluation(m) = [check(p, m, PIPE_ROOT) for p in PIPE_AP]

    first_of = Dict{Vector{Bool},Int}()
    for (i, m) in enumerate(E)
        isoneworld(m, PIPE_ROOT) && get!(first_of, rootvaluation(m), i)
    end
    valuations = sort(collect(keys(first_of)))
    isempty(valuations) && return Int[]

    hamming(a, b) = count(a .!= b)
    chosen = [1]
    while length(chosen) < min(K, length(valuations))
        rest = setdiff(eachindex(valuations), chosen)
        push!(chosen, argmax(
            i -> minimum(hamming(valuations[i], valuations[j]) for j in chosen), rest
        ))
    end

    return [first_of[valuations[i]] for i in chosen]
end

"""
How a base contributes models at every size: `deadends` (pool indices of the
dead-end models, possibly empty) and `ordered` (pool indices of the base's
models, farthest-first, dead-end models skipped when `deadends` is used).
"""
function base_selection(base, nmax::Int, K::Int)
    order = farthest_first_order(
        column_similarities(base.A, Symbol(base.settings["simmeasure"])),
        min(length(base.cols), nmax + K),
    )
    ordered = base.cols[order]
    deadends = deadend_pool_indices(base.E, K)
    if !isempty(deadends)
        ordered = filter(i -> !isoneworld(base.E[i], PIPE_ROOT), ordered)
    end
    return (; deadends, ordered)
end

"""
Pool indices of the `n` models used at size `n`: min(#dead-ends, n ÷ 2)
dead-end models, then the farthest-first base models; `nothing` if the base
has too few models.
"""
function models_at(selection, n::Int)
    q = min(length(selection.deadends), n ÷ 2)
    n - q > length(selection.ordered) && return nothing
    return vcat(selection.deadends[1:q], selection.ordered[1:(n - q)])
end

timestamp() = Dates.format(now(), "yyyy-mm-dd HH:MM:SS")
