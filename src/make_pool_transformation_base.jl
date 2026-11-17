# Usage:
# julia --project=. -t auto src/make_pool_transformation_base.jl --system K --pool 5000 --size 512 --simthreshold 0.8 --simmeasure cosine --rng 2291
#
# Pool-based alternative to src/make_transformation_base.jl.
# Instead of growing the base one formula/model at a time and retrying until the
# new row/column is far enough from the others, this script:
#   1. generates a big pool of random formulae and models (--pool, or
#      --poolformulae/--poolmodels separately);
#   2. model checks every formula on every model once, in parallel;
#   3. clusters the columns (models) with the similarity threshold graph and
#      isolates as many models as possible (a large independent set);
#   4. does the same for the rows (formulae), measured on the kept models;
#   5. alternates 3 and 4 until a whole round removes nothing, so that both
#      rows and columns are verified against the threshold at the same time;
#   6. optionally trims the result to an n x n matrix (--size) with
#      farthest-first selection, and re-verifies;
#   7. reports coverage statistics that go beyond "every pair is below the
#      threshold": how well the representatives cover the rest of the pool and
#      a fresh held-out sample (--holdout), rank, density, cluster sizes.

using ArgParse
using StatsBase
using Graphs
using Random
using LinearAlgebra
using Printf

using Serialization

using SoleLogics
using SoleReasoners

include(joinpath("utilities", "models.jl"))
include(joinpath("utilities", "similarities.jl"))
include(joinpath("utilities", "lazy_check.jl"))

function parse_commandline()
    settings = ArgParseSettings(;
        description="Generate a transformation base by filtering a random pool"
    )

    ArgParse.@add_arg_table settings begin
        "--worlds", "-N"
        help = "Maximum number of worlds in each Kripke model."
        arg_type = Int
        default = 30

        "--modaldepth", "-D"
        help = "Maximum modal depth of each formula."
        arg_type = Int
        default = 10

        "--height", "-H"
        help = "Maximum height of each formula."
        arg_type = Int
        default = 20

        "--pool", "-p"
        help = "Number of random formulae and of random models in the pool."
        arg_type = Int
        default = 5000

        "--poolformulae"
        help = "Number of random formulae in the pool; -1 means --pool."
        arg_type = Int
        default = -1

        "--poolmodels"
        help = "Number of random models in the pool; -1 means --pool."
        arg_type = Int
        default = -1

        "--size", "-n"
        help =
            "Target dimension n of the final n x n base; 0 keeps every " *
            "isolated formula and model (possibly a rectangular matrix)."
        arg_type = Int
        default = 0

        "--simthreshold", "-t"
        help = "Similarity threshold: two vectors with similarity >= t are redundant."
        arg_type = Float64
        default = 0.55

        "--simmeasure", "-s"
        help =
            "Similarity measure; value can be cosine, pmcosine, manhattan, " *
            "euclid, hamming, jaccard, sorensendice, bhattacharyya. " *
            "pmcosine is the absolute cosine on the +1/-1 encoding, so a " *
            "vector and its complement (e.g., a formula and its negation) " *
            "count as redundant."
        arg_type = Symbol
        default = :cosine

        "--formulaefirst"
        help =
            "Isolate formulae (rows) before models (columns) in every round; " *
            "by default models are isolated first."
        action = :store_true

        "--poolcache"
        help =
            "Save the model checked pool to a checkpoint the first time, and " *
            "reuse it in every later run with the same pool parameters " *
            "(--system, --worlds, --modaldepth, --height, pool sizes, --rng), " *
            "whatever the similarity measure, threshold or --size."
        action = :store_true

        "--poolcachedir"
        help = "Directory of the pool checkpoints written by --poolcache."
        arg_type = String
        default = joinpath("data", "pool_cache")

        "--maxrounds"
        help = "Maximum number of column/row isolation rounds."
        arg_type = Int
        default = 20

        "--holdout"
        help =
            "Number of fresh formulae and models, never seen by the selection, " *
            "used to measure how well the base covers unseen items; 0 disables it."
        arg_type = Int
        default = 500

        "--system", "-l"
        help = "Logical system; value can be K, T, S4, K4, B, D, D4, S5."
        arg_type = Symbol
        default = :K

        "--outdir"
        help = "Output directory for the serialized base and its statistics."
        arg_type = String
        default = joinpath("data", "transformation_base_pool")

        "--nosave"
        help = "Do not serialize anything (useful for benchmarking)."
        action = :store_true

        "--rng", "-r"
        help = "RNG Seed."
        arg_type = Int
        default = 1604
    end

    return parse_args(settings)
