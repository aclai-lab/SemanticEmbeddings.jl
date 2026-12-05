# README
# This file differs w.r.t. sat_equiv_ent_table.jl only in the last column of
# each section (Satisfiability, Equivalence, Entailment): instead of the
# transformation base with similarity threshold 0.99, it is evaluated on a
# random transformation base (column "R"), obtained with
# random_transformation_base (see src/utilities/random_transformation_base.jl).
#
# The random transformation base of each system has --subsize models, with at
# most --randmaxworlds worlds each (15 by default, as in
# driver/make_transformation_bases.sh).
#
# Model checking uses the bitset checker (src/utilities/bitset_check.jl, the
# same answers as the lazy checker, hundreds of times faster); each formula is
# checked once per base, for the three problems together. Spartacus's answers
# depend only on the logic and the formula pair, so they are computed once and
# cached in data/tables/spartacus_cache (run with --spartacusonly first to fill
# the cache before launching several sizes in parallel). A Spartacus timeout is
# counted, reported and left out of tp/tn/fp/fn.
#
# Example of usage
# julia --project=. -i -t8 src/figures/sat_equiv_ent_table.jl --size 1100 --subsize 64 --simthresholds 0.60 0.7 0.8 0.9 0.95 --simmeasures cosine cosine cosine cosine cosine --maxmodalheight 10 --maxheight 20 --systems K K4 T S4 --nformulae 1000  --rng 8329

using Base.Threads

using ArgParse

using Dates
using StatsBase
using Graphs
using Random

using Serialization

using SoleLogics
using SoleReasoners

include(joinpath("..", "utilities", "spartacus.jl"))
include(joinpath("..", "utilities", "models.jl"))
include(joinpath("..", "utilities", "similarities.jl"))
include(joinpath("..", "utilities", "lazy_check.jl"))
include(joinpath("..", "utilities", "random_transformation_base.jl"))
include(joinpath("..", "utilities", "bitset_check.jl"))

function parse_commandline()
    settings = ArgParseSettings(; description="Generate a transformation base")

    ArgParse.@add_arg_table settings begin
        "--size"
        help =
            "Total number of of models; serial data is automatically load " *
            "depending on this value."
        arg_type = Int
        default = 10000

        "--subsize"
        help =
            "Total number of models used; after --size models are load, " *
            "the first --subsize are considered. This is also the number " *
            "of models in the random transformation base."
        arg_type = Int
        default = -1

        "--simthresholds"
        help =
            "Similarity thresholds; the random transformation base is " *
            "always added as the last column."
        arg_type = Float64
        nargs = '+'
        default = [0.60, 0.70, 0.80, 0.90, 0.95]

        "--simmeasures"
        help =
            "Similarity measures; value can be cosine, manhattan, euclid, " *
            "hamming, jaccard, sorensendice."
        arg_type = Symbol
        nargs = '+'
        default = [:cosine, :cosine, :cosine, :cosine, :cosine]

        "--maxheight"
        help = "Maximum height of each formulae"
        arg_type = Int
        default = 20

        "--maxmodalheight"
        help = "Maximum modal height of each formulae"
        arg_type = Int
        default = 10

        "--randmaxworlds"
        help = "Maximum number of worlds in the random transformation base."
        arg_type = Int
        default = 15

        "--systems"
        help = "Logical systems; value con be K, T, S4, K4, B, D, S5."
        arg_type = Symbol
        nargs = '+'
        default = [:K, :K4, :T, :S4]

        "--nformulae"
        help =
            "Formulae to be generated within each experiments' batch; " *
            "the (incremental) parameters of each batch are hardcoded."
        arg_type = Int
        default = 100

        "--createmodels"
        help = "Create models instead of loading them from checkpoints."
        arg_type = Bool
        default = false

        "--spartacusonly"
        help = "Only compute and cache Spartacus's answers for the formulae, then exit."
        action = :store_true

        "--timeout"
        help = "Spartacus timeout, in seconds."
        arg_type = Int
        default = 60

        "--rng"
        help = "RNG Seed."
        arg_type = Int
        default = 1604
    end

    return parse_args(settings)
