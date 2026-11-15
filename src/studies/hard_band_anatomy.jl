# Probe P1: what are the hard instances made of?
#
# The formulae of a pipeline-v2 Spartacus sweep (regenerated from its seed)
# at the constraint levels in --ratios are run again through Spartacus, this
# time asking for the model, and for every formula this records:
#   - the verdict, time and branches (checked against the sweep's CSV);
#   - for satisfiable formulae: the witness found by Spartacus (worlds
#     reachable from the root, depth, branching), whether it fits the pool's
#     envelope (depth <= 2 in K/T, <= 3 in K4/S4; branching <= 6; <= 64
#     worlds), and its confirmation by the bitset checker;
#   - for timeouts: a second run with the diamond rule applied last
#     (--exp-ord=[@nAE|<) and the longer --long-timeout, to learn whether they
#     are satisfiable;
#   - the near-witness distance: the largest number of clauses satisfied by a
#     single model of the base (--size models of the sigma --sigma base, as in
#     the error tables) and, for satisfiable formulae, of the whole pool;
#   - cross-coverage: whether the witnesses of the OTHER formulae of the same
#     level satisfy this one, and an online-base simulation (formulae in
#     order, every witness added as it is found: is this formula settled by an
#     earlier witness?).
# Writes <out>_formulae.csv, <out>_summary.csv and <out>_witnesses.jls (the
# witnesses as BitsetModels, for the other probes).
#
# julia --project=. -t auto src/studies/hard_band_anatomy.jl --system K --run experiments/2026-11-11_22-15-31_v2 --out results/transition/K_anatomy

include(joinpath(@__DIR__, "transition_common.jl"))

function parse_anatomy_commandline()
    s = ArgParseSettings(; description="Anatomy of the hard band of a v2 Spartacus sweep")
    @add_arg_table s begin
        "--system"
        arg_type = Symbol
        required = true
        "--run"
        help = "Pipeline-v2 experiment folder (bases/ and spartacus/ inside)."
        arg_type = String
        required = true
        "--ratios"
        arg_type = Float64
        nargs = '+'
        default = [16.0, 24.0, 32.0, 48.0]
        "--sigma"
        arg_type = Float64
        default = 0.8
        "--size"
        arg_type = Int
        default = 512
        "--oneworld"
        arg_type = Int
        default = 16
        "--timeout"
        arg_type = Int
        default = 60
        "--long-timeout"
        help = "Timeout of the second run (diamond rule last) on timed-out formulae; 0 skips it."
        arg_type = Int
        default = 600
        "--skip-pool"
        help = "Do not score the whole pool (only the base)."
        action = :store_true
        "--out"
        arg_type = String
        required = true
    end
    return parse_args(s)
end

const DIA_LAST = ["--exp-ord=[@nAE|<"]

