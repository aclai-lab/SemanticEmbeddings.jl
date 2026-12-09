# This code implements Algorithm 1.
# It builds a σ-separated transformation base and saves its models and
# formulae in data/transformation_base (see the files named adv_emb_ and adv_form_).
#
# You can manually execute this script as below, or run driver/make_transformation_bases.sh
# julia --project=. src/make_transformation_base.jl --worlds 15 --modaldepth 10 --height 20 --size 1100 --simthreshold 0.9 --simmeasure cosine --maxiters 1000 --system K --rng 1604

using ArgParse
using StatsBase
using Graphs
using Random

using Serialization

using SoleLogics
using SoleReasoners

include(joinpath("utilities", "models.jl"))
include(joinpath("utilities", "similarities.jl"))
include(joinpath("utilities", "bitset_check.jl"))

# see https://carlobaldassi.github.io/ArgParse.jl/latest/
function parse_commandline()
    settings = ArgParseSettings(; description="Generate a transformation base")

    ArgParse.@add_arg_table settings begin
        "--worlds", "-N"
        help = "Maximum number of worlds in each Kripke model."
        arg_type = Int
        default = 30

        "--modaldepth", "-D"
        help = "Maximum modal depth of each formula."
        arg_type = Int
        default = 10

        "--height", "-H"
        help = "Maximum height of each formula."
        arg_type = Int
        default = 20

        "--size", "-n"
        help = "Dimension of the transformation base."
        arg_type = Int
        default = 1000

        "--simthreshold", "-t"
        help = "Similarity threshold."
        arg_type = Float64
        default = 0.99

        "--simmeasure", "-s"
        help =
            "Similarity measure; value can be cosine, manhattan, euclid, " *
            "hamming, jaccard, sorensendice, bhattacharyya."
        arg_type = Symbol
        default = :cosine

        "--maxiters", "-m"
        help = "Maximum number of iterations for generating a model/formula."
        arg_type = Int
        default = 1000

        "--system", "-l"
        help = "Logical system; value con be K, T, S4, K4, B, D, S5."
        arg_type = Symbol
        default = :K

        "--rng", "-r"
        help = "RNG Seed."
        arg_type = Int
        default = 1604
    end

    return parse_args(settings)
end

# TODO: the new formula is distant from the others, but should not disrupt 
# the similarities between models
"""
Subroutine of [`redundant`](@ref).

If the `k`-th row is redundant, return `k`. 
Otherwise, if this first preliminary check was ok, also check the other pairs.

If something goes wrong, still return `k`. In other words, we never tell 
the caller to correct something different than the target.

If everything is ok, return `nothing`. 
"""
function _redundant_rows(
    A::Matrix{Bool}, σ_measure::SimilarityMeasure, σ_threshold::Float64, k::Int
) where {SimilarityMeasure<:Function}
    target_row = A[k, 1:k]

    for i in 1:(k - 1)
        current_row = A[i, 1:k]
        if σ_measure(current_row, target_row) >= σ_threshold
            return k
        end
    end

    # don't say victory yet: now, two models (cols in A) might be closer 
    # because of the new formula (row) in A
    cols = [A[1:k, i] for i in 1:(k - 1)]
    cols_before = [A[1:(k - 1), i] for i in 1:(k - 1)]

    for i in 1:(k - 1)
        for j in (i + 1):(k - 1)
            # the new generated row is unfortunate only if it is the one that
            # brings two models closer; a pair that was already too close (kept
            # after an early stop) must not reject every later formula
            if σ_measure(cols[i], cols[j]) >= σ_threshold &&
                σ_measure(cols_before[i], cols_before[j]) < σ_threshold
                # the similarity is too high now 
                # but it was low before, so the responsible of this changing 
                # is k; in other words, if the cols were already too similar,
                # don't mind them
                return k
            end
        end
    end

    return nothing
end

