# Pipeline v2, stage 2: errors of the bases of one system against Spartacus,
# with the random baseline and exact McNemar tests, and the race of every base
# and random model set against Spartacus, on the test pairs of every class.
#
# Test classes: constraint levels L/N (3-CNF pools, --testratios) or classes
# H:D of random formulae (random pools, --testclasses); the formula family is
# the pool's. For each class, --nformulae pairs (φ1, φ2) are drawn with
# `test_formula`; Spartacus decides the satisfiability of φ1, the equivalence of
# φ1 and φ2 and the entailment φ1 → φ2, and the cost of each call is recorded
# (checkpointed in --gtcachedir). The models of a base at size n are the
# one-world models first (min(K, n/2)) and then the base's own models,
# farthest-first; the random baseline draws --randreps sets from the pool's own
# model generator (`pool_model`).
#
# Outputs per class (label `ratio_<r>` or `H<h>_D<d>`):
#   errors_<S>_<label>.jls  error rows in the format of src/pipeline/errors.jl,
#                           so src/pipeline/assemble.jl turns them into tables
#                           and figures (the label is also stored as `class`);
#   race_<S>_<label>.jls/.csv  the race against Spartacus. For every question,
#                           base (sigma, size) and random set: how many pairs the
#                           set certifies (satisfiable / not equivalent / not
#                           entailed), and the total time of Spartacus alone and
#                           of the race (the scan of the set and Spartacus side
#                           by side, the first certain answer wins). The scan
#                           of a set costs (position of the first certifying
#                           model) x (measured time of one bitset check of the
#                           formula). Spartacus's time is its net time, the
#                           wall-clock time of the call minus the cost of
#                           starting the program (`spartacus_startup`), and,
#                           separately, the full wall-clock time; timeouts
#                           count --timeout seconds.
#
# julia --project=. -t auto src/pipeline_v2/errors_v2.jl --system K --bases b1.jls b2.jls --testratios 4 8 12 --outdir experiments/<run>/tables

include(joinpath(@__DIR__, "common_v2.jl"))

function parse_errors_v2_commandline()
    s = ArgParseSettings(; description="Errors and race of the v2 bases vs random model sets")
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
        help = "Test classes of a 3-CNF pool: constraint levels L/N."
        arg_type = Float64
        nargs = '+'
        default = [4.0, 8.0, 12.0, 16.0]
        "--testclasses"
        help = "Test classes of a random-formula pool: H:D (exact height H-band+1..H, modal depth <= D)."
        arg_type = String
        nargs = '*'
        default = String[]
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

