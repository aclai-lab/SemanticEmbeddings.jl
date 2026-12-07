# Race against spartacus.
#
# For every formula height h in [1,maxheight], --nformulae random pairs (φ1, φ2)
# of alternating formulae (as in src/hybrid_check.jl). 
# 
# With --conjuncts m1 m2 etc., the points are the number of conjuncts instead:
# --conjuncts m1 m2 etc. is a version of the code where each formula is a 
# conjunction ψ₁ ∧ … ∧ ψₘ of m alternating formulae of height --conjheight,
# so a model must satisfy all m formulae at once 
#
# For each pair, spartacus decides the problem in the given logic and the 
# answers are cached in experimental/race/cache, so every σ and size resuses them.
# 
# Then, the base is scanned with the bitset checker until a model certifies the 
# positive answer (for sat, equiv or entail); note that the scan is times on 
# one core. 
#
# We keep track of four times, averaged per height;
# 1) embedding; the scan until the first certificate
# 2) spartacus; spartacus' own total time
# 3) hybrid: the scan, then spartacus if nothing certifies 
# 4) race: both spartacus and the scan, side by side (min(scan, spartacus) if certified, else spartacus)
#
# Pairs on which Spartacus reaches time-out are left out of the times and counted.
# The generated csv also gives the means on the positive pairs alone (sat, not equivalent, not entailed).
#
# Example of run from the root of the project
# julia --project=. -t 24 experimental/race/race.jl --system K --simthreshold 0.6 --size 64 --problem SAT

using ArgParse
using Printf
using Random
using Serialization
using Statistics
using StatsBase
using SoleLogics

include(joinpath(@__DIR__, "bitset_check.jl"))
include(joinpath(@__DIR__, "spartacus_timed.jl"))
include(joinpath(@__DIR__, "..", "..", "src", "utilities", "alternating_formulas.jl"))

function parse_race_commandline()
    s = ArgParseSettings(; description="Race of a transformation base against Spartacus")
    @add_arg_table s begin
        "--system"
        arg_type = Symbol
        required = true
        "--simthreshold"
        arg_type = Float64
        required = true
        "--simmeasure"
        arg_type = String
        default = "cosine"
        "--size"
        help = "Models of the base used (its first ones)."
        arg_type = Int
        required = true
        "--filesize"
        help = "Size in the name of the base file."
        arg_type = Int
        default = 1100
        "--problem"
        help = "SAT, EQUIV or ENTAIL."
        arg_type = Symbol
        required = true
        "--maxheight"
        arg_type = Int
        default = 20
        "--conjuncts"
        help = "Numbers of conjuncts m (the points of the x axis); when given, --maxheight is ignored."
        arg_type = Int
        nargs = '*'
        default = Int[]
        "--modaldepth"
        help = "half: the modal depth of every formula is exactly ⌊h/2⌋ + 1, the alternating modalities of its spine (h its height, or the height of each conjunct); free: up to h, as src/hybrid_check.jl."
        arg_type = String
        default = "half"
        "--conjheight"
        help = "Height of each conjunct."
        arg_type = Int
        default = 10
        "--nformulae"
        help = "Pairs per point (height, or number of conjuncts)."
        arg_type = Int
        default = 10000
        "--timeout"
        help = "Spartacus timeout, in seconds."
        arg_type = Int
        default = 60
        "--rng"
        arg_type = Int
        default = 676
    end
    return parse_args(s)
end

# the letters of the models of the transformation bases
# (src/make_transformation_base.jl); src/hybrid_check.jl used a..e, which are
# false in every world of these models
const AP = Atom.(["p", "q", "r", "s", "t"])
const OPERATORS = Vector{Connective}([∧, ∨, →, ¬, ◊, □])

"""
The pairs of one point, the same for every logic, σ and size: alternating
formulae of height `x`, or, when `conjheight > 0`, conjunctions of `x`
alternating formulae of height `conjheight`.
"""
function formula_pairs(x, n, seed, problem; conjheight=0, modaldepth="half")
    rng = Xoshiro(seed + 1000 * x + (problem == :SAT ? 1 : problem == :EQUIV ? 2 : 3) + (conjheight > 0 ? 500_000 : 0))
    leaves = vcat(AP, [⊤, ⊥])
    leaf = r -> StatsBase.sample(r, leaves, StatsBase.uweights(length(leaves)))
    # the spine of an alternating formula of height h holds ⌊h/2⌋ + 1 alternating
    # modalities; with modaldepth = "half" nothing else in the formula is modal
    md = h -> modaldepth == "half" ? h ÷ 2 + 1 : h
    alt = h -> randalternatingformula(rng, h, AP, OPERATORS; maxmodaldepth=md(h),
                                      opweights=StatsBase.uweights(length(OPERATORS)), basecase=leaf)
    formula = conjheight > 0 ? () -> reduce(∧, [alt(conjheight) for _ in 1:x]) : () -> alt(x)
    return [(formula(), formula()) for _ in 1:n]
end

