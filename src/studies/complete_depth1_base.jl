# Probe P4: the exhaustive representation base for modal depth 1.
#
# Over N letters, a model matters to a formula of modal depth 1 only through
# the valuation of its root and the SET of valuations of the root's
# successors. Up to bisimulation there are therefore 2^N * 2^(2^N) such models
# (for N = 4: 2^20, about a million), and the base can contain them all: the
# truth of a depth-1 literal over all of them is one bit vector of 2^20 bits
# (128 KB), computed once per literal, and the truth of a 3-CNF formula is the
# AND over its clauses of the OR of their literals' vectors. Any set bit is a
# witness; no set bit is a proof of unsatisfiability. So the base decides both
# answers exactly, with a few million word operations per formula.
#
# Systems: K and K4 coincide on depth-1 formulae (a star is transitive), as
# do T, S4 and S5 (a reflexive star whose leaves see themselves is enough for
# the root: in the reflexive case the root is its own successor, so a box at
# the root also constrains the root), and D and D4 (serial: the root must have
# at least one successor, so the models with an empty successor set are
# excluded).
#
# Random depth-1 3-CNF formulae (same generator as the pipeline, modal depth 1)
# at the levels in --ratios are decided by the complete base and by Spartacus;
# the script reports agreement, the time of both, the share of satisfiable
# formulae and the size of the smallest witness. Writes <out>_formulae.csv and
# <out>_summary.csv.
#
# julia --project=. -t auto src/studies/complete_depth1_base.jl --system K --out results/transition/K_depth1

include(joinpath(@__DIR__, "transition_common.jl"))

function parse_depth1_commandline()
    s = ArgParseSettings(; description="Complete depth-1 base against Spartacus")
    @add_arg_table s begin
        "--system"
        arg_type = Symbol
        required = true
        "--letters"
        arg_type = Int
        default = 4
        "--ratios"
        arg_type = Float64
        nargs = '+'
        default = [8.0, 12.0, 16.0, 24.0, 32.0, 48.0, 64.0, 96.0]
        "--pprops"
        arg_type = Float64
        nargs = '+'
        default = [0.0, 0.5]
        "--samples"
        arg_type = Int
        default = 100
        "--timeout"
        arg_type = Int
        default = 60
        "--rng"
        arg_type = Int
        default = 2024
        "--out"
        arg_type = String
        required = true
    end
    return parse_args(s)
end

# Model index: i = S * 2^N + v, with v the root valuation (N bits) and S the
# set of successor valuations (2^N bits). Bit i of a vector of 2^(N + 2^N) bits.

struct CompleteBase
    N::Int
    reflexive::Bool
    serial::Bool
    nbits::Int
    words::Int
    cache::Dict{String,Vector{UInt64}}
    lock::ReentrantLock
end
CompleteBase(N::Int, reflexive::Bool, serial::Bool=false) = (nb = 1 << (N + (1 << N));
    CompleteBase(N, reflexive, serial, nb, nb >> 6, Dict{String,Vector{UInt64}}(), ReentrantLock()))

"The valuations (as integers) that satisfy a propositional clause (a disjunction of literals)."
function valuation_mask(cb::CompleteBase, C, AP)
    lits = disjuncts(C)
    mask = 0
    for v in 0:((1 << cb.N) - 1)
        ok = false
        for l in lits
            neg = l isa SyntaxBranch && token(l) == NEGATION
            p = neg ? children(l)[1] : l
            a = findfirst(==(p), AP)
            isnothing(a) && error("not a propositional literal: $(syntaxstring(l))")
            ((v >> (a - 1)) & 1 == 1) != neg && (ok = true; break)
        end
        ok && (mask |= 1 << v)
    end
    return mask
end

"The 2^(N+2^N)-bit vector of a depth-1 literal: where it is true."
function literal_vector(cb::CompleteBase, lit, AP)
    neg = lit isa SyntaxBranch && token(lit) == NEGATION
    body = neg ? children(lit)[1] : lit
    # the key ignores the order of the disjuncts inside a box
    key = (neg ? "~" : "") * (body isa Atom ? syntaxstring(body) :
                              "[]" * join(sort(syntaxstring.(disjuncts(children(body)[1]))), "|"))
    cached = lock(cb.lock) do
        get(cb.cache, key, nothing)
    end
    isnothing(cached) || return cached
    vec = zeros(UInt64, cb.words)
    nv = 1 << cb.N
    if body isa Atom
        a = findfirst(==(body), AP)
        for i in 0:(cb.nbits - 1)
            v = i & (nv - 1)
            (((v >> (a - 1)) & 1) == 1) != neg && (vec[(i >> 6) + 1] |= UInt64(1) << (i & 63))
        end
    elseif body isa SyntaxBranch && token(body) == BOX
        sat = valuation_mask(cb, children(body)[1], AP)
        for i in 0:(cb.nbits - 1)
            v = i & (nv - 1)
            S = i >> cb.N
            boxtrue = (S & ~sat) == 0 && (!cb.reflexive || ((sat >> v) & 1) == 1)
            boxtrue != neg && (vec[(i >> 6) + 1] |= UInt64(1) << (i & 63))
        end
    else
        error("not a depth-1 literal: $(syntaxstring(lit))")
    end
    lock(cb.lock) do
        cb.cache[key] = vec
    end
    return vec
end

