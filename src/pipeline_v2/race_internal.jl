# Race against Spartacus with Spartacus's own clock, timeouts left out.
#
# The race of errors_v2.jl prices Spartacus with an estimate: wall-clock time
# of the call minus the start-up of the program measured separately, and a
# timeout counts as --timeout seconds. This script recomputes the race rows
# from the same cached ground truth (no new Spartacus call) using instead the
# "Total time" Spartacus prints itself (parsing, translation, initialisation
# and solving; no start-up of the program; 1 ms resolution, a reading of 0 ms
# counts as --zero seconds), and on the pairs Spartacus solved only.
# The timed-out pairs are counted apart: how many there are, and how many of
# them the set certifies anyway (a model of φ1; a model separating φ1 and φ2;
# a model of φ1 ∧ ¬φ2), which settles the question with certainty.
#
# Rows have the fields of errors_v2.jl's race rows, with
#   solved          pairs Spartacus answered within the timeout;
#   spartacus_net   total Spartacus time over the solved pairs (its own clock);
#   race_net        total race time over the solved pairs;
#   certified       solved positive pairs certified by the set;
#   timeouts_certified  timed-out pairs certified by the set;
#   clock = "internal".
# Written to race_int_<S>_<class>.jls/.csv next to the grid's race files.
#
# julia --project=. -t auto src/pipeline_v2/race_internal.jl --system K --bases experiments/<run>/A/bases/base_K_sigma_*.jls --outdir experiments/<run>/A/tables

include(joinpath(@__DIR__, "common_v2.jl"))

function parse_race_internal_commandline()
    s = ArgParseSettings(; description="Race against Spartacus with its internal clock")
    @add_arg_table s begin
        "--system"
        arg_type = Symbol
        required = true
        "--bases"
        arg_type = String
        nargs = '+'
        required = true
        "--sizes"
        arg_type = Int
        nargs = '+'
        default = [16, 256, 512]
        "--oneworld"
        arg_type = Int
        default = 32
        "--randreps"
        arg_type = Int
        default = 5
        "--nformulae"
        arg_type = Int
        default = 10000
        "--timeout"
        arg_type = Int
        default = 60
        "--zero"
        help = "Seconds counted for a call Spartacus reports as 0.000 (half its clock resolution)."
        arg_type = Float64
        default = 0.0005
        "--gtcachedir"
        arg_type = String
        default = joinpath("data", "ground_truth_grid")
        "--rng"
        arg_type = Int
        default = 3029
        "--outdir"
        arg_type = String
        required = true
    end
    return parse_args(s)
end

const QUESTIONS_RI = ["Satisfiability", "Equivalence", "Entailment"]

function race_internal_main()
    a = parse_race_internal_commandline()
    system = a["system"]
    sizes = sort(a["sizes"])
    nmax = maximum(sizes)
    K = a["oneworld"]

    bases = [deserialize(f) for f in a["bases"]]
    all(b -> b["system"] == system, bases) || error("the bases are not all for $(system)")
    pool = deserialize(bases[1]["pool"])
    ps = pool["settings"]
    N = ps["letters"]
    AP = v2_alphabet(N)
    A, M = pool["A"], pool["M"]
    family = Symbol(get(ps, "family", "cnf"))
    classes = family == :cnf ? Any[r for r in ps["ratios"]] : Any[c for c in parse_classes(ps["classes"])]

    selections = Dict(b["sigma"] => v2_selection(A, b["rows"], b["cols"], M, b["simmeasure"], nmax, K) for b in bases)
    needed = Int[]
    for sel in values(selections), n in sizes
        idx = v2_models_at(sel, n)
        isnothing(idx) || append!(needed, idx)
    end
    needed = sort(unique(needed))
    column_of = Dict(j => c for (c, j) in enumerate(needed))
    random_models = [begin
                         rr = Xoshiro(a["rng"] + 1000 * r)
                         [pool_model(rr, N, system, ps) for _ in 1:nmax]
                     end for r in 1:a["randreps"]]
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
        isfile(gtpath) || error("missing ground truth $(gtpath): copy data/ground_truth_grid from the server")
        gt = cached_ground_truth_timed(gtpath, pairs, system; timeout=a["timeout"])
        answers = (gt.sat, gt.eqv, gt.ent)
        npairs = length(pairs)
        clock = [isnothing(answers[q][i]) ? NaN : (gt.internal[q, i] > 0 ? gt.internal[q, i] : a["zero"])
                 for q in 1:3, i in 1:npairs]

        F1 = [p[1] for p in pairs]
        F2 = [p[2] for p in pairs]
        T1, t1 = check_matrix_timed(F1, M[needed], AP)
        T2, t2 = check_matrix_timed(F2, M[needed], AP)
        R = [(check_matrix_timed(F1, Rm, AP), check_matrix_timed(F2, Rm, AP)) for Rm in random_models]

        expected = (true, false, false)
        rows = []
        wrong = 0
        function race_of(T1s, T2s, t1s, t2s, cols, setname, σ, rep, n)
            for q in 1:3
                certified = 0
                tcert = 0
                solved = 0
                sp_total = 0.0
                race_total = 0.0
                scan_total = 0.0
                for i in 1:npairs
                    pos = first_certificate(T1s, T2s, i, cols, q)
                    if isnothing(answers[q][i])
                        pos > 0 && (tcert += 1)
                        continue
                    end
                    solved += 1
                    sp_total += clock[q, i]
                    if pos > 0
                        answers[q][i] == expected[q] || (wrong += 1)
                        certified += 1
                        scan = pos * (q == 1 ? t1s[i] : t1s[i] + t2s[i])
                        scan_total += scan
                        race_total += min(scan, clock[q, i])
                    else
                        race_total += clock[q, i]
                    end
                end
                push!(rows, (; system, class=label, question=QUESTIONS_RI[q], set=setname, sigma=σ, rep, n,
                             pairs=npairs, solved, positives=count(==(expected[q]), answers[q]),
                             timeouts=count(isnothing, answers[q]), timeouts_certified=tcert, certified,
                             spartacus_net=sp_total, race_net=race_total, scan_certified=scan_total,
                             clock="internal"))
            end
        end
        for b in bases, n in sizes
            idx = v2_models_at(selections[b["sigma"]], n)
            isnothing(idx) && continue
            race_of(T1, T2, t1, t2, [column_of[j] for j in idx], "base", b["sigma"], 0, n)
        end
        for (k, r) in enumerate(R), n in sizes
            race_of(r[1][1], r[2][1], r[1][2], r[2][2], collect(1:n), "random", NaN, k, n)
        end
        wrong == 0 || error("$(wrong) certificates contradict Spartacus")
        out = joinpath(a["outdir"], "race_int_$(system)_$(label)")
        serialize(out * ".jls", Dict{String,Any}("settings" => a, "system" => system, "class" => label, "rows" => rows))
        open(out * ".csv", "w") do io
            println(io, join(string.(keys(first(rows))), ","))
            for r in rows
                println(io, join(values(r), ","))
            end
        end
        println("[$(timestamp())] saved $(out).{jls,csv}")
        flush(stdout)
    end
end

race_internal_main()
