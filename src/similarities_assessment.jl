using Base.Threads

using StatsBase
using Graphs
using Random

using Serialization

using SoleLogics
using SoleReasoners

include(joinpath("src", "utilities", "similarities.jl"))

# number of models in the adversarial embedding
N = 1000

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

ROOT_WORLD = SoleLogics.World(1)
AP = SoleLogics.Atom.(["p", "q", "r", "s", "t"])
connectives = Vector{Connective}([∧, ∨, →, ¬, ◊, □])
aot = vcat(AP, [⊤, ⊥])
aotpicker = (rng) -> StatsBase.sample(rng, aot, StatsBase.uweights(length(aot)))

# for each of the following, generate 100 formula pairs
modal_heights = collect(5:2:23)
heights = collect(10:2:28)

# so, groups[2] contains 100 formula pairs referring to mh=7 and h=12 
# groups[2][1] contains the first pair; groups[2][1][1] is the first formula.
groups = [[] for _ in 1:length(heights)]

# number of formulae in each group
NFORMULAE = 100

# of the NFORMULAE pairs in each group, this is the actual right bound you want
NFORMULAE_CUT = 10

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
_nedges_min = N - 1
_nedges_max = N * (N - 1)
test_models = KripkeStructure[]

for _ in 1:1000
    _nedges = rand(rng, _nedges_min:_nedges_max)
    push!(test_models, randmodel(rng, N, _nedges, AP, [⊤, ⊥]))
end

# groupid * k(trials) * modelsid
const total_work = length(groups) * NFORMULAE_CUT * 3

const done = Atomic{Int}(0)

# delta time at which print 
const report_every = max(1, total_work ÷ 1000)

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
    # eachindex instead of enumerate because of @threads
    group = groups[groupid][1:NFORMULAE_CUT]

    # local accumulator for a triple of models
    local_acc = [zeros(Float64, 3) for _ in 1:nthreads()]

    println(size(local_acc))
    flush(stdout)

    @threads for k in eachindex(group)
        tid = threadid()
        # same trick as before; we must use eachindex
        φ1, φ2 = group[k]

        println("Thread id: $(tid)")
        flush(stdout)

        for modelsid in 1:3
            # 1000 models of a certain kind (e.g., generated with σ=0.6)
            models = idx_to_models[modelsid]

            println("Modelsid: $(modelsid)")
            flush(stdout)

            # we can see the already generated models as a "training" set
            v1_training = map(model -> check(φ1, model, ROOT_WORLD), models)
            v2_training = map(model -> check(φ2, model, ROOT_WORLD), models)
            similarity_training = cosine_similarity(v1_training, v2_training)

            v1_test = map(model -> check(φ2, model, ROOT_WORLD), test_models)
            v2_test = map(model -> check(φ2, model, ROOT_WORLD), test_models)
            similarity_test = cosine_similarity(v1_test, v2_test)

            println(
                "I am about to access local_acc at tid:$(tid), modelsid:$(modelsid)",
            )
            flush(stdout)

            # numerator of the variance formula
            local_acc[tid][modelsid] +=
                abs(similarity_training - similarity_test)^2

            println("Checking progress...")
            flush(stdout)
            maybe_report_progress()
        end
    end

    # aggregate each local accumulator
    for tid in 1:nthreads()
        results[groupid, 1] += local_acc[tid][1] ./ N
        results[groupid, 2] += local_acc[tid][2] ./ N
        results[groupid, 3] += local_acc[tid][3] ./ N
    end
end

serialize(joinpath("data", "similarities_variance.jls"), results)