function anatomy_main()
    a = parse_anatomy_commandline()
    system = a["system"]
    run = a["run"]
    bp = load_base_and_pool(run, system, a["sigma"], a["size"], a["oneworld"])
    AP, B, M = bp.AP, bp.B, bp.M
    sweep = read_sweep_csv(joinpath(run, "spartacus", "$(system)_formulae.csv"))
    ss = sweep_settings(run, system)
    F = replay_sweep_formulae(AP, bp.ps; ratios=ss.ratios, samples=ss.samples, rng=ss.rng)
    println("[$(timestamp())] $(system): base $(length(B)) models, pool $(length(M)) models, " *
            "$(length(sweep)) sweep rows, $(nthreads()) threads")

    jobs = [(r, i) for r in a["ratios"] for i in 1:ss.samples]
    res = Vector{Any}(undef, length(jobs))
    done = Threads.Atomic{Int}(0)
    Threads.@threads :greedy for k in eachindex(jobs)
        r, i = jobs[k]
        φ = F[r][i]
        rec = sweep[(r, i)]
        st = spartacus_stats(φ; system, timeout=a["timeout"], showmodel=true)
        answer, t, model = st.answer, st.internal, st.model
        retried = false
        if isnothing(answer) && a["long-timeout"] > 0
            retried = true
            st2 = spartacus_stats(φ; system, timeout=a["long-timeout"], options=DIA_LAST, showmodel=true)
            answer2, t2, model2 = st2.answer, st2.internal, st2.model
        else
            answer2, t2, model2 = nothing, 0.0, nothing
        end
        witness = nothing
        worlds = raw_worlds = depth = branching = 0
        fits = false
        confirmed = false
        nodes = !isnothing(model) ? model : model2
        if !isnothing(nodes)
            w = spartacus_bitset_model(nodes, AP, system)
            worlds, raw_worlds, depth, branching = w.worlds, w.raw_worlds, w.depth, w.branching
            fits = worlds <= 64 && depth <= envelope_depth(system) && branching <= 6
            if !isnothing(w.model)
                f = BitsetFormula(φ, AP)
                confirmed = bitset_check(f, w.model)
                confirmed && (witness = w.model)
            end
        end
        cs = ClauseSet(φ, AP)
        L = length(cs)
        bestbase = maximum(nsat(cs, m) for m in B)
        issat = answer === true || answer2 === true
        bestpool = (issat && !a["skip-pool"]) ? maximum(nsat(cs, m) for m in M) : -1
        res[k] = (; ratio=r, i, answer, t, branches=st.branches, csv_answer=rec.answer,
                  csv_branches=rec.branches, csv_t=rec.spartacus, retried, answer2, t2,
                  worlds, raw_worlds, depth, branching, fits, confirmed, witness, L, bestbase, bestpool,
                  base_witness=bestbase == L)
        c = Threads.atomic_add!(done, 1) + 1
        c % 50 == 0 && (println("[$(timestamp())]   $(c)/$(length(jobs))"); flush(stdout))
    end

    # cross-coverage within each level
    cover = Dict{Tuple{Float64,Int},Tuple{Bool,Bool,Int}}()   # (covered by others, by earlier, hits of own witness)
    for r in a["ratios"]
        rows = sort(filter(x -> x.ratio == r, res); by=x -> x.i)
        W = [(x.i, x.witness) for x in rows if !isnothing(x.witness)]
        fs = Dict(x.i => BitsetFormula(F[r][x.i], AP) for x in rows)
        stack = Vector{UInt64}(undef, maximum(f.depth for f in values(fs)))
        hits = Dict(i => 0 for (i, _) in W)
        for x in rows
            f = fs[x.i]
            byother = false
            byearlier = false
            for (j, w) in W
                j == x.i && continue
                if bitset_check(f, w, stack)
                    byother = true
                    hits[j] += 1
                    j < x.i && (byearlier = true)
                end
            end
            cover[(r, x.i)] = (byother, byearlier, get(hits, x.i, 0))
        end
        # hits were accumulated while scanning; recompute own-witness hits after the loop
        for x in rows
            cover[(r, x.i)] = (cover[(r, x.i)][1], cover[(r, x.i)][2], get(hits, x.i, 0))
        end
    end

    mkpath(dirname(a["out"]))
    ans(x) = isnothing(x) ? "timeout" : string(x)
    open(a["out"] * "_formulae.csv", "w") do io
        println(io, "system,ratio,i,answer,spartacus_s,branches,csv_answer,csv_branches,csv_spartacus_s," *
                    "retried,answer_dialast,dialast_s,witness_raw_worlds,witness_worlds,witness_depth,witness_branching," *
                    "fits_envelope,confirmed,clauses,best_base_clauses,best_pool_clauses,base_witness," *
                    "covered_by_others,covered_by_earlier,own_witness_hits")
        for x in sort(res; by=y -> (y.ratio, y.i))
            c = cover[(x.ratio, x.i)]
            println(io, join([system, x.ratio, x.i, ans(x.answer), x.t, x.branches, ans(x.csv_answer),
                              x.csv_branches, x.csv_t, x.retried, x.retried ? ans(x.answer2) : "", x.t2, x.raw_worlds, x.worlds, x.depth,
                              x.branching, x.fits, x.confirmed, x.L, x.bestbase, x.bestpool, x.base_witness,
                              c[1], c[2], c[3]], ","))
        end
    end
    serialize(a["out"] * "_witnesses.jls",
              Dict{String,Any}("system" => system, "settings" => a,
                               "witnesses" => [(x.ratio, x.i, x.witness) for x in res if !isnothing(x.witness)]))

    med(v) = isempty(v) ? NaN : median(v)
    open(a["out"] * "_summary.csv", "w") do io
        println(io, "system,ratio,n,sat,unsat,timeouts,mismatches,retried,retry_sat,retry_unsat,retry_timeout," *
                    "sat_time_s,unsat_time_s,witnesses,witness_raw_worlds_median,witness_worlds_median,witness_worlds_max,witness_depth_max," *
                    "witness_branching_max,fits_envelope,confirmed,base_witness,best_base_median_fraction," *
                    "best_pool_median_fraction,covered_by_others,covered_by_earlier,own_hits_mean,own_hits_max")
        @printf("\n%-5s %4s %4s %4s %4s | %-14s | %-18s | %-16s | %-18s | %-14s\n", "L/N", "n", "sat", "uns", "t/o",
                "retry s/u/t", "witness raw/med/max d b", "fit conf base", "near base/pool", "cross oth/earl")
        for r in a["ratios"]
            rows = filter(x -> x.ratio == r, res)
            sat = filter(x -> x.answer === true, rows)
            uns = filter(x -> x.answer === false, rows)
            tos = filter(x -> isnothing(x.answer), rows)
            mism = count(x -> x.answer !== x.csv_answer, rows)
            rs, ru, rt = count(x -> x.answer2 === true, tos), count(x -> x.answer2 === false, tos),
                         count(x -> x.retried && isnothing(x.answer2), tos)
            wit = filter(x -> x.worlds > 0, rows)
            allsat = filter(x -> x.answer === true || x.answer2 === true, rows)
            c = [cover[(r, x.i)] for x in allsat]
            own = [cover[(r, x.i)][3] for x in rows if !isnothing(x.witness)]
            vals = [system, r, length(rows), length(sat), length(uns), length(tos), mism, count(x -> x.retried, rows),
                    rs, ru, rt, sum(x.t for x in sat; init=0.0), sum(x.t for x in uns; init=0.0), length(wit),
                    med([x.raw_worlds for x in wit]), med([x.worlds for x in wit]), maximum([x.worlds for x in wit]; init=0),
                    maximum([x.depth for x in wit]; init=0), maximum([x.branching for x in wit]; init=0),
                    count(x -> x.fits, wit), count(x -> x.confirmed, wit), count(x -> x.base_witness, allsat),
                    med([x.bestbase / x.L for x in allsat]),
                    med([x.bestpool / x.L for x in allsat if x.bestpool >= 0]),
                    count(y -> y[1], c), count(y -> y[2], c), isempty(own) ? NaN : mean(own),
                    maximum(own; init=0)]
            println(io, join(vals, ","))
            @printf("%-5.0f %4d %4d %4d %4d | %4d/%4d/%4d | %4.0f/%4.0f/%4d %2d %2d  | %3d %3d %3d      | %5.3f / %5.3f     | %4d / %4d\n",
                    r, length(rows), length(sat), length(uns), length(tos), rs, ru, rt, vals[15], vals[16],
                    vals[17], vals[18], vals[19], vals[20], vals[21], vals[22], vals[23], vals[24], vals[25], vals[26])
        end
    end
    println("[$(timestamp())] saved $(a["out"])_formulae.csv, _summary.csv and _witnesses.jls")
    return nothing
end

anatomy_main()
