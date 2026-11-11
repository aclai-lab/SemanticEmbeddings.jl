# Pipeline v2, stage 2: errors of the bases of one system against Spartacus,
# with the random baseline and exact McNemar tests, on 3-CNF test pairs at
# every constraint level in --testratios.
#
# For each ratio r, --nformulae pairs (φ1, φ2) are drawn with
# `cnf_formula(rng, AP, [r], depths, pprops)`; Spartacus decides the
# satisfiability of φ1, the equivalence of φ1 and φ2 and the entailment
# φ1 → φ2 (checkpointed in --gtcachedir). The models of a base at size n are
# the one-world models first (min(K, n/2)) and then the base's own models,
# farthest-first; the random baseline draws --randreps sets of tree models
# from the pool's generator. One file per ratio is written,
# <outdir>/errors_<S>_ratio_<r>.jls, in the format of src/pipeline/errors.jl,
# so src/pipeline/assemble.jl turns each into tables and figures.
#
# julia --project=. -t auto src/pipeline_v2/errors_v2.jl --system K --bases b1.jls b2.jls --testratios 4 8 12 --outdir experiments/<run>/tables

include(joinpath(@__DIR__, "common_v2.jl"))

function parse_errors_v2_commandline()
    s = ArgParseSettings(; description="Errors of the v2 bases vs random bases")
    @add_arg_table s begin
        "--system"
        arg_type = Symbol
        required = true
        "--bases"
        help = "base_<S>_sigma_<sigma>.jls files of this system (bases_v2.jl)."
        arg_type = String
        nargs = '+'
        required = true
        "--testratios"
        arg_type = Float64
        nargs = '+'
        default = [4.0, 8.0, 12.0, 16.0]
        "--sizes"
        arg_type = Int
        nargs = '+'
        default = [8, 16, 32, 64, 128, 256, 512, 1024]
        "--oneworld"
        help = "One-world models put first (0 = none)."
        arg_type = Int
        default = 16
        "--randreps"
        arg_type = Int
        default = 5
        "--nformulae"
        arg_type = Int
        default = 10000
        "--timeout"
        arg_type = Int
        default = 60
        "--gtcachedir"
        arg_type = String
        default = joinpath("data", "ground_truth_v2")
        "--rng"
        arg_type = Int
        default = 3029
        "--outdir"
        arg_type = String
        required = true
    end
    return parse_args(s)
end

function errors_v2_main()
    a = parse_errors_v2_commandline()
    system = a["system"]
    sizes = sort(a["sizes"])
    nmax = maximum(sizes)
    K = a["oneworld"]

    bases = [deserialize(f) for f in a["bases"]]
    all(b -> b["system"] == system, bases) || error("the bases are not all for $(system)")
    pool = deserialize(bases[1]["pool"])
    all(b -> b["pool"] == bases[1]["pool"], bases) || error("the bases come from different pools")
    ps = pool["settings"]
    N = ps["letters"]
    AP = v2_alphabet(N)
    A, M = pool["A"], pool["M"]

    selections = Dict(b["sigma"] => v2_selection(A, b["rows"], b["cols"], M, b["simmeasure"], nmax, K)
                      for b in bases)
    needed = Int[]
    for sel in values(selections), n in sizes
        idx = v2_models_at(sel, n)
        isnothing(idx) || append!(needed, idx)
    end
    needed = sort(unique(needed))
    column_of = Dict(j => c for (c, j) in enumerate(needed))
    # the random baseline: --randreps sets of nmax trees, one random stream per set
    random_models = [begin
                         rr = Xoshiro(a["rng"] + 1000 * r)
                         [tree_model(rr, N, system; depths=ps["treedepths"], maxworlds=ps["maxworlds"],
                                     maxbranch=ps["maxbranch"]) for _ in 1:nmax]
                     end for r in 1:a["randreps"]]

    mkpath(a["outdir"])
    PROBLEMS = ["Satisfiability", "Equivalence", "Entailment"]
    for r in a["testratios"]
        rng = Xoshiro(a["rng"] + round(Int, 100 * r))
        pairs = [(cnf_formula(rng, AP, [r], ps["depths"], ps["pprops"]),
                  cnf_formula(rng, AP, [r], ps["depths"], ps["pprops"])) for _ in 1:a["nformulae"]]
        gt = joinpath(a["gtcachedir"], "gt_v2_system_$(system)_N_$(N)_ratio_$(r)_" *
                      "depths_$(join(ps["depths"], "-"))_pprops_$(join(ps["pprops"], "-"))_" *
                      "n_$(a["nformulae"])_rng_$(a["rng"]).jls")
        t_gt = @elapsed sat, eqv, ent = cached_ground_truth(gt, pairs, system; timeout=a["timeout"])
        @printf("[%s] %s, L/N = %g: ground truth in %.1fs: %d sat, %d eqv, %d ent, timeouts %d/%d/%d\n",
                timestamp(), system, r, t_gt, count(==(true), sat), count(==(true), eqv),
                count(==(true), ent), count(isnothing, sat), count(isnothing, eqv), count(isnothing, ent))

        F1 = [p[1] for p in pairs]
        F2 = [p[2] for p in pairs]
        T1 = check_matrix(F1, M[needed], AP)
        T2 = check_matrix(F2, M[needed], AP)
        R1 = [check_matrix(F1, Rm, AP) for Rm in random_models]
        R2 = [check_matrix(F2, Rm, AP) for Rm in random_models]
        random_errors = Dict(n => [base_errors(R1[k], R2[k], n, sat, eqv, ent) for k in eachindex(R1)]
                             for n in sizes)

        rows = []
        for b in bases, n in sizes
            σ = b["sigma"]
            idx = v2_models_at(selections[σ], n)
            cols = isnothing(idx) ? nothing : [column_of[j] for j in idx]
            perr = isnothing(cols) ? nothing : base_errors(T1[:, cols], T2[:, cols], n, sat, eqv, ent)
            for (k, problem) in enumerate(PROBLEMS)
                push!(rows, (;
                    system, sigma=σ, deadends=K, n, problem, ratio=r,
                    pool=isnothing(perr) ? missing : count(perr[k]),
                    random=[count(e[k]) for e in random_errors[n]],
                    pvalues=isnothing(perr) ? Float64[] : [mcnemar_exact(perr[k], e[k]) for e in random_errors[n]],
                    base_formulae=length(b["rows"]), base_models=length(b["cols"]),
                ))
            end
        end

        out = joinpath(a["outdir"], "errors_$(system)_ratio_$(r).jls")
        serialize(out, Dict{String,Any}("settings" => a, "system" => system, "ratio" => r,
                                        "rows" => rows, "pool_settings" => ps))
        println("[$(timestamp())] saved $(out)")
        flush(stdout)
    end
    return nothing
end

errors_v2_main()
