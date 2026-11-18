# README
# How many mistakes does a pool representation base (built by
# src/make_pool_transformation_base.jl) make, compared with the fully random
# scenario (column "R" of sat_equiv_ent_table.jl), on the usual three problems?
#
# The protocol is the one of sat_equiv_ent_table.jl:
#   - --nformulae pairs (φ1, φ2) of random formulae, each of exact height
#     sampled uniformly in 1:--maxheight (mode=:exactheight, as in the pool);
#   - Spartacus is the ground truth;
#   - an error is: a satisfiable φ1 that no model satisfies (sat); a pair that
#     is not equivalent (resp., does not entail) while every model agrees
#     (resp., every model satisfying φ1 also satisfies φ2).
# The base can only make these one-sided errors.
#
# What differs:
#   - Spartacus is called once per pair, not once per column, in parallel;
#     its answers are checkpointed (--gtcache), so they are computed once;
#   - for every size n in --sizes, the pool base contributes n of its models
#     (farthest-first among them, so that the base keeps being well spread;
#     --select first takes the first n instead), and the random scenario is
#     drawn --randreps times, so that its variability is visible;
#   - random models use the very same generator and the same maximum number of
#     worlds of the pool (read from its statistics file), so that the only
#     difference between the two columns is how the models were chosen;
#   - each pool/random comparison comes with an exact McNemar test on the
#     paired errors (same formulae, two bases).
#
# Example of usage
# julia --project=. -t auto src/figures/pool_vs_random_table.jl --base data/transformation_base_pool/pool_emb_system_K_pool_10000x10000_n_1271x5793_smeasure_cosine_sthreshold_800_rng_1604.jls --sizes 8 16 32 64 128 256 512 1024 --nformulae 10000 --randreps 5 --rng 3029

using Base.Threads

using ArgParse
using Dates
using Printf

using Serialization

# pool helpers (generators, column_similarities); this also includes
# models.jl, similarities.jl and lazy_check.jl
include(joinpath("..", "make_pool_transformation_base.jl"))
include(joinpath("..", "utilities", "spartacus.jl"))

function parse_table_commandline()
    settings = ArgParseSettings(;
        description="Compare a pool representation base with random models"
    )

    ArgParse.@add_arg_table settings begin
        "--base"
        help =
            "A pool_emb_*.jls file written by make_pool_transformation_base.jl; " *
            "the matching pool_matrix_*.jls and pool_stats_*.jls are read too."
        arg_type = String
        required = true

        "--sizes"
        help = "Base dimensions n to evaluate."
        arg_type = Int
        nargs = '+'
        default = [8, 16, 32, 64, 128, 256, 512, 1024]

        "--select"
        help =
            "How n models are taken from the pool base: farthest " *
            "(farthest-first, w.r.t. the base's own formulae) or first."
        arg_type = Symbol
        default = :farthest

        "--deadends"
        help =
            "Add up to this many dead-end models (root without successors) " *
            "from the model checked pool, one per distinct root valuation, " *
            "spread by Hamming distance. At size n the base holds " *
            "min(deadends, n ÷ 2) of them plus pool models for the rest " *
            "(dead-end pool models are then skipped, to avoid duplicates). " *
            "Needs the pool checkpoint (--poolcache). 0 disables it."
        arg_type = Int
        default = 0

        "--randreps"
        help = "Number of independent random bases per size."
        arg_type = Int
        default = 5

        "--randmaxworlds"
        help =
            "Maximum number of worlds of the random models; -1 means the same " *
            "as the pool (recommended); 15 is the R of the paper."
        arg_type = Int
        default = -1

        "--nformulae"
        help = "Number of formula pairs (trials) per problem."
        arg_type = Int
        default = 10000

        "--maxheight"
        help = "Each formula has an exact height sampled uniformly in 1:maxheight."
        arg_type = Int
        default = 20

        "--maxmodalheight"
        help = "Maximum modal height of each formula."
        arg_type = Int
        default = 10

        "--timeout"
        help = "Spartacus timeout (seconds) for each call."
        arg_type = Int
        default = 60

        "--gtcachedir"
        help = "Directory of the Spartacus ground truth checkpoints."
        arg_type = String
        default = joinpath("data", "ground_truth")

        "--rng"
        help = "RNG Seed for the formulae and the random bases."
        arg_type = Int
        default = 3029
    end

    return parse_args(settings)
end

# Selection