const QUESTIONS = ["Satisfiability", "Equivalence", "Entailment"]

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
    family = Symbol(get(ps, "family", "cnf"))
    classes = family == :cnf ? Any[r for r in a["testratios"]] : Any[c for c in parse_classes(a["testclasses"])]
    isempty(classes) && error("no test classes: use --testratios (3-CNF pools) or --testclasses (random pools)")

    selections = Dict(b["sigma"] => v2_selection(A, b["rows"], b["cols"], M, b["simmeasure"], nmax, K)
                      for b in bases)
    for (σ, sel) in selections, n in sizes
        isnothing(v2_models_at(sel, n)) &&
            @warn "the base with sigma $(σ) has fewer than $(n) models: its rows at size $(n) are left empty"
    end
    needed = Int[]
    for sel in values(selections), n in sizes
        idx = v2_models_at(sel, n)
        isnothing(idx) || append!(needed, idx)
    end
    needed = sort(unique(needed))
    column_of = Dict(j => c for (c, j) in enumerate(needed))
    # the random baseline: --randreps sets of nmax models from the pool's generator
    random_models = [begin
                         rr = Xoshiro(a["rng"] + 1000 * r)
                         [pool_model(rr, N, system, ps) for _ in 1:nmax]
                     end for r in 1:a["randreps"]]

    startup = spartacus_startup(AP, system; timeout=a["timeout"])
    @printf("[%s] %s: Spartacus start-up %.4f s (median wall time on a single letter)\n",
            timestamp(), system, startup)

    mkpath(a["outdir"])
    for c in classes
        label = class_label(c)
        seed = c isa Tuple ? a["rng"] + 100 * c[1] + c[2] : a["rng"] + round(Int, 100 * c)
        rng = Xoshiro(seed)
        pairs = [(test_formula(rng, AP, ps, c), test_formula(rng, AP, ps, c)) for _ in 1:a["nformulae"]]
        tag = family == :cnf ?
              "depths_$(join(ps["depths"], "-"))_pprops_$(join(ps["pprops"], "-"))" : "band_$(ps["band"])"
        gtpath = joinpath(a["gtcachedir"], "gtt_v2_system_$(system)_N_$(N)_$(label)_$(tag)_" *
                                           "n_$(a["nformulae"])_t_$(a["timeout"])_rng_$(a["rng"]).jls")
        t_gt = @elapsed gt = cached_ground_truth_timed(gtpath, pairs, system; timeout=a["timeout"])
        sat, eqv, ent = gt.sat, gt.eqv, gt.ent
        @printf("[%s] %s, %s: ground truth in %.1fs: %d sat, %d eqv, %d ent, timeouts %d/%d/%d\n",
                timestamp(), system, label, t_gt, count(==(true), sat), count(==(true), eqv),
                count(==(true), ent), count(isnothing, sat), count(isnothing, eqv), count(isnothing, ent))

        F1 = [p[1] for p in pairs]
        F2 = [p[2] for p in pairs]
        T1, t1 = check_matrix_timed(F1, M[needed], AP)
        T2, t2 = check_matrix_timed(F2, M[needed], AP)
        R = [(check_matrix_timed(F1, Rm, AP), check_matrix_timed(F2, Rm, AP)) for Rm in random_models]
        R1 = [r[1][1] for r in R]
        R2 = [r[2][1] for r in R]
        random_errors = Dict(n => [base_errors(R1[k], R2[k], n, sat, eqv, ent) for k in eachindex(R1)]
                             for n in sizes)

        rows = []
        for b in bases, n in sizes
            σ = b["sigma"]
            idx = v2_models_at(selections[σ], n)
            cols = isnothing(idx) ? nothing : [column_of[j] for j in idx]
            perr = isnothing(cols) ? nothing : base_errors(T1[:, cols], T2[:, cols], n, sat, eqv, ent)
            for (k, problem) in enumerate(QUESTIONS)
                push!(rows, (;
                    system, sigma=σ, deadends=K, n, problem, ratio=c isa Tuple ? NaN : Float64(c), class=label,
                    pool=isnothing(perr) ? missing : count(perr[k]),
                    random=[count(e[k]) for e in random_errors[n]],
                    pvalues=isnothing(perr) ? Float64[] : [mcnemar_exact(perr[k], e[k]) for e in random_errors[n]],
                    base_formulae=length(b["rows"]), base_models=length(b["cols"]),
                ))
            end
        end
        out = joinpath(a["outdir"], "errors_$(system)_$(label).jls")
        serialize(out, Dict{String,Any}("settings" => a, "system" => system, "ratio" => c isa Tuple ? NaN : c,
                                        "class" => label, "rows" => rows, "pool_settings" => ps))

        # the race: Spartacus's net time (wall minus start-up) and full wall time per call
        npairs = length(pairs)
        answers = (sat, eqv, ent)
        net = [isnothing(answers[q][i]) ? Float64(a["timeout"]) : max(gt.wall[q, i] - startup, 0.0)
               for q in 1:3, i in 1:npairs]
        full = [isnothing(answers[q][i]) ? Float64(a["timeout"]) : gt.wall[q, i] for q in 1:3, i in 1:npairs]
        expected = (true, false, false)   # what a certificate proves, per question
        race_rows = []
        wrong = 0
        function race_of(T1s, T2s, t1s, t2s, cols, setname, σ, rep, n)
            for q in 1:3
                certified = 0
                scan_total = 0.0
                race_net = 0.0
                race_full = 0.0
                for i in 1:npairs
                    pos = first_certificate(T1s, T2s, i, cols, q)
                    if pos > 0
                        certified += 1
                        isnothing(answers[q][i]) || answers[q][i] == expected[q] || (wrong += 1)
                        scan = pos * (q == 1 ? t1s[i] : t1s[i] + t2s[i])
                        scan_total += scan
                        race_net += min(scan, net[q, i])
                        race_full += min(scan, full[q, i])
                    else
                        race_net += net[q, i]
                        race_full += full[q, i]
                    end
                end
                push!(race_rows, (; system, class=label, question=QUESTIONS[q], set=setname, sigma=σ, rep, n,
                                  pairs=npairs, positives=count(==(expected[q]), answers[q]),
                                  timeouts=count(isnothing, answers[q]), certified,
                                  spartacus_net=sum(net[q, :]), race_net,
                                  spartacus_full=sum(full[q, :]), race_full, scan_certified=scan_total,
                                  startup))
            end
        end
        for b in bases, n in sizes
            idx = v2_models_at(selections[b["sigma"]], n)
            isnothing(idx) && continue
            race_of(T1, T2, t1, t2, [column_of[j] for j in idx], "base", b["sigma"], 0, n)
        end
        for (k, r) in enumerate(R), n in sizes
            # a random set of size n is the first n models of the set (no one-world models)
            race_of(r[1][1], r[2][1], r[1][2], r[2][2], collect(1:n), "random", NaN, k, n)
        end
        wrong == 0 || error("$(wrong) certificates contradict Spartacus: a model or the checker is wrong")
        racepath = joinpath(a["outdir"], "race_$(system)_$(label)")
        serialize(racepath * ".jls", Dict{String,Any}("settings" => a, "system" => system, "class" => label,
                                                     "rows" => race_rows, "startup" => startup))
        open(racepath * ".csv", "w") do io
            println(io, join(string.(keys(first(race_rows))), ","))
            for r in race_rows
                println(io, join(values(r), ","))
            end
        end
        println("[$(timestamp())] saved $(out) and $(racepath).{jls,csv}")
        flush(stdout)
    end
    return nothing
end

errors_v2_main()
