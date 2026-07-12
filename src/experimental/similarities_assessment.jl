using Base.Threads

using Dates
using StatsBase
using Graphs
using Random

using Serialization

using SoleLogics
using SoleReasoners

include(joinpath("src", "utilities", "similarities.jl"))

# number of models in the adversarial embedding
N = 1000
NFORMULAE = 100

# deserialize all the necessary models
data_dir = joinpath("data", "transformation_base")

models_sigma_60 = deserialize(
    joinpath(
        data_dir, "adv_emb_n_1000_smeasure_cosine_similarity_sthreshold_600.jls"
    ),
)
models_sigma_65 = deserialize(
    joinpath(
        data_dir, "adv_emb_n_1000_smeasure_cosine_similarity_sthreshold_650.jls"
    ),
)
models_sigma_70 = deserialize(
    joinpath(
        data_dir, "adv_emb_n_1000_smeasure_cosine_similarity_sthreshold_700.jls"
    ),
)

# this seed should be different from the one used to generate the
# transformation bases
rng = Xoshiro(1609)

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
# 2nd index: models (sigma 0.6=1, sigma 0.65=2, sigma 0.7=3)
results = zeros(Float64, length(groups), 3)

# after this loop, `groups` is filled with 100 formulae 10 times
for (i, (mh, h)) in enumerate(zip(modal_heights, heights))
    for _ in 1:NFORMULAE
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

# models (and the min/max limits for edges)
nworlds = 30
_nedges_min = nworlds - 1
_nedges_max = nworlds * (nworlds - 1)
test_models = KripkeStructure[]

for _ in 1:N
    _nedges = rand(rng, _nedges_min:_nedges_max)
    push!(test_models, randmodel(rng, nworlds, _nedges, AP, [⊤, ⊥]))
end

# groupid * k(trials/formulae) * modelsid
const total_work = length(groups) * NFORMULAE * 3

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

idx_to_models = [models_sigma_60, models_sigma_65, models_sigma_70]

@threads for groupid in eachindex(groups)
    group = groups[groupid]

    # local accumulator; a triple for each modelsid
    local_acc = zeros(Float64, 3)

    for k in eachindex(group)
        φ1, φ2 = group[k]

        for modelsid in 1:3
            # 1000 models of a certain kind (e.g., generated with σ=0.6)
            models = idx_to_models[modelsid]

            # we can see the already generated models as a "training" set
            v1_training = map(model -> check(φ1, model, ROOT_WORLD), models)
            v2_training = map(model -> check(φ2, model, ROOT_WORLD), models)
            similarity_training = cosine_similarity(v1_training, v2_training)

            v1_test = map(model -> check(φ1, model, ROOT_WORLD), test_models)
            v2_test = map(model -> check(φ2, model, ROOT_WORLD), test_models)
            similarity_test = cosine_similarity(v1_test, v2_test)

            println(
                "Returning from: groupid: $(groupid), k-th formula: $(k), modelsisd: $(modelsid)",
            )
            flush(stdout)

            # numerator of the variance formula
            local_acc[modelsid] += abs(similarity_training - similarity_test)^2

            maybe_report_progress()
        end
    end

    println("I am about to add $(local_acc) to groupid: $(groupid)")
    flush(stdout)

    results[groupid, :] .+= local_acc ./ NFORMULAE
end

serialize(
    joinpath("data", "similarity_variances_$(timestamp_now()).jls"), results
)

# LaTeX schema
#=
% Please add the following required packages to your document preamble:
% \usepackage{multirow}
\begin{table}[]
\begin{tabular}{|c|ccc|}
\hline
\multirow{2}{*}{$L,D$} & \multicolumn{3}{c|}{Similarity}                                                             \\ \cline{2-4} 
                        & \multicolumn{1}{c|}{$\sigma_1=0.6$} & \multicolumn{1}{c|}{$\sigma_2=0.65$} & $\sigma_3=0.7$ \\ \hline
1                       & \multicolumn{1}{c|}{}               & \multicolumn{1}{c|}{}                &                \\ \hline
2                       & \multicolumn{1}{c|}{}               & \multicolumn{1}{c|}{}                &                \\ \hline
3                       & \multicolumn{1}{c|}{}               & \multicolumn{1}{c|}{}                &                \\ \hline
4                       & \multicolumn{1}{c|}{}               & \multicolumn{1}{c|}{}                &                \\ \hline
5                       & \multicolumn{1}{c|}{}               & \multicolumn{1}{c|}{}                &                \\ \hline
6                       & \multicolumn{1}{c|}{}               & \multicolumn{1}{c|}{}                &                \\ \hline
7                       & \multicolumn{1}{c|}{}               & \multicolumn{1}{c|}{}                &                \\ \hline
8                       & \multicolumn{1}{c|}{}               & \multicolumn{1}{c|}{}                &                \\ \hline
9                       & \multicolumn{1}{c|}{}               & \multicolumn{1}{c|}{}                &                \\ \hline
\end{tabular}
\end{table}
=#

for i in 1:10
    println(
        join(
            [
                # the very first cell in each row contains the description
                "\\multicolumn{1}{|c|}{$(heights[i]), $(modal_heights[i])}",
                "&",
                "\\multicolumn{1}{c|}{$(round.(results[i,1], digits=3))}",
                "&",
                "\\multicolumn{1}{c|}{$(round.(results[i,2], digits=3))}",
                "&",
                "$(round.(results[i,3], digits=3)) \\\\ \\hline",
            ],
            " ",
        ),
    )
end
