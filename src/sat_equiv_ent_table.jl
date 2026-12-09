# Error table for one base size (driver/make_sat_equiv_ent_tables.sh runs it for
# every size). For each logic, we draw --nformulae random pairs (φ1, φ2) and ask
# Spartacus whether φ1 is satisfiable, whether φ1 and φ2 are equivalent and whether
# φ1 entails φ2. Then we answer the same questions with the first --subsize models
# of each base (one base per threshold) and count tp, tn, fp, fn against Spartacus.
#
# Spartacus's answers only depend on the logic and the pairs, not on the base, so
# they are cached in data/tables/spartacus_cache; --spartacusonly fills the cache and
# exits (the driver does this once, before running the sizes in parallel). Pairs on
# which Spartacus times out are left out of the counts.
#
# The table is saved in data/tables, as an array indexed by
# [logic, problem (sat=1, equiv=2, entail=3), threshold, (tp=1, tn=2, fp=3, fn=4)].

using Base.Threads
using ArgParse
using Dates
using Random
using Serialization
using StatsBase
using SoleLogics

include(joinpath("utilities", "spartacus.jl"))
include(joinpath("utilities", "bitset_check.jl"))

function parse_commandline()
    settings = ArgParseSettings(; description="Error table for one base size")
    ArgParse.@add_arg_table settings begin
        "--size"
        help = "Size in the name of the base files."
        arg_type = Int
        required = true
        "--subsize"
        help = "Number of models of each base used (its first ones)."
        arg_type = Int
        required = true
        "--simthresholds"
        help = "Thresholds of the bases, one column each."
        arg_type = Float64
        nargs = '+'
        required = true
        "--simmeasures"
        help = "Similarity measure of each base."
        arg_type = Symbol
        nargs = '+'
        required = true
        "--maxheight"
        help = "Maximum height of the formulae."
        arg_type = Int
        required = true
        "--maxmodalheight"
        help = "Maximum modal depth of the formulae."
        arg_type = Int
        required = true
        "--systems"
        help = "Logics: K, K4, T, S4."
        arg_type = Symbol
        nargs = '+'
        required = true
        "--nformulae"
        help = "Pairs of formulae per logic."
        arg_type = Int
        required = true
        "--spartacusonly"
        help = "Only compute and cache Spartacus's answers, then exit."
        action = :store_true
        "--rng"
        help = "Seed of the formulae."
        arg_type = Int
        required = true
    end
    return parse_args(settings)
end

settings = parse_commandline()
TOTN = settings["size"]
N = settings["subsize"]
simthresholds = settings["simthresholds"]
simmeasures = settings["simmeasures"]
systems = settings["systems"]
nformulae = settings["nformulae"]
max_height = settings["maxheight"]
max_modal_height = settings["maxmodalheight"]
SEED = settings["rng"]
const TIMEOUT = 60  # Spartacus's timeout, in seconds

length(simthresholds) == length(simmeasures) ||
    error("--simthresholds and --simmeasures must have the same length")

ROOT_WORLD = SoleLogics.World(1)
AP = SoleLogics.Atom.(["p", "q", "r", "s", "t"])
connectives = Vector{Connective}([∧, ∨, →, ¬, ◊, □])
aot = vcat(AP, [⊤, ⊥])
aotpicker = (rng) -> StatsBase.sample(rng, aot, StatsBase.uweights(length(aot)))

# one random generator per logic, so each logic gets the same pairs whatever the others are
rngs = [Xoshiro(SEED + i) for i in eachindex(systems)]

# bases[i][j]: the first N models of the base of logic i and threshold j
bases = [
    [
        deserialize(
            joinpath(
                "data",
                "transformation_base",
                "adv_emb_system_$(system)_n_$(TOTN)_smeasure_$(measure)_similarity_" *
                "sthreshold_$(Int(threshold * 1000)).jls",
            ),
        )[1:N] for (threshold, measure) in zip(simthresholds, simmeasures)
    ] for system in systems
]

# the pairs of each logic; the height of each formula is drawn in 1:max_height
pairs = [Tuple{Formula,Formula}[] for _ in eachindex(systems)]
for systemid in eachindex(systems)
    rng = rngs[systemid]
    newformula = () -> randformula(rng, rand(rng, 1:max_height), AP, connectives;
                                   maxmodaldepth=max_modal_height, mode=:exactheight, basecase=aotpicker)
    for _ in 1:nformulae
        φ1 = newformula()
        φ2 = newformula()
        push!(pairs[systemid], (φ1, φ2))
    end
