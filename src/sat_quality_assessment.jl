using StatsBase
using Graphs
using Random

using Serialization

using SoleLogics
using SoleReasoners

include(joinpath("src", "utilities", "spartacus.jl"))

# deserialize all the necessary models
data_dir = joinpath("data", "transformation_base")
full_path = joinpath(
    data_dir, "adv_emb_n_1000_smeasure_cosine_similarity_sthreshold_900.jls"
)

models = deserialize(full_path)
rng = Xoshiro(1604)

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
    println("$(mh) $h")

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