"""
Subroutine of [`redundant`](@ref).

See [`_redundant_rows`].
"""
function _redundant_cols(
    A::Matrix{Bool}, σ_measure::SimilarityMeasure, σ_threshold::Float64, k::Int
) where {SimilarityMeasure<:Function}
    # faster and correct version (this is not obvious!)
    target_col = A[1:k, k]

    for i in 1:(k - 1)
        current_col = A[1:k, i]
        if σ_measure(current_col, target_col) >= σ_threshold
            return k
        end
    end

    # don't say victory yet: see _redundant_rows
    rows = [A[i, 1:k] for i in 1:(k - 1)]
    rows_before = [A[i, 1:(k - 1)] for i in 1:(k - 1)]

    for i in 1:(k - 1)
        for j in (i + 1):(k - 1)
            # as in _redundant_rows
            if σ_measure(rows[i], rows[j]) >= σ_threshold &&
                σ_measure(rows_before[i], rows_before[j]) < σ_threshold
                return k
            end
        end
    end

    return nothing
end

"""
Check whether the `k`-th row (or column) of the boolean matrix `A` contains 
a similar row (or column).

Two boolean vectors are similar if their [`similaity`](@ref) is higher than 
`σ_threshold`.

Return two integer, the first one referring to rows and the second one referring 
to columns; each integer is the index triggering the high similarity, 
or `nothing` if no similar vectors are found.
"""
function redundant(
    A::Matrix{Bool}, σ_measure::SimilarityMeasure, σ_threshold::Float64, k::Int
) where {SimilarityMeasure<:Function}
    return _redundant_rows(A, σ_measure, σ_threshold, k),
    _redundant_cols(A, σ_measure, σ_threshold, k)
end

"""
Fill the `k`-th row and column of `A` with the results of model checking the 
`k`-th formula to all the models and the `k`-th model to all the formulae.
"""
function eval!(
    A::Matrix{Bool}, BE::Vector{BitsetModel}, BF::Vector{BitsetFormula}, k
)
    A[k, 1:(k - 1)] = map(model -> bitset_check(BF[k], model), BE[1:(k - 1)])
    # new model for all the old formulae
    A[1:(k - 1), k] = map(
        formula -> bitset_check(formula, BE[k]), BF[1:(k - 1)]
    )
    # the new intersection value
    return A[k, k] = bitset_check(BF[k], BE[k])
end

