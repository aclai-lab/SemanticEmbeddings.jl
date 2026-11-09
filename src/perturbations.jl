using ArgParse
using Base.Threads
using Random
using Serialization
using StatsBase
using StatsPlots
using PGFPlotsX

using SoleLogics
using SoleReasoners

function parse_perturbations_commandline()
    s = ArgParseSettings(; description="Similarity of randomly perturbed formulae")
    @add_arg_table s begin
        "--basefile"
        help = "Serialized vector of models used to embed the formulae."
        arg_type = String
        default = joinpath(
            "data",
            "transformation_base",
            "adv_emb_system_K_n_1100_smeasure_cosine_similarity_sthreshold_990.jls",
        )
        "--outdir"
        arg_type = String
        default = joinpath("results", "similarities")
        "--nformulae"
        arg_type = Int
        default = 1000
        "--rng"
        arg_type = Int
        default = 382
        "--simmeasure"
        help = "Similarity between the embedded formulae (see src/utilities/similarities.jl)."
        arg_type = Symbol
        default = :cosine
    end
    return parse_args(s)
end

ARGS_PERTURBATIONS = parse_perturbations_commandline()

OUTPUT_DIR = ARGS_PERTURBATIONS["outdir"]
mkpath(OUTPUT_DIR)

pgfplotsx()

include(joinpath("utilities", "similarities.jl"))
include(joinpath("utilities", "lazy_check.jl"))

rng = Xoshiro(ARGS_PERTURBATIONS["rng"])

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

NFORMULAE = ARGS_PERTURBATIONS["nformulae"]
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
models = deserialize(ARGS_PERTURBATIONS["basefile"])
println("Loaded $(length(models)) models from $(ARGS_PERTURBATIONS["basefile"])")

for bin_id in eachindex(NBINS)
    println("Starting bin #$(bin_id)")

    @threads for f_id in eachindex(FORMULAE)
        # get the formula pair
        f_original = FORMULAE[f_id]
        f_perturbed = PERTURBED_FORMULAE[bin_id][f_id]

        # transform the formula pair in a pair of boolean values
        b_original = map(
            m -> check(LazyCheckAlgorithm(), f_original, m, ROOT_WORLD), models
        )
        b_perturbed = map(
            m -> check(LazyCheckAlgorithm(), f_perturbed, m, ROOT_WORLD), models
        )

        _similarity = similarity(ARGS_PERTURBATIONS["simmeasure"])(b_original, b_perturbed)

        PERTURBED_SIMILARITIES[bin_id][f_id] = _similarity

        println("Bin id: $bin_id ; F id: $f_id")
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
    xlabel = "Perturbation level",
    ylabel = "Similarity",
)

savefig(p, joinpath(OUTPUT_DIR, "similarity_boxplot.tex"))
savefig(p, joinpath(OUTPUT_DIR, "similarity_boxplot.png"))

