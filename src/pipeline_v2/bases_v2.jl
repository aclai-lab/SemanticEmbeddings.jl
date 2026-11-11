# Pipeline v2, stage 1: the pool of one system and its representation bases.
#
# The pool has --pool 3-CNF formulae (common_v2.jl, `cnf_formula`) and
# --pool models: the 2^N one-world models plus tree models (`tree_model`). It
# is model checked once with the bitset checker and saved to <outdir>/pool_<S>.jls
# (reused if present and built with the same settings). For every sigma the
# formulae and models are isolated as in the first pipeline (alternate
# isolation, formulae first, until a round removes nothing), and the base is
# saved to <outdir>/base_<S>_sigma_<sigma>.jls (pool indices of its rows and
# columns).
#
# julia --project=. -t auto src/pipeline_v2/bases_v2.jl --system K --pool 30000 --sigmas 0.6 0.8 --outdir experiments/<run>/bases

include(joinpath(@__DIR__, "common_v2.jl"))

function parse_bases_v2_commandline()
    s = ArgParseSettings(; description="Pool and representation bases (pipeline v2)")
    @add_arg_table s begin
        "--system"
        arg_type = Symbol
        required = true
        "--pool"
        help = "Formulae and models in the pool (each)."
        arg_type = Int
        default = 30000
        "--letters"
        arg_type = Int
        default = 4
        "--ratios"
        help = "Clauses per letter of the pool formulae."
        arg_type = Float64
        nargs = '+'
        default = [2.0, 4.0, 8.0, 12.0, 16.0]
        "--depths"
        arg_type = Int
        nargs = '+'
        default = [1, 2]
        "--pprops"
        arg_type = Float64
        nargs = '+'
        default = [0.0, 0.5]
        "--treedepths"
        help = "Depths of the tree models."
        arg_type = Int
        nargs = '+'
        default = [1, 2]
        "--maxworlds"
        arg_type = Int
        default = 64
        "--maxbranch"
        arg_type = Int
        default = 16
        "--sigmas"
        arg_type = Float64
        nargs = '+'
        required = true
        "--simmeasure"
        arg_type = Symbol
        default = :pmcosine
        "--maxrounds"
        arg_type = Int
        default = 20
        "--rng"
        arg_type = Int
        default = 1604
        "--outdir"
        arg_type = String
        required = true
    end
    return parse_args(s)
end

function bases_v2_main()
    a = parse_bases_v2_commandline()
    system = a["system"]
    N = a["letters"]
    AP = v2_alphabet(N)
    mkpath(a["outdir"])

    settings = Dict{String,Any}(k => a[k] for k in
        ("system", "pool", "letters", "ratios", "depths", "pprops", "treedepths",
         "maxworlds", "maxbranch", "rng"))
    poolpath = joinpath(a["outdir"], "pool_$(system).jls")

    if isfile(poolpath) && deserialize(poolpath)["settings"] == settings
        pool = deserialize(poolpath)
        println("[$(timestamp())] loaded the checked pool $(poolpath)")
    else
        rng = Xoshiro(a["rng"])
        F = [cnf_formula(rng, AP, a["ratios"], a["depths"], a["pprops"]) for _ in 1:a["pool"]]
        ow = oneworld_models(N, system)
        M = vcat(ow, [tree_model(rng, N, system; depths=a["treedepths"], maxworlds=a["maxworlds"],
                                 maxbranch=a["maxbranch"]) for _ in 1:(a["pool"] - length(ow))])
        println("[$(timestamp())] model checking $(length(F)) x $(length(M)) on $(nthreads()) threads")
        t = @elapsed A = check_matrix(F, M, AP; verbose=true)
        @printf("[%s] checked the pool in %.1fs (density %.3f)\n", timestamp(), t, mean(A))
        pool = Dict{String,Any}("settings" => settings, "F" => F, "M" => M, "A" => A,
                                "check_seconds" => t)
        serialize(poolpath * ".partial", pool)
        mv(poolpath * ".partial", poolpath; force=true)
        println("[$(timestamp())] saved $(poolpath)")
    end

    A = pool["A"]
    for σ in a["sigmas"]
        out = joinpath(a["outdir"], "base_$(system)_sigma_$(σ).jls")
        isfile(out) && (println("[$(timestamp())] $(out) exists, skipped"); continue)
        println("[$(timestamp())] sigma $(σ), $(a["simmeasure"])")
        t = @elapsed rows, cols, converged = alternate_isolation(
            A, collect(1:size(A, 1)), collect(1:size(A, 2)), a["simmeasure"], σ;
            maxrounds=a["maxrounds"], formulae_first=true, label="$(system) σ=$(σ) ",
        )
        @printf("[%s] base %d formulae x %d models in %.1fs (density %.3f, converged %s)\n",
                timestamp(), length(rows), length(cols), t, mean(view(A, rows, cols)), converged)
        serialize(out, Dict{String,Any}(
            "system" => system, "sigma" => σ, "simmeasure" => a["simmeasure"],
            "rows" => rows, "cols" => cols, "converged" => converged, "seconds" => t,
            "pool" => poolpath, "pool_settings" => settings,
        ))
    end
    return nothing
end

bases_v2_main()