"""
Farthest-first ordering of the columns of a similarity matrix: every prefix of
length n of the result is the farthest-first selection of n items. This is the
same rule of `farthest_first` in make_pool_transformation_base.jl, but it keeps
the order, so that all the sizes are nested.
"""
function farthest_first_order(S::AbstractMatrix{<:Real}, n::Int)
    m = size(S, 1)
    n = min(n, m)

    start = argmin(vec(sum(S; dims=2)))
    order = [start]
    picked = falses(m)
    picked[start] = true
    maxsim = S[:, start]

    while length(order) < n
        best = 0
        bestval = Inf
        for v in 1:m
            if !picked[v] && maxsim[v] < bestval
                best = v
                bestval = maxsim[v]
            end
        end

        push!(order, best)
        picked[best] = true
        maxsim .= max.(maxsim, view(S, :, best))
    end

    return order
end

# Dead-end (one-world) models

isdeadend(m, ROOT_WORLD) = isempty(collect(accessibles(m, ROOT_WORLD)))

"""
Whether the root of `m` sees no world but itself. Every pool model has all its
worlds reachable from the root, so these are exactly the one-world models: a
dead end in K and K4, a single reflexive world in T and S4. In such a model the
modalities collapse onto the root, so what it satisfies depends only on the
root valuation; similarity filtering discards them as redundant, yet they are
the only witnesses of many satisfiable formulae (e.g., those implying □⊥ in K).
"""
isoneworld(m, ROOT_WORLD) = all(==(ROOT_WORLD), accessibles(m, ROOT_WORLD))

"""
Up to `K` one-world models (see `isoneworld`) of the model checked pool the base was built from,
one per distinct valuation of the root; the valuations are ordered
farthest-first w.r.t. the Hamming distance, so that any prefix is spread.
"""
function pool_deadends(pool_settings, AP, ROOT_WORLD, K::Int)
    P = pool_settings["poolformulae"] == -1 ? pool_settings["pool"] :
        pool_settings["poolformulae"]
    M = pool_settings["poolmodels"] == -1 ? pool_settings["pool"] :
        pool_settings["poolmodels"]
    key = pool_key(pool_settings, P, M, AP)
    path = pool_cache_path(pool_settings["poolcachedir"], key)
    isfile(path) || error(
        "--deadends needs the pool checkpoint $(path); rebuild the base with --poolcache",
    )

    E = deserialize(path)["E"]
    rootvaluation(m) = [check(p, m, ROOT_WORLD) for p in AP]

    byvaluation = Dict{Vector{Bool},SoleLogics.KripkeStructure}()
    for m in E
        isoneworld(m, ROOT_WORLD) && get!(byvaluation, rootvaluation(m), m)
    end
    valuations = sort(collect(keys(byvaluation)))

    chosen = [1]
    hamming(a, b) = count(a .!= b)
    while length(chosen) < min(K, length(valuations))
        rest = setdiff(eachindex(valuations), chosen)
        best = argmax(
            i -> minimum(hamming(valuations[i], valuations[j]) for j in chosen), rest
        )
        push!(chosen, best)
    end

    println("One-world models: $(count(m -> isoneworld(m, ROOT_WORLD), E)) in the " *
            "pool, $(length(valuations)) distinct root valuations, " *
            "$(length(chosen)) used")
    return [byvaluation[valuations[i]] for i in chosen]
end

# Ground truth

"""
Validity of `φ` with the Spartacus timeout: `nothing` on timeout. Same answer
of `sval` in src/utilities/spartacus.jl, which has no timeout.
"""
function svalid(φ; system::Symbol=:K, timeout::Int=60)
    r = ssat(¬(φ); timeout=timeout, system=system)
    return isnothing(r) ? nothing : !r
end

"""
Spartacus answers for every pair: satisfiability of φ1, equivalence and
entailment of (φ1, φ2). `nothing` marks a timeout. Calls run in parallel: each
one is an independent process with its own temporary file.
"""
function spartacus_ground_truth(pairs, system::Symbol; timeout::Int=60)
    n = length(pairs)
    sat = Vector{Union{Nothing,Bool}}(undef, n)
    eqv = Vector{Union{Nothing,Bool}}(undef, n)
    ent = Vector{Union{Nothing,Bool}}(undef, n)

    done = Atomic{Int}(0)
    step = max(1, n ÷ 20)

    @threads :greedy for i in 1:n
        φ1, φ2 = pairs[i]
        sat[i] = ssat(φ1; timeout=timeout, system=system)
        eqv[i] = svalid(∧(→(φ1, φ2), →(φ2, φ1)); system=system, timeout=timeout)
        ent[i] = svalid(→(φ1, φ2); system=system, timeout=timeout)

        c = atomic_add!(done, 1) + 1
        if c % step == 0
            println("  Spartacus: $(c)/$(n) pairs")
            flush(stdout)
        end
    end

    return sat, eqv, ent
