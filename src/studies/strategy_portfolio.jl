# Probe P2: how much does Spartacus's own strategy give on the hard band?
#
# The formulae of a pipeline-v2 Spartacus sweep (regenerated from its seed) at
# the constraint levels in --ratios are run through Spartacus under several
# configurations:
#   default   the sweep's configuration (profile 1a: lazy branching, pattern
#             blocking, no caching, diamonds before disjunctions);
#   dialast   the diamond rule applied last (--exp-ord=[@nAE|<), the "◇ last"
#             strategy of the Spartacus paper, Table 1;
#   nolazy    lazy branching off (--lazy=off);
#   caching   unsatisfiability caching on (--caching=on).
# For every level it reports the total time of each configuration (a timeout
# counts --timeout seconds), the number of timeouts, the virtual best (the
# per-formula minimum, what a race of all configurations on as many cores
# would achieve) and the virtual best raced with the base scan of the sweep
# (the base settles the formulae it has a witness for, in its scan time).
# Writes <out>_formulae.csv and <out>_summary.csv.
#
# julia --project=. -t auto src/studies/strategy_portfolio.jl --system K --run experiments/2026-11-11_22-15-31_v2 --out results/transition/K_portfolio

include(joinpath(@__DIR__, "transition_common.jl"))

const CONFIGS = [
    ("default", String[]),
    ("dialast", ["--exp-ord=[@nAE|<"]),
    ("nolazy", ["--lazy=off"]),
    ("caching", ["--caching=on"]),
]

function parse_portfolio_commandline()
    s = ArgParseSettings(; description="Spartacus strategies on the hard band of a v2 sweep")
    @add_arg_table s begin
        "--system"
        arg_type = Symbol
        required = true
        "--run"
        arg_type = String
        required = true
        "--ratios"
        arg_type = Float64
        nargs = '+'
        default = [16.0, 24.0, 32.0, 48.0, 64.0]
        "--configs"
        help = "Names among default, dialast, nolazy, caching."
        arg_type = String
        nargs = '+'
        default = ["default", "dialast", "nolazy", "caching"]
        "--timeout"
        arg_type = Int
        default = 60
        "--out"
        arg_type = String
        required = true
    end
    return parse_args(s)
end

function portfolio_main()
    a = parse_portfolio_commandline()
    system = a["system"]
    run = a["run"]
    configs = [c for c in CONFIGS if c[1] in a["configs"]]
    sweep = read_sweep_csv(joinpath(run, "spartacus", "$(system)_formulae.csv"))
    # the alphabet and the formula mixture are those of the sweep's pool
    base = deserialize(joinpath(run, "bases", "base_$(system)_sigma_0.8.jls"))
    ps = base["pool_settings"]
    AP = v2_alphabet(ps["letters"])
    ss = sweep_settings(run, system)
    F = replay_sweep_formulae(AP, ps; ratios=ss.ratios, samples=ss.samples, rng=ss.rng)
    println("[$(timestamp())] $(system): $(length(configs)) configurations, levels $(a["ratios"]), $(nthreads()) threads")

    jobs = [(r, i, c) for r in a["ratios"] for i in 1:ss.samples for c in eachindex(configs)]
    res = Vector{Any}(undef, length(jobs))
    done = Threads.Atomic{Int}(0)
    Threads.@threads :greedy for k in eachindex(jobs)
        r, i, c = jobs[k]
        name, opts = configs[c]
        st = spartacus_stats(F[r][i]; system, timeout=a["timeout"], options=opts)
        res[k] = (; ratio=r, i, config=name, answer=st.answer, branches=st.branches,
                  t=isnothing(st.answer) ? Float64(a["timeout"]) : st.internal)
        n = Threads.atomic_add!(done, 1) + 1
        n % 200 == 0 && (println("[$(timestamp())]   $(n)/$(length(jobs))"); flush(stdout))
    end

    mkpath(dirname(a["out"]))
    ans(x) = isnothing(x) ? "timeout" : string(x)
    open(a["out"] * "_formulae.csv", "w") do io
        println(io, "system,ratio,i,config,answer,spartacus_s,branches")
        for x in sort(res; by=y -> (y.ratio, y.i, y.config))
            println(io, join([system, x.ratio, x.i, x.config, ans(x.answer), x.t, x.branches], ","))
        end
    end

    names = first.(configs)
    open(a["out"] * "_summary.csv", "w") do io
        println(io, "system,ratio,n,default_mismatches," *
                    join(["$(n)_total_s,$(n)_timeouts" for n in names], ",") *
                    ",vbest_total_s,vbest_timeouts,base_witnesses,race_total_s,race_timeouts")
        @printf("\n%-5s %4s %5s | %s | %-12s | %-14s\n", "L/N", "n", "mism",
                join([@sprintf("%-16s", n * " s/t.o.") for n in names], " | "), "virtual best", "+ base race")
        for r in a["ratios"]
            rows = filter(x -> x.ratio == r, res)
            n = ss.samples
            mism = count(x -> x.config == "default" && x.answer !== sweep[(r, x.i)].answer, rows)
            percfg = Dict(nm => filter(x -> x.config == nm, rows) for nm in names)
            vb = Float64[]; vbt = 0; race = Float64[]; racet = 0; bw = 0
            for i in 1:n
                ts = [x.t for x in rows if x.i == i]
                answers = [x.answer for x in rows if x.i == i]
                t = minimum(ts)
                solved = any(!isnothing, answers)
                push!(vb, t); solved || (vbt += 1)
                rec = sweep[(r, i)]
                if rec.base_witness
                    bw += 1
                    push!(race, min(t, rec.base_scan))
                else
                    push!(race, t); solved || (racet += 1)
                end
            end
            vals = Any[system, r, n, mism]
            for nm in names
                push!(vals, sum(x.t for x in percfg[nm]))
                push!(vals, count(x -> isnothing(x.answer), percfg[nm]))
            end
            append!(vals, [sum(vb), vbt, bw, sum(race), racet])
            println(io, join(vals, ","))
            @printf("%-5.0f %4d %5d | %s | %8.1f s %2d | %8.1f s %2d\n", r, n, mism,
                    join([@sprintf("%9.1f s %3d  ", vals[4 + 2k - 1], vals[4 + 2k]) for k in eachindex(names)], " | "),
                    sum(vb), vbt, sum(race), racet)
        end
    end
    println("[$(timestamp())] saved $(a["out"])_formulae.csv and _summary.csv")
    return nothing
end

portfolio_main()