end

# Generation

"""
Return two closures, generating a random model and a random formula exactly as
[`create_adversarial_embedding`](@ref) in src/make_transformation_base.jl does.
"""
function generators(
    rng::AbstractRNG,
    N::Int,
    D::Int,
    H::Int,
    AP::Vector{<:Atom},
    system::Symbol;
    connectives=Vector{Connective}([∧, ∨, →, ¬, ◊, □]),
    ROOT_WORLD::SoleLogics.World{Int}=SoleLogics.World(1),
)
    aot = vcat(AP, [⊤, ⊥])
    aotpicker =
        (rng) -> StatsBase.sample(rng, aot, StatsBase.uweights(length(aot)))

    new_model =
        () -> begin
            _current_N = rand(rng, 1:N)
            _nedges_min = _current_N - 1
            _nedges_max = _current_N * (_current_N - 1)
            _nedges = rand(rng, _nedges_min:_nedges_max)

            randmodel(
                rng,
                _current_N,
                _nedges,
                AP,
                [⊤, ⊥],
                system;
                enforce_reachability=true,
                reachable_from=name(ROOT_WORLD),
            )
        end
    new_formula =
        () -> randformula(
            rng,
            rand(rng, 1:H),
            AP,
            connectives;
            maxmodaldepth=D,
            mode=:exactheight,
            basecase=aotpicker,
        )

    return new_model, new_formula
end

"""
Model check every formula in `F` on every model in `E` at `ROOT_WORLD`.

Return a `length(F) x length(E)` boolean matrix; rows are formulae, columns are
models. Rows are distributed across threads (start julia with `-t auto`).

The fastest checker in src/utilities/lazy_check.jl on this kind of pool is
`MemoLazyCheckAlgorithm` (it agrees with `LazyCheckAlgorithm` on every check).
"""
function model_check_all(
    F::Vector{<:SoleLogics.Formula},
    E::Vector{<:SoleLogics.KripkeStructure};
    ROOT_WORLD=SoleLogics.World(1),
    verbose::Bool=true,
)
    A = Matrix{Bool}(undef, length(F), length(E))
    done = Threads.Atomic{Int}(0)
    step = max(1, length(F) ÷ 20)

    Threads.@threads :dynamic for i in eachindex(F)
        φ = F[i]
        # subformula heights depend only on φ: memoize them once per row,
        # privately, so threads never contend on a shared dictionary
        heights = ThreadSafeDict{SyntaxTree,Int}()
        for j in eachindex(E)
            A[i, j] = check(
                MemoLazyCheckAlgorithm(), φ, E[j], ROOT_WORLD; heights=heights
            )
        end

        c = Threads.atomic_add!(done, 1) + 1
        if verbose && c % step == 0
            println("  model checked $(c)/$(length(F)) formulae")
            flush(stdout)
        end
    end

    return A
end

# Similarities