end

"""
Load the ground truth checkpoint at `path` if it was computed on exactly these
formulae; otherwise compute it and write the checkpoint.
"""
function cached_ground_truth(path, pairs, system; timeout=60)
    fingerprint = [(syntaxstring(φ1), syntaxstring(φ2)) for (φ1, φ2) in pairs]

    if isfile(path)
        cache = deserialize(path)
        if cache["fingerprint"] == fingerprint && cache["system"] == system
            println("Loaded the Spartacus ground truth from $(path)")
            return cache["sat"], cache["eqv"], cache["ent"]
        end
        error(
            "The ground truth checkpoint $(path) was computed on different " *
            "formulae or for a different system; move it away to recompute.",
        )
    end

    sat, eqv, ent = spartacus_ground_truth(pairs, system; timeout=timeout)

    mkpath(dirname(path))
    _tmp = path * ".partial"
    serialize(
        _tmp,
        Dict{String,Any}(
            "system" => system,
            "fingerprint" => fingerprint,
            "sat" => sat,
            "eqv" => eqv,
            "ent" => ent,
        ),
    )
    mv(_tmp, path; force=true)
    println("Saved the Spartacus ground truth to $(path)")

    return sat, eqv, ent
end

"""
    spartacus_ground_truth_timed(pairs, system; timeout=60)

The answers of `spartacus_ground_truth` (satisfiability of φ1, equivalence
and entailment of (φ1, φ2), `nothing` on timeout) together with the cost of
each of the three Spartacus calls: `internal` (Spartacus's own clock, 1 ms
resolution) and `wall` (the whole call, program start-up included), as
3 x n matrices (rows: satisfiability, equivalence, entailment). Equivalence and
entailment are validity checks, decided as the unsatisfiability of
¬(φ1 ↔ φ2) and ¬(φ1 → φ2).
"""
function spartacus_ground_truth_timed(pairs, system::Symbol; timeout::Int=60)
    n = length(pairs)
    sat = Vector{Union{Nothing,Bool}}(undef, n)
    eqv = Vector{Union{Nothing,Bool}}(undef, n)
    ent = Vector{Union{Nothing,Bool}}(undef, n)
    internal = zeros(3, n)
    wall = zeros(3, n)
    done = Atomic{Int}(0)
    step = max(1, n ÷ 20)
    valid(r) = isnothing(r) ? nothing : !r
    @threads :greedy for i in 1:n
        φ1, φ2 = pairs[i]
        r1 = spartacus_stats(φ1; system, timeout)
        r2 = spartacus_stats(¬(∧(→(φ1, φ2), →(φ2, φ1))); system, timeout)
        r3 = spartacus_stats(¬(→(φ1, φ2)); system, timeout)
        sat[i] = r1.answer
        eqv[i] = valid(r2.answer)
        ent[i] = valid(r3.answer)
        for (k, r) in enumerate((r1, r2, r3))
            internal[k, i] = isnothing(r.answer) ? Float64(timeout) : r.internal
            wall[k, i] = r.wall
        end
        c = atomic_add!(done, 1) + 1
        if c % step == 0
            println("  Spartacus: $(c)/$(n) pairs")
            flush(stdout)
        end
    end
    return (; sat, eqv, ent, internal, wall)
end

