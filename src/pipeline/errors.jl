# Pipeline stage: errors of the pool bases of one system, against Spartacus,
# for every sigma, dead-end variant and size, together with the random
# baseline (--randreps independent random bases) and exact McNemar tests.
#
# Spartacus is called once per pair (checkpointed in --gtcachedir), and every
# model is model checked once, whatever the number of sigmas and sizes.
#
# julia --project=. -t auto src/pipeline/errors.jl --system K --bases b1.jls b2.jls --sigmas 0.6 0.8 --sizes 8 64 --deadends 0 32 --out errors_K.jls

include(joinpath(@__DIR__, "common.jl"))

function parse_errors_commandline()
    s = ArgParseSettings(; description="Errors of pool bases vs random bases")
    @add_arg_table s begin
        "--system"
        arg_type = Symbol
        required = true
        "--bases"
        help = "pool_emb_*.jls files of this system, one per sigma."
        arg_type = String
        nargs = '+'
        required = true
        "--sigmas"
        help = "The sigma of each file in --bases (same order)."
        arg_type = Float64
        nargs = '+'
        required = true
        "--sizes"
        arg_type = Int
        nargs = '+'
        default = [8, 16, 32, 64, 128, 256, 512, 1024]
        "--deadends"
        help = "Dead-end variants to evaluate (0 = pure pool base)."
        arg_type = Int
        nargs = '+'
        default = [0, 32]
        "--randreps"
        arg_type = Int
        default = 5
        "--randmaxworlds"
        help = "-1 = the same maximum number of worlds of the pool."
        arg_type = Int
        default = -1
        "--nformulae"
        arg_type = Int
        default = 10000
        "--maxheight"
        arg_type = Int
        default = 20
        "--maxmodalheight"
        arg_type = Int
        default = 10
        "--timeout"
        help = "Spartacus timeout (seconds) per call; timed out pairs are not counted."
        arg_type = Int
        default = 60
        "--gtcachedir"
        arg_type = String
        default = joinpath("data", "ground_truth")
        "--rng"
        arg_type = Int
        default = 3029
        "--out"
        arg_type = String
        required = true
    end
    return parse_args(s)
end