"""
Algorithm 1 of the paper: `n` models and `n` formulae such that no two rows and no
two columns of the matrix of truth values (formula i at the root of model j) are
σ-similar. Returns the models and the formulae.
"""
function create_adversarial_embedding(
    N::Int, # max number of worlds in a model
    D::Int, # maximal modal depth
    H::Int, # maximal height 
    AP::Vector{<:Atom}, # propositional alphabet
    n::Int, # embedding cardinality
    MAX_ITERATIONS::Int, # maximum number of iterations
    σ_measure::SimilarityMeasure, # function
    σ_threshold::Float64, # similarity threshold
    system::Symbol; # logical system
    rng::AbstractRNG,
    connectives=Vector{Connective}([∧, ∨, →, ¬, ◊, □]),
    ROOT_WORLD::SoleLogics.World{Int}=SoleLogics.World(1),
) where {SimilarityMeasure<:Function}
    # iterations for each model/formula generation;
    # iterations[0] is always 0, and the maximum value is MAX_ITERATIONS
    iterations_at_k = zeros(Int, n)

    # first part of pseudocode in AAAI2026
    A = zeros(Bool, n, n)
    E = Vector{SoleLogics.KripkeStructure}(undef, n)
    F = Vector{SoleLogics.Formula}(undef, n)

    BE = Vector{BitsetModel}(undef, n)
    BF = Vector{BitsetFormula}(undef, n)
    function setmodel!(i, m)
        (E[i] = m; BE[i] = BitsetModel(m, AP; ROOT_WORLD=ROOT_WORLD))
    end
    setformula!(i, φ) = (F[i] = φ; BF[i] = BitsetFormula(φ, AP))

    # utility for putting a letter or a truth value in formulae leaves;
    # aot stands for "atom or truth"
    aot = vcat(AP, [⊤, ⊥])
    aotpicker =
        (rng) -> StatsBase.sample(rng, aot, StatsBase.uweights(length(aot)))

    # AddModel and AddFormula of pseudocode
    # note: the "add" is misleading here, since we are not adding but returning
    new_model =
        () -> begin
            # toss a coin and choose the current number of worlds
            _current_N = rand(rng, 1:N)

            # boundaries for producing edges
            _nedges_min = _current_N - 1
            _nedges_max = _current_N * (_current_N - 1)
            _nedges = rand(rng, _nedges_min:_nedges_max)

            randmodel(
                rng,
                _current_N,
                _nedges,
                AP,
                [⊤, ⊥],
                system;
                # these should always be fixed to these values;
                # there is no sense in generating non-reachable worlds
                enforce_reachability=true,
                reachable_from=name(ROOT_WORLD),
            )
        end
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

    # utilities for logging later
    unique_rows = X -> length(unique(eachrow(X)))
    unique_cols = X -> length(unique(eachcol(X)))

    k = 1
    setmodel!(k, new_model())
    setformula!(k, new_formula())
    A[k, k] = bitset_check(BF[k], BE[k])

    # main cycle
    while k < n
        println("Cycle for k=$(k+1)")
        print("Unique rows: $(unique_rows(A[1:k, 1:k])); ")
        println("cols: $(unique_cols(A[1:k, 1:k]))")

        # after this assignemnt E[1:(k-1)] are the old models (same for F)
        k += 1
        setmodel!(k, new_model())
        setformula!(k, new_formula())

        eval!(A, BE, BF, k)

        # this implements the behaviour of Tight in the pseudocode of AAAI
        redundant_formula_idx, redundant_model_idx = redundant(
            A, σ_measure, σ_threshold, k
        )

        # repeat if the new model or the new formula is redundant;
        # instead, if both the redundant indexes are nothing, everything is ok
        while !(
            isnothing(redundant_model_idx) && isnothing(redundant_formula_idx)
        )
            if !isnothing(redundant_formula_idx)
                setformula!(redundant_formula_idx, new_formula())
                A[redundant_formula_idx, 1:k] = map(
                    model -> bitset_check(BF[redundant_formula_idx], model),
                    BE[1:k],
                )
            end

            if !isnothing(redundant_model_idx)
                setmodel!(redundant_model_idx, new_model())
                A[1:k, redundant_model_idx] = map(
                    formula -> bitset_check(formula, BE[redundant_model_idx]),
                    BF[1:k],
                )
            end

            redundant_formula_idx, redundant_model_idx = redundant(
                A, σ_measure, σ_threshold, k
            )

            iterations_at_k[k] += 1
            if iterations_at_k[k] == MAX_ITERATIONS
                println("Early stopping!")
                break
            end
        end

        # sometimes, the log output is not up to date! this should fix
        flush(stdout)
    end

    return E, F
end

# Driver code

ROOT_WORLD = SoleLogics.World(1)
AP = SoleLogics.Atom.(["p", "q", "r", "s", "t"])

settings = parse_commandline()
N = settings["worlds"]                  # worlds in each kripke model
D = settings["modaldepth"]              # max modal depth
H = settings["height"]                  # max height
n = settings["size"]                    # max dimension of embeddings

σ_threshold = settings["simthreshold"]  # similarity threshold
σ_id = settings["simmeasure"]           # similarity measure, as a Symbol
σ_measure = similarity(Val(σ_id))       # similarity measure

MAX_ITERATIONS = settings["maxiters"]   # iterations after which you give up

system = settings["system"]             # logical system

rng_int = settings["rng"]
Random.seed!(rng_int)
rng = Random.GLOBAL_RNG

E, F = create_adversarial_embedding(
    N, D, H, AP, n, MAX_ITERATIONS, σ_measure, σ_threshold, system; rng=rng, ROOT_WORLD=ROOT_WORLD
)

name = "system_$(system)_n_$(n)_smeasure_$(string(σ_measure))_sthreshold_$(Int(σ_threshold*1000))"
outdir = joinpath("data", "transformation_base")
mkpath(outdir)
serialize(joinpath(outdir, "adv_emb_" * name * ".jls"), E)
serialize(joinpath(outdir, "adv_form_" * name * ".jls"), F)
println("saved $(outdir)/adv_emb_$(name).jls and adv_form_$(name).jls")
