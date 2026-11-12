# Pipeline v2, extra stage: a base built from 3-CNF formulae, raced against
# Spartacus on random formulae that are NOT in CNF.
#
# Three families, each swept along one parameter (--family):
#   height      random formulae of exact height h (any connective, any modal
#               depth up to h), h in --values;
#   modaldepth  random formulae of exact height --height whose modal depth is
#               at most d, d in --values;
#   alternation random formulae of exact height h in which some path from the
#               root alternates □ and ◊ more than h/2 times
#               (randalternatingformula), h in --values.
# Connectives are ¬ ∧ ∨ → ◊ □; leaves are the letters of the base (p, q, r, s
# for 4 letters), ⊤ and ⊥. For every formula, Spartacus's own time and answer
# are recorded, the bitset checker looks for a witness in the base (--size
# models, as in the error tables) and in the whole pool, and the sequential
# and racing hybrids are timed as in spartacus_v2.jl. Spartacus reports its own
# time with a resolution of 1 ms, and most of these formulae take less, so the
# wall-clock time of every call (which includes starting the program) is also
# recorded, with a racing hybrid timed against it, and Spartacus's net solving
# time is estimated as that wall-clock time minus the cost of starting the
# program (the median wall-clock time of calls on the trivial formula p, under
# the same parallel load); the summary figure uses this net time. Writes <out>_formulae.csv
# (with the height, modal depth and alternation depth of every formula),
# <out>_summary.csv and <out>.jls (for plot_v2.jl, x = the swept parameter).
#
# julia --project=. -t auto src/pipeline_v2/random_race_v2.jl --system K --base base_K_sigma_0.8.jls --family height --values 1 2 4 6 8 10 12 14 16 18 20 --out experiments/<run>/random_race/K_height

include(joinpath(@__DIR__, "common_v2.jl"))
include(joinpath(@__DIR__, "..", "utilities", "alternating_formulas.jl"))

function parse_random_race_commandline()
    s = ArgParseSettings(; description="3-CNF base against Spartacus on random formulae")
    @add_arg_table s begin
        "--system"
        arg_type = Symbol
        required = true
        "--base"
        arg_type = String
        required = true
        "--size"
        arg_type = Int
        default = 512
        "--oneworld"
        arg_type = Int
        default = 16
        "--family"
        help = "height, modaldepth or alternation."
        arg_type = Symbol
        required = true
        "--values"
        help = "Values of the swept parameter."
        arg_type = Int
        nargs = '+'
        required = true
        "--height"
        help = "Exact height of the formulae in the modaldepth family."
        arg_type = Int
        default = 15
        "--samples"
        arg_type = Int
        default = 200
        "--timeout"
        arg_type = Int
        default = 60
        "--rng"
        arg_type = Int
        default = 2718
        "--out"
        arg_type = String
        required = true
    end
    return parse_args(s)
end

const RACE_CONNECTIVES = Vector{Connective}([∧, ∨, →, ¬, ◊, □])

function race_formula(rng, family::Symbol, v::Int, AP, height::Int)
    leaves = vcat(AP, [⊤, ⊥])
    basecase = r -> rand(r, leaves)
    if family == :height
        return randformula(rng, v, AP, RACE_CONNECTIVES; maxmodaldepth=v,
                           mode=:exactheight, basecase=basecase)
    elseif family == :modaldepth
        return randformula(rng, height, AP, RACE_CONNECTIVES; maxmodaldepth=v,
                           mode=:exactheight, basecase=basecase)
    elseif family == :alternation
        return randalternatingformula(rng, v, AP, RACE_CONNECTIVES; basecase=basecase)
    end
    error("--family must be height, modaldepth or alternation")
end

modaldepth_of(φ) = φ isa SyntaxLeaf ? 0 :
    (ismodal(token(φ)) ? 1 : 0) + maximum(modaldepth_of(c) for c in children(φ))

function first_witness_time(f, B, stack)
    t0 = time_ns()
    for b in B
        bitset_check(f, b, stack) && return true, (time_ns() - t0) / 1e9
    end
    return false, (time_ns() - t0) / 1e9
end

