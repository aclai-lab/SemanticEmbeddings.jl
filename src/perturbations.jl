# given a representation base (of a certain logic system, of a certain sigma)
# consider an alphabet of 5 literals and 10_000 formulae of max height 20 
# and max modal height 10.
#
# Mutate each formula at different depths and compare the similarity w.r.t.
# the representation base, considering the pre- and post- versions.

using Base.Threads
using Random
using Serialization
using StatsBase
using StatsPlots
using PGFPlotsX

using SoleLogics
using SoleReasoners

OUTPUT_DIR = joinpath("results", "similarities")
mkpath(OUTPUT_DIR)

pgfplotsx()

include(joinpath("utilities", "similarities.jl"))
include(joinpath("utilities", "bitset_check.jl"))

# the representation base: logic, threshold and number of models (its first ones);
# the defaults are the paper's (K, σ = 0.9, 1024 models):
#   julia --project=. -t 16 src/perturbations.jl
#   SYSTEM=S4 SIGMA=0.6 SIZE=512 julia --project=. -t 16 src/perturbations.jl
SYSTEM = get(ENV, "SYSTEM", "K")
SIGMA = parse(Float64, get(ENV, "SIGMA", "0.9"))
SIZE = parse(Int, get(ENV, "SIZE", "1024"))

rng = Xoshiro(382)

# preamble to create a pool of formulae
ROOT_WORLD = SoleLogics.World(1)
AP = SoleLogics.Atom.(["p", "q", "r", "s", "t"])
aotpicker = (rng) -> StatsBase.sample(rng, AP, StatsBase.uweights(length(AP)))

UNARY_CONNECTIVES = Vector{Connective}([¬, ◊, □])
BINARY_CONNECTIVES = Vector{Connective}([∧, ∨, →])
CONNECTIVES = Vector{Connective}([UNARY_CONNECTIVES..., BINARY_CONNECTIVES...])

MIN_HEIGHT = 10
MAX_HEIGHT = 20

# utility to create a new pool of formulae
new_formula =
    (min_height, max_height) -> randformula(
        rng,
        rand(rng, min_height:max_height),
        AP,
        CONNECTIVES;
        maxmodaldepth=max_height,
        mode=:exactheight,
        basecase=aotpicker,
    )

# utility to retrieve the modal height of a formula (this is more general)
function height_of_property(
    φ::SyntaxTree; contribution_logic=token -> token == DIAMOND || token == BOX
)::Int
    ch = SoleLogics.children(φ)
    current_token = SoleLogics.token(φ)
    contribution = contribution_logic(current_token) == true ? 1 : 0

    if isempty(ch)
        return 0
    else
        return contribution + maximum(
            height_of_property.(ch; contribution_logic=contribution_logic)
        )
    end
end

modal_height(φ) = height_of_property(φ)

NFORMULAE = 1000
FORMULAE = [new_formula(MIN_HEIGHT, MAX_HEIGHT) for _ in 1:NFORMULAE]

# julia> mean(height.(FORMULAE))
# 14.851
#
# julia> mean(modal_height.(FORMULAE))
# 5.275

# this collection will contain the original formulae, perturbed at different
# heights;
# each bin perturbs a set of formulae at heights (i*2-1) and i*2
NBINS = collect(1:10)
PERTURBED_FORMULAE = [FORMULAE for i in eachindex(NBINS)]
PERTURBED_SIMILARITIES = [zeros(NFORMULAE) for i in eachindex(NBINS)]

# perturb one random node at height target_height
function perturb_formula(rng, φ::SyntaxTree, target_height)
    # it is not immediate to deal with pointers an inject a new node within
    # a SoleLogics structure; it is a dirty solution.
    # Instead, we collect integers encoding a path in the tree;
    # later, we will rebuild this path, but considering a perturbation
    candidates = Vector{Vector{Int}}()

    _height = height(φ)
    if target_height > _height
        # we impose that the height must be suitable!
        # uncomment to log how many times this happens
        # @warn "Target height: $(target_height); but height(φ) is $(_height)"
        target_height = _height
    end

    function collect!(node, current_height, path)
        if current_height == target_height
            push!(candidates, copy(path))
        end

        next_height = current_height + 1

        for (i, ch) in enumerate(SoleLogics.children(node))
            push!(path, i)
            collect!(ch, next_height, path)
            pop!(path)
        end
    end

    collect!(φ, 0, Int[])

    if isempty(candidates)
        println("No perturbation can be appliead at height $(target_height)")
    end

    chosen = rand(rng, candidates)

    # we want to rebuild the chosen node (see perturb_node)
    function rebuild(node, path)
        if isempty(path)
            return perturb_node(rng, node)
        end

        _children = collect(SoleLogics.children(node))

        i = first(path)
        _children[i] = rebuild(_children[i], path[2:end])

        return typeof(node)(SoleLogics.token(node), _children...)
    end

    return rebuild(φ, chosen)