"""
Return the matrix of pairwise similarities between the columns of `X`.

`:cosine` and `:pmcosine` are computed through a Gram matrix (one matrix
product); every other measure falls back to the pairwise functions of
src/utilities/similarities.jl, distributed across threads.
"""
function column_similarities(X::AbstractMatrix{Bool}, σ_id::Symbol)
    m = size(X, 2)

    if σ_id == :cosine
        # Float32 is exact here: every entry is an integer count <= size(X, 1)
        Y = Float32.(X)
        G = Float64.(Y' * Y)
        ones_count = diag(G)
        S = similar(G)

        @inbounds for j in 1:m, i in 1:m
            if ones_count[i] == 0 || ones_count[j] == 0
                # same edge case of cosine_similarity
                S[i, j] = (ones_count[i] == 0 && ones_count[j] == 0) ? 1.0 : 0.0
            else
                S[i, j] = G[i, j] / sqrt(ones_count[i] * ones_count[j])
            end
        end
        return S

    elseif σ_id == :pmcosine
        Y = 2 .* Float32.(X) .- 1
        return Float64.(abs.(Y' * Y)) ./ max(1, size(X, 1))

    else
        σ = similarity(Val(σ_id))
        cols = [Vector{Bool}(X[:, j]) for j in 1:m]
        S = ones(Float64, m, m)

        Threads.@threads :dynamic for j in 1:m
            for i in 1:(j - 1)
                s = σ(cols[i], cols[j])
                S[i, j] = s
                S[j, i] = s
            end
        end
        return S
    end
end

row_similarities(X::AbstractMatrix{Bool}, σ_id::Symbol) =
    column_similarities(permutedims(X), σ_id)

"""
Largest off-diagonal entry of a square similarity matrix (`-Inf` if it is 1x1).
"""
function max_offdiagonal(S::AbstractMatrix{<:Real})
    m = size(S, 1)
    best = -Inf
    @inbounds for j in 1:m, i in 1:m
        if i != j && S[i, j] > best
            best = S[i, j]
        end
    end
    return best
end

# Selection

"""
Greedy minimum-degree independent set in the threshold graph of `S`, where two
items are adjacent when their similarity is `>= σ_threshold`.

Repeatedly keep the alive item with the fewest alive neighbours, then discard
all of its neighbours. The result is maximal: every discarded item was
redundant with at least one kept item. Ties are broken by the lowest index, so
the selection is deterministic.

Return the sorted indices of the kept items.
"""
function isolate(S::AbstractMatrix{<:Real}, σ_threshold::Real)
    m = size(S, 1)
    adj = falses(m, m)
    @inbounds for j in 1:m, i in 1:m
        adj[i, j] = i != j && S[i, j] >= σ_threshold
    end

    deg = vec(sum(adj; dims=1))
    alive = trues(m)
    kept = Int[]

    while any(alive)
        best = 0
        bestdeg = typemax(Int)
        for v in 1:m
            if alive[v] && deg[v] < bestdeg
                best = v
                bestdeg = deg[v]
            end
        end

        push!(kept, best)
        removed = [best; [u for u in 1:m if alive[u] && adj[u, best]]]
        for u in removed
            alive[u] = false
        end
        for u in removed, w in 1:m
            if alive[w] && adj[w, u]
                deg[w] -= 1
            end
        end
    end

    return sort(kept)
end

"""
Farthest-first selection of `n` items from the similarity matrix `S`: start from
the item with the lowest mean similarity, then repeatedly add the item whose
highest similarity to the already chosen ones is the lowest.

Return the sorted indices of the chosen items.
"""
function farthest_first(S::AbstractMatrix{<:Real}, n::Int)
    m = size(S, 1)
    n >= m && return collect(1:m)

    start = argmin(vec(sum(S; dims=2)))
    chosen = [start]
    picked = falses(m)
    picked[start] = true
    maxsim = S[:, start]

    while length(chosen) < n
        best = 0
        bestval = Inf
        for v in 1:m
            if !picked[v] && maxsim[v] < bestval
                best = v
                bestval = maxsim[v]
            end
        end

        push!(chosen, best)
        picked[best] = true
        maxsim .= max.(maxsim, view(S, :, best))
    end

    return sort(chosen)
end

"""
Alternate column (model) isolation and row (formula) isolation on `A[rows, cols]`
(rows first when `formulae_first` is true) until a whole round removes nothing, or `maxrounds` is reached.

Return the kept rows, the kept columns and whether the final matrix is verified,
i.e., no pair of rows and no pair of columns reaches `σ_threshold`.
"""
function alternate_isolation(
    A::AbstractMatrix{Bool},
    rows::Vector{Int},
    cols::Vector{Int},
    σ_id::Symbol,
    σ_threshold::Float64;
    maxrounds::Int=20,
    formulae_first::Bool=false,
    label::String="",
)
    for round in 1:maxrounds
        if formulae_first
            Sr = row_similarities(view(A, rows, cols), σ_id)
            newrows = rows[isolate(Sr, σ_threshold)]

            Sc = column_similarities(view(A, newrows, cols), σ_id)
            newcols = cols[isolate(Sc, σ_threshold)]
        else
            Sc = column_similarities(view(A, rows, cols), σ_id)
            newcols = cols[isolate(Sc, σ_threshold)]

            Sr = row_similarities(view(A, rows, newcols), σ_id)
            newrows = rows[isolate(Sr, σ_threshold)]
        end

        @printf(
            "  %sround %d: models %d -> %d, formulae %d -> %d\n",
            label,
            round,
            length(cols),
            length(newcols),
            length(rows),
            length(newrows)
        )
        flush(stdout)

        stable = newcols == cols && newrows == rows
        rows, cols = newrows, newcols
        stable && return rows, cols, true
    end

    println("  $(label)stopped after $(maxrounds) rounds without converging")
    return rows, cols, false
end

# Statistics

function quantile_string(v::AbstractVector{<:Real})
    isempty(v) && return "(none)"
    q = quantile(v, [0.0, 0.05, 0.5, 0.95, 1.0])
    return @sprintf(
        "min %.3f  p5 %.3f  median %.3f  p95 %.3f  max %.3f",
        q[1], q[2], q[3], q[4], q[5]
    )
end

"""
Coverage statistics for one axis of the base.

`X` has one column per candidate item (all the pool items of this axis),
measured on the kept items of the other axis; `kept` are the indices of the
representatives among those columns. `holdout`, if not empty, has one column
per fresh item, measured on the same kept items of the other axis.
"""
function axis_report(
    axisname::String,
    X::AbstractMatrix{Bool},
    kept::Vector{Int},
    holdout::AbstractMatrix{Bool},
    σ_id::Symbol,
    σ_threshold::Float64,
)
    m = size(X, 2)
    S = column_similarities(X, σ_id)
    Skept = S[kept, kept]

    others = setdiff(1:m, kept)
    nearest_other = [maximum(view(S, j, kept)) for j in others]
    cluster_of = [kept[argmax(view(S, j, kept))] for j in 1:m]
    cluster_sizes = sort(collect(values(countmap(cluster_of))); rev=true)

    Xkept = X[:, kept]
    density = vec(mean(Xkept; dims=1))
    offdiag = [Skept[i, j] for j in 1:length(kept) for i in 1:length(kept) if i != j]

    stats = Dict{String,Any}(
        "kept" => length(kept),
        "pool" => m,
        "max_similarity_between_kept" => max_offdiagonal(Skept),
        "mean_similarity_between_kept" => isempty(offdiag) ? NaN : mean(offdiag),
        "distinct_kept_vectors" => length(unique(eachcol(Xkept))),
        "rank" => rank(Float64.(Xkept)),
        "nearest_kept_similarity_discarded" => nearest_other,
        "absorbed_fraction_discarded" =>
            isempty(nearest_other) ? NaN : mean(nearest_other .>= σ_threshold),
        "cluster_sizes" => cluster_sizes,
        "density" => density,
    )

    println("$(axisname):")
    @printf("  kept %d of %d pool items\n", length(kept), m)
    @printf(
        "  similarity between kept items: max %.3f, mean %.3f (threshold %.3f)\n",
        stats["max_similarity_between_kept"],
        stats["mean_similarity_between_kept"],
        σ_threshold
    )
    @printf(
        "  distinct kept vectors: %d, rank of the kept vectors: %d\n",
        stats["distinct_kept_vectors"],
        stats["rank"]
    )
    println("  fraction of ones per kept vector: ", quantile_string(density))
    println(
        "  discarded pool items, similarity to nearest representative: ",
        quantile_string(nearest_other),
    )
    @printf(
        "  discarded pool items within the threshold of a representative: %.1f%%\n",
        100 * stats["absorbed_fraction_discarded"]
    )
    @printf(
        "  clusters: %d, largest %d, singletons %d\n",
        length(cluster_sizes),
        isempty(cluster_sizes) ? 0 : first(cluster_sizes),
        count(==(1), cluster_sizes)
    )

    if size(holdout, 2) > 0
        # similarities of every held-out item against the representatives
        Sh = column_similarities(hcat(Xkept, holdout), σ_id)
        nk = length(kept)
        nearest_holdout = [
            maximum(view(Sh, nk + j, 1:nk)) for j in 1:size(holdout, 2)
        ]
        stats["nearest_kept_similarity_holdout"] = nearest_holdout
        stats["absorbed_fraction_holdout"] = mean(nearest_holdout .>= σ_threshold)
        kept_vectors = Set(Vector{Bool}.(eachcol(Xkept)))
        stats["new_vectors_holdout"] = count(
            v -> !(Vector{Bool}(v) in kept_vectors), eachcol(holdout)
        )

        println(
            "  held-out items, similarity to nearest representative: ",
            quantile_string(nearest_holdout),
        )
        @printf(
            "  held-out items within the threshold of a representative: %.1f%%\n",
            100 * stats["absorbed_fraction_holdout"]
        )
        @printf(
            "  held-out items with a vector equal to no representative: %d of %d\n",
            stats["new_vectors_holdout"],
            size(holdout, 2)
        )
    end

    return stats
end

# Pool checkpoint

"""
Return the pool parameters a checkpoint depends on; two runs can share the
same model checked pool if and only if these are equal.
"""
function pool_key(settings, P, M, AP)
    return Dict{String,Any}(
        "system" => settings["system"],
        "worlds" => settings["worlds"],
        "modaldepth" => settings["modaldepth"],
        "height" => settings["height"],
        "poolformulae" => P,
        "poolmodels" => M,
        "rng" => settings["rng"],
        "atoms" => string.(AP),
    )
end

function pool_cache_path(dir, key)
    _name = join(
        [
            "pool_cache",
            "system_$(key["system"])",
            "pool_$(key["poolformulae"])x$(key["poolmodels"])",
            "N_$(key["worlds"])",
            "D_$(key["modaldepth"])",
            "H_$(key["height"])",
            "rng_$(key["rng"])",
        ],
        "_",
    )
    return joinpath(dir, _name * ".jls")
end

"""
Load the checkpoint at `path`; return `nothing` if it does not exist, and
throw if it was written for different pool parameters.
"""
function load_pool_cache(path, key)
    isfile(path) || return nothing

    cache = deserialize(path)
    if cache["key"] != key
        error(
            "The pool checkpoint $(path) was written for different pool " *
            "parameters:\n  stored: $(cache["key"])\n  wanted: $(key)",
        )
    end
    return cache["E"], cache["F"], cache["A"]
end

"""
Write the checkpoint to a temporary file first, so that an interrupted run
never leaves a truncated checkpoint behind.
"""
function save_pool_cache(path, key, E, F, A)
    mkpath(dirname(path))
    _tmp = path * ".partial"
    serialize(_tmp, Dict{String,Any}("key" => key, "E" => E, "F" => F, "A" => A))
    mv(_tmp, path; force=true)
    return println("Saved the model checked pool to $(path)")
end

# Driver code

function main()
    settings = parse_commandline()

    ROOT_WORLD = SoleLogics.World(1)
    AP = SoleLogics.Atom.(["p", "q", "r", "s", "t"])

    N = settings["worlds"]
    D = settings["modaldepth"]
    H = settings["height"]
    P = settings["poolformulae"] == -1 ? settings["pool"] : settings["poolformulae"]
    M = settings["poolmodels"] == -1 ? settings["pool"] : settings["poolmodels"]
    n = settings["size"]
    σ_threshold = settings["simthreshold"]
    σ_id = settings["simmeasure"]
    maxrounds = settings["maxrounds"]
    formulae_first = settings["formulaefirst"]
    nholdout = settings["holdout"]
    system = settings["system"]

    # fail early on an unknown measure
    σ_id in (:cosine, :pmcosine) || similarity(Val(σ_id))

    rng = Xoshiro(settings["rng"])
    new_model, new_formula = generators(
        rng, N, D, H, AP, system; ROOT_WORLD=ROOT_WORLD
    )
    # held-out items come from their own stream, so they are the same whether
    # the pool is generated now or loaded from a checkpoint
    holdout_rng = Xoshiro(settings["rng"] + 7_919)
    new_holdout_model, new_holdout_formula = generators(
        holdout_rng, N, D, H, AP, system; ROOT_WORLD=ROOT_WORLD
    )

    println("System $(system), pool of $(P) formulae and $(M) models, " *
            "$(settings["simmeasure"]) >= $(σ_threshold) is redundant, " *
            "$(Threads.nthreads()) threads")
    timings = Dict{String,Float64}()

    key = pool_key(settings, P, M, AP)
    cache_path = pool_cache_path(settings["poolcachedir"], key)
    cached = settings["poolcache"] ? load_pool_cache(cache_path, key) : nothing

    if !isnothing(cached)
        timings["generate"] = 0.0
        timings["check"] = @elapsed E, F, A = cached
        @printf("Loaded the model checked pool from %s in %.1fs\n",
                cache_path, timings["check"])
    else
        # 1. pool generation (sequential, so that the seed fixes the pool)
        E = Vector{SoleLogics.KripkeStructure}(undef, M)
        F = Vector{SoleLogics.Formula}(undef, P)
        timings["generate"] = @elapsed begin
            for j in 1:M
                E[j] = new_model()
            end
            for i in 1:P
                F[i] = new_formula()
            end
        end
        @printf("Generated the pool in %.1fs\n", timings["generate"])

        # 2. model check everything once
        println("Model checking $(P) x $(M) = $(P * M) pairs...")
        timings["check"] = @elapsed A = model_check_all(F, E; ROOT_WORLD=ROOT_WORLD)
        @printf("Model checked the pool in %.1fs\n", timings["check"])

        # checkpoint right away, before anything else can fail
        settings["poolcache"] && save_pool_cache(cache_path, key, E, F, A)
    end
    @printf(
        "Pool: %d distinct formula rows, %d distinct model columns, %.1f%% ones\n",
        length(unique(eachrow(A))),
        length(unique(eachcol(A))),
        100 * mean(A)
    )

    # 3-5. isolate models, then formulae, until both are verified
    println("Isolating models and formulae...")
    timings["isolate"] = @elapsed begin
        rows, cols, verified = alternate_isolation(
            A, collect(1:P), collect(1:M), σ_id, σ_threshold;
            maxrounds=maxrounds, formulae_first=formulae_first,
        )
    end
    @printf(
        "Isolated %d formulae x %d models in %.1fs (%s)\n",
        length(rows),
        length(cols),
        timings["isolate"],
        verified ? "verified" : "NOT verified"
    )

    # 6. trim to n x n
    timings["trim"] = 0.0
    if n > 0
        if length(rows) < n || length(cols) < n
            println("Shortfall: cannot reach $(n) x $(n) from this pool; " *
                    "keeping the whole $(length(rows)) x $(length(cols)) matrix " *
                    "(try a bigger --pool or a higher --simthreshold)")
        else
            println("Trimming to $(n) x $(n)...")
            timings["trim"] = @elapsed begin
                Sc = column_similarities(view(A, rows, cols), σ_id)
                cols = cols[farthest_first(Sc, n)]
                Sr = row_similarities(view(A, rows, cols), σ_id)
                rows = rows[farthest_first(Sr, n)]

                # trimming one axis changes the similarities on the other one
                rows, cols, verified = alternate_isolation(
                    A, rows, cols, σ_id, σ_threshold;
                    maxrounds=maxrounds, formulae_first=formulae_first,
                    label="trim ",
                )
            end
            if length(rows) < n || length(cols) < n
                println("Shortfall after trimming: $(length(rows)) x " *
                        "$(length(cols)) instead of $(n) x $(n)")
            end
        end
    end

    println()
    println("=" ^ 72)
    @printf(
        "FINAL MATRIX: %d formulae x %d models (%s)\n",
        length(rows),
        length(cols),
        verified ? "verified against the threshold" : "NOT verified"
    )
    println("=" ^ 72)

    # 7. coverage statistics, on the pool and on fresh held-out items
    timings["report"] = @elapsed begin
        Eh = [new_holdout_model() for _ in 1:nholdout]
        Fh = [new_holdout_formula() for _ in 1:nholdout]
        holdout_models = model_check_all(F[rows], Eh; ROOT_WORLD=ROOT_WORLD, verbose=false)
        holdout_formulae = model_check_all(Fh, E[cols]; ROOT_WORLD=ROOT_WORLD, verbose=false)

        model_stats = axis_report(
            "Models (columns)", A[rows, :], cols, holdout_models, σ_id, σ_threshold
        )
        formula_stats = axis_report(
            "Formulae (rows)",
            permutedims(A[:, cols]),
            rows,
            permutedims(holdout_formulae),
            σ_id,
            σ_threshold,
        )
    end

    timings["total"] = sum(values(timings))
    println()
    @printf(
        "TIMING generate=%.1fs check=%.1fs isolate=%.1fs trim=%.1fs report=%.1fs total=%.1fs\n",
        timings["generate"],
        timings["check"],
        timings["isolate"],
        timings["trim"],
        timings["report"],
        timings["total"]
    )

    if !settings["nosave"]
        outdir = settings["outdir"]
        mkpath(outdir)
        _name = join(
            [
                "system_$(system)",
                "pool_$(P)x$(M)",
                "n_$(length(rows))x$(length(cols))",
                "smeasure_$(settings["simmeasure"])",
                "sthreshold_$(Int(round(σ_threshold*1000)))",
                "rng_$(settings["rng"])",
            ],
            "_",
        )
        for (prefix, obj) in [
            ("pool_emb_", E[cols]),
            ("pool_form_", F[rows]),
            ("pool_matrix_", A[rows, cols]),
            (
                "pool_stats_",
                Dict(
                    "settings" => settings,
                    "timings" => timings,
                    "verified" => verified,
                    # indices of the kept formulae (rows) and models (cols)
                    # within the model checked pool
                    "rows" => rows,
                    "cols" => cols,
                    "models" => model_stats,
                    "formulae" => formula_stats,
                ),
            ),
        ]
            _fpath = joinpath(outdir, prefix * _name * ".jls")
            println("Serializing: $(_fpath)")
            serialize(_fpath, obj)
        end
    end

    return nothing
end

# run only when executed as a script, so that other scripts can include this
# file and reuse its functions
if abspath(PROGRAM_FILE) == @__FILE__
    main()
end