function random_race_main()
    a = parse_random_race_commandline()
    system = a["system"]
    family = a["family"]
    base = deserialize(a["base"])
    base["system"] == system || error("$(a["base"]) is not a base for $(system)")
    pool = deserialize(base["pool"])
    N = pool["settings"]["letters"]
    AP = v2_alphabet(N)
    M = pool["M"]
    sel = v2_selection(pool["A"], base["rows"], base["cols"], M, base["simmeasure"], a["size"], a["oneworld"])
    idx = v2_models_at(sel, a["size"])
    isnothing(idx) && error("the base has fewer than $(a["size"]) models")
    B = M[idx]
    println("[$(timestamp())] $(system), family $(family), base sigma $(base["sigma"]) with $(length(B)) " *
            "models, pool $(length(M)) models, $(nthreads()) threads")

    # cost of starting Spartacus, under the same parallel load as the runs below:
    # the median wall-clock time of a call on the trivial formula p
    calls = Vector{Float64}(undef, 4 * nthreads())
    Threads.@threads :greedy for k in eachindex(calls)
        calls[k] = spartacus_stats(AP[1]; system=system, timeout=a["timeout"]).wall
    end
    startup = median(calls)
    @printf("[%s] Spartacus startup (median wall time on p, %d calls): %.4f s\n",
            timestamp(), length(calls), startup)

    rng = Xoshiro(a["rng"])
    rows = []
    for v in a["values"]
        F = [race_formula(rng, family, v, AP, a["height"]) for _ in 1:a["samples"]]
        res = Vector{Any}(undef, length(F))
        Threads.@threads :greedy for i in eachindex(F)
            φ = F[i]
            st = spartacus_stats(φ; system=system, timeout=a["timeout"])
            f = BitsetFormula(φ, AP)
            stack = Vector{UInt64}(undef, f.depth)
            inbase, tbase = first_witness_time(f, B, stack)
            inpool = st.answer === true ? first_witness_time(f, M, stack)[1] : false
            tsp = isnothing(st.answer) ? Float64(a["timeout"]) : st.internal
            res[i] = (; x=v, i, answer=st.answer, spartacus=tsp, branches=st.branches,
                      height=SoleLogics.height(φ), modaldepth=modaldepth_of(φ),
                      alternation=alternationdepth(φ), inbase, inpool, tbase,
                      sequential=inbase ? tbase : tbase + tsp,
                      racing=inbase ? min(tbase, tsp) : tsp,
                      wall=st.wall, racing_wall=inbase ? min(tbase, st.wall) : st.wall,
                      net=isnothing(st.answer) ? tsp : max(st.wall - startup, 0.0),
                      racing_net=inbase ? min(tbase, isnothing(st.answer) ? tsp : max(st.wall - startup, 0.0)) :
                                 (isnothing(st.answer) ? tsp : max(st.wall - startup, 0.0)))
        end
        append!(rows, res)
        sat = count(y -> y.answer === true, res)
        @printf("  %s = %3d: sat %5.1f%%, timeouts %3d, witnesses pool %3d base %3d (of %d sat), Spartacus %.3f s, sequential %.3f s, racing %.3f s\n",
                family, v, 100 * sat / length(res), count(y -> isnothing(y.answer), res),
                count(y -> y.inpool, res), count(y -> y.inbase, res), sat,
                sum(y.spartacus for y in res), sum(y.sequential for y in res), sum(y.racing for y in res))
        flush(stdout)
    end

    mkpath(dirname(a["out"]))
    open(a["out"] * "_formulae.csv", "w") do io
        println(io, "system,family,x,i,answer,spartacus_s,branches,height,modaldepth,alternation," *
                    "base_witness,pool_witness,base_scan_s,sequential_s,racing_s,spartacus_wall_s,racing_wall_s")
        for y in rows
            println(io, join([system, family, y.x, y.i, isnothing(y.answer) ? "timeout" : y.answer,
                              y.spartacus, y.branches, y.height, y.modaldepth, y.alternation,
                              y.inbase, y.inpool, y.tbase, y.sequential, y.racing, y.wall,
                              y.racing_wall], ","))
        end
    end
    summary = []
    for v in a["values"]
        x = filter(y -> y.x == v, rows)
        solved = filter(y -> !isnothing(y.answer), x)
        sat = count(y -> y.answer === true, x)
        push!(summary, (; system, x=Float64(v), samples=length(x), sat_fraction=sat / length(x),
                        timeouts=length(x) - length(solved),
                        spartacus_median=isempty(solved) ? NaN : median(y.spartacus for y in solved),
                        spartacus_max=isempty(solved) ? NaN : maximum(y.spartacus for y in solved),
                        pool_coverage=sat == 0 ? NaN : count(y -> y.inpool, x) / sat,
                        base_coverage=sat == 0 ? NaN : count(y -> y.inbase, x) / sat,
                        spartacus_total=sum(y.spartacus for y in x),
                        sequential_total=sum(y.sequential for y in x),
                        racing_total=sum(y.racing for y in x),
                        spartacus_wall_total=sum(y.wall for y in x),
                        racing_wall_total=sum(y.racing_wall for y in x),
                        spartacus_zero_time=count(y -> y.spartacus == 0, x),
                        spartacus_net_total=sum(y.net for y in x),
                        racing_net_total=sum(y.racing_net for y in x),
                        startup=startup,
                        mean_modaldepth=mean(y.modaldepth for y in x),
                        mean_alternation=mean(y.alternation for y in x)))
    end
    open(a["out"] * "_summary.csv", "w") do io
        println(io, join(string.(keys(first(summary))), ","))
        for y in summary
            println(io, join(values(y), ","))
        end
    end
    serialize(a["out"] * ".jls", Dict{String,Any}("settings" => a, "family" => family,
                                                  "base_sigma" => base["sigma"], "summary" => summary))
    println("[$(timestamp())] saved $(a["out"])_formulae.csv, _summary.csv and .jls")
    return nothing
end

random_race_main()
