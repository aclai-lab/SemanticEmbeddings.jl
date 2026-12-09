# The race against Spartacus (Fig. 4) for one logic and one problem.
#
# For every formula height h from 1 to 30, 10^4 random pairs (φ1, φ2) of alternating
# formulae of height h and modal depth ⌊h/2⌋ + 1, over the letters of the models; the
# pairs depend only on the problem and the height, so every logic sees the same ones.
#
# For each pair, Spartacus decides the problem in the given logic, timed by its own
# clock; its answers are cached in data/race_cache. Then the first 32 models of the
# 0.9-separated base of the logic are scanned with the bitset checker until a model
# certifies the positive answer (satisfiable, not equivalent, not entailed); the scan
# is timed on one core. Per height, the CSV gives the mean (and median) time per pair of
# 1) embedding: the scan until the first certificate, or the whole base;
# 2) spartacus: Spartacus's own total time;
# 3) hybrid (the paper's): the scan, then Spartacus if nothing certifies;
# 4) race: both side by side (min(scan, Spartacus) if certified, else Spartacus).
# Pairs on which Spartacus reaches its timeout are counted and left out of the times.
#
# From the root of the project (driver/race.sh runs the three panels of Fig. 4):
#   julia --project=. -t 16 src/race/race.jl --system S4 --problem SAT

using ArgParse
using Printf
using Random
using Serialization
using Statistics
using StatsBase
using SoleLogics

include(joinpath(@__DIR__, "..", "utilities", "bitset_check.jl"))
include(joinpath(@__DIR__, "spartacus_timed.jl"))
include(joinpath(@__DIR__, "..", "utilities", "alternating_formulas.jl"))

function parse_race_commandline()
    s = ArgParseSettings(; description="Race of a transformation base against Spartacus")
    @add_arg_table s begin
        "--system"
        help = "K, K4, T or S4."
        arg_type = Symbol
        required = true
        "--problem"
        help = "SAT, EQUIV or ENTAIL."
        arg_type = Symbol
        required = true
    end
    return parse_args(s)
end

const SIGMA = 0.9         # the base: its threshold ...
const SIZE = 32           # ... and the number of its models used (its first ones)
const MAXHEIGHT = 30      # heights 1..MAXHEIGHT
const NFORMULAE = 10_000  # pairs per height
const TIMEOUT = 60        # Spartacus's timeout, in seconds
const RNG = 676           # seed of the pairs

# the letters of the models of the transformation bases
const AP = Atom.(["p", "q", "r", "s", "t"])
const OPERATORS = Vector{Connective}([∧, ∨, →, ¬, ◊, □])

"The pairs of height `h` for `problem`: the same for every logic."
function formula_pairs(h, problem)
    rng = Xoshiro(RNG + 1000 * h + (problem == :SAT ? 1 : problem == :EQUIV ? 2 : 3))
    leaves = vcat(AP, [⊤, ⊥])
    leaf = r -> StatsBase.sample(r, leaves, StatsBase.uweights(length(leaves)))
    # the spine of an alternating formula of height h holds ⌊h/2⌋ + 1 alternating
    # modalities, and nothing else in the formula is modal
    alt = () -> randalternatingformula(rng, h, AP, OPERATORS; maxmodaldepth=h ÷ 2 + 1,
                                       opweights=StatsBase.uweights(length(OPERATORS)), basecase=leaf)
    return [(alt(), alt()) for _ in 1:NFORMULAE]
end

"Spartacus's answers and times for the pairs of height `h`, computed once and cached on disk."
function spartacus_answers(pairs, system, problem, h)
    dir = joinpath("data", "race_cache")
    mkpath(dir)
    file = joinpath(dir, "spartacus_$(system)_$(problem)_h_$(h)_md_half_n_$(length(pairs))_t_$(TIMEOUT)_rng_$(RNG).jls")
    isfile(file) && return deserialize(file)
    answers = Vector{Union{Nothing,Bool}}(undef, length(pairs))
    times = zeros(length(pairs))
    Threads.@threads :dynamic for i in eachindex(pairs)
        r = spartacus_run(spartacus_query(problem, pairs[i]...); system, timeout=TIMEOUT)
        answers[i] = r.answer
        times[i] = r.internal
    end
    result = (; answers, times)
    serialize(file * ".partial", result)
    mv(file * ".partial", file; force=true)
    return result