"""
Load the timed ground truth checkpoint at `path` if it was computed on exactly
these formulae for this system; otherwise compute it and write the checkpoint.

The checkpoint identifies the formulae by one hash per pair (3-CNF formulae of
modal depth 3 are tens of kilobytes each, so storing the formulae themselves
made checkpoints of hundreds of megabytes); checkpoints written with the full
formula strings are still recognised. A checkpoint that cannot be read is
renamed to `<path>.unreadable` with a warning, and the ground truth is
computed again.
"""
function cached_ground_truth_timed(path, pairs, system; timeout=60)
    pairhash((s1, s2)) = hash(s2, hash(s1))
    fingerprint = [pairhash((syntaxstring(φ1), syntaxstring(φ2))) for (φ1, φ2) in pairs]
    if isfile(path)
        cache = try
            deserialize(path)
        catch e
            @warn "the ground truth checkpoint $(path) cannot be read; it is moved to $(path).unreadable and recomputed" exception = e
            mv(path, path * ".unreadable"; force=true)
            nothing
        end
        if !isnothing(cache)
            stored = cache["fingerprint"]
            stored = eltype(stored) <: Tuple ? [pairhash(x) for x in stored] : stored
            if stored == fingerprint && cache["system"] == system
                println("Loaded the timed Spartacus ground truth from $(path)")
                return cache["gt"]
            end
            error("The ground truth checkpoint $(path) was computed on different formulae or for a " *
                  "different system; move it away to recompute.")
        end
    end
    gt = spartacus_ground_truth_timed(pairs, system; timeout=timeout)
    mkpath(dirname(path))
    serialize(path * ".partial", Dict{String,Any}("system" => system, "fingerprint" => fingerprint, "gt" => gt))
    mv(path * ".partial", path; force=true)
    println("Saved the timed Spartacus ground truth to $(path)")
    return gt
end

# Errors

"""
Per-pair errors of the base whose truth values are the first `n` columns of
`T1` (on φ1) and `T2` (on φ2). Return three boolean vectors (sat, eqv, ent);
pairs on which Spartacus timed out are never counted as errors.
"""
function base_errors(T1, T2, n, sat, eqv, ent)
    npairs = size(T1, 1)
    err_sat = falses(npairs)
    err_eqv = falses(npairs)
    err_ent = falses(npairs)

    @inbounds for i in 1:npairs
        model_sat = false
        model_eqv = true
        model_ent = true
        for j in 1:n
            a, b = T1[i, j], T2[i, j]
            model_sat |= a
            model_eqv &= a == b
            model_ent &= !a | b
        end

        err_sat[i] = sat[i] === true && !model_sat
        err_eqv[i] = eqv[i] === false && model_eqv
        err_ent[i] = ent[i] === false && model_ent
    end

    return err_sat, err_eqv, err_ent
end

"""
Two-sided exact McNemar test on paired errors: p-value of the null hypothesis
that the two bases make mistakes equally often, given the discordant pairs.
"""
function mcnemar_exact(errA::AbstractVector{Bool}, errB::AbstractVector{Bool})
    b = count(errA .& .!errB)
    c = count(.!errA .& errB)
    k, m = min(b, c), b + c
    m == 0 && return 1.0

    # log(i!) for i = 0, ..., m
    logfact = vcat(0.0, cumsum(log.(1:m)))
    logbinom(i) = logfact[m + 1] - logfact[i + 1] - logfact[m - i + 1]
    tail = sum(exp(logbinom(i) - m * log(2)) for i in 0:k)

    return min(1.0, 2 * tail)
end

# Driver code

