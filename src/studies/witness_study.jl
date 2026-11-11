# Preliminary study: can model checking speed up Spartacus on hard formulae?
#
# For the random modal 3-CNF formulae of a src/modal_cnf_sweep.jl run (they are
# regenerated from the same settings and seed, and checked against the
# per-formula CSV of that run), and for every formula Spartacus proved
# satisfiable, this asks:
#   - does the whole model pool contain a witness (a model satisfying it)?
#   - does the base (the first --nbase models of --base) contain one?
#   - how long does the bitset checker take to find it, against Spartacus's own
#     solving time?
# and it estimates the time of a hybrid solver (base first, Spartacus only when
# the base has no witness) on the whole sweep, unsatisfiable formulae included.
#
# julia --project=. -t auto src/studies/witness_study.jl --formulae results/modal_cnf/K_formulae.csv --atoms 4 --depth 2 --pprop 0.5 --clauses 8 16 32 48 64 96 128 160 192 224 256 320 384 512 --samples 200 --system K --base results/modal_cnf/models_K_n_1024_sigma_0.8_deadends_32.jls --out results/witness/K

include(joinpath(@__DIR__, "..", "pipeline", "common.jl"))
include(joinpath(@__DIR__, "..", "utilities", "modal_cnf.jl"))
include(joinpath(@__DIR__, "..", "utilities", "bitset_check.jl"))

using Statistics

function parse_witness_commandline()
    s = ArgParseSettings(; description="Witness models for satisfiable 3-CNF formulae")
    @add_arg_table s begin
        "--formulae"
        help = "Per-formula CSV of a modal_cnf_sweep.jl run."
        arg_type = String
        required = true
        "--system"
        arg_type = Symbol
        default = :K
        "--atoms"
        arg_type = Int
        default = 4
        "--k"
        arg_type = Int
        default = 3
        "--depth"
        arg_type = Int
        default = 2
        "--pprop"
        arg_type = Float64
        default = 0.5
        "--clauses"
        help = "The --clauses of the sweep, in the same order."
        arg_type = Int
        nargs = '+'
        required = true
        "--samples"
        arg_type = Int
        default = 200
        "--rng"
        arg_type = Int
        default = 1312
        "--pool"
        help = "Model checked pool (pool_cache_*.jls); default: the 30k pool of --system."
        arg_type = String
        default = ""
        "--base"
        help = "Serialized vector of models; its first --nbase models are the base."
        arg_type = String
        required = true
        "--nbase"
        arg_type = Int
        default = 512
        "--out"
        help = "Output prefix: <out>_formulae.csv and <out>_summary.csv."
        arg_type = String
        required = true
    end
    return parse_args(s)
end

"Index of the first model of `B` satisfying `f`, or 0, and the time spent (seconds)."
function first_witness(f, B, stack)
    t0 = time_ns()
    for (j, b) in enumerate(B)
        bitset_check(f, b, stack) && return j, (time_ns() - t0) / 1e9
    end
    return 0, (time_ns() - t0) / 1e9
end

function witness_main()
    a = parse_witness_commandline()
    system = a["system"]
    AP = SoleLogics.Atom.(["p", "q", "r", "s", "t", "u", "v", "w", "x", "y", "z"][1:a["atoms"]])
    all(p -> p in PIPE_AP, AP) || error("the models interpret only $(string.(PIPE_AP))")

    # the sweep's formulae and Spartacus results
    lines = readlines(a["formulae"])
    header = split(lines[1], ',')
    col(name) = findfirst(==(name), header)
    rows = [split(l, ',') for l in lines[2:end] if !isempty(l)]
    # replay the sweep: same seed, same order of L
    rng = Xoshiro(a["rng"])
    F = Dict{Int,Vector{Any}}()
    for L in a["clauses"]
        F[L] = [randmodalcnf(rng, AP, L, a["k"], a["depth"], a["pprop"]) for _ in 1:a["samples"]]
    end
    for r in rows
        L, i = parse(Int, r[col("L")]), parse(Int, r[col("i")])
        length(syntaxstring(F[L][i])) == parse(Int, r[col("length")]) ||
            error("formula $(i) at L = $(L) does not match the sweep: check the generator settings")
    end
    println("[$(timestamp())] replayed and matched $(length(rows)) formulae of $(a["formulae"])")

    pool_path = isempty(a["pool"]) ?
        joinpath("data", "pool_cache", "pool_cache_system_$(system)_pool_30000x30000_N_15_D_10_H_20_rng_1604.jls") :
        a["pool"]
    P = [BitsetModel(m, PIPE_AP) for m in deserialize(pool_path)["E"]]
    B = [BitsetModel(m, PIPE_AP) for m in deserialize(a["base"])[1:a["nbase"]]]
    println("[$(timestamp())] pool $(length(P)) models, base $(length(B)) models, $(nthreads()) threads")

    out = Vector{Any}(undef, length(rows))
    Threads.@threads :dynamic for k in eachindex(rows)
        r = rows[k]
        L, i = parse(Int, r[col("L")]), parse(Int, r[col("i")])
        f = BitsetFormula(F[L][i], PIPE_AP)
        stack = Vector{UInt64}(undef, f.depth)
        answer = r[col("answer")]
        jb, tb = first_witness(f, B, stack)
        jp = answer == "true" ? first_witness(f, P, stack)[1] : 0
        out[k] = (; L, i, answer, spartacus=parse(Float64, r[col("internal_s")]),
                  base_witness=jb, base_time=tb, pool_witness=jp)
    end

    mkpath(dirname(a["out"]))
    open(a["out"] * "_formulae.csv", "w") do io
        println(io, "system,L,i,answer,spartacus_internal_s,base_witness,base_time_s,pool_witness")
        for x in out
            println(io, join([system, x.L, x.i, x.answer, x.spartacus, x.base_witness,
                              x.base_time, x.pool_witness], ","))
        end
    end

    # hybrid: the base first; Spartacus only when the base has no witness
    # (timed out formulae count with the timeout as their Spartacus time)
    open(a["out"] * "_summary.csv", "w") do io
        println(io, "system,L,ratio,satisfiable,pool_witness,base_witness," *
                    "spartacus_total_s,hybrid_total_s,speedup,witness_speedup_median")
        @printf("%-4s %5s %6s %6s %6s %6s %12s %12s %8s %10s\n", "", "L", "L/N", "sat", "pool", "base",
                "spartacus s", "hybrid s", "speedup", "per-hit x")
        for L in a["clauses"]
            r = filter(x -> x.L == L, out)
            sat = filter(x -> x.answer == "true", r)
            hits = filter(x -> x.base_witness > 0, sat)
            tsp = sum(x.spartacus for x in r)
            thy = sum(x.base_witness > 0 ? x.base_time : x.base_time + x.spartacus for x in r)
            perhit = isempty(hits) ? NaN :
                median(x.spartacus / max(x.base_time, 1e-9) for x in hits)
            println(io, join([system, L, L / a["atoms"], length(sat), count(x -> x.pool_witness > 0, sat),
                              length(hits), tsp, thy, tsp / thy, perhit], ","))
            @printf("%-4s %5d %6.1f %6d %6d %6d %12.3f %12.3f %8.2f %10.1f\n", system, L, L / a["atoms"],
                    length(sat), count(x -> x.pool_witness > 0, sat), length(hits), tsp, thy, tsp / thy, perhit)
        end
    end
    println("[$(timestamp())] saved $(a["out"])_formulae.csv and $(a["out"])_summary.csv")
    return nothing
end

witness_main()
