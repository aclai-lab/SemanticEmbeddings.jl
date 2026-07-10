using Base.Threads

using Dates
using StatsBase
using Graphs
using Random

using Serialization

using SoleLogics
using SoleReasoners

include(joinpath("src", "utilities", "spartacus.jl"))
include(joinpath("src", "utilities", "lazy_check.jl"))

# number of models in the adversarial embedding
N = 1000

# deserialize all the necessary models
data_dir = joinpath("data", "transformation_base")

models_sigma_60 = deserialize(
    joinpath(
        data_dir, "adv_emb_system_K_n_1000_smeasure_cosine_similarity_sthreshold_600.jls"
    ),
)
models_sigma_65 = deserialize(
    joinpath(
        data_dir, "adv_emb_system_K_n_1000_smeasure_cosine_similarity_sthreshold_650.jls"
    ),
)
models_sigma_70 = deserialize(
    joinpath(
        data_dir, "adv_emb_system_K_n_1000_smeasure_cosine_similarity_sthreshold_700.jls"
    ),
)

# this seed should be different from the one used to generate the
# transformation bases
rng = Xoshiro(1619)

timestamp_now() = Dates.format(now(), "mm_dd_HH_MM_SS")

ROOT_WORLD = SoleLogics.World(1)
AP = SoleLogics.Atom.(["p", "q", "r", "s", "t"])
connectives = Vector{Connective}([∧, ∨, →, ¬, ◊, □])
aot = vcat(AP, [⊤, ⊥])
aotpicker = (rng) -> StatsBase.sample(rng, aot, StatsBase.uweights(length(aot)))

# for each of the following, generate 100 formula pairs
modal_heights = [1, 2, 3, 4, 5, 6, 7, 8, 9, 10] # collect(5:2:23)
heights = [4, 5, 6, 7, 8, 9, 10, 11, 12, 13] # collect(10:2:28)

# so, groups[2] contains 100 formula pairs referring to mh=7 and h=12 
# groups[2][1] contains the first pair; groups[2][1][1] is the first formula.
groups = [[] for _ in 1:length(heights)]

# BEWARE of the encoding
#
# 1st index: formulae group (row of the table)
# 2nd index: type of problem (sat=1, equiv=2, entail=3)
# 3rd index: models (sigma 0.6=1, sigma 0.65=2, sigma 0.7=3)
# 4th index: tp, tn, fp, fn
results = zeros(Int64, length(groups), 3, 3, 4)

# after this loop, `groups` is filled with 100 formulae 10 times
for (i, (mh, h)) in enumerate(zip(modal_heights, heights))
    for _ in 1:100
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
const total_work = length(groups) * 100 * 3 * 3

const done = Atomic{Int}(0)

# delta time at which print 
const report_every = max(1, total_work ÷ 10000)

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

idx_to_problem = [_do_sat, _do_equiv, _do_entail]
idx_to_models = [models_sigma_60, models_sigma_65, models_sigma_70]

@threads for groupid in eachindex(groups)
    group = groups[groupid]

    # local accumulator for a triple of (problemid, modelsid, tp/tn/fp/fn)
    local_acc = zeros(Int64, 3, 3, 4)

    for k in eachindex(group)
        φ1, φ2 = group[k]

        for problemid in 1:3
            problem = idx_to_problem[problemid]

            for modelsid in 1:3
                models = idx_to_models[modelsid]

                truth_values_1 = map(m -> check(LazyCheckAlgorithm(), φ1, m, ROOT_WORLD), models)
                truth_values_2 = map(m -> check(LazyCheckAlgorithm(), φ2, m, ROOT_WORLD), models)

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

    println("I am about to add $(local_acc) to groupid: $(groupid)")
    flush(stdout)

    results[groupid, :, :, :] .+= local_acc
end

serialize(joinpath("data", "sat_eqv_ent_table_$(timestamp_now()).jls"), results)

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

# Code for filling the schema above
for i in 1:10
    println(join([
        # the very first cell in each row contains the description
        "\\multicolumn{1}{|c|}{$(heights[i]), $(modal_heights[i])}",
        "&", "\\multicolumn{1}{c|}{$(results[i,1,1,4])}",
        "&", "\\multicolumn{1}{c|}{$(results[i,1,2,4])}",
        "&", "$(results[i,1,3,4])",
        "&", "\\multicolumn{1}{c|}{$(results[i,2,1,3])}",
        "&", "\\multicolumn{1}{c|}{$(results[i,2,2,3])}",
        "&", "$(results[i,2,3,3])",
        "&", "\\multicolumn{1}{c|}{$(results[i,3,1,3])}",
        "&", "\\multicolumn{1}{c|}{$(results[i,3,2,3])}",
        "&", "$(results[i,3,3,3]) \\\\ \\hline"
    ], " "))
end
