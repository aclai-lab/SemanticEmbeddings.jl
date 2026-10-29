# README
# This file differs substantially w.r.t sat_equiv_ent_table_old.
# Now, the generated table has only one row for each system, and formulae are 
# not divided in group: they only have a maximum height (20 by default) and 
# modal height (10 by default)
#
# Example of usage
# julia --project=. -i -t8 src/sat_equiv_ent_table.jl --size 1100 --subsize 64 --simthresholds 0.60 0.7 0.8 0.9 0.95 0.99 --simmeasures cosine cosine cosine cosine cosine cosine --maxmodalheight 10 --maxheight 20 --systems K K4 T S4 --nformulae 1000  --rng 8329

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

function parse_commandline()
    settings = ArgParseSettings(; description="Generate a transformation base")

    ArgParse.@add_arg_table settings begin
        "--size"
        help =
            "Total number of of models; serial data is automatically load " *
            "depending on this value."
        arg_type = Int
        default = 1000

        "--subsize"
        help =
            "Total number of models used; after --size models are load, " *
            "the first --subsize are considered."
        arg_type = Int
        default = -1

        "--simthresholds"
        help = "Similarity thresholds."
        arg_type = Float64
        nargs = '+'
        default = [0.60, 0.70, 0.80, 0.90]

        "--simmeasures"
        help =
            "Similarity measures; value can be cosine, manhattan, euclid, " *
            "hamming, jaccard, sorensendice."
        arg_type = Symbol
        nargs = '+'
        default = [:cosine, :cosine, :cosine, :cosine]

        "--maxheight"
        help = "Maximum height of each formulae"
        arg_type = Int
        default = 20

        "--maxmodalheight"
        help = "Maximum modal height of each formulae"
        arg_type = Int
        default = 10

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

nformulae = settings["nformulae"]
SEED = settings["rng"]

createmodels = settings["createmodels"]

# deserialize all the necessary models
data_dir = joinpath("data", "transformation_base")

# this seed should be different from the one used to generate the
# transformation bases
# rng = Xoshiro(SEED) # single RNG version
rngs = [Xoshiro(SEED + i) for i in eachindex(systems)] # one rng per sigma

timestamp_now() = Dates.format(now(), "mm_dd_HH_MM_SS")

ROOT_WORLD = SoleLogics.World(1)
AP = SoleLogics.Atom.(["p", "q", "r", "s", "t"])
connectives = Vector{Connective}([∧, ∨, →, ¬, ◊, □])
aot = vcat(AP, [⊤, ⊥])
aotpicker = (rng) -> StatsBase.sample(rng, aot, StatsBase.uweights(length(aot)))

# list of models for each parameterizations
# ITH_MODELS[1][1] refers to the first (metric, threshold) given for system K
# ITH_MODELS[2][1] is the first pair of parameterization, but for another system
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
            nworlds = 30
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

            # push!(newmodels, _models)
        end

        push!(newmodels, _models)
    end

    push!(ITH_MODELS, newmodels)
end

# for each of the following, generate `nformulae` formula pairs
max_modal_height = settings["maxmodalheight"]
max_height = settings["maxheight"]

# all the formulae are stored here
# ALLFORMULAE = [] # single RNG version
ALLFORMULAE = [Tuple{Formula,Formula}[] for _ in eachindex(systems)]

# BEWARE of the encoding:
# 1st index: system (row of the table)
# 2nd index: type of problem (sat=1, equiv=2, entail=3)
# 3rd index: models (sigma 0.6=1, sigma 0.7=2, sigma 0.8=3, sigma 0.9=4)
# 4th index: tp, tn, fp, fn
#
# notice how the cardinality of the 3rd index is simmeasures; 
# simthresholds could be fine too, because the length of the 2 groups must match
results = zeros(Int64, length(systems), 3, length(simmeasures), 4)