"Spartacus's answers and times for the pairs, computed once and cached on disk."
function spartacus_answers(pairs, a, point)
    dir = joinpath(@__DIR__, "cache")
    mkpath(dir)
    file = joinpath(dir, "spartacus_$(a["system"])_$(a["problem"])_$(point)_n_$(length(pairs))_" *
                         "t_$(a["timeout"])_rng_$(a["rng"]).jls")
    isfile(file) && return deserialize(file)
    answers = Vector{Union{Nothing,Bool}}(undef, length(pairs))
    times = zeros(length(pairs))
    Threads.@threads :dynamic for i in eachindex(pairs)
        r = spartacus_run(spartacus_query(a["problem"], pairs[i]...); system=a["system"], timeout=a["timeout"])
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
    system, problem, size = a["system"], a["problem"], a["size"]
    σ = a["simthreshold"]
    file = joinpath("data", "transformation_base",
                    "adv_emb_system_$(system)_n_$(a["filesize"])_smeasure_$(a["simmeasure"])_similarity_" *
                    "sthreshold_$(Int(round(σ * 1000))).jls")
    base = [BitsetModel(m, AP) for m in deserialize(file)[1:size]]
    println("$(system), σ = $(σ), $(size) models, $(problem)")

    conj = !isempty(a["conjuncts"])
    xs = conj ? a["conjuncts"] : collect(1:a["maxheight"])
    xname = conj ? "conjuncts" : "height"
    conj && println("conjunctions of m alternating formulae of height $(a["conjheight"]), m in $(xs)")

    rows = []
    perpair = []
    false_certificates = 0
    for x in xs
        pairs = formula_pairs(x, a["nformulae"], a["rng"], problem; conjheight=conj ? a["conjheight"] : 0,
                              modaldepth=a["modaldepth"])
        sp = spartacus_answers(pairs, a, (conj ? "conj_$(x)_of_h_$(a["conjheight"])" : "h_$(x)") * "_md_$(a["modaldepth"])")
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
        tsp = [max(sp.times[i], 0.0005) for i in solved]
        temb = scan[solved]
        thyb = [certified[i] ? scan[i] : scan[i] + max(sp.times[i], 0.0005) for i in solved]
        trace = [certified[i] ? min(scan[i], max(sp.times[i], 0.0005)) : max(sp.times[i], 0.0005) for i in solved]
        timeouts = n - length(solved)
        # the positive pairs alone: the only ones a model can certify
        pos = [k for (k, i) in enumerate(solved) if sp.answers[i] === true]
        posmean(v) = isempty(pos) ? NaN : 1000mean(v[pos])
        # the per-pair times, for statistics other than the mean
        push!(perpair, (; x, scan, position, solved, tsp, temb, thyb, trace))
        push!(rows, (; x, height=conj ? a["conjheight"] : x, conjuncts=conj ? x : 1,
                     modaldepth=a["modaldepth"] == "half" ? (conj ? a["conjheight"] : x) ÷ 2 + 1 : -1, pairs=n, solved=length(solved), timeouts,
                     timeouts_certified=count(i -> isnothing(sp.answers[i]) && certified[i], 1:n),
                     certified=count(certified[solved]), positives=count(i -> sp.answers[i] === true, solved),
                     embedding_ms=1000mean(temb), spartacus_ms=1000mean(tsp), hybrid_ms=1000mean(thyb),
                     race_ms=1000mean(trace), embedding_pos_ms=posmean(temb), spartacus_pos_ms=posmean(tsp),
                     race_pos_ms=posmean(trace),
                     # medians: robust to the few calls on which Spartacus takes seconds
                     embedding_med_ms=1000median(temb), spartacus_med_ms=1000median(tsp),
                     hybrid_med_ms=1000median(thyb), race_med_ms=1000median(trace)))
        r = rows[end]
        @printf("  %s = %2d: certified %5d of %5d positives, timeouts %d; ms: embedding %.4f, spartacus %.3f, hybrid %.4f, race %.4f\n",
                xname, x, r.certified, r.positives, timeouts, r.embedding_ms, r.spartacus_ms, r.hybrid_ms, r.race_ms)
        flush(stdout)
    end
    false_certificates == 0 || @warn "$(false_certificates) certificates contradict Spartacus: check the logic's models"

    out = joinpath(@__DIR__, "results")
    mkpath(out)
    name = "$(system)_sigma_$(σ)_size_$(size)_$(problem)" * (conj ? "_conj_h_$(a["conjheight"])" : "")
    open(joinpath(out, name * ".csv"), "w") do io
        println(io, join(string.(keys(first(rows))), ","))
        foreach(r -> println(io, join(values(r), ",")), rows)
    end
    mkpath(joinpath(@__DIR__, "cache", "pairs"))
    serialize(joinpath(@__DIR__, "cache", "pairs", name * ".jls"), perpair)
    title = Dict(:SAT => "Satisfiability", :EQUIV => "Equivalence", :ENTAIL => "Entailment")[problem]
    coords(f) = join("($(r.x),$(f(r)))" for r in rows)
    open(joinpath(out, name * ".tex"), "w") do io
        print(io, """
        \\begin{tikzpicture}
        \\begin{axis}[
            title={$(title), $(system), \$\\sigma = $(σ)\$, $(size) models},
            xlabel={$(conj ? "Conjuncts \$m\$ (height $(a["conjheight"]) each)" : "Formula height")}, ylabel={Mean time per pair (ms)},
            xmin=$(first(xs)), xmax=$(last(xs)), ymode=log,
            legend pos=outer north east, ymajorgrids=true, grid style=dashed,
        ]
        \\addplot[color=blue, mark=square] coordinates {$(coords(r -> r.embedding_ms))};
        \\addplot[color=red, mark=square] coordinates {$(coords(r -> r.spartacus_ms))};
        \\addplot[color=green!60!black, mark=square] coordinates {$(coords(r -> r.hybrid_ms))};
        \\addplot[color=black, mark=o, dashed] coordinates {$(coords(r -> r.race_ms))};
        \\legend{embedding, spartacus, hybrid, race}
        \\end{axis}
        \\end{tikzpicture}
        """)
    end
    println("saved $(joinpath(out, name)).{csv,tex}")
end

race_main()
