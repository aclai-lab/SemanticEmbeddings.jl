# Example of usage
# julia --project=. -t16 src/sat_equiv_ent_table.jl --size 1000 --subsize 100 --simthresholds 0.60 0.65 0.70 --simmeasures cosine cosine cosine --systems K K K --nformulae 500 --rng 1604
#
# Lightweight example for testing
# julia --project=. -i -t16 src/sat_equiv_ent_table.jl --size 1000 --subsize 100 --simthresholds 0.60 0.65 0.70 --simmeasures cosine cosine cosine --systems K K K --nformulae 50 --rng 1604

using Base.Threads

using ArgParse

using Dates
using StatsBase
using Graphs
using Random

using Serialization

using SoleLogics
using SoleReasoners

include(joinpath("utilities", "spartacus.jl"))
include(joinpath("utilities", "lazy_check.jl"))

function parse_commandline()
    settings = ArgParseSettings(; description="Generate a transformation base")

    ArgParse.@add_arg_table settings begin
        "--size"
        help = "Total number of of models"
        arg_type = Int
        default = 1000

        "--subsize"
        help = "Number of models randomly picked from the total --size"
        arg_type = Int
        default = 100

        "--simthresholds"
        help = "Similarity thresholds."
        arg_type = Float64
        nargs = '+'
        default = [0.60, 0.65, 0.70]

        "--simmeasures"
        help =
            "Similarity measures; value can be cosine, manhattan, euclid, " *
            "hamming, jaccard, sorensendice, bhattacharyya."
        arg_type = Symbol
        nargs = '+'
        default = [:cosine, :cosine, :cosine]

        "--systems"
        help = "Logical systems; value con be K, T, S4, K4, B, D, S5."
        arg_type = Symbol
        nargs = '+'
        default = [:K, :K, :K]

        "--nformulae"
        help =
            "Formulae to be generated within each experiments' batch; " *
            "the (incremental) parameters of each batch are hardcoded."
        arg_type = Int
        default = 100

        "--rng"
        help = "RNG Seed."
        arg_type = Int
        default = 1604
    end

    return parse_args(settings)
end

settings = parse_commandline()

# number of models in the adversarial embedding
# this is used for picking the proper files
NMAX = settings["size"]
# this is the number of models (with no redundant discriminatory power)
# to take by looking at the NMAX x NMAX boolean matrix above
N = settings["subsize"]

simthresholds = settings["simthresholds"]
simmeasures = settings["simmeasures"]
systems = settings["systems"]

nformulae = settings["nformulae"]
SEED = settings["rng"]

# deserialize all the necessary models
data_dir = joinpath("data", "transformation_base")

# this seed should be different from the one used to generate the
# transformation bases
rng = Xoshiro(SEED)

timestamp_now() = Dates.format(now(), "mm_dd_HH_MM_SS")

ROOT_WORLD = SoleLogics.World(1)
AP = SoleLogics.Atom.(["p", "q", "r", "s", "t"])
connectives = Vector{Connective}([∧, ∨, →, ¬, ◊, □])
aot = vcat(AP, [⊤, ⊥])
aotpicker = (rng) -> StatsBase.sample(rng, aot, StatsBase.uweights(length(aot)))

# list of models for each parameterizations;
# every list has length N (--subsize)
ITH_MODELS = []

# fill the two collections above
for (_threshold, _measure, _system) in zip(simthresholds, simmeasures, systems)
    model_path = joinpath(
        data_dir,
        "adv_emb_system_$(_system)_n_$(NMAX)_smeasure_" *
        "$(_measure)_similarity_sthreshold_$(Int(_threshold*1000)).jls",
    )

    _models = deserialize(model_path)
    _sampledmodels = sample(_models, N; replace=false)

    push!(ITH_MODELS, _sampledmodels)
end

# for each of the following, generate 100 formula pairs
modal_heights = [1, 2, 3, 4, 5, 6, 7, 8, 9, 10] # collect(5:2:23)
heights = [4, 5, 6, 7, 8, 9, 10, 11, 12, 13] # collect(10:2:28)

# so, groups[2] contains 100 formula pairs referring to mh=7 and h=12 
# groups[2][1] contains the first pair; groups[2][1][1] is the first formula.
groups = [[] for _ in 1:length(heights)]

# BEWARE of the encoding:
# 1st index: formulae group (row of the table)
# 2nd index: type of problem (sat=1, equiv=2, entail=3)
# 3rd index: models (sigma 0.6=1, sigma 0.65=2, sigma 0.7=3)
# 4th index: tp, tn, fp, fn
#
# The first iteration of this code was designed to handle 3 problems and 
# 3 different thresholds (i.e., hardcoding zeros(Int, length(groups), 3, 3, 4))
results = zeros(Int64, length(groups), 3, N, 4)

