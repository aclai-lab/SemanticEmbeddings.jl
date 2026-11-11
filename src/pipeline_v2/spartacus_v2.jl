# Pipeline v2, stage 3: the base against Spartacus, across constraint levels.
#
# For every ratio in --ratios, --samples 3-CNF formulae are drawn (same
# mixture as the pool) and solved by Spartacus, recording its own internal
# time (spartacus_stats). For every satisfiable formula the bitset checker
# looks for a witness in the base (its --size models, as in the error tables)
# and in the whole pool. Two hybrid solvers are timed:
#   - sequential: scan the base; call Spartacus only if no witness is found;
#   - racing: scan the base and run Spartacus in parallel; the first certain
#     answer wins (a witness, or Spartacus's answer). Never slower than
#     Spartacus alone, assuming two cores.
# Spartacus runs time out after --timeout seconds and then count as
# --timeout seconds. Writes <out>_formulae.csv, <out>_summary.csv and
# <out>.jls (the summary, for plot_v2.jl).
#
# julia --project=. -t auto src/pipeline_v2/spartacus_v2.jl --system K --base base_K_sigma_0.8.jls --out experiments/<run>/spartacus/K

include(joinpath(@__DIR__, "common_v2.jl"))

function parse_spartacus_v2_commandline()
    s = ArgParseSettings(; description="v2 base against Spartacus")
    @add_arg_table s begin
        "--system"
        arg_type = Symbol
        required = true
        "--base"
        help = "base_<S>_sigma_<sigma>.jls (bases_v2.jl)."
        arg_type = String
        required = true
        "--size"
        arg_type = Int
        default = 512
        "--oneworld"
        arg_type = Int
        default = 16
        "--ratios"
        arg_type = Float64
        nargs = '+'
        default = [2.0, 4.0, 8.0, 12.0, 16.0, 24.0, 32.0, 48.0, 64.0]
        "--samples"
        arg_type = Int
        default = 200
        "--timeout"
        arg_type = Int
        default = 60
        "--rng"
        arg_type = Int
        default = 1312
        "--out"
        help = "Output prefix."
        arg_type = String
        required = true
    end
    return parse_args(s)
end

function first_witness_time(f, B, stack)
    t0 = time_ns()
    for b in B
        bitset_check(f, b, stack) && return true, (time_ns() - t0) / 1e9
    end
    return false, (time_ns() - t0) / 1e9
end

function spartacus_v2_main()
    a = parse_spartacus_v2_commandline()
    system = a["system"]
    base = deserialize(a["base"])
    base["system"] == system || error("$(a["base"]) is not a base for $(system)")
    pool = deserialize(base["pool"])
    ps = pool["settings"]
    N = ps["letters"]
    AP = v2_alphabet(N)
    M = pool["M"]

    sel = v2_selection(pool["A"], base["rows"], base["cols"], M, base["simmeasure"], a["size"], a["oneworld"])
    idx = v2_models_at(sel, a["size"])
    isnothing(idx) && error("the base has fewer than $(a["size"]) models")
    B = M[idx]
    println("[$(timestamp())] $(system), base sigma $(base["sigma"]) with $(length(B)) models, " *
            "pool $(length(M)) models, $(nthreads()) threads")

    rng = Xoshiro(a["rng"])
    rows = []
    for r in a["ratios"]
        F = [cnf_formula(rng, AP, [r], ps["depths"], ps["pprops"]) for _ in 1:a["samples"]]
        res = Vector{Any}(undef, length(F))
        Threads.@threads :greedy for i in eachindex(F)
            st = spartacus_stats(F[i]; system=system, timeout=a["timeout"])
            f = BitsetFormula(F[i], AP)
            stack = Vector{UInt64}(undef, f.depth)
            inbase, tbase = first_witness_time(f, B, stack)
            inpool = st.answer === true ? first_witness_time(f, M, stack)[1] : false
            tsp = isnothing(st.answer) ? Float64(a["timeout"]) : st.internal
            res[i] = (; ratio=r, i, answer=st.answer, spartacus=tsp, branches=st.branches,
                      inbase, inpool, tbase,
                      sequential=inbase ? tbase : tbase + tsp,
                      racing=inbase ? min(tbase, tsp) : tsp)
        end
        append!(rows, res)
        x = res
        sat = count(y -> y.answer === true, x)
        @printf("  L/N = %5.1f: sat %5.1f%%, timeouts %3d, witnesses pool %3d base %3d (of %d sat), Spartacus %.3f s, sequential %.3f s, racing %.3f s\n",
                r, 100 * sat / length(x), count(y -> isnothing(y.answer), x),
                count(y -> y.inpool, x), count(y -> y.inbase, x), sat,
                sum(y.spartacus for y in x), sum(y.sequential for y in x), sum(y.racing for y in x))
        flush(stdout)
    end

    mkpath(dirname(a["out"]))
    open(a["out"] * "_formulae.csv", "w") do io
        println(io, "system,ratio,i,answer,spartacus_s,branches,base_witness,pool_witness,base_scan_s,sequential_s,racing_s")
        for x in rows
            println(io, join([system, x.ratio, x.i, isnothing(x.answer) ? "timeout" : x.answer,
                              x.spartacus, x.branches, x.inbase, x.inpool, x.tbase, x.sequential, x.racing], ","))
        end
    end
    summary = []
    for r in a["ratios"]
        x = filter(y -> y.ratio == r, rows)
        solved = filter(y -> !isnothing(y.answer), x)
        sat = count(y -> y.answer === true, x)
        push!(summary, (; system, ratio=r, samples=length(x), sat_fraction=sat / length(x),
                        timeouts=length(x) - length(solved),
                        spartacus_median=isempty(solved) ? NaN : median(y.spartacus for y in solved),
                        spartacus_max=isempty(solved) ? NaN : maximum(y.spartacus for y in solved),
                        pool_coverage=sat == 0 ? NaN : count(y -> y.inpool, x) / sat,
                        base_coverage=sat == 0 ? NaN : count(y -> y.inbase, x) / sat,
                        spartacus_total=sum(y.spartacus for y in x),
                        sequential_total=sum(y.sequential for y in x),
                        racing_total=sum(y.racing for y in x)))
    end
    open(a["out"] * "_summary.csv", "w") do io
        println(io, join(string.(keys(first(summary))), ","))
        for x in summary
            println(io, join(values(x), ","))
        end
    end
    serialize(a["out"] * ".jls", Dict{String,Any}("settings" => a, "base_sigma" => base["sigma"],
                                                  "summary" => summary))
    println("[$(timestamp())] saved $(a["out"])_formulae.csv, _summary.csv and .jls")
    return nothing
end

spartacus_v2_main()
