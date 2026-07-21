# README
# # This file encodes the human-driven similarity evaluation of the article.
# Use this file as a copy-paste scratchpad to calculate the similarity 
# between two hardcoded formulae.

using Base.Threads

using Serialization
using Statistics
using StatsBase
using StatsPlots
using PGFPlotsX
using Random

using SoleLogics
using SoleReasoners

pgfplotsx()

models = deserialize(
    "data/transformation_base/adv_emb_system_K_n_1050_smeasure_cosine_similarity_sthreshold_600.jls",
)[1:1024]

p, q, r, s, t = Atom.(["p", "q", "r", "s", "t"])
AP = [p, q, r, s, t]
ROOT_WORLD = SoleLogics.World(1)

include("src/utilities/lazy_check.jl")
include("src/utilities/similarities.jl")

# first pair
# obfuscated means that redundant negations are injected
φ11 = p ∧ □(q → t) ∧ ◊(◊(p ∧ ◊(q)))
φ12 = p ∧ □(q → t) ∧ ◊(◊(p ∧ ◊(q ∧ r)))
# → is rewritten as ∨, then De Morgan is applied to obtain ∧
φ12_obfuscated = ¬¬p ∧ ¬◊(q ∧ ¬t) ∧ ¬□(□(¬p ∨ □(q → ¬r)))

# boolean values
b11 = map(m -> check(LazyCheckAlgorithm(), φ11, m, ROOT_WORLD), models)
b12 = map(m -> check(LazyCheckAlgorithm(), φ12, m, ROOT_WORLD), models)

sim11 = cosine_similarity(b11, b12)

# second pair

φ21 = p ∧ □(q → t) ∧ ◊(◊(p ∧ ◊(q)))
φ22 = ¬p ∨ ¬□(q → t) ∨ ¬◊(◊(p ∧ ◊(q ∧ r)))

b21 = map(m -> check(LazyCheckAlgorithm(), φ21, m, ROOT_WORLD), models)
b22 = map(m -> check(LazyCheckAlgorithm(), φ22, m, ROOT_WORLD), models)

sim21 = cosine_similarity(b21, b22)

# Plot showing the similarity distributions between random pair sampled from 
# a common pool of 1000 formulae

rng = Xoshiro(9832)
H = 20 # max height
D = 10 # max modal height
connectives = SoleLogics.Connective[∧, ∨, →, ¬, ◊, □]

aot = vcat(AP, [⊤, ⊥])
aotpicker = (rng) -> StatsBase.sample(rng, aot, StatsBase.uweights(length(aot)))

new_formula =
    () -> randformula(
        rng,
        rand(rng, 1:H),
        AP,
        connectives;
        maxmodaldepth=D,
        # mode=:maxheight,
        mode=:exactheight,
        basecase=aotpicker,
    )

NFORMULAE = 10000
formulae_pairs = [(new_formula(), new_formula()) for _ in 1:NFORMULAE]

similarities = zeros(NFORMULAE)

@threads for (i, (φ, ψ)) in collect(enumerate(formulae_pairs))
    # this could be a dedicated lambda function
    φ_truths = map(m -> check(LazyCheckAlgorithm(), φ, m, ROOT_WORLD), models)
    ψ_truths = map(m -> check(LazyCheckAlgorithm(), ψ, m, ROOT_WORLD), models)

    similarities[i] = cosine_similarity(φ_truths, ψ_truths)

    println("Filled index: $(i)")
end

histogram(similarities; nbins=30)


plot(similarities)

default(;
    linewidth=2,
    framestyle=:box,
    legendfontsize=10,
    guidefontsize=12,
    tickfontsize=10,
)

plt = histogram(
    similarities;
    bins=35,
    normalize=:pdf,
    alpha=0.35,
    color=:royalblue,
    label="Random formula pairs",
    xlabel="Cosine similarity",
    ylabel="Density",
    title="Semantic Similarity Distribution\n(Random Modal Formula Pairs)",
)

SAVE_FOLDER = joinpath("data", "comparisons")

FORMULAE_PAIRS_PATH = joinpath(SAVE_FOLDER, "formulae")
mkpath(FORMULAE_PAIRS_PATH)

SIMILARITIES_PATH = joinpath(SAVE_FOLDER, "similarities")
mkpath(SIMILARITIES_PATH)

serialize(FORMULAE_PAIRS_PATH * ".jls", formulae_pairs)
serialize(SIMILARITIES_PATH * ".jls", similarities)

# line plot with binned frequencies
nbins = 50
edges = range(minimum(similarities), maximum(similarities); length=nbins + 1)

# assign each similarity to a bin
bin_ids = searchsortedlast.(Ref(collect(edges)), similarities)
bin_ids = clamp.(bin_ids, 1, nbins)

# compute average count per bin
counts = [sum(bin_ids .== i) for i in 1:nbins]

# bin centers (x-axis = similarity)
centers = (edges[1:(end - 1)] .+ edges[2:end]) ./ 2

# optional smoothing with moving average
window = 5
smooth_counts = [
    mean(counts[max(1, i - window):min(nbins, i + window)]) for i in 1:nbins
]

plot(
    centers,
    smooth_counts;
    linewidth=3,
    xlabel="Cosine similarity",
    ylabel="Average frequency",
    legend=false,
    marker=:circle,
    ylims=(0,500)
)