# after this loop, `groups` is filled with --noformulae formulae 10 times
for (i, (mh, h)) in enumerate(zip(modal_heights, heights))
    for _ in 1:nformulae
        φ1 = randformula(
            rng,
            h,
            AP,
            connectives;
            maxmodaldepth=mh,
            mode=:exactheight,
            basecase=aotpicker,
        )

        φ2 = randformula(
            rng,
            h,
            AP,
            connectives;
            maxmodaldepth=mh,
            mode=:exactheight,
            basecase=aotpicker,
        )

        push!(groups[i], (φ1, φ2))
    end
end

function _do_sat(φ1, _, truth_values_1, _)
    tp, tn, fp, fn = 0, 0, 0, 0

    result_model = any(x -> x == true, truth_values_1)
    result_spartacus = ssat(φ1; timeout=60)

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

function _do_equiv(φ1, φ2, truth_values_1, truth_values_2)
    tp, tn, fp, fn = 0, 0, 0, 0

    result_model = all(x -> x[1] == x[2], zip(truth_values_1, truth_values_2))
    result_spartacus = seqv(φ1, φ2)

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

function _do_entail(φ1, φ2, truth_values_1, truth_values_2)
    tp, tn, fp, fn = 0, 0, 0, 0

    result_model = all(x -> !x[1] || x[2], zip(truth_values_1, truth_values_2))

    result_spartacus = sent(φ1, φ2)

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
const total_work = length(groups) * nformulae * 3 * 3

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

@threads for groupid in eachindex(groups)
    group = groups[groupid]

    # local accumulator for a triple of (problemid, modelsid, tp/tn/fp/fn)
    local_acc = zeros(Int64, 3, N, 4)

    for k in eachindex(group)
        φ1, φ2 = group[k]

        for problemid in 1:3
            problem = PROBLEMS[problemid]

            for modelsid in 1:length(ITH_MODELS) # once for every parameterization
                models = ITH_MODELS[modelsid]

                truth_values_1 = map(
                    m -> check(LazyCheckAlgorithm(), φ1, m, ROOT_WORLD), models
                )
                truth_values_2 = map(
                    m -> check(LazyCheckAlgorithm(), φ2, m, ROOT_WORLD), models
                )

                tp, tn, fp, fn = problem(φ1, φ2, truth_values_1, truth_values_2)

                println(
                    "Returning from: groupid: $(groupid), k-th formula: $(k), problemid: $(problemid), modelsisd: $(modelsid)",
                )
                flush(stdout)

                local_acc[problemid, modelsid, 1] += tp
                local_acc[problemid, modelsid, 2] += tn
                local_acc[problemid, modelsid, 3] += fp
                local_acc[problemid, modelsid, 4] += fn

                maybe_report_progress()
            end
        end
    end

    results[groupid, :, :, :] .+= local_acc
end

# choose a descriptive name and dump the table
# after, we are going to also print a latex version of this same table
resultname = "sat_eqv_ent_table_$(timestamp_now())_" * 
    "size_$(N)_nformulae_$(nformulae)_" * "system_$(join(systems))_" * 
    "$(join(simthresholds, "_"))_" * "$(join(simmeasures, "_"))"

TABLES_PATH = joinpath("data", "tables")
mkpath(TABLES_PATH)
serialize(joinpath(TABLES_PATH, resultname * ".jls"), results)

# create the output directory, if it does not exist, and print the schema below
# this code is not general, but ad-hoc for 3 sigmas
OUTPUT_PATH = joinpath("results", "tables")
mkpath(OUTPUT_PATH)

open(joinpath(OUTPUT_PATH, resultname * ".tex"), "w") do io
    # println(io, "\\begin{table*}[t!]")
    println(io, "\\begin{tabular}{|c|ccc|ccc|ccc||ccc|}")
    println(io, "\\cline{2-10}")
    for i in 1:length(heights)
        println(
            io,
            join(
                [
                    # the very first cell in each row contains the description
                    "\\multicolumn{1}{|c|}{$(heights[i]), $(modal_heights[i])}",
                    "&",
                    "\\multicolumn{1}{c|}{$(results[i,1,1,4])}",
                    "&",
                    "\\multicolumn{1}{c|}{$(results[i,1,2,4])}",
                    "&",
                    "$(results[i,1,3,4])",
                    "&",
                    "\\multicolumn{1}{c|}{$(results[i,2,1,3])}",
                    "&",
                    "\\multicolumn{1}{c|}{$(results[i,2,2,3])}",
                    "&",
                    "$(results[i,2,3,3])",
                    "&",
                    "\\multicolumn{1}{c|}{$(results[i,3,1,3])}",
                    "&",
                    "\\multicolumn{1}{c|}{$(results[i,3,2,3])}",
                    "&",
                    "$(results[i,3,3,3])",
                    "&",
                    "\\multicolumn{1}{c|}{$(results[i,2,1,3])}",
                    "&",
                    "\\multicolumn{1}{c|}{$(results[i,2,2,3])}",
                    "&",
                    "$(results[i,2,3,3]) \\\\ \\hline",
                ],
                " ",
            ),
        )
    end
    println(io, "\\end{tabular}")
    # println(io, "\\end{table*}")