function table_main()
    settings = parse_table_commandline()

    ROOT_WORLD = SoleLogics.World(1)
    AP = SoleLogics.Atom.(["p", "q", "r", "s", "t"])
    connectives = Vector{Connective}([∧, ∨, →, ¬, ◊, □])
    aot = vcat(AP, [⊤, ⊥])
    aotpicker =
        (rng) -> StatsBase.sample(rng, aot, StatsBase.uweights(length(aot)))

    # the pool base, its matrix and the parameters it was generated with
    base_path = settings["base"]
    occursin("pool_emb_", basename(base_path)) ||
        error("--base must be a pool_emb_*.jls file")
    matrix_path = joinpath(
        dirname(base_path), replace(basename(base_path), "pool_emb_" => "pool_matrix_")
    )
    stats_path = joinpath(
        dirname(base_path), replace(basename(base_path), "pool_emb_" => "pool_stats_")
    )

    Eb = deserialize(base_path)
    Ab = deserialize(matrix_path)
    pool_settings = deserialize(stats_path)["settings"]
    system = pool_settings["system"]
    pool_worlds = pool_settings["worlds"]

    sizes = sort(settings["sizes"])
    nmax = maximum(sizes)
    if nmax > length(Eb)
        println("Note: the base has only $(length(Eb)) models; sizes above it " *
                "are skipped for the base and kept for the random scenario.")
    end

    randmaxworlds =
        settings["randmaxworlds"] == -1 ? pool_worlds : settings["randmaxworlds"]
    nformulae = settings["nformulae"]
    randreps = settings["randreps"]
    SEED = settings["rng"]

    println("System $(system); base of $(length(Eb)) models (worlds <= " *
            "$(pool_worlds)); random models with worlds <= $(randmaxworlds); " *
            "$(nformulae) pairs; $(nthreads()) threads")
    if randmaxworlds != pool_worlds
        println("WARNING: random models and pool models have a different " *
                "maximum number of worlds, so the comparison is not like for like.")
    end

    # 1. formulae, exactly as in sat_equiv_ent_table.jl (exact height, sampled)
    rng = Xoshiro(SEED)
    pairs = [
        (
            randformula(
                rng, rand(rng, 1:settings["maxheight"]), AP, connectives;
                maxmodaldepth=settings["maxmodalheight"], mode=:exactheight,
                basecase=aotpicker,
            ),
            randformula(
                rng, rand(rng, 1:settings["maxheight"]), AP, connectives;
                maxmodaldepth=settings["maxmodalheight"], mode=:exactheight,
                basecase=aotpicker,
            ),
        ) for _ in 1:nformulae
    ]

    # 2. Spartacus ground truth, once per pair (checkpointed)
    gt_path = joinpath(
        settings["gtcachedir"],
        "gt_system_$(system)_exactheight_nformulae_$(nformulae)_H_$(settings["maxheight"])_" *
        "D_$(settings["maxmodalheight"])_rng_$(SEED).jls",
    )
    t_gt = @elapsed sat, eqv, ent = cached_ground_truth(
        gt_path, pairs, system; timeout=settings["timeout"]
    )
    ntimeouts = count(isnothing, sat)
    @printf("Ground truth ready in %.1fs (%d satisfiable, %d equivalent, %d entailing pairs; %d sat timeouts)\n",
            t_gt, count(==(true), sat), count(==(true), eqv),
            count(==(true), ent), ntimeouts)

    # 3. the models: pool base (ordered) and random bases (prefixes)
    nbase = min(nmax, length(Eb))
    order = if settings["select"] == :farthest
        farthest_first_order(column_similarities(Ab, Symbol(pool_settings["simmeasure"])), nbase)
    elseif settings["select"] == :first
        collect(1:nbase)
    else
        error("--select must be farthest or first")
    end

    deadend_models = SoleLogics.KripkeStructure[]
    if settings["deadends"] > 0
        deadend_models = pool_deadends(pool_settings, AP, ROOT_WORLD, settings["deadends"])
        order = filter(i -> !isoneworld(Eb[i], ROOT_WORLD), order)
    end
    base_models = Eb[order]

    random_models = [
        random_transformation_base_like_pool(
            Xoshiro(SEED + 1000 * rep), nmax, system, randmaxworlds, AP, ROOT_WORLD
        ) for rep in 1:randreps
    ]

    # 4. model check every formula on every model, once
    F1 = [p[1] for p in pairs]
    F2 = [p[2] for p in pairs]
    println("Model checking the formulae on the pool base and on " *
            "$(randreps) random bases...")
    t_check = @elapsed begin
        B1 = model_check_all(F1, base_models; ROOT_WORLD=ROOT_WORLD, verbose=false)
        B2 = model_check_all(F2, base_models; ROOT_WORLD=ROOT_WORLD, verbose=false)
        D1 = model_check_all(F1, deadend_models; ROOT_WORLD=ROOT_WORLD, verbose=false)
        D2 = model_check_all(F2, deadend_models; ROOT_WORLD=ROOT_WORLD, verbose=false)
        R1 = [model_check_all(F1, E; ROOT_WORLD=ROOT_WORLD, verbose=false) for E in random_models]
        R2 = [model_check_all(F2, E; ROOT_WORLD=ROOT_WORLD, verbose=false) for E in random_models]
    end
    @printf("Model checked in %.1fs\n", t_check)

    # 5. errors, per size, problem and base
    PROBLEMS = ["Satisfiability", "Equivalence", "Entailment"]
    rows = []
    for n in sizes
        # dead-end models first (if any), then the pool models
        q = min(length(deadend_models), n ÷ 2)
        base_err = if n - q <= length(base_models)
            base_errors(
                hcat(D1[:, 1:q], B1[:, 1:(n - q)]),
                hcat(D2[:, 1:q], B2[:, 1:(n - q)]),
                n, sat, eqv, ent,
            )
        else
            nothing
        end
        rand_err = [base_errors(R1[r], R2[r], n, sat, eqv, ent) for r in 1:randreps]

        for (k, problem) in enumerate(PROBLEMS)
            pool_count = isnothing(base_err) ? missing : count(base_err[k])
            rand_counts = [count(e[k]) for e in rand_err]
            pvalues = isnothing(base_err) ? [missing] :
                [mcnemar_exact(base_err[k], e[k]) for e in rand_err]
            push!(rows, (; n, problem, pool_count, rand_counts, pvalues))
        end
    end

    # 6. print the table
    println()
    println("=" ^ 96)
    println("Errors in $(nformulae) trials, system $(system): pool base vs " *
            "$(randreps) random bases (R)")
    println("=" ^ 96)
    for problem in PROBLEMS
        println(problem)
        @printf("  %6s  %6s  %22s  %10s  %12s\n",
                "n", "pool", "R mean ± sd [min,max]", "reduction", "worst p")
        for r in rows
            r.problem == problem || continue
            rm_, rs_ = mean(r.rand_counts), randreps > 1 ? std(r.rand_counts) : 0.0
            rstr = @sprintf("%.1f ± %.1f [%d,%d]", rm_, rs_,
                            minimum(r.rand_counts), maximum(r.rand_counts))
            if ismissing(r.pool_count)
                @printf("  %6d  %6s  %22s  %10s  %12s\n", r.n, "-", rstr, "-", "-")
            else
                red = rm_ == 0 ? "-" : @sprintf("%.0f%%", 100 * (1 - r.pool_count / rm_))
                @printf("  %6d  %6d  %22s  %10s  %12.2e\n",
                        r.n, r.pool_count, rstr, red, maximum(r.pvalues))
            end
        end
    end
    println("reduction = 1 - pool / mean(R); worst p = largest exact McNemar " *
            "p-value among the random bases (small = the difference is not chance)")

    # 7. save
    resultname =
        "pool_vs_random_$(Dates.format(now(), "mm_dd_HH_MM_SS"))_" *
        "system_$(system)_nformulae_$(nformulae)_reps_$(randreps)_" *
        "select_$(settings["select"])_deadends_$(settings["deadends"])_" * replace(basename(base_path), ".jls" => "")
    mkpath(joinpath("data", "tables"))
    serialize(
        joinpath("data", "tables", resultname * ".jls"),
        Dict{String,Any}(
            "settings" => settings, "rows" => rows,
            "randmaxworlds" => randmaxworlds, "system" => system,
        ),
    )

    mkpath(joinpath("results", "tables"))
    open(joinpath("results", "tables", resultname * ".tex"), "w") do io
        println(io, "\\begin{tabular}{|c|cc|cc|cc|}")
        println(io, "\\hline")
        println(io, "\\multirow{2}{*}{\$n\$} & \\multicolumn{2}{c|}{Satisfiability} & " *
                    "\\multicolumn{2}{c|}{Equivalence} & \\multicolumn{2}{c|}{Entailment} \\\\")
        println(io, "\\cline{2-7} & Pool & \$R\$ & Pool & \$R\$ & Pool & \$R\$ \\\\")
        println(io, "\\hline")
        for n in sizes
            cells = [string(n)]
            for problem in PROBLEMS
                r = only(filter(x -> x.n == n && x.problem == problem, rows))
                push!(cells, ismissing(r.pool_count) ? "--" : string(r.pool_count))
                push!(cells, @sprintf("%.1f", mean(r.rand_counts)))
            end
            println(io, join(cells, " & ") * " \\\\ \\hline")
        end
        println(io, "\\end{tabular}")
    end
    println("Saved data/tables/$(resultname).jls and results/tables/$(resultname).tex")

    return nothing
end

"""
`n` random models drawn with the generator of the pool (and of
random_transformation_base.jl): worlds in 1:maxworlds, a random number of
edges, reachability from the root and the closures of `system`.
"""
function random_transformation_base_like_pool(rng, n, system, maxworlds, AP, ROOT_WORLD)
    new_model, _ = generators(rng, maxworlds, 1, 1, AP, system; ROOT_WORLD=ROOT_WORLD)
    return Vector{SoleLogics.KripkeStructure}([new_model() for _ in 1:n])
end

# run only when executed as a script, so that the pipeline can include this file
if abspath(PROGRAM_FILE) == @__FILE__
    table_main()
end
