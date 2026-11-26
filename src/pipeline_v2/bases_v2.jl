# Pipeline v2, stage 1: the pool of one system and its representation bases.
#
# The pool has --pool formulae (common_v2.jl, `pool_formulae`: 3-CNF with
# --family cnf, the random formulae of the --classes with --family random) and
# --pool models: the 2^N one-world models plus models from `pool_model`
# (--modelgen trees: `tree_model`; --modelgen mixed: half random graphs, half
# cluster trees). It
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
        "--family"
        help = "Pool formulae: cnf (random modal 3-CNF) or random (random formulae of the --classes)."
        arg_type = String
        default = "cnf"
        "--classes"
        help = "Random formulae (--family random): classes H:D, exact height in H-band+1..H, modal depth <= D."
        arg_type = String
        nargs = '+'
        default = ["10:5", "20:10", "25:20"]
        "--band"
        arg_type = Int
        default = 3
        "--modelgen"
        help = "Pool models: trees (pipeline v2) or mixed (half random graphs, half cluster trees)."
        arg_type = String
        default = "trees"
        "--witnessfile"
        help = "Store of Spartacus witnesses (src/pipeline_v2/witnesses_v2.jl), for --modelgen witnesses (category C)."
        arg_type = String
        default = ""
        "--graphworlds"
        help = "Maximum worlds of the random graphs (--modelgen mixed)."
        arg_type = Int
        default = 15
        "--clusterq"
        help = "Probability that a tree node is a cluster (--modelgen mixed)."
        arg_type = Float64
        default = 0.3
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

    keys_v2 = ("system", "pool", "letters", "ratios", "depths", "pprops", "treedepths",
               "maxworlds", "maxbranch", "rng")
    settings = Dict{String,Any}(k => a[k] for k in keys_v2)
    # the grid's settings enter only when they differ from pipeline v2, so the
    # pools of earlier v2 runs are still recognised and reused
    if a["family"] != "cnf" || a["modelgen"] != "trees"
        for k in ("family", "classes", "band", "modelgen", "graphworlds", "clusterq")
            settings[k] = a[k]
        end
        a["modelgen"] == "witnesses" && (settings["witnessfile"] = a["witnessfile"])
    end
    poolpath = joinpath(a["outdir"], "pool_$(system).jls")

    if isfile(poolpath) && deserialize(poolpath)["settings"] == settings
        pool = deserialize(poolpath)
        println("[$(timestamp())] loaded the checked pool $(poolpath)")
    else
        rng = Xoshiro(a["rng"])
        F = pool_formulae(rng, AP, settings, a["pool"])
        ow = oneworld_models(N, system)
        M = if a["modelgen"] == "witnesses"
            # category C: distinct witnesses, drawn without replacement from the store
            store = witness_store(a["witnessfile"], system)
            need = a["pool"] - length(ow)
            length(store) >= need || error("the witness store has $(length(store)) models, the pool needs $(need)")
            vcat(ow, store[randperm(rng, length(store))[1:need]])
        else
            vcat(ow, [pool_model(rng, N, system, settings) for _ in 1:(a["pool"] - length(ow))])
        end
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