end

# LaTeX table schema for displaying results
#=
\begin{table}[]
\begin{tabular}{l|lll|lll|lll|}
\cline{2-10}
\multicolumn{1}{c|}{}    & \multicolumn{3}{c|}{Satisfiability}                                                            & \multicolumn{3}{c|}{Equivalence}                                                               & \multicolumn{3}{c|}{Entailment}                                                                \\ \cline{2-10} 
                         & \multicolumn{1}{l|}{$\sigma=0.6$} & \multicolumn{1}{l|}{$\sigma=0.65$} & $\sigma=0.7$          & \multicolumn{1}{l|}{$\sigma=0.6$} & \multicolumn{1}{l|}{$\sigma=0.65$} & $\sigma=0.7$          & \multicolumn{1}{l|}{$\sigma=0.6$} & \multicolumn{1}{l|}{$\sigma=0.65$} & $\sigma=0.7$          \\ \hline
\multicolumn{1}{|l|}{1}  & \multicolumn{1}{l|}{}             & \multicolumn{1}{l|}{}              &                       & \multicolumn{1}{l|}{}             & \multicolumn{1}{l|}{}              &                       & \multicolumn{1}{l|}{}             & \multicolumn{1}{l|}{}              &                       \\ \hline
\multicolumn{1}{|l|}{2}  & \multicolumn{1}{l|}{}             & \multicolumn{1}{l|}{}              &                       & \multicolumn{1}{l|}{}             & \multicolumn{1}{l|}{}              &                       & \multicolumn{1}{l|}{}             & \multicolumn{1}{l|}{}              &                       \\ \hline
\multicolumn{1}{|l|}{3}  & \multicolumn{1}{l|}{}             & \multicolumn{1}{l|}{}              &                       & \multicolumn{1}{l|}{}             & \multicolumn{1}{l|}{}              &                       & \multicolumn{1}{l|}{}             & \multicolumn{1}{l|}{}              &                       \\ \hline
\multicolumn{1}{|l|}{4}  & \multicolumn{1}{l|}{}             & \multicolumn{1}{l|}{}              &                       & \multicolumn{1}{l|}{}             & \multicolumn{1}{l|}{}              &                       & \multicolumn{1}{l|}{}             & \multicolumn{1}{l|}{}              &                       \\ \hline
\multicolumn{1}{|l|}{5}  & \multicolumn{1}{l|}{}             & \multicolumn{1}{l|}{}              &                       & \multicolumn{1}{l|}{}             & \multicolumn{1}{l|}{}              &                       & \multicolumn{1}{l|}{}             & \multicolumn{1}{l|}{}              &                       \\ \hline
\multicolumn{1}{|l|}{6}  & \multicolumn{1}{l|}{}             & \multicolumn{1}{l|}{}              &                       & \multicolumn{1}{l|}{}             & \multicolumn{1}{l|}{}              &                       & \multicolumn{1}{l|}{}             & \multicolumn{1}{l|}{}              &                       \\ \hline
\multicolumn{1}{|l|}{7}  & \multicolumn{1}{l|}{}             & \multicolumn{1}{l|}{}              &                       & \multicolumn{1}{l|}{}             & \multicolumn{1}{l|}{}              &                       & \multicolumn{1}{l|}{}             & \multicolumn{1}{l|}{}              &                       \\ \hline
\multicolumn{1}{|l|}{8}  & \multicolumn{1}{l|}{}             & \multicolumn{1}{l|}{}              &                       & \multicolumn{1}{l|}{}             & \multicolumn{1}{l|}{}              &                       & \multicolumn{1}{l|}{}             & \multicolumn{1}{l|}{}              &                       \\ \hline
\multicolumn{1}{|l|}{9}  & \multicolumn{1}{l|}{}             & \multicolumn{1}{l|}{}              &                       & \multicolumn{1}{l|}{}             & \multicolumn{1}{l|}{}              &                       & \multicolumn{1}{l|}{}             & \multicolumn{1}{l|}{}              &                       \\ \hline
\multicolumn{1}{|c|}{10} & \multicolumn{1}{c|}{}             & \multicolumn{1}{c|}{}              & \multicolumn{1}{c|}{} & \multicolumn{1}{c|}{}             & \multicolumn{1}{c|}{}              & \multicolumn{1}{c|}{} & \multicolumn{1}{c|}{}             & \multicolumn{1}{c|}{}              & \multicolumn{1}{c|}{} \\ \hline
\end{tabular}
\end{table}
=#