"Decide `φ` (a depth-1 CNF): (satisfiable, smallest witness worlds, seconds)."
function decide(cb::CompleteBase, φ, AP, acc::Vector{UInt64}, cl::Vector{UInt64})
    t0 = time_ns()
    fill!(acc, typemax(UInt64))
    for C in cnf_clauses(φ)
        lits = disjuncts(C)
        fill!(cl, UInt64(0))
        for l in lits
            v = literal_vector(cb, l, AP)
            @inbounds @simd for w in eachindex(cl)
                cl[w] |= v[w]
            end
        end
        @inbounds @simd for w in eachindex(acc)
            acc[w] &= cl[w]
        end
    end
    if cb.serial
        # the models with an empty successor set (S = 0) are the first 2^N bits
        acc[1] &= ~((UInt64(1) << (1 << cb.N)) - 1)
    end
    sat = any(!=(UInt64(0)), acc)
    worlds = 0
    if sat
        # the smallest witness: fewest successor valuations S among the set bits;
        # a word holds 64 / 2^N consecutive values of S, 2^N root valuations each
        nv = 1 << cb.N
        per = 64 ÷ nv
        chunk = nv == 64 ? typemax(UInt64) : (UInt64(1) << nv) - 1
        best = typemax(Int)
        for w in eachindex(acc)
            x = acc[w]
            x == 0 && continue
            for j in 0:(per - 1)
                ((x >> (j * nv)) & chunk) == 0 && continue
                best = min(best, count_ones((w - 1) * per + j) + 1)
            end
        end
        worlds = best
    end
    return sat, worlds, (time_ns() - t0) / 1e9
end

function depth1_main()
    a = parse_depth1_commandline()
    system = a["system"]
    N = a["letters"]
    N <= 4 || error("the complete base needs 2^(N + 2^N) bits: N = $(N) is too large")
    AP = v2_alphabet(N)
    cb = CompleteBase(N, system in (:T, :S4, :S5), system in (:D, :D4))
    println("[$(timestamp())] $(system): complete depth-1 base of $(cb.nbits) models ($(cb.words) words per vector), $(nthreads()) threads")

    rng = Xoshiro(a["rng"])
    jobs = []
    for r in a["ratios"], i in 1:a["samples"]
        L = max(1, round(Int, r * N))
        push!(jobs, (r, i, randmodalcnf(rng, AP, L, 3, 1, rand(rng, a["pprops"]))))
    end
    # warm the literal cache sequentially (72 literals at most for N = 4)
    for (_, _, φ) in jobs, C in cnf_clauses(φ)
        for l in disjuncts(C)
            literal_vector(cb, l, AP)
        end
    end
    println("[$(timestamp())] $(length(cb.cache)) literal vectors cached")

    res = Vector{Any}(undef, length(jobs))
    Threads.@threads :greedy for k in eachindex(jobs)
        r, i, φ = jobs[k]
        acc = Vector{UInt64}(undef, cb.words)
        cl = Vector{UInt64}(undef, cb.words)
        sat, worlds, t = decide(cb, φ, AP, acc, cl)
        st = spartacus_stats(φ; system, timeout=a["timeout"])
        res[k] = (; ratio=r, i, sat, worlds, t, answer=st.answer,
                  spartacus=isnothing(st.answer) ? Float64(a["timeout"]) : st.internal, wall=st.wall)
    end

    mkpath(dirname(a["out"]))
    ans(x) = isnothing(x) ? "timeout" : string(x)
    open(a["out"] * "_formulae.csv", "w") do io
        println(io, "system,ratio,i,base_sat,witness_worlds,base_s,spartacus_answer,spartacus_s,spartacus_wall_s")
        for x in sort(res; by=y -> (y.ratio, y.i))
            println(io, join([system, x.ratio, x.i, x.sat, x.worlds, x.t, ans(x.answer), x.spartacus, x.wall], ","))
        end
    end
    open(a["out"] * "_summary.csv", "w") do io
        println(io, "system,ratio,n,sat,agree,disagree,spartacus_timeouts,base_median_s,base_max_s," *
                    "spartacus_median_s,spartacus_max_s,spartacus_wall_median_s,witness_worlds_median,witness_worlds_max")
        @printf("\n%-5s %4s %4s %6s %4s | %-20s | %-28s | %-10s\n", "L/N", "n", "sat", "agree", "t/o",
                "base med/max", "Spartacus own med/max, wall", "witness w")
        for r in a["ratios"]
            rows = filter(x -> x.ratio == r, res)
            agree = count(x -> x.answer === x.sat, rows)
            dis = count(x -> !isnothing(x.answer) && x.answer !== x.sat, rows)
            tos = count(x -> isnothing(x.answer), rows)
            w = [x.worlds for x in rows if x.sat]
            vals = [system, r, length(rows), count(x -> x.sat, rows), agree, dis, tos,
                    median(x.t for x in rows), maximum(x.t for x in rows),
                    median(x.spartacus for x in rows), maximum(x.spartacus for x in rows),
                    median(x.wall for x in rows), isempty(w) ? NaN : median(w), maximum(w; init=0)]
            println(io, join(vals, ","))
            @printf("%-5.0f %4d %4d %6d %4d | %8s / %8s  | %8s / %8s, %8s | %4.0f / %3d\n", r, length(rows), vals[4],
                    agree, tos, fmt_time(vals[8]), fmt_time(vals[9]), fmt_time(vals[10]), fmt_time(vals[11]),
                    fmt_time(vals[12]), vals[13], vals[14])
        end
    end
    println("[$(timestamp())] saved $(a["out"])_formulae.csv and _summary.csv")
    return nothing
end

depth1_main()