end

settings = parse_commandline()

# number of models in the adversarial embedding
TOTN = settings["size"]
N = settings["subsize"]

# if N (subsize) is the default value, then N = TOTN;
# in other cases, I could set TOTN=1000 (to load the proper serialized files)
# and then set N = 64, or 128 etc.
if N == -1
    N = TOTN
end

simthresholds = settings["simthresholds"]
simmeasures = settings["simmeasures"]
systems = settings["systems"]

if length(simthresholds) != length(simmeasures)
    error("--simthresholds and --simmeasures must have the same length")
end

nformulae = settings["nformulae"]
SEED = settings["rng"]

createmodels = settings["createmodels"]

# for each of the following, generate `nformulae` formula pairs
max_modal_height = settings["maxmodalheight"]
max_height = settings["maxheight"]

rand_max_worlds = settings["randmaxworlds"]

# deserialize all the necessary models
data_dir = joinpath("data", "transformation_base")

# this seed should be different from the one used to generate the
# transformation bases
# rng = Xoshiro(SEED) # single RNG version
rngs = [Xoshiro(SEED + i) for i in eachindex(systems)] # one rng per sigma

# the random transformation bases have their own rngs, so that the formulae
# generated below are exactly the same as in sat_equiv_ent_table.jl
random_rngs = [Xoshiro(SEED + length(systems) + i) for i in eachindex(systems)]

timestamp_now() = Dates.format(now(), "mm_dd_HH_MM_SS")

ROOT_WORLD = SoleLogics.World(1)
AP = SoleLogics.Atom.(["p", "q", "r", "s", "t"])
connectives = Vector{Connective}([∧, ∨, →, ¬, ◊, □])
aot = vcat(AP, [⊤, ⊥])
aotpicker = (rng) -> StatsBase.sample(rng, aot, StatsBase.uweights(length(aot)))

# labels of the columns within each section of the table;
# the last one refers to the random transformation base
column_labels = vcat(string.(simthresholds), ["R"])
ncolumns = length(column_labels)

# list of models for each parameterizations
# ITH_MODELS[1][1] refers to the first (metric, threshold) given for system K
# ITH_MODELS[2][1] is the first pair of parameterization, but for another system
# ITH_MODELS[i][end] is the random transformation base for the i-th system
ITH_MODELS = []

# fill the collection above
for systemid in eachindex(systems)
    _system = systems[systemid]
    newmodels = []

    for (_threshold, _measure) in zip(simthresholds, simmeasures)
        model_path = joinpath(
            data_dir,
            "adv_emb_system_$(_system)_n_$(TOTN)_smeasure_" *
            "$(_measure)_similarity_sthreshold_$(Int(_threshold*1000)).jls",
        )

        if createmodels == false
            _models = deserialize(model_path)
            _models = _models[1:N]
        else
            # the _model should be created here
            nworlds = 15
            nedges = rand(
                rngs[systemid], (nworlds - 1):(nworlds * (nworlds - 1))
            )

            _models = [
                randmodel(
                    rngs[systemid],
                    nworlds,
                    nedges,
                    AP,
                    [⊤, ⊥],
                    _system;
                    enforce_reachability=true,
                    reachable_from=name(SoleLogics.World(1)),
                ) for _ in 1:N
            ]
        end

        push!(newmodels, _models)
    end

    # the last column: a random transformation base with N models
    _random_models = random_transformation_base(
        random_rngs[systemid],
        N,
        _system;
        maxworlds=rand_max_worlds,
        AP=AP,
        ROOT_WORLD=ROOT_WORLD,
    )
    push!(newmodels, _random_models)

    push!(ITH_MODELS, newmodels)
end

# all the formulae are stored here
# ALLFORMULAE = [] # single RNG version
ALLFORMULAE = [Tuple{Formula,Formula}[] for _ in eachindex(systems)]