end

# Spartacus's answers for a pair, `nothing` on timeout: φ1 satisfiable; φ1 and φ2
# equivalent (¬((φ1 → φ2) ∧ (φ2 → φ1)) unsatisfiable); φ1 entails φ2 (¬(φ1 → φ2)
# unsatisfiable)
function spartacus_triple(φ1, φ2, system)
    sat = ssat(φ1; timeout=TIMEOUT, system)
    neq = ssat(¬(∧(→(φ1, φ2), →(φ2, φ1))); timeout=TIMEOUT, system)
    nent = ssat(¬(→(φ1, φ2)); timeout=TIMEOUT, system)
    return (sat, isnothing(neq) ? nothing : !neq, isnothing(nent) ? nothing : !nent)
end

function spartacus_answers(systemid)
    dir = joinpath("data", "tables", "spartacus_cache")
    mkpath(dir)
    file = joinpath(dir, "spartacus_system_$(systems[systemid])_position_$(systemid)_nformulae_$(nformulae)_" *
                         "height_$(max_height)_modal_$(max_modal_height)_timeout_$(TIMEOUT)_rng_$(SEED).jls")
    isfile(file) && return deserialize(file)
    answers = Vector{NTuple{3,Union{Nothing,Bool}}}(undef, nformulae)
    @threads :dynamic for k in 1:nformulae
        answers[k] = spartacus_triple(pairs[systemid][k]..., systems[systemid])
    end
    # written under another name and then moved, so a parallel run never reads half a file
    tmp = file * ".partial.$(getpid())"
    serialize(tmp, answers)
    mv(tmp, file; force=true)
    return answers
end

if settings["spartacusonly"]
    for systemid in eachindex(systems)
        a = spartacus_answers(systemid)
        println("$(systems[systemid]): Spartacus answers cached for $(length(a)) pairs, ",
                "$(count(t -> any(isnothing, t), a)) with a timeout")
    end
    exit()
end

# the base's answers from the truth values t1, t2 of φ1, φ2 on its models:
# satisfiable, equivalent, entailed
model_answers(t1, t2) = (any(t1), all(t1 .== t2), all(.!t1 .| t2))

# the cell of the confusion matrix: tp=1, tn=2, fp=3, fn=4 (Spartacus is the reference)
function confusion(spartacus::Bool, model::Bool)
    spartacus && model && return 1
    !spartacus && !model && return 2
    !spartacus && model && return 3
    return 4
end

println("Computing Spartacus's answers (or loading them from the cache)")
flush(stdout)
SPARTACUS = [spartacus_answers(systemid) for systemid in eachindex(systems)]

results = zeros(Int64, length(systems), 3, length(simthresholds), 4)
timeouts = zeros(Int64, length(systems), 3)

@threads for systemid in eachindex(systems)
    compiled = [(BitsetFormula(φ1, AP), BitsetFormula(φ2, AP)) for (φ1, φ2) in pairs[systemid]]
    counts = zeros(Int64, 3, length(simthresholds), 4)
    for j in eachindex(simthresholds)
        models = [BitsetModel(m, AP; ROOT_WORLD=ROOT_WORLD) for m in bases[systemid][j]]
        for (k, (f1, f2)) in enumerate(compiled)
            stack = Vector{UInt64}(undef, max(f1.depth, f2.depth))
            t1 = [bitset_check(f1, m, stack) for m in models]
            t2 = [bitset_check(f2, m, stack) for m in models]
            answers = model_answers(t1, t2)
            for problem in 1:3
                reference = SPARTACUS[systemid][k][problem]
                if isnothing(reference)
                    j == 1 && (timeouts[systemid, problem] += 1)
                else
                    counts[problem, j, confusion(reference, answers[problem])] += 1
                end
            end
        end
    end
    results[systemid, :, :, :] .+= counts
end

if any(>(0), timeouts)
    println("Spartacus timeouts (left out of the table), rows ", join(string.(systems), ", "),
            ", columns satisfiability, equivalence, entailment:")
    display(timeouts)
end

name = "sat_eqv_ent_table_v2_$(Dates.format(now(), "mm_dd_HH_MM_SS"))_size_$(N)_nformulae_$(nformulae)_" *
       "system_$(join(systems))_$(join(simthresholds, "_"))_$(join(simmeasures, "_"))"
mkpath(joinpath("data", "tables"))
serialize(joinpath("data", "tables", name * ".jls"), results)
println("saved data/tables/$(name).jls")