# after this loop, `groups` is filled with --noformulae formulae 10 times
for systemid in eachindex(systems)
    rng = rngs[systemid]

    for _ in 1:nformulae
        φ1 = randformula(
            rng,
            max_height,
            AP,
            connectives;
            maxmodaldepth=max_modal_height,
            mode=:maxheight,
            basecase=aotpicker,
        )

        φ2 = randformula(
            rng,
            max_height,
            AP,
            connectives;
            maxmodaldepth=max_modal_height,
            mode=:maxheight,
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
const total_work = length(systems) * nformulae * 3 * length(simmeasures)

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
    local_acc = zeros(Int64, 3, length(simmeasures), 4)

    for paramsid in eachindex(simmeasures)
        # each system has its own list of models
        # groupid: specific system
        # paramsid: reference to a specific parameterization
        models = ITH_MODELS[groupid][paramsid]

        for (φ1, φ2) in ALLFORMULAE[groupid]
            for problemid in 1:3
                problem = PROBLEMS[problemid]

                truth_values_1 = map(
                    m -> check(LazyCheckAlgorithm(), φ1, m, ROOT_WORLD),
                    models,
                    # m -> check(φ1, m, ROOT_WORLD), models
                )
                truth_values_2 = map(
                    m -> check(LazyCheckAlgorithm(), φ2, m, ROOT_WORLD),
                    models,
                    # m -> check(φ2, m, ROOT_WORLD), models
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
    "sat_eqv_ent_table_$(timestamp_now())_" *
    "size_$(N)_nformulae_$(nformulae)_" *
    "system_$(join(systems))_" *
    "$(join(simthresholds, "_"))_" *
    "$(join(simmeasures, "_"))"

TABLES_PATH = joinpath("data", "tables")
mkpath(TABLES_PATH)
serialize(joinpath(TABLES_PATH, resultname * ".jls"), results)

# create the output directory, if it does not exist, and print the schema below
# this code is not general, but ad-hoc for 3 sigmas
OUTPUT_PATH = joinpath("results", "tables")
mkpath(OUTPUT_PATH)

# print all the similarities
open(joinpath(OUTPUT_PATH, resultname * ".tex"), "w") do io
    # println(io, "\\begin{table*}[t!]")
    println(io, "\\begin{tabular}{|c|cccccc|cccccc|cccccc|cccccc|}")
    println(io, "\\cline{2-16}")
    println(io, "\\hline")

    println(
        io,
        "\\multirow{2}{*}{System} & \\multicolumn{6}{c|}{Satisfiability} & \\multicolumn{6}{c|}{Equivalence} & \\multicolumn{6}{c|}{Entailment} \\\\",
    )

    println(
        io,
        "\\cline{2-19} & \\multicolumn{1}{c|}{\$0.6\$} & \\multicolumn{1}{c|}{\$0.7\$} & \\multicolumn{1}{c|}{\$0.8\$} & \\multicolumn{1}{c|}{\$0.9\$} & \\multicolumn{1}{c|}{\$0.95\$} & \$0.99\$ & \\multicolumn{1}{c|}{\$0.6\$} & \\multicolumn{1}{c|}{\$0.7\$} & \\multicolumn{1}{c|}{\$0.8\$} & \\multicolumn{1}{c|}{\$0.9\$} & \\multicolumn{1}{c|}{\$0.95\$} & \$0.99\$ & \\multicolumn{1}{c|}{\$0.6\$} & \\multicolumn{1}{c|}{\$0.7\$} & \\multicolumn{1}{c|}{\$0.8\$} & \\multicolumn{1}{c|}{\$0.9\$} & \\multicolumn{1}{c|}{\$0.95\$} & \$0.99\$ \\\\",
    )

    println(io, "\\hline")

    for i in eachindex(systems)
        println(
            io,
            join(
                [
                    # the very first cell in each row contains the description
                    "\\multicolumn{1}{|c|}{$(systems[i])}",
                    "&",
                    "\\multicolumn{1}{c|}{$(results[i,1,1,4])}",
                    "&",
                    "\\multicolumn{1}{c|}{$(results[i,1,2,4])}",
                    "&",
                    "\\multicolumn{1}{c|}{$(results[i,1,3,4])}",
                    "&",
                    "\\multicolumn{1}{c|}{$(results[i,1,4,4])}",
                    "&",
                    "\\multicolumn{1}{c|}{$(results[i,1,5,4])}",
                    "&",
                    "$(results[i,1,6,4])",
                    "&",
                    "\\multicolumn{1}{c|}{$(results[i,2,1,3])}",
                    "&",
                    "\\multicolumn{1}{c|}{$(results[i,2,2,3])}",
                    "&",
                    "\\multicolumn{1}{c|}{$(results[i,2,3,3])}",
                    "&",
                    "\\multicolumn{1}{c|}{$(results[i,2,4,3])}",
                    "&",
                    "\\multicolumn{1}{c|}{$(results[i,2,5,3])}",
                    "&",
                    "$(results[i,2,6,3])",
                    "&",
                    "\\multicolumn{1}{c|}{$(results[i,3,1,3])}",
                    "&",
                    "\\multicolumn{1}{c|}{$(results[i,3,2,3])}",
                    "&",
                    "\\multicolumn{1}{c|}{$(results[i,3,3,3])}",
                    "&",
                    "\\multicolumn{1}{c|}{$(results[i,3,4,3])}",
                    "&",
                    "\\multicolumn{1}{c|}{$(results[i,3,5,3])}",
                    "&",
                    "$(results[i,3,6,3]) \\\\ \\hline",
                ],
                " ",
            ),
        )
    end
    println(io, "\\end{tabular}")
    # println(io, "\\end{table*}")
end

# only print 0.6 and 0.7 similarity
# open(joinpath(OUTPUT_PATH, resultname * ".tex"), "w") do io
#     # println(io, "\\begin{table*}[t!]")
#     println(io, "\\begin{tabular}{|c|cc|cc|cc|}")
#     println(io, "\\hline")
#
#     println(
#         io,
#         "\\multirow{2}{*}{System} & \\multicolumn{2}{c|}{Satisfiability} & \\multicolumn{2}{c|}{Equivalence} & \\multicolumn{2}{c|}{Entailment} \\\\",
#     )
#
#     println(
#         io,
#         "\\cline{2-7} & \\multicolumn{1}{c|}{\$0.6\$} & \$0.7\$ & \\multicolumn{1}{c|}{\$0.6\$} & \$0.7\$ & \\multicolumn{1}{c|}{\$0.6\$} & \$0.7\$ \\\\",
#     )
#
#     println(io, "\\hline")
#
#     for i in eachindex(systems)
#         println(
#             io,
#             join(
#                 [
#                     # the very first cell in each row contains the description
#                     "\\multicolumn{1}{|c|}{$(systems[i])}",
#                     "&",
#                     "\\multicolumn{1}{c|}{$(results[i,1,1,4])}",
#                     "&",
#                     "$(results[i,1,2,4])",
#                     "&",
#                     "\\multicolumn{1}{c|}{$(results[i,2,1,3])}",
#                     "&",
#                     "$(results[i,2,2,3])",
#                     "&",
#                     "\\multicolumn{1}{c|}{$(results[i,3,1,3])}",
#                     "&",
#                     "$(results[i,3,2,3]) \\\\ \\hline",
#                 ],
#                 " ",
#             ),
#         )
#     end
#     println(io, "\\end{tabular}")
#     # println(io, "\\end{table*}")
# end