function errors_main()
    a = parse_errors_commandline()
    system = a["system"]
    length(a["bases"]) == length(a["sigmas"]) ||
        error("--bases and --sigmas must have the same length")
    sizes = sort(a["sizes"])
    nmax = maximum(sizes)
    nformulae = a["nformulae"]
    randreps = a["randreps"]
    seed = a["rng"]

    println("[$(timestamp())] errors for system $(system), $(nthreads()) threads")

    # bases (they all come from the same model checked pool)
    first_base = load_pool_base(a["bases"][1])
    first_base.settings["system"] == system ||
        error("$(a["bases"][1]) is a base for $(first_base.settings["system"]), not $(system)")
    bases = [first_base; [load_pool_base(f; pool_models=first_base.E) for f in a["bases"][2:end]]]
    for (f, b) in zip(a["bases"], bases)
        b.settings["system"] == system || error("$(f) is not a base for $(system)")
        b.settings["rng"] == first_base.settings["rng"] &&
            b.settings["pool"] == first_base.settings["pool"] ||
            error("$(f) comes from a different pool than $(a["bases"][1])")
    end
    E = first_base.E
    randmaxworlds = a["randmaxworlds"] == -1 ? first_base.settings["worlds"] : a["randmaxworlds"]

    # formulae and Spartacus ground truth
    rng = Xoshiro(seed)
    pairs = [
        (pipe_formula(rng, a["maxheight"], a["maxmodalheight"]),
         pipe_formula(rng, a["maxheight"], a["maxmodalheight"])) for _ in 1:nformulae
    ]
    gt_path = joinpath(
        a["gtcachedir"],
        "gt_system_$(system)_exactheight_nformulae_$(nformulae)_H_$(a["maxheight"])_" *
        "D_$(a["maxmodalheight"])_rng_$(seed).jls",
    )
    t_gt = @elapsed sat, eqv, ent = cached_ground_truth(
        gt_path, pairs, system; timeout=a["timeout"]
    )
    timeouts = Dict(
        "Satisfiability" => count(isnothing, sat),
        "Equivalence" => count(isnothing, eqv),
        "Entailment" => count(isnothing, ent),
    )
    @printf("[%s] ground truth in %.1fs: %d sat, %d eqv, %d ent; timeouts %s\n",
            timestamp(), t_gt, count(==(true), sat), count(==(true), eqv),
            count(==(true), ent), timeouts)

    # which pool models are needed, for every base and variant
    selections = Dict(
        (σ, K) => base_selection(b, nmax, K) for (σ, b) in zip(a["sigmas"], bases)
        for K in a["deadends"]
    )
    needed = Int[]
    for sel in values(selections), n in sizes
        idx = models_at(sel, n)
        isnothing(idx) || append!(needed, idx)
    end
    needed = sort(unique(needed))
    column_of = Dict(i => j for (j, i) in enumerate(needed))

    F1 = [p[1] for p in pairs]
    F2 = [p[2] for p in pairs]
    println("[$(timestamp())] model checking $(length(F1)) pairs on $(length(needed)) " *
            "pool models and $(randreps) random bases of $(nmax) models")
    t_check = @elapsed begin
        T1 = model_check_all(F1, E[needed]; ROOT_WORLD=PIPE_ROOT, verbose=false)
        T2 = model_check_all(F2, E[needed]; ROOT_WORLD=PIPE_ROOT, verbose=false)
        random_models = [
            random_transformation_base_like_pool(
                Xoshiro(seed + 1000 * r), nmax, system, randmaxworlds, PIPE_AP, PIPE_ROOT
            ) for r in 1:randreps
        ]
        R1 = [model_check_all(F1, M; ROOT_WORLD=PIPE_ROOT, verbose=false) for M in random_models]
        R2 = [model_check_all(F2, M; ROOT_WORLD=PIPE_ROOT, verbose=false) for M in random_models]
    end
    @printf("[%s] model checked in %.1fs\n", timestamp(), t_check)

    # errors
    PROBLEMS = ["Satisfiability", "Equivalence", "Entailment"]
    random_errors = Dict(
        n => [base_errors(R1[r], R2[r], n, sat, eqv, ent) for r in 1:randreps] for n in sizes
    )
    rows = []
    for (σ, b) in zip(a["sigmas"], bases), K in a["deadends"], n in sizes
        idx = models_at(selections[(σ, K)], n)
        cols = isnothing(idx) ? nothing : [column_of[i] for i in idx]
        perr = isnothing(cols) ? nothing :
            base_errors(T1[:, cols], T2[:, cols], n, sat, eqv, ent)

        for (k, problem) in enumerate(PROBLEMS)
            push!(rows, (;
                system, sigma=σ, deadends=K, n, problem,
                pool=isnothing(perr) ? missing : count(perr[k]),
                random=[count(e[k]) for e in random_errors[n]],
                pvalues=isnothing(perr) ? Float64[] :
                    [mcnemar_exact(perr[k], e[k]) for e in random_errors[n]],
                base_formulae=length(b.rows),
                base_models=length(b.cols),
            ))
        end
    end

    mkpath(dirname(a["out"]))
    serialize(
        a["out"],
        Dict{String,Any}(
            "settings" => a,
            "system" => system,
            "rows" => rows,
            "timeouts" => timeouts,
            "randmaxworlds" => randmaxworlds,
            "pool_settings" => first_base.settings,
            "timings" => Dict("ground_truth" => t_gt, "model_checking" => t_check),
        ),
    )
    println("[$(timestamp())] saved $(a["out"])")
    return nothing
end

errors_main()