end

# perturb the current node; this must be called by a function managing 
# the re-building of a formula tree
function perturb_node(rng, node)
    tok = SoleLogics.token(node)
    _children = SoleLogics.children(node)

    # literal
    if isempty(_children)
        if tok isa Atom
            return sample(rng, filter(!=(tok), AP))
        else
            return node
        end
    end

    # unary operator
    if length(_children) == 1
        if tok in UNARY_CONNECTIVES
            newtok = sample(rng, filter(!=(tok), UNARY_CONNECTIVES))
            return typeof(node)(newtok, _children[1])
        end
    end

    # binary operator
    if length(_children) == 2
        if tok in BINARY_CONNECTIVES
            newtok = sample(rng, filter(!=(tok), BINARY_CONNECTIVES))
            return typeof(node)(newtok, _children[1], _children[2])
        end
    end

    return node
end

PERTURBED_FORMULAE = [
    [perturb_formula(rng, φ, rand(rng, (2 * i - 1):(2 * i))) for φ in FORMULAE]
    for i in eachindex(NBINS)
]

# deserialize all the necessary models
EMB_DIR = joinpath("data", "transformation_base")

models = deserialize(
    joinpath(
        EMB_DIR,
        "adv_emb_system_$(SYSTEM)_n_1100_smeasure_cosine_similarity_sthreshold_$(Int(round(SIGMA * 1000))).jls",
    ),
)[1:SIZE]
# the bitset checker gives the same answers as SoleLogics' check(φ, m, world), much faster
bitset_models = [BitsetModel(m, AP; ROOT_WORLD=ROOT_WORLD) for m in models]
println("$(SYSTEM), σ = $(SIGMA), $(length(models)) models")

for bin_id in eachindex(NBINS)
    println("Starting bin #$(bin_id)")

    @threads for f_id in eachindex(FORMULAE)
        # get the formula pair
        f_original = FORMULAE[f_id]
        f_perturbed = PERTURBED_FORMULAE[bin_id][f_id]

        # transform the formula pair in a pair of boolean values
        c_original = BitsetFormula(f_original, AP)
        c_perturbed = BitsetFormula(f_perturbed, AP)
        stack = Vector{UInt64}(undef, max(c_original.depth, c_perturbed.depth))
        b_original = [bitset_check(c_original, m, stack) for m in bitset_models]
        b_perturbed = [bitset_check(c_perturbed, m, stack) for m in bitset_models]

        _similarity = cosine_similarity(b_original, b_perturbed)

        PERTURBED_SIMILARITIES[bin_id][f_id] = _similarity
    end
end


p = boxplot(
    PERTURBED_SIMILARITIES;
    fillcolor = "purple",
    fillalpha = 0.45,
    linecolor = "black",
    outliers = true,
    # framestyle = "box",
    grid = false,
    legend = false,
    labels = string.(1:10),
    xticks = (1:10, string.(1:10)),
    yticks = 0:0.25:1,
    xlabel = "Perturbation level",
    ylabel = "Similarity",
    # the figure is scaled to the 7in text width, about half its size: large fonts keep
    # the labels close to the size of the caption
    guidefontsize = 17,
    tickfontsize = 14,
    # wide and fairly low: the figure takes the full width and about 3.2 inches of height
    size = (1000, 460),
    left_margin = 2Plots.mm,
    bottom_margin = 2Plots.mm,
    top_margin = 0Plots.mm,
    right_margin = 0Plots.mm,
)

name = "similarity_boxplot_$(SYSTEM)_sigma_$(SIGMA)_size_$(SIZE)"
savefig(p, joinpath(OUTPUT_DIR, name * ".tex"))
savefig(p, joinpath(OUTPUT_DIR, name * ".png"))
savefig(p, joinpath(OUTPUT_DIR, name * ".pdf"))
serialize(joinpath(OUTPUT_DIR, name * ".jls"), PERTURBED_SIMILARITIES)
mkpath(joinpath("results", "paper"))
cp(joinpath(OUTPUT_DIR, name * ".tex"), joinpath("results", "paper", "fig_similarities_boxplot.tex"); force=true)
println("saved $(joinpath(OUTPUT_DIR, name)).{tex,png,pdf,jls}")