# BEWARE of the encoding:
# 1st index: system (row of the table)
# 2nd index: type of problem (sat=1, equiv=2, entail=3)
# 3rd index: models (one for each similarity threshold, then the random base)
# 4th index: tp, tn, fp, fn
results = zeros(Int64, length(systems), 3, ncolumns, 4)

# after this loop, `groups` is filled with --noformulae formulae 10 times
for systemid in eachindex(systems)
    rng = rngs[systemid]

    for _ in 1:nformulae
        # exact height drawn uniformly in 1:max_height (mode=:maxheight made half of
        # the formulae a single symbol)
        φ1 = randformula(
            rng,
            rand(rng, 1:max_height),
            AP,
            connectives;
            maxmodaldepth=max_modal_height,
            mode=:exactheight,
            basecase=aotpicker,
        )

        # exact height drawn uniformly in 1:max_height (mode=:maxheight made half of
        # the formulae a single symbol)
        φ2 = randformula(
            rng,
            rand(rng, 1:max_height),
            AP,
            connectives;
            maxmodaldepth=max_modal_height,
            mode=:exactheight,
            basecase=aotpicker,
        )

        push!(ALLFORMULAE[systemid], (φ1, φ2))
    end
end

# Spartacus's answers for one pair: satisfiability of φ1, equivalence and
# entailment of (φ1, φ2), as `ssat`, `seqv` and `sent` decide them (equivalence:
# ¬((φ1 → φ2) ∧ (φ2 → φ1)) unsatisfiable; entailment: ¬(φ1 → φ2) unsatisfiable);
# `nothing` on timeout
function spartacus_triple(φ1, φ2, system, timeout)
    sat = ssat(φ1; timeout, system)
    neq = ssat(¬(∧(→(φ1, φ2), →(φ2, φ1))); timeout, system)
    nent = ssat(¬(→(φ1, φ2)); timeout, system)
    return (sat, isnothing(neq) ? nothing : !neq, isnothing(nent) ? nothing : !nent)
end

# the answers for every pair of a logic, computed once and cached on disk
# (they do not depend on the base, its size, or the similarity threshold)
function spartacus_answers(systemid)
    dir = joinpath("data", "tables", "spartacus_cache")
    mkpath(dir)
    file = joinpath(dir, "spartacus_system_$(systems[systemid])_position_$(systemid)_nformulae_$(nformulae)_" *
                         "height_$(max_height)_modal_$(max_modal_height)_timeout_$(settings["timeout"])_rng_$(SEED).jls")
    isfile(file) && return deserialize(file)
    pairs = ALLFORMULAE[systemid]
    answers = Vector{NTuple{3,Union{Nothing,Bool}}}(undef, length(pairs))
    @threads :dynamic for k in eachindex(pairs)
        answers[k] = spartacus_triple(pairs[k]..., systems[systemid], settings["timeout"])
    end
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

# what the models say for each problem, from the truth values of φ1 and φ2 on
# the base: satisfiable, equivalent, entailed
model_answers(t1, t2) = (any(t1), all(t1 .== t2), all(.!t1 .| t2))

# one cell of the confusion matrix: the reference answer is Spartacus's
function confusion(result_spartacus::Bool, result_model::Bool)
    result_spartacus && result_model && return 1     # tp
    !result_spartacus && !result_model && return 2   # tn
    !result_spartacus && result_model && return 3    # fp
    return 4                                         # fn
end

println("Computing Spartacus's answers (or loading them from the cache)")
flush(stdout)
SPARTACUS = [spartacus_answers(systemid) for systemid in eachindex(systems)]

# timeouts of Spartacus, per system and problem: left out of the table
timeouts = zeros(Int64, length(systems), 3)

