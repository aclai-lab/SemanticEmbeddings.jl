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

function _do_sat(φ1, _, truth_values_1, _, system)
    tp, tn, fp, fn = 0, 0, 0, 0

    result_model = any(x -> x == true, truth_values_1)
    result_spartacus = ssat(φ1; timeout=60, system=system)

    if result_spartacus
        if result_model
            tp += 1
        else
            fn += 1
        end
    else
        if result_model
            fp += 1
        else
            tn += 1
        end
    end

    return tp, tn, fp, fn
end

function _do_equiv(φ1, φ2, truth_values_1, truth_values_2, system)
    tp, tn, fp, fn = 0, 0, 0, 0

    result_model = all(x -> x[1] == x[2], zip(truth_values_1, truth_values_2))
    result_spartacus = seqv(φ1, φ2; system=system)

    if result_spartacus
        if result_model
            tp += 1
        else
            fn += 1
        end
    else
        if result_model
            fp += 1
        else
            tn += 1
        end
    end

    return tp, tn, fp, fn
end

function _do_entail(φ1, φ2, truth_values_1, truth_values_2, system)
    tp, tn, fp, fn = 0, 0, 0, 0

    result_model = all(x -> !x[1] || x[2], zip(truth_values_1, truth_values_2))

    result_spartacus = sent(φ1, φ2; system=system)

    if result_spartacus
        if result_model
            tp += 1
        else
            fn += 1
        end
    else
        if result_model
            fp += 1
        else
            tn += 1
        end
    end

    return tp, tn, fp, fn
end

# groupid * k(trials) * problemid * modelsid
const total_work = length(systems) * nformulae * 3 * ncolumns

const done = Atomic{Int}(0)

# delta time at which print
const report_every = max(1, total_work ÷ 100)

function maybe_report_progress()
    # we add one to `done`; atomic_add returns the old value (we adjust with +1)
    d = atomic_add!(done, 1) + 1
    if d % report_every == 0 || d == total_work
        pct = 100 * d / total_work
        println("Progress: $(round(pct; digits=2))% ($d/$total_work)")
        flush(stdout)
    end

    return nothing
end

PROBLEMS = [_do_sat, _do_equiv, _do_entail]

@threads for groupid in eachindex(systems)
    _system = systems[groupid]

    # local accumulator for a triple of (problemid, modelsid, tp/tn/fp/fn)
    local_acc = zeros(Int64, 3, ncolumns, 4)

    for paramsid in 1:ncolumns
        # each system has its own list of models
        # groupid: specific system
        # paramsid: reference to a specific parameterization (or the random base)
        models = ITH_MODELS[groupid][paramsid]

        for (φ1, φ2) in ALLFORMULAE[groupid]
            for problemid in 1:3
                problem = PROBLEMS[problemid]

                truth_values_1 = map(
                    m -> check(LazyCheckAlgorithm(), φ1, m, ROOT_WORLD),
                    models,
                )
                truth_values_2 = map(
                    m -> check(LazyCheckAlgorithm(), φ2, m, ROOT_WORLD),
                    models,
                )

                tp, tn, fp, fn = problem(
                    φ1, φ2, truth_values_1, truth_values_2, _system
                )

                local_acc[problemid, paramsid, 1] += tp
                local_acc[problemid, paramsid, 2] += tn
                local_acc[problemid, paramsid, 3] += fp
                local_acc[problemid, paramsid, 4] += fn

                maybe_report_progress()
            end
        end
    end

    results[groupid, :, :, :] .+= local_acc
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