end

"Index of the first model certifying the positive answer, or 0."
function first_certificate(problem, f1, f2, base, stack)
    for (k, m) in enumerate(base)
        t1 = bitset_check(f1, m, stack)
        problem == :SAT && t1 && return k
        problem == :EQUIV && t1 != bitset_check(f2, m, stack) && return k
        problem == :ENTAIL && t1 && !bitset_check(f2, m, stack) && return k
    end
    return 0
end

"Seconds taken by `f()`, repeated until the measurement lasts at least 20 μs."
function timed(f)
    f()   # compiled and warm
    reps = 1
    while true
        t0 = time_ns()
        for _ in 1:reps
            f()
        end
        dt = (time_ns() - t0) / 1e9
        dt >= 2e-5 && return dt / reps
        reps *= 4
    end
end

function race_main()
    a = parse_race_commandline()
    system, problem = a["system"], a["problem"]
    file = joinpath("data", "transformation_base",
                    "adv_emb_system_$(system)_n_1100_smeasure_cosine_similarity_sthreshold_$(Int(round(SIGMA * 1000))).jls")
    base = [BitsetModel(m, AP) for m in deserialize(file)[1:SIZE]]
    println("$(system), σ = $(SIGMA), $(SIZE) models, $(problem)")

    rows = []
    false_certificates = 0
    for h in 1:MAXHEIGHT
        pairs = formula_pairs(h, problem)
        sp = spartacus_answers(pairs, system, problem, h)
        n = length(pairs)
        position = zeros(Int, n)
        scan = zeros(n)
        Threads.@threads :dynamic for i in 1:n
            f1, f2 = BitsetFormula(pairs[i][1], AP), BitsetFormula(pairs[i][2], AP)
            stack = Vector{UInt64}(undef, max(f1.depth, f2.depth))
            position[i] = first_certificate(problem, f1, f2, base, stack)
            scan[i] = timed(() -> first_certificate(problem, f1, f2, base, stack))
        end
        certified = position .> 0
        # a certificate is a model, so Spartacus must find the positive answer too
        false_certificates += count(i -> certified[i] && sp.answers[i] === false, 1:n)
        solved = findall(!isnothing, sp.answers)
        # Spartacus's clock has 1 ms resolution: a reading of 0 counts 0.5 ms
        tsp = [max(sp.times[i], 0.0005) for i in solved]
        temb = scan[solved]
        thyb = [certified[i] ? scan[i] : scan[i] + max(sp.times[i], 0.0005) for i in solved]
        trace = [certified[i] ? min(scan[i], max(sp.times[i], 0.0005)) : max(sp.times[i], 0.0005) for i in solved]
        timeouts = n - length(solved)
        push!(rows, (; height=h, modaldepth=h ÷ 2 + 1, pairs=n, solved=length(solved), timeouts,
                     certified=count(certified[solved]), positives=count(i -> sp.answers[i] === true, solved),
                     embedding_ms=1000mean(temb), spartacus_ms=1000mean(tsp), hybrid_ms=1000mean(thyb),
                     race_ms=1000mean(trace),
                     # medians: robust to the few calls on which Spartacus takes seconds
                     embedding_med_ms=1000median(temb), spartacus_med_ms=1000median(tsp),
                     hybrid_med_ms=1000median(thyb), race_med_ms=1000median(trace)))
        r = rows[end]
        @printf("  height = %2d: certified %5d of %5d positives, timeouts %d; ms: embedding %.4f, spartacus %.3f, hybrid %.4f, race %.4f\n",
                h, r.certified, r.positives, timeouts, r.embedding_ms, r.spartacus_ms, r.hybrid_ms, r.race_ms)
        flush(stdout)
    end
    false_certificates == 0 || @warn "$(false_certificates) certificates contradict Spartacus: check the logic's models"

    name = "$(system)_sigma_$(SIGMA)_size_$(SIZE)_$(problem)"
    out = joinpath("results", "race")
    mkpath(out)
    open(joinpath(out, name * ".csv"), "w") do io
        println(io, join(string.(keys(first(rows))), ","))
        foreach(r -> println(io, join(values(r), ",")), rows)
    end
    println("saved $(joinpath(out, name)).csv")
end

race_main()
