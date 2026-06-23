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
full_path = joinpath(
    data_dir, "adv_emb_n_$(N)_smeasure_cosine_similarity_sthreshold_900.jls"
)

models = deserialize(full_path)

rng = Xoshiro(1604)

ROOT_WORLD = SoleLogics.World(1)
AP = SoleLogics.Atom.(["p", "q", "r", "s", "t"])
connectives = Vector{Connective}([∧, ∨, →, ¬, ◊, □])
aot = vcat(AP, [⊤, ⊥])
aotpicker = (rng) -> StatsBase.sample(rng, aot, StatsBase.uweights(length(aot)))

# for each of the following, generate 100 formulae
modal_heights = collect(5:2:23)
heights = collect(10:2:28)

# so, groups[2] contains 100 formulae referring to mh=7 and h=12 
groups = [SyntaxTree[] for _ in 1:length(heights)]

for (i, (mh, h)) in enumerate(zip(modal_heights, heights))
    for _ in 1:100
        _formula = randformula(
            rng,
            h,
            AP,
            connectives;
            maxmodaldepth=mh,
            mode=:exactheight,
            basecase=aotpicker,
        )

        push!(groups[i], _formula)
    end
end

# TODO: make this a latex table when alberto is not watching
for group in groups
    for φ in group
        tp, tn, fp, fn = 0, 0, 0, 0

        for (i, model) in enumerate(models)
            result_model = check(φ, model, ROOT_WORLD)
            result_spartacus = ssat(φ; timeout=60)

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
    end
end