@threads for groupid in eachindex(systems)
    # each formula is compiled once, each base converted once
    compiled = [(BitsetFormula(φ1, AP), BitsetFormula(φ2, AP)) for (φ1, φ2) in ALLFORMULAE[groupid]]
    local_acc = zeros(Int64, 3, ncolumns, 4)

    for paramsid in 1:ncolumns
        # groupid: specific system; paramsid: a similarity threshold, or the random base
        models = [BitsetModel(m, AP; ROOT_WORLD=ROOT_WORLD) for m in ITH_MODELS[groupid][paramsid]]

        for (k, (f1, f2)) in enumerate(compiled)
            stack = Vector{UInt64}(undef, max(f1.depth, f2.depth))
            t1 = [bitset_check(f1, m, stack) for m in models]
            t2 = [bitset_check(f2, m, stack) for m in models]
            answers = model_answers(t1, t2)
            for problemid in 1:3
                reference = SPARTACUS[groupid][k][problemid]
                if isnothing(reference)
                    paramsid == 1 && (timeouts[groupid, problemid] += 1)
                else
                    local_acc[problemid, paramsid, confusion(reference, answers[problemid])] += 1
                end
            end
        end
    end

    results[groupid, :, :, :] .+= local_acc
end

if any(>(0), timeouts)
    println("Spartacus timeouts (left out of the table), rows ", join(string.(systems), ", "),
            ", columns satisfiability, equivalence, entailment:")
    display(timeouts)
end

# choose a descriptive name and dump the table
# after, we are going to also print a latex version of this same table
resultname =
    "sat_eqv_ent_table_v2_$(timestamp_now())_" *
    "size_$(N)_nformulae_$(nformulae)_" *
    "system_$(join(systems))_" *
    "$(join(simthresholds, "_"))_R_" *
    "$(join(simmeasures, "_"))"

TABLES_PATH = joinpath("data", "tables")
mkpath(TABLES_PATH)
serialize(joinpath(TABLES_PATH, resultname * ".jls"), results)

# create the output directory, if it does not exist
OUTPUT_PATH = joinpath("results", "tables")
mkpath(OUTPUT_PATH)

# the error reported in each section:
# for satisfiability, fn (satisfiable formula, but no model satisfies it);
# for equivalence and entailment, fp (the models wrongly agree)
SECTIONS = [("Satisfiability", 1, 4), ("Equivalence", 2, 3), ("Entailment", 3, 3)]

# within a section, every cell but the last one closes with a vertical rule
function _section_cells(cells::Vector{String})
    return [
        i < length(cells) ? "\\multicolumn{1}{c|}{$(c)}" : c for
        (i, c) in enumerate(cells)
    ]
end

function latex_table(results, systems, column_labels)
    nsections = length(SECTIONS)
    ncols = length(column_labels)
    lastcol = 1 + nsections * ncols

    lines = String[]

    push!(
        lines,
        "\\begin{tabular}{|c|" * join(fill("c"^ncols, nsections), "|") * "|}",
    )
    push!(lines, "\\hline")

    push!(
        lines,
        "\\multirow{2}{*}{System} & " *
        join(
            ["\\multicolumn{$(ncols)}{c|}{$(s[1])}" for s in SECTIONS], " & "
        ) *
        " \\\\",
    )

    labels = _section_cells(["\$$(l)\$" for l in column_labels])
    push!(
        lines,
        "\\cline{2-$(lastcol)} & " *
        join(fill(join(labels, " & "), nsections), " & ") *
        " \\\\",
    )

    push!(lines, "\\hline")

    for i in eachindex(systems)
        cells = ["\\multicolumn{1}{|c|}{$(systems[i])}"]
        for (_, problemid, metricid) in SECTIONS
            values = [string(results[i, problemid, j, metricid]) for j in 1:ncols]
            append!(cells, _section_cells(values))
        end
        push!(lines, join(cells, " & ") * " \\\\ \\hline")
    end

    push!(lines, "\\end{tabular}")

    return join(lines, "\n")
end

table = latex_table(results, systems, column_labels)

open(joinpath(OUTPUT_PATH, resultname * ".tex"), "w") do io
    println(io, table)
end

# the huge print
# println()
# println(table)
# println()
