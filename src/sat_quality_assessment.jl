using Base.Threads

using StatsBase
using Graphs
using Random

using Serialization

using SoleLogics
using SoleReasoners

include(joinpath("src", "utilities", "spartacus.jl"))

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

function _do_sat(φ1, _, models)
    tp, tn, fp, fn = 0, 0, 0, 0

    for (i, model) in enumerate(models)
        result_model = check(φ1, model, ROOT_WORLD)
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
    end

    return tp, tn, fp, fn
end

function _do_equiv(φ1, φ2, models)
    tp, tn, fp, fn = 0, 0, 0, 0

    for (i, model) in enumerate(models)
        result_model_1 = check(φ1, model, ROOT_WORLD)
        result_model_2 = check(φ2, model, ROOT_WORLD)
        result_model = result_model_1 == result_model_2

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
    end

    return tp, tn, fp, fn
end

function _do_entail(φ1, φ2, models)
    tp, tn, fp, fn = 0, 0, 0, 0

    for (i, model) in enumerate(models)
        result_model_1 = check(φ1, model, ROOT_WORLD)
        result_model_2 = check(φ2, model, ROOT_WORLD)
        result_model = !result_model_1 || result_model_2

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

# I love these kind of parallel loop
@threads for groupid in eachindex(groups)
    # eachindex instead of enumerate because of @threads
    group = groups[groupid]

    # local accumulator for a triple of (problemid, modelsid, tp/tn/fp/fn)
    local_acc = [zeros(Int64, 3, 3, 4) for _ in 1:nthreads()]

    @threads for k in eachindex(group)
        tid = threadid()
        # same trick as before; we must use eachindex
        φ1, φ2 = group[k]

        for problemid in 1:3
            problem = idx_to_problem[problemid]

            for modelsid in 1:3
                models = idx_to_models[modelsid]

                tp, tn, fp, fn = problem(φ1, φ2, models)
                local_acc[tid][problemid, modelsid, 1] += tp
                local_acc[tid][problemid, modelsid, 2] += tn
                local_acc[tid][problemid, modelsid, 3] += fp
                local_acc[tid][problemid, modelsid, 4] += fn

                println("Checking progress...")
                flush(stdout)

                maybe_report_progress()
            end
        end
    end

    # aggregate each local accumulator
    for tid in 1:nthreads()
        results[groupid, :, :, :] .+= local_acc[tid]
    end
end

serialize(joinpath("data", "sat_eqv_ent_table.jls"), results)

# naive parallelization (external loop only; max threads is 10)
# @threads for groupid in eachindex(groups)
#     group = groups[groupid] # eachindex instead of enumerate because of @threads
#
#     for φ_pair in group
#         φ1, φ2 = φ_pair
#
#         for (problemid, problem) in enumerate([_do_sat, _do_equiv, _do_entail])
#             for (modelsid, models) in
#                 enumerate([models_sigma_60, models_sigma_65, models_sigma_70])
#
#                 println(
#                     "Solving group: $(groupid), problem: $(problemid), models: $(modelsid)",
#                 )
#
#                 tp, tn, fp, fn = problem(φ1, φ2, models)
#                 results[groupid, problemid, modelsid, 1] += tp
#                 results[groupid, problemid, modelsid, 2] += tn
#                 results[groupid, problemid, modelsid, 3] += fp
#                 results[groupid, problemid, modelsid, 4] += fn
#             end
#         end
#     end
# end
